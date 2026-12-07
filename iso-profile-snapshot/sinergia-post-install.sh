#!/usr/bin/env bash
set -euo pipefail

LOCALE="${LOCALE:-es_AR.UTF-8}"
KEYMAP="${KEYMAP:-es}"
TIMEZONE="${TIMEZONE:-America/Argentina/Buenos_Aires}"
HOSTNAME="${HOSTNAME:-sinergia-linux}"
USERNAME="${USERNAME:-usuario}"
FULL_NAME="${FULL_NAME:-$USERNAME}"
PASSWORD="${PASSWORD:-}"
ROOT_PASSWORD="${ROOT_PASSWORD:-$PASSWORD}"
SUDO_NOPASSWD="${SUDO_NOPASSWD:-0}"
IS_UEFI="${IS_UEFI:-1}"

echo "==> [1/7] Limpiando artefactos del entorno Live..."
if id "live" &>/dev/null; then
    userdel -r live 2>/dev/null || rm -rf /home/live
fi
rm -f /etc/sudoers.d/live-nopasswd
rm -f /etc/sddm.conf.d/autologin.conf
rm -f /etc/xdg/autostart/sinergia-panel-fix.desktop /usr/local/bin/sinergia-live-panel-fix /etc/xdg/plasma-org.kde.plasma.desktop-appletsrc
install -d -m 0755 /var/lib/AccountsService/icons /var/lib/AccountsService/users

systemctl disable choose-mirror.service livecd-alsa-unmuter.service livecd-talk.service pacman-init.service 2>/dev/null || true
rm -f /etc/systemd/system/choose-mirror.service \
      /etc/systemd/system/livecd-alsa-unmuter.service \
      /etc/systemd/system/livecd-talk.service \
      /etc/systemd/system/pacman-init.service \
      /etc/systemd/system/etc-pacman.d-gnupg.mount
rm -f /usr/local/bin/choose-mirror /usr/local/bin/Installation_guide /usr/local/bin/livecd-sound
rm -rf /usr/local/share/livecd-sound
rm -f /root/.automated_script.sh /root/.zlogin

rm -rf /opt/sinergia-installer
rm -f /usr/share/applications/sinergia-installer.desktop
rm -f /usr/local/bin/sinergia-installer

echo "==> [2/7] Configurando zona horaria (${TIMEZONE}) y reloj..."
ln -sf "/usr/share/zoneinfo/${TIMEZONE}" /etc/localtime
hwclock --systohc || true

echo "==> [3/7] Configurando locale (${LOCALE}) y teclado (${KEYMAP})..."
sed -i "s/^#${LOCALE}/${LOCALE}/" /etc/locale.gen
grep -q "^${LOCALE}" /etc/locale.gen || echo "${LOCALE} UTF-8" >> /etc/locale.gen
locale-gen
echo "LANG=${LOCALE}" >| /etc/locale.conf
echo "KEYMAP=${KEYMAP}" >| /etc/vconsole.conf

echo "==> [4/7] Configurando hostname (${HOSTNAME})..."
echo "${HOSTNAME}" >| /etc/hostname
cat >| /etc/hosts <<HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   ${HOSTNAME}.localdomain ${HOSTNAME}
HOSTS

echo "==> [5/7] Creando usuario (${USERNAME}) y configurando contraseñas..."
if [[ -n "${ROOT_PASSWORD}" ]]; then
    echo "root:${ROOT_PASSWORD}" | chpasswd
fi

if ! id "${USERNAME}" &>/dev/null; then
    useradd -m -G wheel,audio,video,storage,optical,network -s /bin/bash -c "${FULL_NAME}" "${USERNAME}"
fi

if [[ -n "${PASSWORD}" ]]; then
    echo "${USERNAME}:${PASSWORD}" | chpasswd
fi

mkdir -p /etc/sudoers.d
chmod 0750 /etc/sudoers.d
if [[ "${SUDO_NOPASSWD}" == "1" ]]; then
    echo "%wheel ALL=(ALL:ALL) NOPASSWD: ALL" >| /etc/sudoers.d/10-wheel
else
    echo "%wheel ALL=(ALL:ALL) ALL" >| /etc/sudoers.d/10-wheel
fi
chmod 0440 /etc/sudoers.d/10-wheel

echo "==> [6/7] Habilitando servicios del sistema (NetworkManager y SDDM)..."
systemctl disable --now systemd-networkd.service systemd-networkd.socket systemd-networkd-wait-online.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/systemd-networkd.service \
      /etc/systemd/system/network-online.target.wants/systemd-networkd-wait-online.service \
      /etc/systemd/system/sockets.target.wants/systemd-networkd.socket \
      /etc/systemd/system/dbus-org.freedesktop.network1.service
