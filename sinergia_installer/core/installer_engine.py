from PyQt6.QtCore import QObject, QProcess, QProcessEnvironment, pyqtSignal
from sinergia_installer.models.install_config import InstallConfig, ManualPartitionAssignment


def _hunspell_pkg_for_locale(locale_str: str | None) -> str | None:
    code = (locale_str or "es_AR.UTF-8").split(".")[0].strip()
    if not code:
        return None
    mapping = {
        "es_AR": "hunspell-es_ar",
        "es_ES": "hunspell-es_es",
        "es_MX": "hunspell-es_mx",
        "es_CL": "hunspell-es_cl",
        "es_CO": "hunspell-es_co",
        "es_UY": "hunspell-es_uy",
        "es_PE": "hunspell-es_pe",
        "en_US": "hunspell-en_us",
        "en_GB": "hunspell-en_gb",
        "pt_BR": "hunspell-pt_br",
        "fr_FR": "hunspell-fr",
        "de_DE": "hunspell-de",
        "it_IT": "hunspell-it",
    }
    if code in mapping:
        return mapping[code]
    if code.startswith("es_"):
        return "hunspell-es_ar"
    parts = code.split("_")
    if len(parts) == 2:
        return f"hunspell-{parts[0].lower()}_{parts[1].lower()}"
    return None


def build_chroot_env(config: InstallConfig) -> dict[str, str]:
    root_pw = config.password if config.same_password_for_root else config.root_password
    return {
        "LOCALE": config.locale,
        "KEYMAP": config.keymap,
        "TIMEZONE": config.timezone,
        "HOSTNAME": config.hostname,
        "USERNAME": config.username,
        "FULL_NAME": config.full_name,
        "PASSWORD": config.password,
        "ROOT_PASSWORD": root_pw,
        "SUDO_NOPASSWD": "1" if config.sudo_nopasswd else "0",
        "IS_UEFI": "1" if config.partitions.is_uefi else "0",
        "DESKTOP_ENV": config.desktop_env,
        "ENABLE_BLUETOOTH": "1" if config.enable_bluetooth else "0",
        "ENABLE_PRINTING": "1" if config.enable_printing else "0",
        "ENABLE_FIREWALL": "1" if config.enable_firewall else "0",
        "POST_EXTRA_PKGS": " ".join(dict.fromkeys(config.post_packages)),
    }


def _format_cmd_for_log(cmd: list[str]) -> str:
    return " ".join(
        "PASSWORD=***"
        if p.startswith("PASSWORD=")
        else "ROOT_PASSWORD=***"
        if p.startswith("ROOT_PASSWORD=")
        else p
        for p in cmd
    )


def _format_fs_cmd(dev: str, fstype: str) -> tuple[str, list[str]]:
    fs = (fstype or "ext4").lower()
    if fs == "btrfs":
        return f"Formatear {dev} como BTRFS", ["mkfs.btrfs", "-f", dev]
    if fs == "vfat":
        return f"Formatear {dev} como FAT32 (vfat)", ["mkfs.fat", "-F32", dev]
    if fs == "swap":
        return f"Formatear {dev} como swap", ["mkswap", "-f", dev]
    return f"Formatear {dev} como ext4", ["mkfs.ext4", "-F", dev]


