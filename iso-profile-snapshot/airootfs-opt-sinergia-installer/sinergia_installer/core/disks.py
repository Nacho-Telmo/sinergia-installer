import json
import os
import shutil
import subprocess
from dataclasses import dataclass

from sinergia_installer.models.install_config import ManualPartitionAssignment


MIN_AUTO_DISK_BYTES = 16 * 1024**3
MIN_SEPARATE_HOME_DISK_BYTES = 32 * 1024**3
MIN_ROOT_GIB = 20
EFI_MIB = 512


@dataclass
class PartitionInfo:
    name: str
    path: str
    size: str
    fstype: str
    mountpoint: str | None
    partlabel: str = ""
    label: str = ""


@dataclass
class PhysicalDiskInfo:
    name: str
    path: str
    size_bytes: int
    size_human: str
    model: str
    tran: str


def is_uefi_boot() -> bool:
    return os.path.exists("/sys/firmware/efi")


def has_partition_manager() -> bool:
    return shutil.which("partitionmanager") is not None


def _human_size(num_bytes: int) -> str:
    gib = num_bytes / (1024**3)
    if gib >= 1000:
        return f"{gib / 1024:.2f} TiB"
    return f"{gib:.1f} GiB"


def _top_block_device(dev_path: str) -> str | None:
    cur = dev_path
    seen: set[str] = set()
    while cur and cur not in seen:
        seen.add(cur)
        pk = subprocess.run(
            ["lsblk", "-no", "PKNAME", cur],
            capture_output=True,
            text=True,
            check=False,
        ).stdout.strip()
        parents = [line.strip() for line in pk.splitlines() if line.strip()]
        if not parents:
            break
        cur = f"/dev/{parents[0]}"
    return cur


def _protected_root_disks() -> set[str]:
    protected: set[str] = set()
    for mp in ("/run/archiso/bootmnt", "/run/ventoy", "/run/initramfs", "/"):
        if not os.path.exists(mp):
            continue
        try:
            src_dev = subprocess.run(
                ["findmnt", "-n", "-o", "SOURCE", mp],
                capture_output=True,
                text=True,
                check=False,
            ).stdout.strip()
            if not src_dev or not src_dev.startswith("/dev/"):
                continue
            top = _top_block_device(src_dev)
            if top:
                protected.add(top)
            pk = subprocess.run(
                ["lsblk", "-no", "PKNAME", src_dev],
                capture_output=True,
                text=True,
                check=False,
            ).stdout.strip()
            for line in pk.splitlines():
                dev_name = line.strip()
                if dev_name:
                    protected.add(f"/dev/{dev_name}")
            base = os.path.basename(src_dev)
            if base.startswith(("sd", "vd", "xvd")):
                protected.add(f"/dev/{base.rstrip('0123456789')}")
        except Exception:
            continue
    return protected


def list_physical_disks() -> list[PhysicalDiskInfo]:
    cmd = ["lsblk", "-J", "-b", "-d", "-o", "NAME,PATH,SIZE,MODEL,TRAN,TYPE,RO"]
    proc = subprocess.run(cmd, capture_output=True, text=True, check=True)
    data = json.loads(proc.stdout)
    protected = _protected_root_disks()

    disks: list[PhysicalDiskInfo] = []
    for dev in data.get("blockdevices", []):
        if dev.get("type") != "disk" or bool(dev.get("ro")):
            continue
        path = dev.get("path", "")
        if not path or path in protected:
            continue
        size_bytes = int(dev.get("size") or 0)
        if size_bytes < MIN_AUTO_DISK_BYTES:
            continue
        disks.append(
            PhysicalDiskInfo(
                name=dev.get("name", ""),
                path=path,
                size_bytes=size_bytes,
                size_human=_human_size(size_bytes),
                model=(dev.get("model") or "Disco").strip(),
                tran=(dev.get("tran") or "disco").strip().upper(),
            )
        )
    return disks


def _is_live_mountpoint(mp: str | None) -> bool:
    if not mp:
        return False
    live_prefixes = ("/run/archiso", "/run/ventoy", "/run/initramfs", "/run/media")
    return mp == "/" or any(mp == p or mp.startswith(p + "/") for p in live_prefixes)


def _is_ventoy_or_live_dev(dev: dict) -> bool:
    text = " ".join(
        str(dev.get(k) or "").lower()
        for k in ("partlabel", "label", "name", "path", "mountpoint")
    )
    return any(tok in text for tok in ("ventoy", "vtoyefi", "ventoyfs", "archiso"))