rm -rf /etc/systemd/network
systemctl disable --now systemd-networkd.service systemd-networkd.socket systemd-networkd-wait-online.service 2>/dev/null || true
rm -rf /etc/systemd/network /etc/systemd/system/systemd-networkd-wait-online.service.d
systemctl mask systemd-networkd.service systemd-networkd.socket systemd-networkd-wait-online.service
systemctl enable NetworkManager.service
systemctl enable sddm.service

echo "==> [7/7] Regenerando initramfs e instalando GRUB..."
echo "==> Inicializando keyring de pacman y claves de repositorios..."
rm -rf /etc/pacman.d/gnupg
pacman-key --init

POPULATE_RINGS=(archlinux)
[[ -f /usr/share/pacman/keyrings/chaotic.gpg ]] && POPULATE_RINGS+=(chaotic)
[[ -f /usr/share/pacman/keyrings/sinergia.gpg ]] && POPULATE_RINGS+=(sinergia)
pacman-key --populate "${POPULATE_RINGS[@]}" || pacman-key --populate archlinux

# Clave y keyring de sinergia-repo (priorizando archivo local del Live; red solo si falta)
SINERGIA_KEY="33986859CBA9A0329EE9321E1AA165CC95EBE1F1"
if [[ -s /etc/pacman.d/sinergia-repo.asc ]]; then
    pacman-key --add /etc/pacman.d/sinergia-repo.asc || true
fi

if ! pacman-key --list-keys "${SINERGIA_KEY}" >/dev/null 2>&1; then
    for ks in "hkps://keyserver.ubuntu.com" "hkps://keys.openpgp.org" "hkps://pgp.mit.edu"; do
        if pacman-key --keyserver "${ks}" --recv-keys "${SINERGIA_KEY}" >/dev/null 2>&1; then
            break
        fi
    done
fi

if ! pacman-key --list-keys "${SINERGIA_KEY}" >/dev/null 2>&1; then
    SINERGIA_KEY_TMP="/tmp/sinergia-repo.asc"
    rm -f "${SINERGIA_KEY_TMP}"
    for url in \
        "https://nacho-telmo.github.io/sinergia-repo/x86_64/sinergia-repo.asc" \
        "https://nacho-telmo.github.io/sinergia-repo/sinergia-repo.asc" \
        "https://nacho-telmo.github.io/sinergia-repo/x86_64/sinergia.gpg"; do
        if curl -fsSL "${url}" -o "${SINERGIA_KEY_TMP}" 2>/dev/null && [[ -s "${SINERGIA_KEY_TMP}" ]]; then
            pacman-key --add "${SINERGIA_KEY_TMP}" || true
            break
        fi
    done
    rm -f "${SINERGIA_KEY_TMP}"
fi

pacman-key --lsign-key "${SINERGIA_KEY}" || true

# Clave, mirrorlist y keyring de chaotic-aur (usando archivos locales del Live primero)
CHAOTIC_KEY="3056513887B78AEB"
if [[ ! -f /etc/pacman.d/chaotic-mirrorlist ]]; then
    cat >| /etc/pacman.d/chaotic-mirrorlist <<'EOF_CHAOTIC_MIRROR'
Server = https://geo-mirror.chaotic.cx/$repo/$arch
Server = https://cdn-mirror.chaotic.cx/$repo/$arch
EOF_CHAOTIC_MIRROR
fi

if ! pacman-key --list-keys "${CHAOTIC_KEY}" >/dev/null 2>&1; then
    pacman-key --recv-key "${CHAOTIC_KEY}" --keyserver keyserver.ubuntu.com || \
        pacman-key --recv-key "${CHAOTIC_KEY}" || true
fi
pacman-key --lsign-key "${CHAOTIC_KEY}" || true
if [[ -f /usr/share/pacman/keyrings/chaotic.gpg ]]; then
    pacman-key --populate chaotic || true
fi

pacman -Sy --noconfirm || true
if [[ ! -f /usr/share/pacman/keyrings/chaotic.gpg ]]; then
    pacman -U --noconfirm https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-keyring.pkg.tar.zst https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst || true
    pacman-key --populate chaotic || true
fi
# Asegurar repositorios [chaotic-aur] y [sinergia-repo] en /etc/pacman.conf
if ! grep -q '^\[chaotic-aur\]' /etc/pacman.conf; then
    cat >> /etc/pacman.conf <<'EOF_CHAOTIC_CONF'

[chaotic-aur]
Include = /etc/pacman.d/chaotic-mirrorlist
EOF_CHAOTIC_CONF
fi

if ! grep -q '^\[sinergia-repo\]' /etc/pacman.conf; then
    cat >> /etc/pacman.conf <<'EOF_SINERGIA_CONF'

[sinergia-repo]
SigLevel = Required DatabaseOptional
Server = https://nacho-telmo.github.io/sinergia-repo/$arch
EOF_SINERGIA_CONF
fi