class InstallerEngine(QObject):
    log_line = pyqtSignal(str)
    step_changed = pyqtSignal(int, int, str)
    finished_install = pyqtSignal(bool, str)

    def __init__(self, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._process: QProcess | None = None
        self._steps: list[tuple[str, list[str]]] = []
        self._current_index = 0
        self._cancelled = False
        self._active_config: InstallConfig | None = None

    def _auto_partition_script(self, config: InstallConfig) -> str:
        from sinergia_installer.core.auto_partition_plan import GIB, compute_auto_plan

        pr = config.partitions
        swap_gib = int(pr.auto_swap_gib) if pr.auto_swap else 0
        sep_home = bool(pr.auto_separate_home)
        uefi = bool(pr.is_uefi)
        fs = (pr.root_fs or "ext4").lower()

        disk_bytes = int(getattr(pr, "target_disk_bytes", 0) or 0)
        if disk_bytes <= 0:
            disk_bytes = 120 * GIB

        specs = compute_auto_plan(
            disk_bytes,
            is_uefi=uefi,
            auto_swap=bool(pr.auto_swap),
            auto_swap_gib=swap_gib,
            auto_separate_home=sep_home,
            root_fs=fs,
            home_fs=fs,
        )

        lines = [
            "set -euo pipefail",
            f'DISK="{pr.target_disk}"',
            'for m in $(lsblk -ln -o MOUNTPOINT "$DISK" | awk \'NF\' | sort -r); do umount -R "$m" 2>/dev/null || true; done',
            'for part in $(lsblk -ln -o PATH "$DISK" | tail -n +2); do swapoff "$part" 2>/dev/null || true; done',
            'wipefs -af "$DISK" && sgdisk --zap-all "$DISK" && udevadm settle',
            "n=1; EFI_N=''; SWAP_N=''; ROOT_N=''; HOME_N=''",
        ]

        for spec in specs:
            if not spec.sgdisk_type or not spec.sgdisk_size:
                continue
            lines.append(
                f'sgdisk -n "${{n}}:0:{spec.sgdisk_size}" -t "${{n}}:{spec.sgdisk_type}" -c "${{n}}:{spec.name}" "$DISK"'
            )
            if spec.name == "EFI":
                lines.append('EFI_N="$n"')
            elif spec.name == "Swap":
                lines.append('SWAP_N="$n"')
            elif spec.name == "/":
                lines.append('ROOT_N="$n"')
            elif spec.name == "/home":
                lines.append('HOME_N="$n"')
            lines.append("n=$((n+1))")

        lines.extend([
            'partprobe "$DISK" || true; udevadm settle',
            'pp() { case $DISK in *nvme[0-9]*n[0-9]*|*mmcblk[0-9]*) printf "%sp%s" "$DISK" "$1" ;; *) printf "%s%s" "$DISK" "$1" ;; esac; }',
            "mkdir -p /run/sinergia-auto",
            '[ -n "$ROOT_N" ] && pp "$ROOT_N" > /run/sinergia-auto/root_dev || : > /run/sinergia-auto/root_dev',
            '[ -n "$EFI_N" ] && pp "$EFI_N" > /run/sinergia-auto/efi_dev || : > /run/sinergia-auto/efi_dev',
            '[ -n "$SWAP_N" ] && pp "$SWAP_N" > /run/sinergia-auto/swap_dev || : > /run/sinergia-auto/swap_dev',
            '[ -n "$HOME_N" ] && pp "$HOME_N" > /run/sinergia-auto/home_dev || : > /run/sinergia-auto/home_dev',
        ])
        return chr(10).join(lines) + chr(10)

    def _effective_manual_entries(self, pr) -> list[ManualPartitionAssignment]:
        if pr.manual_assignments:
            return [e for e in pr.manual_assignments if (e.mountpoint or "").strip()]
        fallback: list[ManualPartitionAssignment] = []
        if pr.root_device:
            fallback.append(
                ManualPartitionAssignment(
                    device=pr.root_device,
                    mountpoint="/",
                    fstype=(pr.root_fs or "ext4").lower() if pr.format_root else "keep",
                    format_part=bool(pr.format_root),
                )
            )
        if pr.is_uefi and pr.efi_device:
            fallback.append(
                ManualPartitionAssignment(
                    device=pr.efi_device,
                    mountpoint="/boot/efi",
                    fstype="vfat" if pr.format_efi else "keep",
                    format_part=bool(pr.format_efi),
                )
            )
        if pr.home_device:
            h_fs = (pr.home_fs or pr.root_fs or "ext4").lower()
            fallback.append(
                ManualPartitionAssignment(
                    device=pr.home_device,
                    mountpoint="/home",
                    fstype=h_fs if pr.format_home else "keep",
                    format_part=bool(pr.format_home),
                )
            )
        swap_dev = (getattr(pr, "swap_device", "") or "").strip()
        if swap_dev:
            fmt_swap = bool(getattr(pr, "format_swap", True))
            fallback.append(
                ManualPartitionAssignment(
                    device=swap_dev,
                    mountpoint="swap",
                    fstype="swap" if fmt_swap else "keep",
                    format_part=fmt_swap,
                )
            )
        return fallback

    def _detect_fs_script(self, dev: str) -> str:
        return f"blkid -s TYPE -o value '{dev}' 2>/dev/null || true"

    def build_plan(self, config: InstallConfig) -> list[tuple[str, list[str]]]:
        pr = config.partitions
        plan: list[tuple[str, list[str]]] = []
        is_auto = pr.mode == "auto" and bool(pr.target_disk)
        fs = (pr.root_fs or "ext4").lower()
        nl = chr(10)

        if is_auto:
            plan.append(("Preparando el disco...", ["bash", "-c", self._auto_partition_script(config)]))
            prep_parts = [
                "set -euo pipefail",
                'ROOT_DEV="$(cat /run/sinergia-auto/root_dev)"',
                'EFI_DEV="$(cat /run/sinergia-auto/efi_dev)"',
                'HOME_DEV="$(cat /run/sinergia-auto/home_dev)"',
                'SWAP_DEV="$(cat /run/sinergia-auto/swap_dev)"',
                f'FS="{fs}"',
                'if [ "$FS" = "btrfs" ]; then',
                '  wipefs -af "$ROOT_DEV" 2>/dev/null || true',
                '  mkfs.btrfs -f "$ROOT_DEV" && udevadm settle',
                '  mkdir -p /mnt_btrfs && mount -t btrfs -o subvolid=5 "$ROOT_DEV" /mnt_btrfs',
                '  btrfs subvolume create /mnt_btrfs/@',
                '  [ -z "$HOME_DEV" ] && btrfs subvolume create /mnt_btrfs/@home',
                '  btrfs subvolume create /mnt_btrfs/@log',
                '  btrfs subvolume create /mnt_btrfs/@cache',
                '  btrfs subvolume create /mnt_btrfs/@snapshots',
                '  umount /mnt_btrfs && rmdir /mnt_btrfs && mkdir -p /mnt',
                '  mount -t btrfs -o subvol=@,compress=zstd:1,noatime "$ROOT_DEV" /mnt',
                '  mkdir -p /mnt/var/log /mnt/var/cache /mnt/.snapshots',
                '  [ -z "$HOME_DEV" ] && mkdir -p /mnt/home && mount -t btrfs -o subvol=@home,compress=zstd:1,noatime "$ROOT_DEV" /mnt/home',
                '  mount -t btrfs -o subvol=@log,compress=zstd:1,noatime "$ROOT_DEV" /mnt/var/log',
                '  mount -t btrfs -o subvol=@cache,compress=zstd:1,noatime "$ROOT_DEV" /mnt/var/cache',
                '  mount -t btrfs -o subvol=@snapshots,compress=zstd:1,noatime "$ROOT_DEV" /mnt/.snapshots',
                'else',
                '  mkfs.ext4 -F "$ROOT_DEV" && udevadm settle && mkdir -p /mnt && mount -t "$FS" "$ROOT_DEV" /mnt',
                'fi',
                'if [ -n "$EFI_DEV" ]; then mkdir -p /mnt/boot/efi && mkfs.fat -F32 "$EFI_DEV" && udevadm settle && mount -t vfat "$EFI_DEV" /mnt/boot/efi; fi',
                'if [ -n "$HOME_DEV" ]; then mkdir -p /mnt/home; if [ "$FS" = "btrfs" ]; then mkfs.btrfs -f "$HOME_DEV" && udevadm settle && mount -t btrfs -o compress=zstd:1,noatime "$HOME_DEV" /mnt/home; else mkfs.ext4 -F "$HOME_DEV" && udevadm settle && mount -t ext4 "$HOME_DEV" /mnt/home; fi; fi',
                'if [ -n "$SWAP_DEV" ]; then mkswap -f "$SWAP_DEV" && swapon "$SWAP_DEV"; fi',
            ]
            plan.append(("Preparando las particiones...", ["bash", "-c", nl.join(prep_parts) + nl]))
        else:
            entries = self._effective_manual_entries(pr)
            root_entry = next((e for e in entries if e.mountpoint == "/"), None)
            has_separate_home = any(e.mountpoint == "/home" for e in entries)

            for e in entries:
                if e.format_part and e.fstype and e.fstype != "keep":
                    lbl, cmd = _format_fs_cmd(e.device, e.fstype)
                    plan.append((lbl, cmd))

            if root_entry is not None:
                r_dev = root_entry.device
                r_fs = root_entry.fstype if root_entry.format_part and root_entry.fstype != "keep" else ""
                if r_fs == "btrfs" and root_entry.format_part:
                    b_parts = [
                        "set -euo pipefail",
                        f'mkdir -p /mnt_btrfs && udevadm settle && mount -t btrfs -o subvolid=5 "{r_dev}" /mnt_btrfs',
                        "btrfs subvolume create /mnt_btrfs/@",
                        *([] if has_separate_home else ["btrfs subvolume create /mnt_btrfs/@home"]),
                        "btrfs subvolume create /mnt_btrfs/@log",
                        "btrfs subvolume create /mnt_btrfs/@cache",
                        "btrfs subvolume create /mnt_btrfs/@snapshots",
                        f'umount /mnt_btrfs && rmdir /mnt_btrfs && mkdir -p /mnt && mount -t btrfs -o subvol=@,compress=zstd:1,noatime "{r_dev}" /mnt',
                        "mkdir -p /mnt/var/log /mnt/var/cache /mnt/.snapshots",
                        *([] if has_separate_home else [f'mkdir -p /mnt/home && mount -t btrfs -o subvol=@home,compress=zstd:1,noatime "{r_dev}" /mnt/home']),
                        f'mount -t btrfs -o subvol=@log,compress=zstd:1,noatime "{r_dev}" /mnt/var/log',
                        f'mount -t btrfs -o subvol=@cache,compress=zstd:1,noatime "{r_dev}" /mnt/var/cache',
                        f'mount -t btrfs -o subvol=@snapshots,compress=zstd:1,noatime "{r_dev}" /mnt/.snapshots',
                    ]
                    plan.append(("Preparando el sistema de archivos...", ["bash", "-c", nl.join(b_parts) + nl]))
                else:
                    mount_root_script = (
                        "set -euo pipefail\n"
                        f'DEV="{r_dev}"\n'
                        f'FST="$(blkid -s TYPE -o value "$DEV" 2>/dev/null || true)"\n'
                        'mkdir -p /mnt\n'
                        'if [ "$FST" = "btrfs" ] && btrfs subvolume list "$DEV" 2>/dev/null | grep -qE " path @$" ; then\n'
                        '  mount -t btrfs -o subvol=@,compress=zstd:1,noatime "$DEV" /mnt\n'
                        'else\n'
                        '  mount "$DEV" /mnt\n'
                        'fi\n'
                    )
                    plan.append(("Preparando el sistema de archivos...", ["bash", "-c", mount_root_script]))

            for e in entries:
                if e.mountpoint in ("/", "swap"):
                    continue
                target_mp = f"/mnt{e.mountpoint}"
                eff_fs = e.fstype if e.format_part and e.fstype != "keep" else ""
                opts = "-o compress=zstd:1,noatime " if eff_fs == "btrfs" else ""
                fs_flag = "-t vfat " if (eff_fs == "vfat" or e.mountpoint == "/boot/efi") else ""
                mount_script = (
                    "set -euo pipefail\n"
                    f'mkdir -p "{target_mp}"\n'
                    f'FST="$(blkid -s TYPE -o value "{e.device}" 2>/dev/null || true)"\n'
                    'if [ "$FST" = "swap" ]; then\n'
                    f'  echo "Omitiendo montaje en {target_mp}: {e.device} es swap"\n'
                    '  exit 0\n'
                    'fi\n'
                    f'mount {fs_flag}{opts}"{e.device}" "{target_mp}"\n'
                )
                plan.append(("Preparando particiones adicionales...", ["bash", "-c", mount_script]))

            for e in entries:
                if e.mountpoint == "swap":
                    plan.append(("Activando memoria de intercambio...", ["swapon", e.device]))

        sfs_cmd = "set -e; SFS=/run/archiso/bootmnt/arch/x86_64/airootfs.sfs; [ -f \"$SFS\" ] || SFS=$(find /run/archiso -name airootfs.sfs 2>/dev/null | head -n 1); if [ -n \"$SFS\" ] && [ -f \"$SFS\" ] && command -v unsquashfs >/dev/null 2>&1; then unsquashfs -f -d /mnt \"$SFS\"; else rsync -aAX --exclude=/dev/* --exclude=/proc/* --exclude=/sys/* --exclude=/tmp/* --exclude=/run/* --exclude=/mnt/* --exclude=/media/* --exclude=/var/tmp/* --exclude=/var/cache/pacman/pkg/* --exclude=/lost+found / /mnt/; fi"
        krn_cmd = 'set -e; KRN=/run/archiso/bootmnt/arch/boot/x86_64/vmlinuz-linux; [ -f "$KRN" ] || KRN=$(find /run/archiso -name "vmlinuz*" 2>/dev/null | head -n 1); [ -f "$KRN" ] || [ ! -f /boot/vmlinuz-linux ] || KRN=/boot/vmlinuz-linux; mkdir -p /mnt/boot && cp "$KRN" /mnt/boot/vmlinuz-linux'
        fstab_cmd = 'set -e; printf %s aW1wb3J0IG9zLCBzdWJwcm9jZXNzCgpvcy5tYWtlZGlycygiL21udC9ldGMiLCBleGlzdF9vaz1UcnVlKQpvdXQgPSAiIgp0cnk6CiAgICByID0gc3VicHJvY2Vzcy5ydW4oWyJnZW5mc3RhYiIsICItVSIsICIvbW50Il0sIGNhcHR1cmVfb3V0cHV0PVRydWUsIHRleHQ9VHJ1ZSwgY2hlY2s9VHJ1ZSkKICAgIG91dCA9IHIuc3Rkb3V0CmV4Y2VwdCBFeGNlcHRpb246CiAgICByID0gc3VicHJvY2Vzcy5ydW4oWyJmaW5kbW50IiwgIi1ybiIsICItbyIsICJUQVJHRVQsU09VUkNFLEZTVFlQRSxPUFRJT05TIl0sIGNhcHR1cmVfb3V0cHV0PVRydWUsIHRleHQ9VHJ1ZSwgY2hlY2s9VHJ1ZSkKICAgIHJvd3MgPSBbXQogICAgZm9yIGxpbmUgaW4gci5zdGRvdXQuc3BsaXRsaW5lcygpOgogICAgICAgIHBhcnRzID0gbGluZS5zcGxpdChOb25lLCAzKQogICAgICAgIGlmIGxlbihwYXJ0cykgPCAzOgogICAgICAgICAgICBjb250aW51ZQogICAgICAgIHRndCwgc3JjLCBmc3QgPSBwYXJ0c1swXSwgcGFydHNbMV0sIHBhcnRzWzJdCiAgICAgICAgb3B0cyA9IHBhcnRzWzNdIGlmIGxlbihwYXJ0cykgPiAzIGVsc2UgImRlZmF1bHRzIgogICAgICAgIGlmIHRndCA9PSAiL21udCIgb3IgdGd0LnN0YXJ0c3dpdGgoIi9tbnQvIik6CiAgICAgICAgICAgIHJlbCA9IHRndFs0Ol0gb3IgIi8iCiAgICAgICAgICAgIG9wdHNfY2xlYW4gPSAiLCIuam9pbih4IGZvciB4IGluIG9wdHMuc3BsaXQoIiwiKSBpZiBub3QgeC5zdGFydHN3aXRoKCJzdWJ2b2w9IikpIG9yICJkZWZhdWx0cyIKICAgICAgICAgICAgcm93cy5hcHBlbmQoZiJ7c3JjfVx0e3JlbH1cdHtmc3R9XHR7b3B0c19jbGVhbn1cdDBcdDAiKQogICAgb3V0ID0gIlxuIi5qb2luKHJvd3MpICsgKCJcbiIgaWYgcm93cyBlbHNlICIiKQoKYXNzZXJ0IG91dC5zdHJpcCgpLCAiZnN0YWIgdmFjaW8iCgpmb3IgZCBpbiBzdWJwcm9jZXNzLnJ1bihbImJsa2lkIiwgIi10IiwgIlRZUEU9c3dhcCIsICItbyIsICJkZXZpY2UiXSwgY2FwdHVyZV9vdXRwdXQ9VHJ1ZSwgdGV4dD1UcnVlKS5zdGRvdXQuc3BsaXRsaW5lcygpOgogICAgZCA9IGQuc3RyaXAoKQogICAgaWYgbm90IGQ6CiAgICAgICAgY29udGludWUKICAgIHUgPSBzdWJwcm9jZXNzLnJ1bihbImJsa2lkIiwgIi1zIiwgIlVVSUQiLCAiLW8iLCAidmFsdWUiLCBkXSwgY2FwdHVyZV9vdXRwdXQ9VHJ1ZSwgdGV4dD1UcnVlKS5zdGRvdXQuc3RyaXAoKQogICAgaWYgdSBhbmQgZiJVVUlEPXt1fSIgbm90IGluIG91dDoKICAgICAgICBvdXQgKz0gZiJVVUlEPXt1fVx0bm9uZVx0c3dhcFx0ZGVmYXVsdHNcdDBcdDBcbiIKCndpdGggb3BlbigiL21udC9ldGMvZnN0YWIiLCAidyIsIGVuY29kaW5nPSJ1dGYtOCIpIGFzIGY6CiAgICBmLndyaXRlKG91dCkK | base64 -d | python3 -'
        keyrings_cmd = 'set -e; mkdir -p /mnt/usr/share/pacman/keyrings /mnt/etc/pacman.d; if [ -d /usr/share/pacman/keyrings ]; then cp -a /usr/share/pacman/keyrings/. /mnt/usr/share/pacman/keyrings/; fi; for f in /etc/pacman.d/sinergia-repo.asc /etc/pacman.d/chaotic-mirrorlist; do [ -f "$f" ] && cp -f "$f" /mnt/etc/pacman.d/; done'
        ml_cmd = (
            'python3 -c "from pathlib import Path; p=Path(\\\"/mnt/etc/pacman.conf\\\"); t=p.read_text(); nl=chr(10); '
            'p.write_text(t.replace(\\\"#[multilib]\\\"+nl+\\\"#Include = /etc/pacman.d/mirrorlist\\\", \\\"[multilib]\\\"+nl+\\\"Include = /etc/pacman.d/mirrorlist\\\")) if \\\"#[multilib]\\\" in t else None" '
            '&& arch-chroot /mnt pacman -Sy --noconfirm || true'
        )

        if config.install_mode == "online":
            de_pkgs_map = {
                "plasma": "plasma sddm sddm-kcm konsole dolphin kcalc",
                "gnome": "gnome gdm gnome-tweaks file-roller xdg-user-dirs-gtk gedit gnome-browser-connector extension-manager",
                "xfce": "xfce4 xfce4-goodies papirus-icon-theme lightdm lightdm-gtk-greeter network-manager-applet gvfs gvfs-mtp gvfs-smb xdg-user-dirs-gtk xfce4-whiskermenu-plugin xfce4-pulseaudio-plugin xfce4-power-manager pavucontrol",
            }
            de_pkgs = de_pkgs_map.get(config.desktop_env, de_pkgs_map["plasma"])
            selected_kernels = list(dict.fromkeys(getattr(config, "kernels", None) or ["linux"]))
            kernel_pkgs_list: list[str] = []
            for k in selected_kernels:
                kernel_pkgs_list.append(k)
                kernel_pkgs_list.append(f"{k}-headers")
            kernel_pkgs = " ".join(dict.fromkeys(kernel_pkgs_list))
            base_pkgs = (
                f"base {kernel_pkgs} linux-firmware networkmanager grub efibootmgr sudo "
                "pipewire pipewire-pulse wireplumber os-prober ntfs-3g btrfs-progs base-devel "
                "fastfetch openssh git nano less man-db xdg-user-dirs xdg-utils powerline-fonts"
            )
            prep_online_cmd = (
                "set -e; "
                "rm -rf /mnt/usr/share/pacman/keyrings; "
                "mkdir -p /mnt/etc/pacman.d /mnt/usr/share/pacman/keyrings /mnt/var/cache/pacman/pkg; "
                "cp -f /etc/pacman.conf /mnt/etc/pacman.pacstrap.conf; "
                "for f in /etc/pacman.d/mirrorlist /etc/pacman.d/sinergia-repo.asc /etc/pacman.d/chaotic-mirrorlist; do "
                '  [ -f "$f" ] && cp -f "$f" /mnt/etc/pacman.d/; '
                "done; "
                "python3 -c \"from pathlib import Path; p = Path('/mnt/etc/pacman.pacstrap.conf'); t = p.read_text(encoding='utf-8'); nl = chr(10); t = t.replace('#[multilib]' + nl + '#Include = /etc/pacman.d/mirrorlist', '[multilib]' + nl + 'Include = /etc/pacman.d/mirrorlist'); p.write_text(t, encoding='utf-8')\"; "
                "[ -f /mnt/etc/pacman.pacstrap.conf ]"
            )
            merged_extra = list(
                dict.fromkeys(
                    list(config.extra_packages) + list(getattr(config, "custom_packages", []) or [])
                )
            )
            extra_pkgs = " ".join(merged_extra)
            if config.desktop_env == "gnome":
                for _pkg in ("gnome-terminal-transparency", "gnome-shell-extension-dash-to-dock"):
                    if _pkg not in config.post_packages:
                        config.post_packages.append(_pkg)
            pacstrap_cmd = (
                "set -eo pipefail; "
                "mkdir -p /mnt/var/cache/pacman/pkg; "
                f"pacstrap -K -C /mnt/etc/pacman.pacstrap.conf /mnt {base_pkgs} {de_pkgs} {extra_pkgs} < /dev/null; "
                "rm -f /mnt/etc/pacman.pacstrap.conf; "
                "cp -f /etc/pacman.conf /mnt/etc/pacman.conf || true"
            )
            assets_sync_cmd = (
                "set -e; "
                "mkdir -p /mnt/usr/local/bin /mnt/usr/share/pixmaps /mnt/usr/share/backgrounds /mnt/usr/share/sinergia; "
                "cp -f /usr/local/bin/sinergia-post-install.sh /mnt/usr/local/bin/sinergia-post-install.sh; "
                "[ -x /usr/local/bin/sinergia-patch-panel ] && cp -f /usr/local/bin/sinergia-patch-panel /mnt/usr/local/bin/sinergia-patch-panel || true; "
                '[ -f /usr/share/pixmaps/sinergia-linux.png ] && cp -f /usr/share/pixmaps/sinergia-linux.png /mnt/usr/share/pixmaps/sinergia-linux.png || true; for _s in "/usr/share/pixmaps/sinergia-gdm-logo.png" "/home/nacho/Leo sinergia/sinergia_welcome/welcome.svg"; do if [ -f "$_s" ]; then cp -f "$_s" /mnt/usr/share/pixmaps/sinergia-gdm-logo.png && chmod 0644 /mnt/usr/share/pixmaps/sinergia-gdm-logo.png && break; fi; done; '
                "[ -d /usr/share/backgrounds/sinergia ] && cp -a /usr/share/backgrounds/sinergia /mnt/usr/share/backgrounds/ || true; "
                "[ -d /usr/share/sinergia ] && cp -a /usr/share/sinergia/. /mnt/usr/share/sinergia/ || true; "
                "[ -d /usr/share/oh-my-bash ] && rm -rf /mnt/usr/share/oh-my-bash && cp -a /usr/share/oh-my-bash /mnt/usr/share/oh-my-bash || true; "
                "[ -f /etc/skel/.bashrc ] && mkdir -p /mnt/etc/skel && cp -f /etc/skel/.bashrc /mnt/etc/skel/.bashrc || true; "
                "mkdir -p /mnt/usr/share/sddm/themes /mnt/etc/sddm.conf.d /mnt/usr/share/plasma/look-and-feel; "
                "[ -d /usr/share/sddm/themes/sinergia-sddm ] && cp -a /usr/share/sddm/themes/sinergia-sddm /mnt/usr/share/sddm/themes/ || true; "
                "[ -f /etc/sddm.conf.d/10-sinergia-theme.conf ] && cp -f /etc/sddm.conf.d/10-sinergia-theme.conf /mnt/etc/sddm.conf.d/10-sinergia-theme.conf || true; [ -f /etc/sddm.conf.d/10-wayland.conf ] && cp -f /etc/sddm.conf.d/10-wayland.conf /mnt/etc/sddm.conf.d/10-wayland.conf || true; "
                "[ -d /usr/share/plasma/look-and-feel/org.sinergia.desktop ] && cp -a /usr/share/plasma/look-and-feel/org.sinergia.desktop /mnt/usr/share/plasma/look-and-feel/ || true; "
                "[ -d /usr/share/grub/themes/sinergia ] && mkdir -p /mnt/usr/share/grub/themes && rm -rf /mnt/usr/share/grub/themes/sinergia && cp -a /usr/share/grub/themes/sinergia /mnt/usr/share/grub/themes/ || true; "
                "rm -f /mnt/etc/sddm.conf.d/autologin.conf"
            )
            plan.append(("Preparando la instalación...", ["bash", "-c", prep_online_cmd]))
            plan.append((f"Instalando base + {config.desktop_env.upper()}...", ["bash", "-c", pacstrap_cmd]))
            plan.append(("Configurando particiones del sistema...", ["bash", "-c", fstab_cmd]))
            plan.append(("Aplicando identidad de Sinergia Linux...", ["bash", "-c", assets_sync_cmd]))
            plan.append(("Preparando configuración final...", ["chmod", "0755", "/mnt/usr/local/bin/sinergia-post-install.sh"]))
        else:
            sfs_cmd = 'set -e; SFS=/run/archiso/bootmnt/arch/x86_64/airootfs.sfs; [ -f "$SFS" ] || SFS=$(find /run/archiso -name airootfs.sfs 2>/dev/null | head -n 1); if [ -n "$SFS" ] && [ -f "$SFS" ] && command -v unsquashfs >/dev/null 2>&1; then unsquashfs -f -d /mnt "$SFS"; else rsync -aAX --exclude=/dev/* --exclude=/proc/* --exclude=/sys/* --exclude=/tmp/* --exclude=/run/* --exclude=/mnt/* --exclude=/media/* --exclude=/var/tmp/* --exclude=/var/cache/pacman/pkg/* --exclude=/lost+found / /mnt/; fi'
            krn_cmd = 'set -e; KRN=/run/archiso/bootmnt/arch/boot/x86_64/vmlinuz-linux; [ -f "$KRN" ] || KRN=$(find /run/archiso -name "vmlinuz*" 2>/dev/null | head -n 1); [ -f "$KRN" ] || [ ! -f /boot/vmlinuz-linux ] || KRN=/boot/vmlinuz-linux; mkdir -p /mnt/boot && cp "$KRN" /mnt/boot/vmlinuz-linux'
            plan.append((f"Instalando base + {config.desktop_env.upper()}...", ["bash", "-c", sfs_cmd]))
            plan.append(("Instalando núcleo del sistema...", ["bash", "-c", krn_cmd]))
            plan.append(("Configurando particiones del sistema...", ["bash", "-c", fstab_cmd]))
            plan.append(("Configurando claves de seguridad...", ["bash", "-c", keyrings_cmd]))
            plan.append(("Configurando repositorios...", ["bash", "-c", ml_cmd]))
            plan.append(("Configurando inicio de sesión...", ["rm", "-f", "/mnt/etc/sddm.conf.d/autologin.conf"]))
            plan.append(("Preparando configuración final...", ["chmod", "0755", "/mnt/usr/local/bin/sinergia-post-install.sh"]))
        env_vars = [f"{k}={v}" for k, v in build_chroot_env(config).items()]
        plan.append(("Configurando usuario, zona horaria y arranque...", ["arch-chroot", "/mnt", "env", *env_vars, "bash", "/usr/local/bin/sinergia-post-install.sh"]))
        plan.append(("Guardando cambios en el disco...", ["sync"]))
        plan.append(("Finalizando instalación...", ["umount", "-R", "/mnt"]))
        return plan

    def _run_next_real_step(self) -> None:
        if self._cancelled:
            self.finished_install.emit(False, "Instalación cancelada.")
            return
        total = len(self._steps)
        if self._current_index >= total:
            self.finished_install.emit(True, "Instalación completada.")
            return
        label, cmd = self._steps[self._current_index]
        self.step_changed.emit(self._current_index + 1, total, label)
        self.log_line.emit(f"==> {label}")
        self.log_line.emit(f"$ {_format_cmd_for_log(cmd)}")
        self._process = QProcess(self)
        self._process.setProcessChannelMode(QProcess.ProcessChannelMode.MergedChannels)
        qenv = QProcessEnvironment.systemEnvironment()
        if cmd[0] == "arch-chroot" and self._active_config is not None:
            for k, v in build_chroot_env(self._active_config).items():
                qenv.insert(k, v)
        self._process.setProcessEnvironment(qenv)
        self._process.readyReadStandardOutput.connect(self._on_output)
        self._process.finished.connect(self._on_step_finished)
        self._process.start(cmd[0], cmd[1:])

    def _on_output(self) -> None:
        if not self._process:
            return
        text = bytes(self._process.readAllStandardOutput()).decode("utf-8", errors="replace")
        for line in text.splitlines():
            if line.strip():
                self.log_line.emit(line)

    def _on_step_finished(self, exit_code: int, exit_status: QProcess.ExitStatus) -> None:
        if exit_status != QProcess.ExitStatus.NormalExit or exit_code != 0:
            self.finished_install.emit(False, f"Error en el paso {self._current_index + 1} (código {exit_code}).")
            return
        self._current_index += 1
        self._run_next_real_step()

    def start(self, config: InstallConfig) -> None:
        self._cancelled = False
        self._active_config = config
        self._steps = self.build_plan(config)
        self._current_index = 0
        if not self._steps:
            self.finished_install.emit(False, "No hay pasos definidos para ejecutar.")
            return
        if config.dry_run:
            self._run_dry_run()
        else:
            self._run_next_real_step()

    def cancel(self) -> None:
        self._cancelled = True
        if self._process and self._process.state() != QProcess.ProcessState.NotRunning:
            self._process.kill()

    def _run_dry_run(self) -> None:
        total = len(self._steps)
        for idx, (label, cmd) in enumerate(self._steps, start=1):
            if self._cancelled:
                self.finished_install.emit(False, "Simulación cancelada por el usuario.")
                return
            self.step_changed.emit(idx, total, label)
            self.log_line.emit(f"[DRY-RUN] {label}")
            self.log_line.emit(f"          $ {_format_cmd_for_log(cmd)}")
        self.finished_install.emit(True, "Simulación completada sin modificar discos.")