def list_partitions() -> list[PartitionInfo]:
    cmd = ["lsblk", "-J", "-o", "NAME,PATH,SIZE,FSTYPE,MOUNTPOINT,PARTLABEL,LABEL,TYPE"]
    proc = subprocess.run(cmd, capture_output=True, text=True, check=True)
    data = json.loads(proc.stdout)
    protected = _protected_root_disks()
    result: list[PartitionInfo] = []

    def walk(devices: list[dict], parent_path: str = "", ancestor_blocked: bool = False) -> None:
        for dev in devices:
            name = dev.get("name", "")
            path = dev.get("path", "")
            top_parent = parent_path or path
            blocked = (
                ancestor_blocked
                or name.startswith("loop")
                or path in protected
                or top_parent in protected
                or _is_ventoy_or_live_dev(dev)
            )
            if dev.get("type") == "part":
                mp = dev.get("mountpoint")
                if blocked or _is_live_mountpoint(mp):
                    continue
                result.append(
                    PartitionInfo(
                        name=name,
                        path=path,
                        size=dev.get("size", ""),
                        fstype=dev.get("fstype") or "sin formato",
                        mountpoint=mp,
                        partlabel=(dev.get("partlabel") or "").strip(),
                        label=(dev.get("label") or "").strip(),
                    )
                )
            if "children" in dev:
                walk(dev["children"], top_parent, blocked)

    walk(data.get("blockdevices", []))
    return result



def validate_auto_assignment(
    target_disk: str,
    disk_size_bytes: int,
    auto_swap: bool,
    swap_gib: int,
    separate_home: bool,
) -> list[str]:
    errors: list[str] = []
    if not target_disk:
        errors.append("Seleccioná un disco destino para el particionado automático.")
        return errors
    min_req = MIN_SEPARATE_HOME_DISK_BYTES if separate_home else MIN_AUTO_DISK_BYTES
    if disk_size_bytes > 0 and disk_size_bytes < min_req:
        req_gib = min_req // (1024**3)
        errors.append(
            f"El disco {target_disk} es menor al mínimo recomendado ({req_gib} GiB) para este esquema automático."
        )
    if auto_swap and swap_gib < 1:
        errors.append("El tamaño de swap debe ser al menos 1 GiB.")
    return errors


def validate_manual_entries(
    entries: list[ManualPartitionAssignment],
    uefi: bool,
    partitions_by_dev: dict[str, PartitionInfo] | None = None,
) -> list[str]:
    errors: list[str] = []
    active = [e for e in entries if (e.mountpoint or "").strip()]
    known = partitions_by_dev or {}

    root_entries = [e for e in active if e.mountpoint == "/"]
    if len(root_entries) == 0:
        errors.append("Debés asignar una partición al punto de montaje raíz (/).")
    elif len(root_entries) > 1:
        errors.append("Solo puede haber una partición asignada a raíz (/).")

    seen_mp: set[str] = set()
    seen_dev: set[str] = set()
    for e in active:
        if e.device in seen_dev:
            errors.append(f"La partición {e.device} está asignada más de una vez.")
        seen_dev.add(e.device)

        if e.mountpoint != "swap":
            if e.mountpoint in seen_mp:
                errors.append(f"El punto de montaje {e.mountpoint} está repetido.")
            seen_mp.add(e.mountpoint)

        if e.mountpoint == "swap" and e.format_part and e.fstype not in ("swap", "keep"):
            errors.append(f"La partición swap ({e.device}) debe usar tipo 'swap'.")
        if e.mountpoint in ("/boot/efi", "/boot") and e.format_part and e.fstype not in ("vfat", "ext4", "keep"):
            errors.append(f"La partición {e.mountpoint} ({e.device}) debe usar 'vfat' o 'ext4'.")

        info = known.get(e.device)
        cur_fs = (info.fstype or "").lower() if info else ""
        if not e.format_part and e.fstype == "keep" and info is not None:
            if cur_fs in ("", "sin formato") and e.mountpoint in ("/", "/boot/efi", "/boot", "/home", "swap"):
                errors.append(
                    f"La partición {e.device} asignada a {e.mountpoint} figura sin formato: elegí un sistema de archivos para formatearla."
                )
            elif e.mountpoint == "swap" and cur_fs not in ("swap", "linux-swap"):
                errors.append(
                    f"La partición {e.device} asignada a swap tiene formato '{info.fstype}': formateala como swap o elegí otra."
                )
            elif e.mountpoint == "/boot/efi" and cur_fs not in ("vfat", "fat32"):
                errors.append(
                    f"La partición {e.device} asignada a /boot/efi tiene formato '{info.fstype}': se recomienda formatear como FAT32 (vfat)."
                )

    if uefi:
        boot_entries = [e for e in active if e.mountpoint in ("/boot/efi", "/boot")]
        if not boot_entries:
            errors.append(
                "En arranque UEFI debés asignar una partición a /boot/efi (o /boot), preferentemente FAT32 (vfat)."
            )

    return errors


def validate_assignments(
    root_dev: str,
    efi_dev: str,
    home_dev: str,
    uefi: bool,
    swap_dev: str = "",
) -> list[str]:
    entries = []
    if root_dev:
        entries.append(ManualPartitionAssignment(device=root_dev, mountpoint="/", fstype="ext4", format_part=True))
    if efi_dev:
        entries.append(ManualPartitionAssignment(device=efi_dev, mountpoint="/boot/efi", fstype="vfat", format_part=False))
    if home_dev:
        entries.append(ManualPartitionAssignment(device=home_dev, mountpoint="/home", fstype="ext4", format_part=False))
    if swap_dev:
        entries.append(ManualPartitionAssignment(device=swap_dev, mountpoint="swap", fstype="swap", format_part=True))
    return validate_manual_entries(entries, uefi)