pacman -Sy --noconfirm sinergia-keyring || true
pacman -S --needed --noconfirm base-devel qt5-base os-prober ntfs-3g || true

# Configurar mapa de teclado elegido en consola, X11 y KDE Plasma Wayland
KEYMAP="${KEYMAP:-es}"
printf 'KEYMAP=%s\n' "${KEYMAP}" >| /etc/vconsole.conf

XKB_LAYOUT="${KEYMAP}"
XKB_VARIANT=""
case "${KEYMAP}" in
    la-latin1|latam) XKB_LAYOUT="latam" ;;
    es|es-cp850|es-olpc) XKB_LAYOUT="es" ;;
    us) XKB_LAYOUT="us" ;;
    us-acentos|us-intl) XKB_LAYOUT="us"; XKB_VARIANT="intl" ;;
    br-abnt2|br-abnt) XKB_LAYOUT="br" ;;
    pt-latin1|pt-latin9) XKB_LAYOUT="pt" ;;
    fr|fr-latin1|fr-latin9) XKB_LAYOUT="fr" ;;
    de|de-latin1|de-latin1-nodeadkeys) XKB_LAYOUT="de" ;;
    it|it2) XKB_LAYOUT="it" ;;
    uk) XKB_LAYOUT="gb" ;;
    *)
        if command -v localectl >/dev/null 2>&1; then
            XKB_LAYOUT="$(localectl list-x11-keymap-layouts 2>/dev/null | grep -Fx "${KEYMAP}" || printf '%s' "${KEYMAP%%-*}")"
        else
            XKB_LAYOUT="${KEYMAP%%-*}"
        fi
        ;;
esac
[[ -z "${XKB_LAYOUT}" ]] && XKB_LAYOUT="us"

if command -v localectl >/dev/null 2>&1; then
    if [[ -n "${XKB_VARIANT}" ]]; then
        localectl set-x11-keymap "${XKB_LAYOUT}" pc105 "${XKB_VARIANT}" || true
    else
        localectl set-x11-keymap "${XKB_LAYOUT}" pc105 || true
    fi
fi

mkdir -p /etc/X11/xorg.conf.d
cat >| /etc/X11/xorg.conf.d/00-keyboard.conf <<EOF_X11_KB
Section "InputClass"
        Identifier "system-keyboard"
        MatchIsKeyboard "on"
        Option "XkbLayout" "${XKB_LAYOUT}"
        Option "XkbModel" "pc105"
EOF_X11_KB
if [[ -n "${XKB_VARIANT}" ]]; then
    printf '        Option "XkbVariant" "%s"\n' "${XKB_VARIANT}" >> /etc/X11/xorg.conf.d/00-keyboard.conf
fi
printf 'EndSection\n' >> /etc/X11/xorg.conf.d/00-keyboard.conf

if [[ "${DESKTOP_ENV}" == "plasma" ]]; then
    mkdir -p /etc/skel/.config
    cat >| /etc/skel/.config/kxkbrc <<EOF_KXKB
    [Layout]
    DisplayNames=
    LayoutList=${XKB_LAYOUT}
    ResetOldOptions=true
    Use=true
EOF_KXKB
    if [[ -n "${XKB_VARIANT}" ]]; then
        printf 'VariantList=%s\n' "${XKB_VARIANT}" >> /etc/skel/.config/kxkbrc
    fi

    for user_home in /home/*; do
        [[ -d "${user_home}" ]] || continue
        owner="$(stat -c '%u:%g' "${user_home}" 2>/dev/null || true)"
        mkdir -p "${user_home}/.config"
        cp -f /etc/skel/.config/kxkbrc "${user_home}/.config/kxkbrc"
        [[ -n "${owner}" ]] && chown -R "${owner}" "${user_home}/.config"
    done
fi

rm -f /etc/mkinitcpio.conf.d/archiso.conf
if pacman -Qi mkinitcpio-archiso >/dev/null 2>&1; then
    pacman -Rdd --noconfirm mkinitcpio-archiso
fi
mkinitcpio -P

if [[ -f /etc/default/grub ]]; then
    sed -i 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="Sinergia"/' /etc/default/grub
    sed -i 's/^GRUB_DISABLE_LINUX_UUID=true/#GRUB_DISABLE_LINUX_UUID=true/' /etc/default/grub
    grep -q '^GRUB_DISABLE_SUBMENU=' /etc/default/grub && sed -i 's/^GRUB_DISABLE_SUBMENU=.*/GRUB_DISABLE_SUBMENU=y/' /etc/default/grub || echo 'GRUB_DISABLE_SUBMENU=y' >> /etc/default/grub
    grep -q '^GRUB_DISABLE_RECOVERY=' /etc/default/grub && sed -i 's/^#*GRUB_DISABLE_RECOVERY=.*/GRUB_DISABLE_RECOVERY="true"/' /etc/default/grub || echo 'GRUB_DISABLE_RECOVERY="true"' >> /etc/default/grub
    grep -q '^GRUB_DISABLE_OS_PROBER=' /etc/default/grub && sed -i 's/^#*GRUB_DISABLE_OS_PROBER=.*/GRUB_DISABLE_OS_PROBER=true/' /etc/default/grub || echo 'GRUB_DISABLE_OS_PROBER=true' >> /etc/default/grub
fi
chmod -x /etc/grub.d/25_bli /etc/grub.d/31_efi_bootnext 2>/dev/null || true
chmod +x /etc/grub.d/30_uefi-firmware /etc/grub.d/30_os-prober 2>/dev/null || true
if grep -q '^#\?GRUB_DISABLE_OS_PROBER=' /etc/default/grub; then
    sed -i 's/^#\?GRUB_DISABLE_OS_PROBER=.*/GRUB_DISABLE_OS_PROBER=false/' /etc/default/grub
else
    echo 'GRUB_DISABLE_OS_PROBER=false' >> /etc/default/grub
fi

if ! grep -qE '[[:space:]]/[[:space:]]' /etc/fstab; then
    ROOT_SRC=$(findmnt -n -o SOURCE / || true)
    if [[ -n "${ROOT_SRC}" ]]; then
        genfstab -U / >> /etc/fstab
    fi
fi

if [[ "${IS_UEFI}" == "1" ]]; then
    grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=SinergiaLinux --removable --recheck
else
    ROOT_PART=$(findmnt -n -o SOURCE /)
    ROOT_DISK=$(lsblk -no PKNAME "${ROOT_PART}" | head -n1)
    grub-install --target=i386-pc "/dev/${ROOT_DISK}" --recheck
fi

grub-mkconfig -o /boot/grub/grub.cfg

ROOT_UUID=""
if [[ -f /etc/fstab ]]; then
    ROOT_UUID=$(awk '$2 == "/" {print $1}' /etc/fstab | sed -n 's/^UUID=//p' | head -n1)
fi
if [[ -z "${ROOT_UUID}" ]]; then
    ROOT_UUID=$(findmnt -n -o UUID / 2>/dev/null || true)
fi
ROOT_DEV=$(findmnt -n -o SOURCE / 2>/dev/null || true)
if [[ -z "${ROOT_UUID}" && -n "${ROOT_DEV}" && -b "${ROOT_DEV}" ]]; then
    ROOT_UUID=$(blkid -s UUID -o value "${ROOT_DEV}" 2>/dev/null || true)
fi

if [[ -n "${ROOT_UUID}" ]]; then
    TARGET_ROOT="UUID=${ROOT_UUID}"
elif [[ -n "${ROOT_DEV}" && -b "${ROOT_DEV}" ]]; then
    TARGET_ROOT="${ROOT_DEV}"
else
    TARGET_ROOT=""
fi

if [[ -n "${TARGET_ROOT}" && -f /boot/grub/grub.cfg ]]; then
    python3 - "${TARGET_ROOT}" <<'FIX_GRUB'
import re
import sys
from pathlib import Path

target_root = sys.argv[1]
cfg_path = Path("/boot/grub/grub.cfg")
lines = cfg_path.read_text(encoding="utf-8").splitlines(keepends=True)

updated = []
for line in lines:
    if re.match(r"^[ 	]*(linux|linuxefi)[ 	]+", line):
        line = re.sub(r"\broot=[^ \t]*", f"root={target_root}", line)
    updated.append(line)

content = "".join(updated)
# Limpiar sufijo redundante ", with Linux linux" dejando solo "Sinergia Linux"
content = content.replace("Sinergia Linux, with Linux linux", "Sinergia Linux")
# Eliminar cualquier bloque menuentry residual de tipo (EFI BootNext)
content = re.sub(
    r"\n?menuentry\s+'[^']*\(EFI BootNext\)'[^\{]*\{[\s\S]*?\n\}\n?",
    "\n",
    content,
)
cfg_path.write_text(content, encoding="utf-8")
FIX_GRUB
fi
# Identidad de Sinergia Linux en /etc/os-release y logo global de fastfetch
echo "==> Configurando identidad de Sinergia Linux y logo de fastfetch..."
install -d -m 0755 /usr/local/share/sinergia /usr/share/sinergia /etc/pacman.d/hooks /etc/xdg/fastfetch

rm -f /etc/os-release
cat <<'EOS' > /usr/local/share/sinergia/os-release
NAME="Sinergia Linux"
PRETTY_NAME="Sinergia Linux"
ID=sinergia
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;0;229;255"
HOME_URL="https://github.com/Nacho-Telmo"
DOCUMENTATION_URL="https://github.com/Nacho-Telmo"
SUPPORT_URL="https://github.com/Nacho-Telmo"
BUG_REPORT_URL="https://github.com/Nacho-Telmo"
LOGO=sinergia-installer
EOS
install -m 0644 /usr/local/share/sinergia/os-release /etc/os-release

cat <<'EOS' > /etc/pacman.d/hooks/99-sinergia-os-release.hook
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = filesystem

[Action]
Description = Restaurando identidad de Sinergia Linux en /etc/os-release...
When = PostTransaction
Exec = /usr/bin/install -m 0644 /usr/local/share/sinergia/os-release /etc/os-release
EOS

cat <<'EOS' > /usr/share/sinergia/fastfetch-logo.txt
⠀⠀              ⡀⠀⢀⡄⠀⣄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⢰⢺⡄⢠⡇⢀⡾⣇⢀⡿⣆⣠⡞⠀⢀⡄⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⣀⡀⠸⡆⢸⠀⢿⣟⢀⣾⢃⢹⣾⠀⢻⣏⣤⠾⢻⣠⢞⣤⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⢺⣬⠙⡟⠷⣾⣦⣌⣿⣾⠷⣼⡄⢿⣤⣶⢿⡅⣠⡞⢡⡾⠁⣠⠇⠀⠀⠀⠀⠀
⠀⠀⠰⣄⠀⣙⢷⣿⡀⣿⡏⠙⣿⣿⡄⠙⣧⣾⡟⣡⡼⣿⡉⣰⣿⠷⣶⠿⠶⠶⢆⡀⠀⠀
⠀⠰⠶⠾⢷⣍⠉⠻⣷⣽⡇⣸⡿⢿⣧⢀⣨⣿⠟⠋⠀⢿⣿⡿⠴⣰⠿⠒⣠⠞⢉⣡⠀⠀
⣠⠶⠶⠶⠶⣿⡿⠿⠿⠿⣿⣿⡃⢸⣿⣿⠟⣿⡀⠀⣠⣿⣏⣀⣼⣯⣤⣼⣷⣞⢋⡥⠀⠀
⠈⠛⠦⣄⣾⠋⠠⠤⢤⣤⣾⣿⣿⣾⣿⣧⡀⣿⣇⣴⣿⠟⢛⣿⠟⠻⣍⠀⠈⣉⣉⣭⠽⠆
⠀⢀⡴⠛⢙⣻⠷⣶⡾⠛⠁⠀⠻⣿⣿⣿⣷⣝⢿⡿⠃⣠⣾⣯⣤⣶⠶⠿⢿⣍⣁⣀⣀⠀
⠈⠉⠀⠈⠉⠡⠞⠋⠀⠀⠀⠀⠀⠈⠻⣿⣿⣿⣷⣭⡻⠟⠛⠉⠙⢧⠀⠀⠀⠙⢦⡀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⠻⣿⣿⣿⣿⣦⡀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠙⣿⣿⣿⣿⣄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⢿⣿⣿⣿⡆⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣸⢸⣿⣿⣿⣧⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⣀⣠⣤⣤⣤⣤⣄⣀⣤⣴⣾⣟⣼⣿⣿⣿⣿⡀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠘⠒⠒⠒⣿⠟⠉⣡⡾⠛⠉⠛⠛⣛⣻⣵⣿⣿⣿⣿⢻⣿⣿⡻⠶⠶⠋⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠉⠁⠔⠚⢩⠇⣠⣶⣿⡿⠿⠿⣻⣿⡿⠋⣹⣧⠈⢹⡿⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠠⢴⣾⡿⠋⢀⣤⠶⢾⡿⠃⠀⢸⠃⠸⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠊⠀⠀⠘⠃⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
EOS

cat <<'EOS' > /etc/xdg/fastfetch/config.jsonc
{
  "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
  "logo": {
    "type": "file",
    "source": "/usr/share/sinergia/fastfetch-logo.txt",
    "color": {
      "1": "cyan",
      "2": "blue"
    }
  },
  "modules": [
    "title",
    "separator",
    "os",
    "host",
    "kernel",
    "uptime",
    "packages",
    "shell",
    "display",
    "de",
    "wm",
    "wmtheme",
    "theme",
    "icons",
    "font",
    "cursor",
    "terminal",
    "terminalfont",
    "cpu",
    "gpu",
    "memory",
    "swap",
    "disk",
    "localip",
    "battery",
    "poweradapter",
    "locale",
    "break",
    "colors"
  ]
}
EOS


# Identidad visual de SinergiaLinux para kinfocenter y el sistema
if [ -f /usr/share/pixmaps/sinergia-linux.png ]; then
  install -d -m 0755 /usr/share/icons/hicolor/256x256/apps
  install -m 0644 /usr/share/pixmaps/sinergia-linux.png /usr/share/icons/hicolor/256x256/apps/sinergia-linux.png
  command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t /usr/share/icons/hicolor || true
fi

if [ -f /etc/os-release ]; then
  if grep -q '^LOGO=' /etc/os-release; then
    sed -i 's/^LOGO=.*/LOGO=sinergia-linux/' /etc/os-release
  else
    echo 'LOGO=sinergia-linux' >> /etc/os-release
  fi
fi

install -d -m 0755 /etc/xdg
cat <<'EOS' > /etc/xdg/kcm-about-distrorc
[General]
LogoPath=/usr/share/pixmaps/sinergia-linux.png
Website=https://nacho-telmo.github.io/sinergia-repo/
EOS

echo "==> Verificando paquete de iconos vortex-dark-icons y modo oscuro..."
if ! pacman -Qi vortex-dark-icons >/dev/null 2>&1; then
  pacman -Sy --noconfirm vortex-dark-icons || true
fi

install -d -m 0755 /etc/xdg /etc/xdg/gtk-3.0 /etc/xdg/gtk-4.0
cat >| /etc/xdg/kdeglobals <<'EOF_KDEGLOBALS'
[General]
ColorScheme=BreezeDark
Name=Breeze Dark
shadeSortColumn=true

[KDE]
LookAndFeelPackage=org.sinergia.desktop
widgetStyle=Breeze

[Icons]
Theme=Vortex-Dark
EOF_KDEGLOBALS

cat >| /etc/xdg/gtk-3.0/settings.ini <<'EOF_GTK3'
[Settings]
gtk-icon-theme-name=Vortex-Dark
gtk-application-prefer-dark-theme=true
EOF_GTK3

cat >| /etc/xdg/gtk-4.0/settings.ini <<'EOF_GTK4'
[Settings]
gtk-icon-theme-name=Vortex-Dark
gtk-application-prefer-dark-theme=true
EOF_GTK4

if [ -f /usr/share/plasma/wallpapers/org.kde.image/contents/config/main.xml ] && [ -f /usr/share/backgrounds/sinergia/sinergia2_fhd.jpg ]; then
  sed -i 's|<default></default>|<default>file:///usr/share/backgrounds/sinergia/sinergia2_fhd.jpg</default>|' /usr/share/plasma/wallpapers/org.kde.image/contents/config/main.xml
fi

if [[ "${DESKTOP_ENV}" == "plasma" ]]; then
    echo "==> Quitando Discover y fijando Preferencias, Dolphin y Konsole en la barra de tareas..."
    if [ -x /usr/local/bin/sinergia-patch-panel ]; then
      /usr/local/bin/sinergia-patch-panel
    fi
fi


if [[ "${DESKTOP_ENV}" == "plasma" ]]; then
    echo "==> Configurando autostart de sinergia-welcome..."
    mkdir -p /etc/xdg/autostart
    cat >| /etc/xdg/autostart/sinergia-welcome.desktop <<'EOF_WELCOME_POST'
    [Desktop Entry]
    Type=Application
    Name=Sinergia Welcome
    Comment=Pantalla de bienvenida de Sinergia Linux
    Exec=/usr/bin/sinergia-welcome
    Terminal=false
    OnlyShowIn=KDE;
    X-KDE-autostart-phase=2
EOF_WELCOME_POST
    chmod 0644 /etc/xdg/autostart/sinergia-welcome.desktop
fi

if [[ "${DESKTOP_ENV}" == "plasma" ]]; then
    echo "==> Aplicando icono de Kickoff y lanzadores de barra con kwriteconfig6 en usuarios..."
    if command -v kwriteconfig6 >/dev/null 2>&1; then
      for u_home in /root /home/*; do
        [ -d "${u_home}" ] || continue
        rc_file="${u_home}/.config/plasma-org.kde.plasma.desktop-appletsrc"
        [ -f "${rc_file}" ] || continue
        u_owner="$(stat -c '%U:%G' "${u_home}")"
        while IFS=: read -r c_id a_id plugin; do
          [ -n "${c_id}" ] && [ -n "${a_id}" ] || continue
          if [ "${plugin}" = "org.kde.plasma.kickoff" ]; then
            kwriteconfig6 --file "${rc_file}"           --group Containments --group "${c_id}" --group Applets --group "${a_id}" --group Configuration --group General           --key icon "/usr/share/pixmaps/sinergia-linux.png"
          elif [ "${plugin}" = "org.kde.plasma.icontasks" ]; then
            kwriteconfig6 --file "${rc_file}"           --group Containments --group "${c_id}" --group Applets --group "${a_id}" --group Configuration --group General           --key launchers "applications:systemsettings.desktop,applications:org.kde.dolphin.desktop,applications:org.kde.konsole.desktop,applications:firefox.desktop"
          fi
        done < <(python3 - "${rc_file}" <<'PY_POST_PARSE'
    import pathlib, re, sys

    lines = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace").splitlines()
    cur_c = cur_a = None
    for line in lines:
        s = line.strip()
        m = re.fullmatch(r"\[Containments\]\[(\d+)\]\[Applets\]\[(\d+)\]", s)
        if m:
            cur_c, cur_a = m.group(1), m.group(2)
        elif s.startswith("[Containments]["):
            cur_c = cur_a = None
        elif s.startswith("plugin=") and cur_c and cur_a:
            print(f"{cur_c}:{cur_a}:{s.split('=', 1)[1]}")
PY_POST_PARSE
    )
        chown -R "${u_owner}" "${u_home}/.config" 2>/dev/null || true
      done
fi
fi


if [[ "${DESKTOP_ENV}" == "plasma" ]]; then
    echo "==> Fijando plantilla defaultPanel/contents/layout.js para nuevos usuarios..."
    if [ -f /usr/share/plasma/layout-templates/org.kde.plasma.desktop.defaultPanel/contents/layout.js ]; then
      python3 - /usr/share/plasma/layout-templates/org.kde.plasma.desktop.defaultPanel/contents/layout.js <<'PY_JS_POST'
    import pathlib, re, sys
fi
p = pathlib.Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")

kickoff_rep = (
    'var sinergiaKickoff = panel.addWidget("org.kde.plasma.kickoff");\n'
    'sinergiaKickoff.currentConfigGroup = ["General"];\n'
    'sinergiaKickoff.writeConfig("icon", "/usr/share/pixmaps/sinergia-linux.png");'
)
icontasks_rep = (
    'var sinergiaTasks = panel.addWidget("org.kde.plasma.icontasks");\n'
    'sinergiaTasks.currentConfigGroup = ["General"];\n'
    'sinergiaTasks.writeConfig("launchers", ['
    '"applications:systemsettings.desktop", '
    '"applications:org.kde.dolphin.desktop", '
    '"applications:org.kde.konsole.desktop", '
    '"applications:firefox.desktop"]);\n'
)

if "sinergiaKickoff" not in txt:
    txt = re.sub(r'panel\.addWidget\("org\.kde\.plasma\.kickoff"\);?', kickoff_rep, txt, count=1)
if "sinergiaTasks" not in txt:
    txt = re.sub(r'panel\.addWidget\("org\.kde\.plasma\.icontasks"\);?', icontasks_rep, txt, count=1)

p.write_text(txt, encoding="utf-8")
PY_JS_POST
fi
fi


echo "==> Configurando tema KSplash Sinergia por defecto..."
mkdir -p /etc/skel/.config
cat >| /etc/skel/.config/ksplashrc <<'EOF_POST_KSPLASH_RC'
[KSplash]
Theme=org.sinergia.desktop
Engine=KSplashQML
EOF_POST_KSPLASH_RC
chmod 0644 /etc/skel/.config/ksplashrc

for u_home in /home/*; do
  [ -d "${u_home}" ] || continue
  u_owner="$(stat -c '%U:%G' "${u_home}")"
  mkdir -p "${u_home}/.config"
  cp -f /etc/skel/.config/ksplashrc "${u_home}/.config/ksplashrc"
  chown -R "${u_owner}" "${u_home}/.config" 2>/dev/null || true
done


mkdir -p /etc/xdg
cat >| /etc/xdg/ksplashrc <<'EOF_POST_XDG_KSPLASH'
[KSplash]
Theme=org.sinergia.desktop
Engine=KSplashQML
EOF_POST_XDG_KSPLASH
chmod 0644 /etc/xdg/ksplashrc


echo "==> Configurando tema GRUB Sinergia (placa industrial de acero)..."
configure_sinergia_grub_theme() {
    local asset_src="/usr/share/sinergia/grub-steel-bg.png"
    if [[ ! -f "$asset_src" ]]; then
        for fallback in \
            "/home/nacho/sinergia-installer/iso-profile-snapshot/airootfs-assets/grub-steel-bg.png" \
            "/usr/share/backgrounds/sinergia/Placa industrial de acero con árbol Sinergia.png"
        do
            if [[ -f "$fallback" ]]; then
                mkdir -p /usr/share/sinergia
                cp -f "$fallback" "$asset_src"
                break
            fi
        done
    fi

    local theme_dir="/boot/grub/themes/sinergia"
    local steel_bg=""
    local candidate

    for candidate in \
        "/usr/share/sinergia/grub-steel-bg.png" \
        "/usr/share/backgrounds/sinergia/Placa industrial de acero con árbol Sinergia.png" \
        "/home/nacho/Descargas/Telegram Desktop/Placa industrial de acero con árbol Sinergia.png"
    do
        if [[ -f "$candidate" ]]; then
            steel_bg="$candidate"
            break
        fi
    done

    if [[ ! -d /boot/grub ]] || ! command -v grub-mkconfig >/dev/null 2>&1; then
        echo "[sinergia-post-install] GRUB no presente o grub-mkconfig no disponible; se omite el tema GRUB."
        return 0
    fi

    mkdir -p "$theme_dir"

    if [[ -n "$steel_bg" ]] && command -v magick >/dev/null 2>&1; then
        magick "$steel_bg" -resize 1920x1080^ -gravity center -extent 1920x1080 -brightness-contrast -18x-5 "$theme_dir/background.png"
    elif [[ -n "$steel_bg" ]]; then
        cp -f "$steel_bg" "$theme_dir/background.png"
    fi

    if command -v grub-mkfont >/dev/null 2>&1; then
        local font_reg font_bold
        font_reg="$(find /usr/share/fonts -name "DejaVuSans.ttf" 2>/dev/null | head -n 1)"
        font_bold="$(find /usr/share/fonts -name "DejaVuSans-Bold.ttf" 2>/dev/null | head -n 1)"
        [[ -n "$font_reg" ]] && grub-mkfont -s 14 -o "$theme_dir/dejavu-14.pf2" "$font_reg"
        [[ -n "$font_reg" ]] && grub-mkfont -s 18 -o "$theme_dir/dejavu-18.pf2" "$font_reg"
        [[ -n "$font_bold" ]] && grub-mkfont -s 24 -o "$theme_dir/dejavu-bold-24.pf2" "$font_bold"
    fi

    if command -v magick >/dev/null 2>&1; then
        magick -size 760x42 xc:none -fill "rgba(18,24,33,0.78)" -stroke "rgba(56,189,248,0.28)" -strokewidth 1 -draw "roundrectangle 0,0 759,41 8,8" "$theme_dir/item_n.png"
        magick -size 760x42 xc:none -fill "rgba(14,116,184,0.85)" -stroke "#38bdf8" -strokewidth 1 -draw "roundrectangle 0,0 759,41 8,8" "$theme_dir/item_c.png"
    fi

    cat <<'EOF_THEME_TXT' > "$theme_dir/theme.txt"
title-text: ""
desktop-image: "background.png"
desktop-color: "#11151c"
terminal-font: "DejaVu Sans Regular 14"
terminal-left: "10%"
terminal-top: "10%"
terminal-width: "80%"
terminal-height: "80%"

+ boot_menu {
    left = 50%-380
    top = 56%
    width = 760
    height = 29%
    item_font = "DejaVu Sans Regular 18"
    item_color = "#e2e8f0"
    selected_item_font = "DejaVu Sans Bold 18"
    selected_item_color = "#ffffff"
    item_height = 44
    item_padding = 14
    item_spacing = 8
    icon_width = 0
    icon_height = 0
    item_pixmap_style = "item_*.png"
    selected_item_pixmap_style = "item_*.png"
}

+ progress_bar {
    id = "__timeout__"
    left = 50%-260
    top = 86%
    width = 520
    height = 10
    fg_color = "#38bdf8"
    bg_color = "#1e293b"
    border_color = "#334155"
}

+ label {
    id = "__timeout__"
    left = 20%
    top = 88.5%
    width = 60%
    align = "center"
    text = "Iniciando automáticamente en %d s..."
    color = "#cbd5e1"
    font = "DejaVu Sans Regular 14"
}

+ label {
    left = 15%
    top = 93.5%
    width = 70%
    align = "center"
    text = "Enter: Iniciar   |   e: Editar parámetros   |   c: Consola GRUB"
    color = "#94a3b8"
    font = "DejaVu Sans Regular 14"
}
EOF_THEME_TXT

    if [[ -f /etc/default/grub ]]; then
        python3 - <<'EOF_PY'
from pathlib import Path
p = Path("/etc/default/grub")
lines = p.read_text(encoding="utf-8").splitlines()
seen_theme = False
seen_gfx = False
out = []
for line in lines:
    if line.startswith("#GRUB_THEME=") or line.startswith("GRUB_THEME="):
        if not seen_theme:
            out.append('GRUB_THEME="/boot/grub/themes/sinergia/theme.txt"')
            seen_theme = True
    elif line.startswith("#GRUB_GFXMODE=") or line.startswith("GRUB_GFXMODE="):
        if not seen_gfx:
            out.append("GRUB_GFXMODE=1920x1080,auto")
            seen_gfx = True
    else:
        out.append(line)
if not seen_theme:
    out.append('GRUB_THEME="/boot/grub/themes/sinergia/theme.txt"')
if not seen_gfx:
    out.append("GRUB_GFXMODE=1920x1080,auto")
p.write_text("\n".join(out) + "\n", encoding="utf-8")
EOF_PY
    fi

    grub-mkconfig -o /boot/grub/grub.cfg || true
}

configure_sinergia_grub_theme
