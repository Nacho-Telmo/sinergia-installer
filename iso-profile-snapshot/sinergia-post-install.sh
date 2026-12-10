#!/usr/bin/env bash
set -euo pipefail
DESKTOP_ENV="${DESKTOP_ENV:-plasma}"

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
if [[ "${ENABLE_BLUETOOTH:-0}" == "1" ]]; then
    systemctl enable bluetooth.service 2>/dev/null || true
fi
if [[ "${ENABLE_PRINTING:-0}" == "1" ]]; then
    systemctl enable cups.service avahi-daemon.service 2>/dev/null || true
fi
if [[ "${ENABLE_FIREWALL:-0}" == "1" ]]; then
    systemctl enable ufw.service 2>/dev/null || true
fi
case "${DESKTOP_ENV}" in
    gnome)
        systemctl disable sddm.service lightdm.service 2>/dev/null || true
        systemctl enable gdm.service
        mkdir -p /etc/dconf/profile /etc/dconf/db/gdm.d
        cat >| /etc/dconf/profile/gdm <<'EOF_GDM_PROFILE'
user-db:user
system-db:gdm
file-db:/usr/share/gdm/greeter-dconf-defaults
EOF_GDM_PROFILE
        cat >| /etc/dconf/db/gdm.d/01-sinergia-login <<'EOF_GDM_DB'
[org/gnome/login-screen]
logo='/usr/share/pixmaps/sinergia-gdm-logo.png'
disable-user-list=false

[org/gnome/desktop/interface]
color-scheme='prefer-dark'
icon-theme='Vortex-Dark'
EOF_GDM_DB
        chmod 0644 /etc/dconf/profile/gdm /etc/dconf/db/gdm.d/01-sinergia-login
        command -v dconf >/dev/null 2>&1 && dconf update || true
        ;;
    xfce)
        systemctl disable sddm.service gdm.service 2>/dev/null || true
        systemctl enable lightdm.service
        BG_XFCE="/usr/share/backgrounds/sinergia/sinergia2_fhd.jpg"
        [[ -f "$BG_XFCE" ]] || BG_XFCE="/usr/share/backgrounds/sinergia/sinergia1_fhd.jpg"
        LOGO_XFCE="/usr/share/pixmaps/sinergia-linux.png"
        [[ -f "$LOGO_XFCE" ]] || LOGO_XFCE="/usr/share/pixmaps/sinergia-installer.png"
        mkdir -p /etc/lightdm
        cat >| /etc/lightdm/lightdm-gtk-greeter.conf <<EOF_LIGHTDM_GREETER
[greeter]
background=${BG_XFCE}
default-user-image=${LOGO_XFCE}
theme-name=Adwaita-dark
icon-theme-name=Vortex-Dark
font-name=Sans 10
indicators=~host;~spacer;~clock;~spacer;~session;~language;~a11y;~power
position=50%,center 50%,center
EOF_LIGHTDM_GREETER
        chmod 0644 /etc/lightdm/lightdm-gtk-greeter.conf
        ;;
    *)
        systemctl disable gdm.service lightdm.service 2>/dev/null || true
        systemctl enable sddm.service
        if [[ -d /usr/share/sddm/themes/sinergia ]]; then
            mkdir -p /etc/sddm.conf.d
            cat >| /etc/sddm.conf.d/theme.conf <<'EOF_SDDM_THEME'
[Theme]
Current=sinergia
EOF_SDDM_THEME
            chmod 0644 /etc/sddm.conf.d/theme.conf
        fi
        ;;
esac

echo "==> [7/7] Regenerando initramfs e instalando GRUB..."
echo "==> Inicializando keyring de pacman y claves de repositorios..."
rm -rf /etc/pacman.d/gnupg
pacman-key --init

POPULATE_RINGS=(archlinux)
[[ -f /usr/share/pacman/keyrings/chaotic.gpg ]] && POPULATE_RINGS+=(chaotic)
[[ -f /usr/share/pacman/keyrings/sinergia.gpg ]] && POPULATE_RINGS+=(sinergia)
pacman-key --populate "${POPULATE_RINGS[@]}" || pacman-key --populate archlinux

# Clave y keyring de sinergia-repo (siempre priorizando archivos locales del Live)
SINERGIA_KEY="33986859CBA9A0329EE9321E1AA165CC95EBE1F1"
if [[ -s /etc/pacman.d/sinergia-repo.asc ]]; then
    pacman-key --add /etc/pacman.d/sinergia-repo.asc || true
fi
pacman-key --lsign-key "${SINERGIA_KEY}" || true

# Clave, mirrorlist y keyring de chaotic-aur (siempre usando archivos locales del Live)
CHAOTIC_KEY="3056513887B78AEB"
if [[ ! -f /etc/pacman.d/chaotic-mirrorlist ]]; then
    cat >| /etc/pacman.d/chaotic-mirrorlist <<'EOF_CHAOTIC_MIRROR'
Server = https://geo-mirror.chaotic.cx/$repo/$arch
Server = https://cdn-mirror.chaotic.cx/$repo/$arch
EOF_CHAOTIC_MIRROR
fi
if pacman-key --list-keys "${CHAOTIC_KEY}" >/dev/null 2>&1; then
    pacman-key --lsign-key "${CHAOTIC_KEY}" || true
fi
if [[ -f /usr/share/pacman/keyrings/chaotic.gpg ]]; then
    pacman-key --populate chaotic || true
fi
pacman -Sy --noconfirm || true
# Asegurar repositorio [multilib] en /etc/pacman.conf
if grep -q '^#\[multilib\]' /etc/pacman.conf; then
    sed -i '/^#\[multilib\]/,/^#Include = \/etc\/pacman.d\/mirrorlist/ s/^#//' /etc/pacman.conf
elif ! grep -q '^\[multilib\]' /etc/pacman.conf; then
    cat >> /etc/pacman.conf <<'EOF_MULTILIB_CONF'

[multilib]
Include = /etc/pacman.d/mirrorlist
EOF_MULTILIB_CONF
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

echo "==> Asegurando clave y confianza de chaotic-aur..."
export GNUPGHOME=/etc/pacman.d/gnupg
pacman-key --init || true
pacman-key --populate archlinux || true
for keyfile in /usr/share/pacman/keyrings/chaotic.gpg /etc/pacman.d/chaotic-keyring.gpg; do
  [ -f "$keyfile" ] && pacman-key --add "$keyfile" || true
done
pacman-key --recv-key 3056513887B78AEB --keyserver hkps://keyserver.ubuntu.com || pacman-key --recv-key 3056513887B78AEB --keyserver hkps://keys.openpgp.org || pacman-key --recv-key 3056513887B78AEB --keyserver hkps://pgp.mit.edu || true
pacman-key --lsign-key 3056513887B78AEB || true
pacman-key --populate chaotic archlinux || true
rm -f /var/cache/pacman/pkg/*.part /var/cache/pacman/pkg/yay-*.pkg.tar.* 2>/dev/null || true

echo "==> Sincronizando bases de datos y paquetes de Sinergia..."
pacman -Syy --noconfirm || true
pacman -S --needed --noconfirm chaotic-keyring || true
pacman-key --populate chaotic archlinux || true
pacman -S --needed --noconfirm sinergia-keyring || echo "Aviso: no se pudo instalar sinergia-keyring"
pacman -S --needed --noconfirm sinergia-welcome || echo "Aviso: no se pudo instalar sinergia-welcome"
if [[ -n "${POST_EXTRA_PKGS:-}" ]]; then
    read -r -a _post_pkgs <<< "${POST_EXTRA_PKGS}"
    if (( ${#_post_pkgs[@]} > 0 )); then
        echo "==> Instalando paquetes adicionales seleccionados: ${_post_pkgs[*]}"
        for _pkg in "${_post_pkgs[@]}"; do
            if pacman -Si "$_pkg" >/dev/null 2>&1; then
                pacman -S --noconfirm --needed "$_pkg" || echo "Aviso: falló la instalación de $_pkg"
            else
                echo "Aviso: paquete '$_pkg' no encontrado en los repositorios sincronizados"
            fi
        done
    fi
fi
for pkg in discover plasma-bigscreen plasma-welcome gnome-software gnome-tour gnome-console epiphany; do
  if pacman -Qi "$pkg" >/dev/null 2>&1; then
    echo "==> Eliminando paquete no deseado: $pkg"
    pacman -Rns --noconfirm "$pkg" || pacman -Rdd --noconfirm "$pkg" || true
  fi
done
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

if [[ "${DESKTOP_ENV}" == "gnome" ]]; then
    echo "==> Configurando identidad visual, wallpaper y teclado de Sinergia en GNOME..."
    mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
    cat >| /etc/dconf/profile/user <<'EOF_GNOME_USER_PROFILE'
user-db:user
system-db:local
EOF_GNOME_USER_PROFILE

    if [[ -n "${XKB_VARIANT}" ]]; then
        GNOME_XKB_SOURCE="[('xkb', '${XKB_LAYOUT}+${XKB_VARIANT}')]"
    else
        GNOME_XKB_SOURCE="[('xkb', '${XKB_LAYOUT}')]"
    fi

    GNOME_FAVORITE_APPS="'org.gnome.Nautilus.desktop', 'org.gnome.Terminal.desktop'"
    _GNOME_BROWSER=""
    for _b in firefox.desktop chromium.desktop librewolf.desktop zen.desktop brave-browser.desktop; do
        if [[ -f "/usr/share/applications/${_b}" || -f "/usr/local/share/applications/${_b}" ]]; then
            _GNOME_BROWSER="${_b}"
            break
        fi
    done
    if [[ -z "${_GNOME_BROWSER}" ]]; then
        _ALT_B="$(find /usr/share/applications /usr/local/share/applications -maxdepth 1 \( -iname '*chromium*' -o -iname '*firefox*' -o -iname '*librewolf*' -o -iname '*brave*' -o -iname '*zen*' \) -name '*.desktop' 2>/dev/null | head -n1)"
        [[ -n "${_ALT_B}" ]] && _GNOME_BROWSER="$(basename "${_ALT_B}")"
    fi
    if [[ -n "${_GNOME_BROWSER}" ]]; then
        GNOME_FAVORITE_APPS="${GNOME_FAVORITE_APPS}, '${_GNOME_BROWSER}'"
    fi

    GNOME_ICON_THEME="Vortex-Dark"
    if command -v git >/dev/null 2>&1; then
        echo "==> Instalando tema de iconos Conflux para GNOME..."
        rm -rf /usr/share/icons/Conflux
        if git clone --depth=1 https://github.com/MoshiurRahmanAdib/Conflux-Icon-Theme.git /usr/share/icons/Conflux 2>/dev/null; then
            rm -rf /usr/share/icons/Conflux/.git
            if [[ -f /usr/share/icons/Conflux/index.theme ]]; then
                if grep -q '^Inherits=' /usr/share/icons/Conflux/index.theme; then
                    sed -i 's/^Inherits=.*/Inherits=Adwaita,breeze,hicolor/' /usr/share/icons/Conflux/index.theme
                else
                    sed -i '/^\[Icon Theme\]/a Inherits=Adwaita,breeze,hicolor' /usr/share/icons/Conflux/index.theme
                fi
            fi
            command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t /usr/share/icons/Conflux || true
            GNOME_ICON_THEME="Conflux"
        else
            echo "  [AVISO] No se pudo clonar Conflux; se mantiene Vortex-Dark en GNOME."
            rm -rf /usr/share/icons/Conflux
        fi
    fi

    cat >| /etc/dconf/db/local.d/01-sinergia-desktop <<EOF_GNOME_LOCAL_DB
[org/gnome/desktop/background]
picture-uri='file:///usr/share/backgrounds/sinergia/sinergia2_fhd.jpg'
picture-uri-dark='file:///usr/share/backgrounds/sinergia/sinergia2_fhd.jpg'
picture-options='zoom'

[org/gnome/desktop/screensaver]
picture-uri='file:///usr/share/backgrounds/sinergia/sinergia2_fhd.jpg'
picture-options='zoom'

[org/gnome/desktop/interface]
color-scheme='prefer-dark'
icon-theme='${GNOME_ICON_THEME}'

[org/gnome/desktop/wm/preferences]
button-layout='appmenu:minimize,maximize,close'

[org/gnome/desktop/input-sources]
sources=${GNOME_XKB_SOURCE}

[org/gnome/shell]
welcome-dialog-last-shown-version='99.0'
favorite-apps=[${GNOME_FAVORITE_APPS}]

[org/gnome/terminal/legacy/profiles:]
default='b1dcc9dd-5262-4d8d-a863-c897e6d979b9'
list=['b1dcc9dd-5262-4d8d-a863-c897e6d979b9']

[org/gnome/terminal/legacy/profiles:/:b1dcc9dd-5262-4d8d-a863-c897e6d979b9]
visible-name='Sinergia'
use-transparent-background=true
background-transparency-percent=12
EOF_GNOME_LOCAL_DB
    chmod 0644 /etc/dconf/profile/user /etc/dconf/db/local.d/01-sinergia-desktop
    command -v dconf >/dev/null 2>&1 && dconf update || true

    mkdir -p /etc/skel/.config
    printf 'yes
' >| /etc/skel/.config/gnome-initial-setup-done
    chmod 0644 /etc/skel/.config/gnome-initial-setup-done
    for user_home in /home/*; do
        [[ -d "${user_home}" ]] || continue
        owner="$(stat -c '%u:%g' "${user_home}" 2>/dev/null || true)"
        mkdir -p "${user_home}/.config"
        printf 'yes
' >| "${user_home}/.config/gnome-initial-setup-done"
        [[ -n "${owner}" ]] && chown -R "${owner}" "${user_home}/.config"
    done
fi

if [[ "${DESKTOP_ENV}" == "xfce" ]]; then
    echo "==> Configurando identidad visual, panel, wallpaper y teclado de Sinergia en Xfce..."
    mkdir -p /etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml \
             /etc/skel/.config/xfce4/panel

    cat >| /etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml <<'EOF_XFCE_XSETTINGS'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="ThemeName" type="string" value="Adwaita-dark"/>
    <property name="IconThemeName" type="string" value="Vortex-Dark"/>
  </property>
</channel>
EOF_XFCE_XSETTINGS

    cat >| /etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/keyboard-layout.xml <<EOF_XFCE_KB
<?xml version="1.0" encoding="UTF-8"?>
<channel name="keyboard-layout" version="1.0">
  <property name="Default" type="empty">
    <property name="XkbDisable" type="bool" value="false"/>
    <property name="XkbLayout" type="string" value="${XKB_LAYOUT}"/>
    <property name="XkbVariant" type="string" value="${XKB_VARIANT}"/>
  </property>
</channel>
EOF_XFCE_KB

    drm_monitors_xml=""
    seen_monitors=""
    set +u
    shopt -s nullglob
    for status_file in /sys/class/drm/card*-*/status; do
        [[ -n "${status_file:-}" && -r "${status_file:-}" ]] || continue
        state="$(cat "${status_file}" 2>/dev/null || true)"
        [[ "${state:-}" == "connected" ]] || continue
        conn="$(basename "${status_file%/*}" | sed -E 's/^card[0-9]+-//')"
        [[ -n "${conn:-}" ]] || continue
        for mname in "monitor${conn}" "monitor-${conn}" "${conn}"; do
            case " ${seen_monitors:-} " in
                *" ${mname} "*) continue ;;
            esac
            seen_monitors="${seen_monitors} ${mname}"
            drm_monitors_xml="${drm_monitors_xml}      <property name=\"${mname}\" type=\"empty\">
        <property name=\"workspace0\" type=\"empty\">
          <property name=\"color-style\" type=\"int\" value=\"0\"/>
          <property name=\"image-style\" type=\"int\" value=\"5\"/>
          <property name=\"last-image\" type=\"string\" value=\"/usr/share/backgrounds/sinergia/sinergia2_fhd.jpg\"/>
        </property>
      </property>
"
        done
    done
    shopt -u nullglob
    set -u

    cat >| /etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml <<EOF_XFCE_DESKTOP
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
  <property name="backdrop" type="empty">
    <property name="screen0" type="empty">
      <property name="monitor0" type="empty">
        <property name="workspace0" type="empty">
          <property name="color-style" type="int" value="0"/>
          <property name="image-style" type="int" value="5"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/sinergia/sinergia2_fhd.jpg"/>
        </property>
      </property>
      <property name="monitorVirtual-1" type="empty">
        <property name="workspace0" type="empty">
          <property name="color-style" type="int" value="0"/>
          <property name="image-style" type="int" value="5"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/sinergia/sinergia2_fhd.jpg"/>
        </property>
      </property>
      <property name="monitorVirtual1" type="empty">
        <property name="workspace0" type="empty">
          <property name="color-style" type="int" value="0"/>
          <property name="image-style" type="int" value="5"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/sinergia/sinergia2_fhd.jpg"/>
        </property>
      </property>
${drm_monitors_xml}    </property>
  </property>
</channel>
EOF_XFCE_DESKTOP

    cat >| /etc/skel/.config/xfce4/panel/whiskermenu-1.rc <<'EOF_XFCE_WHISKER'
button-icon=/usr/share/pixmaps/sinergia-linux.png
button-single-row=false
show-button-title=false
show-button-icon=true
launcher-show-name=true
launcher-show-description=true
launcher-show-tooltip=true
item-icon-size=2
category-icon-size=1
hover-switch-category=false
display-recent=true
recent-items-max=10
favorites-in-recent=true
menu-width=460
menu-height=520
menu-opacity=95
EOF_XFCE_WHISKER

    python3 - <<'PY_XFCE_PANEL'
from pathlib import Path
import shutil

apps_dir = Path("/usr/share/applications")
panel_dir = Path("/etc/skel/.config/xfce4/panel")
xml_path = Path("/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml")
plugin_dirs = [Path("/usr/lib/xfce4/panel/plugins"), Path("/usr/share/xfce4/panel/plugins")]

def has_plugin(name: str) -> bool:
    for d in plugin_dirs:
        if not d.is_dir():
            continue
        if (d / f"{name}.desktop").is_file() or (d / f"lib{name}.so").is_file():
            return True
    return False

menu_plugin = "whiskermenu" if has_plugin("whiskermenu") else "applicationsmenu"
plugins_xml = [f'    <property name="plugin-1" type="string" value="{menu_plugin}"/>']
plugin_ids = [1]
next_id = 2

candidate_groups = [
    ["xfce-settings-manager.desktop", "xfce4-settings-manager.desktop"],
    ["thunar.desktop", "org.xfce.thunar.desktop"],
    ["xfce4-terminal.desktop", "org.xfce.terminal.desktop"],
    ["firefox.desktop", "chromium.desktop", "librewolf.desktop", "zen.desktop", "brave-browser.desktop"],
]

for group in candidate_groups:
    for desk in group:
        src = apps_dir / desk
        if src.is_file():
            ldir = panel_dir / f"launcher-{next_id}"
            ldir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, ldir / desk)
            plugins_xml.append(
                f'    <property name="plugin-{next_id}" type="string" value="launcher">\n'
                f'      <property name="items" type="array">\n'
                f'        <value type="string" value="{desk}"/>\n'
                f'      </property>\n'
                f'    </property>'
            )
            plugin_ids.append(next_id)
            next_id += 1
            break

tail_plugins = [
    ('tasklist', '<property name="grouping" type="uint" value="1"/>\n      <property name="show-labels" type="bool" value="true"/>'),
    ('separator', '<property name="expand" type="bool" value="true"/>\n      <property name="style" type="uint" value="0"/>'),
    ('systray', '<property name="square-icons" type="bool" value="true"/>'),
]
if has_plugin("pulseaudio"):
    tail_plugins.append(('pulseaudio', '<property name="enable-keyboard-shortcuts" type="bool" value="true"/>'))
if has_plugin("power-manager-plugin"):
    tail_plugins.append(('power-manager-plugin', ''))
tail_plugins.extend([
    ('clock', ''),
    ('actions', ''),
])

for ptype, body in tail_plugins:
    if not has_plugin(ptype):
        continue
    if body:
        plugins_xml.append(
            f'    <property name="plugin-{next_id}" type="string" value="{ptype}">\n'
            f'      {body}\n'
            f'    </property>'
        )
    else:
        plugins_xml.append(f'    <property name="plugin-{next_id}" type="string" value="{ptype}"/>')
    plugin_ids.append(next_id)
    next_id += 1

ids_xml = "\n".join(f'        <value type="int" value="{i}"/>' for i in plugin_ids)
xml_content = f"""<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="configver" type="int" value="2"/>
  <property name="panels" type="array">
    <value type="int" value="1"/>
    <property name="dark-mode" type="bool" value="true"/>
    <property name="panel-1" type="empty">
      <property name="position" type="string" value="p=6;x=0;y=0"/>
      <property name="length" type="uint" value="100"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="icon-size" type="uint" value="20"/>
      <property name="size" type="uint" value="32"/>
      <property name="plugin-ids" type="array">
{ids_xml}
      </property>
    </property>
  </property>
  <property name="plugins" type="empty">
{chr(10).join(plugins_xml)}
  </property>
</channel>
"""
xml_path.write_text(xml_content, encoding="utf-8")
PY_XFCE_PANEL

    cat >| /usr/local/bin/sinergia-xfce-apply-theme <<'EOF_XFCE_SCRIPT'
#!/usr/bin/env bash
BG="/usr/share/backgrounds/sinergia/sinergia2_fhd.jpg"
[[ -f "$BG" ]] || exit 0

xfconf-query -c xsettings -p /Net/ThemeName -s "Adwaita-dark" --create -t string 2>/dev/null || true
xfconf-query -c xsettings -p /Net/IconThemeName -s "Vortex-Dark" --create -t string 2>/dev/null || true

for _ in $(seq 1 10); do
    xfconf-query -c xfce4-desktop -l >/dev/null 2>&1 && break
    sleep 1
done

target_bases=(
    "/backdrop/screen0/monitor0/workspace0"
    "/backdrop/screen0/monitorVirtual-1/workspace0"
    "/backdrop/screen0/monitorVirtual1/workspace0"
)

shopt -s nullglob
    for status_file in /sys/class/drm/card*-*/status; do
    [[ -n "${status_file:-}" && -r "${status_file:-}" ]] || continue
    [[ "$(cat "$status_file" 2>/dev/null)" == "connected" ]] || continue
    conn="$(basename "$(dirname "$status_file")" | sed -E 's/^card[0-9]+-//')"
    target_bases+=(
        "/backdrop/screen0/monitor${conn}/workspace0"
        "/backdrop/screen0/monitor-${conn}/workspace0"
        "/backdrop/screen0/${conn}/workspace0"
    )
done

for base in "${target_bases[@]}"; do
    xfconf-query -c xfce4-desktop -p "${base}/last-image" -s "$BG" --create -t string 2>/dev/null || true
    xfconf-query -c xfce4-desktop -p "${base}/image-style" -s 5 --create -t int 2>/dev/null || true
done

for prop in $(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep -E '/backdrop/.*/last-image$' || true); do
    xfconf-query -c xfce4-desktop -p "$prop" -s "$BG" --create -t string 2>/dev/null || true
    style_prop="${prop%/last-image}/image-style"
    xfconf-query -c xfce4-desktop -p "$style_prop" -s 5 --create -t int 2>/dev/null || true
done

xfdesktop --reload 2>/dev/null || true

mkdir -p "${HOME}/.config/autostart"
cat >| "${HOME}/.config/autostart/sinergia-xfce-theme.desktop" <<'EOF_HIDE'
[Desktop Entry]
Hidden=true
EOF_HIDE
EOF_XFCE_SCRIPT
    chmod 0755 /usr/local/bin/sinergia-xfce-apply-theme

    mkdir -p /etc/xdg/autostart
    cat >| /etc/xdg/autostart/sinergia-xfce-theme.desktop <<'EOF_XFCE_AUTO'
[Desktop Entry]
Type=Application
Name=Sinergia Xfce Theme Setup
Exec=/usr/local/bin/sinergia-xfce-apply-theme
OnlyShowIn=XFCE;
Terminal=false
EOF_XFCE_AUTO
    chmod 0644 /etc/xdg/autostart/sinergia-xfce-theme.desktop

    for user_home in /home/*; do
        [[ -d "${user_home}" ]] || continue
        owner="$(stat -c '%u:%g' "${user_home}" 2>/dev/null || true)"
        rm -rf "${user_home}/.config/xfce4"
        mkdir -p "${user_home}/.config/xfce4"
        cp -rf /etc/skel/.config/xfce4/. "${user_home}/.config/xfce4/"
        [[ -n "${owner}" ]] && chown -R "${owner}" "${user_home}/.config"
    done
fi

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
ROOT_FSTYPE="$(findmnt -n -o FSTYPE / 2>/dev/null || true)"
if [[ -z "${ROOT_FSTYPE}" && -f /etc/fstab ]]; then
    ROOT_FSTYPE="$(awk '$2 == "/" {print $3}' /etc/fstab | head -n1)"
fi
if [[ "${ROOT_FSTYPE}" == "btrfs" ]]; then
    if ! pacman -Qi btrfs-progs >/dev/null 2>&1; then
        pacman -S --needed --noconfirm btrfs-progs || true
    fi
    if [[ -f /etc/mkinitcpio.conf ]] && ! grep -Eq '^MODULES=.*\bbtrfs\b' /etc/mkinitcpio.conf; then
        python3 - <<'PY_MK'
from pathlib import Path
p = Path("/etc/mkinitcpio.conf")
txt = p.read_text(encoding="utf-8")
lines = txt.splitlines(keepends=True)
out = []
done = False
for line in lines:
    if not done and line.startswith("MODULES=("):
        if "()" in line:
            line = line.replace("()", "(btrfs)", 1)
        elif ")" in line:
            line = line.replace(")", " btrfs)", 1)
        done = True
    out.append(line)
p.write_text("".join(out), encoding="utf-8")
PY_MK
    fi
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
if [[ -f /usr/share/icons/Vortex-Dark/index.theme ]]; then
  if grep -q '^Inherits=' /usr/share/icons/Vortex-Dark/index.theme; then
    sed -i 's/^Inherits=.*/Inherits=Adwaita,hicolor/' /usr/share/icons/Vortex-Dark/index.theme
  else
    sed -i '/^\[Icon Theme\]/a Inherits=Adwaita,hicolor' /usr/share/icons/Vortex-Dark/index.theme
  fi
  command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t /usr/share/icons/Vortex-Dark || true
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


echo "==> Configurando autostart de sinergia-welcome..."
mkdir -p /etc/xdg/autostart
cat >| /etc/xdg/autostart/sinergia-welcome.desktop <<'EOF_WELCOME_POST'
[Desktop Entry]
Type=Application
Name=Sinergia Welcome
Comment=Pantalla de bienvenida de Sinergia Linux
Exec=/usr/bin/sinergia-welcome
Terminal=false
X-KDE-autostart-phase=2
EOF_WELCOME_POST
chmod 0644 /etc/xdg/autostart/sinergia-welcome.desktop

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
# Detectar lanzador de navegador instalado para el panel de Plasma
BROWSER_LAUNCHER=""
for _b_desktop in firefox.desktop chromium.desktop librewolf.desktop zen.desktop brave-browser.desktop; do
    if [[ -f "/usr/share/applications/${_b_desktop}" ]]; then
        BROWSER_LAUNCHER="applications:${_b_desktop}"
        break
    fi
done
export BROWSER_LAUNCHER
PANEL_LAUNCHERS="applications:systemsettings.desktop,applications:org.kde.dolphin.desktop,applications:org.kde.konsole.desktop"
if [[ -n "${BROWSER_LAUNCHER}" ]]; then
    PANEL_LAUNCHERS="${PANEL_LAUNCHERS},${BROWSER_LAUNCHER}"
fi
            kwriteconfig6 --file "${rc_file}"           --group Containments --group "${c_id}" --group Applets --group "${a_id}" --group Configuration --group General           --key icon "/usr/share/pixmaps/sinergia-linux.png"
          elif [ "${plugin}" = "org.kde.plasma.icontasks" ]; then
            kwriteconfig6 --file "${rc_file}"           --group Containments --group "${c_id}" --group Applets --group "${a_id}" --group Configuration --group General           --key launchers "${PANEL_LAUNCHERS}"
          fi
        done < <(python3 - "${rc_file}" <<'PY_POST_PARSE'
    import os, pathlib, re, sys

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
import os, pathlib, re, sys

p = pathlib.Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")

kickoff_rep = (
    'var sinergiaKickoff = panel.addWidget("org.kde.plasma.kickoff");\n'
    'sinergiaKickoff.currentConfigGroup = ["General"];\n'
    'sinergiaKickoff.writeConfig("icon", "/usr/share/pixmaps/sinergia-linux.png");'
)
browser_launcher = os.environ.get("BROWSER_LAUNCHER", "").strip()
browser_entry = f', "{browser_launcher}"' if browser_launcher else ""
icontasks_rep = (
    'var sinergiaTasks = panel.addWidget("org.kde.plasma.icontasks");\\n'
    'sinergiaTasks.currentConfigGroup = ["General"];\\n'
    'sinergiaTasks.writeConfig("launchers", ['
    '"applications:systemsettings.desktop", '
    '"applications:org.kde.dolphin.desktop", '
    '"applications:org.kde.konsole.desktop"'
    + browser_entry
    + ']);\\n'
)
if "sinergiaKickoff" not in txt:
    txt = re.sub(r'panel\.addWidget\("org\.kde\.plasma\.kickoff"\);?', kickoff_rep, txt, count=1)
if "sinergiaTasks" not in txt:
    txt = re.sub(r'panel\.addWidget\("org\.kde\.plasma\.icontasks"\);?', icontasks_rep, txt, count=1)

p.write_text(txt, encoding="utf-8")
PY_JS_POST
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
fi




if command -v flatpak >/dev/null 2>&1; then
    echo "==> Configurando repositorio Flathub..."
    flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
fi

echo "==> Configurando Oh My Bash (tema powerline)..."
if [ -d /usr/share/oh-my-bash ]; then
    mkdir -p /etc/skel
    if [ ! -f /etc/skel/.bashrc ] || ! grep -q "oh-my-bash.sh" /etc/skel/.bashrc; then
        cat >| /etc/skel/.bashrc <<'EOF_POST_OMB'
case $- in
  *i*) ;;
    *) return;;
esac

export OSH='/usr/share/oh-my-bash'
OSH_THEME="powerline"
OMB_USE_SUDO=true
OMB_PROMPT_SHOW_PYTHON_VENV=true

completions=(
  git
  composer
  ssh
)

aliases=(
  general
)

plugins=(
  git
  bashmarks
)

if [ -f "$OSH/oh-my-bash.sh" ]; then
  source "$OSH/oh-my-bash.sh"
fi

alias ls='ls --color=auto'
alias grep='grep --color=auto'
EOF_POST_OMB
        chmod 0644 /etc/skel/.bashrc
    fi
    cp -f /etc/skel/.bashrc /root/.bashrc
    chmod 0644 /root/.bashrc
    for u_home in /home/*; do
        [ -d "${u_home}" ] || continue
        u_owner="$(stat -c '%U:%G' "${u_home}")"
        cp -f /etc/skel/.bashrc "${u_home}/.bashrc"
        chown "${u_owner}" "${u_home}/.bashrc" 2>/dev/null || true
        chmod 0644 "${u_home}/.bashrc" 2>/dev/null || true
    done
fi

echo "==> Configurando tema GRUB Sinergia (placa industrial de acero)..."
configure_sinergia_grub_theme() {
    rm -rf /boot/grub/themes/sinergia
    if [[ -f /etc/default/grub ]]; then
        sed -i '/^GRUB_THEME=/d; /^GRUB_GFXMODE=/d' /etc/default/grub
    fi
    grub-mkconfig -o /boot/grub/grub.cfg || true
}

configure_sinergia_grub_theme

# === SINERGIA GNOME EXTENSIONS (EGO) ===
if [[ "${DESKTOP_ENV:-}" == "gnome" ]]; then
    echo "==> Instalando extensiones desde extensions.gnome.org..."
    pacman -S --needed --noconfirm jq unzip curl || true

    SHELL_VER="$(gnome-shell --version 2>/dev/null | grep -oE '[0-9]+' | head -n1)"
    if [[ -z "${SHELL_VER}" ]]; then
        SHELL_VER="$(pacman -Q gnome-shell 2>/dev/null | awk '{print $2}' | cut -d. -f1 | tr -cd '0-9')"
    fi
    echo "==> Versión de GNOME Shell detectada: ${SHELL_VER:-desconocida}"

    EGO_EXTENSIONS=(
        "compiz-alike-magic-lamp-effect@hermes83.github.com"
        "compiz-windows-effect@hermes83.github.com"
        "arcmenu@arcmenu.com"
        "monitor@astraext.github.io"
        "burn-my-windows@schneegans.github.com"
        "CoverflowAltTab@palatis.blogspot.com"
        "desktop-cube@schneegans.github.com"
        "tiling-assistant@leleat-on-github"
    )

    if [[ -n "${SHELL_VER}" ]] && command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1; then
        SKEL_EXT_DIR="/etc/skel/.local/share/gnome-shell/extensions"
        mkdir -p "${SKEL_EXT_DIR}"
        TMP_EGO_DIR="$(mktemp -d /tmp/sinergia-ego.XXXXXX)"

        for uuid in "${EGO_EXTENSIONS[@]}"; do
            echo "  -> Descargando extensión: ${uuid}"
            info_json="$(curl -fsSL "https://extensions.gnome.org/extension-info/?uuid=${uuid}&shell_version=${SHELL_VER}" 2>/dev/null || true)"
            dl_path="$(printf '%s' "${info_json}" | jq -r '.download_url // empty' 2>/dev/null || true)"
            if [[ -z "${dl_path}" ]]; then
                echo "     [AVISO] No se encontró versión compatible para GNOME ${SHELL_VER}: ${uuid}"
                continue
            fi
            zip_file="${TMP_EGO_DIR}/${uuid}.zip"
            if curl -fsSL "https://extensions.gnome.org${dl_path}" -o "${zip_file}"; then
                rm -rf "${SKEL_EXT_DIR:?}/${uuid}"
                mkdir -p "${SKEL_EXT_DIR}/${uuid}"
                unzip -oq "${zip_file}" -d "${SKEL_EXT_DIR}/${uuid}"
                if [[ -d "${SKEL_EXT_DIR}/${uuid}/schemas" ]] && command -v glib-compile-schemas >/dev/null 2>&1; then
                    glib-compile-schemas "${SKEL_EXT_DIR}/${uuid}/schemas" || true
                fi
                for u_home in /home/*; do
                    [[ -d "${u_home}" ]] || continue
                    u_owner="$(stat -c '%U:%G' "${u_home}")"
                    u_ext_dir="${u_home}/.local/share/gnome-shell/extensions"
                    mkdir -p "${u_ext_dir}"
                    rm -rf "${u_ext_dir:?}/${uuid}"
                    cp -a "${SKEL_EXT_DIR}/${uuid}" "${u_ext_dir}/${uuid}"
                    chown -R "${u_owner}" "${u_home}/.local" 2>/dev/null || true
                done
            else
                echo "     [AVISO] Error al descargar ${uuid}"
            fi
        done

        rm -rf "${TMP_EGO_DIR}"
    else
        echo "  [AVISO] Faltan herramientas (curl/jq/unzip) o versión de GNOME Shell; omitiendo descarga de extensiones."
    fi

    echo "==> Habilitando extensiones de GNOME por defecto desde el primer inicio..."
    ALL_GNOME_EXTS=(
        "dash-to-dock@micxgx.gmail.com"
        "${EGO_EXTENSIONS[@]}"
    )
    EXT_LIST_GSETTINGS="$(printf "'%s', " "${ALL_GNOME_EXTS[@]}")"
    EXT_LIST_GSETTINGS="[${EXT_LIST_GSETTINGS%, }]"

    mkdir -p /usr/share/glib-2.0/schemas
    cat >| /usr/share/glib-2.0/schemas/99_sinergia-gnome.gschema.override <<EOF_GNOME_EXT
[org.gnome.shell]
disable-user-extensions=false
enabled-extensions=${EXT_LIST_GSETTINGS}
EOF_GNOME_EXT
    glib-compile-schemas /usr/share/glib-2.0/schemas || true

    mkdir -p /etc/skel/.config/burn-my-windows/profiles
    cat >| /etc/skel/.config/burn-my-windows/profiles/sinergia.conf <<'EOF_BMW_PROFILE'
[burn-my-windows-profile]
fire-enable-effect=false
hexagon-enable-effect=true
hexagon-animation-time=450
hexagon-scale=3.0
EOF_BMW_PROFILE
    chmod 0644 /etc/skel/.config/burn-my-windows/profiles/sinergia.conf

    for u_home in /home/*; do
        [[ -d "${u_home}" ]] || continue
        u_owner="$(stat -c '%U:%G' "${u_home}")"
        mkdir -p "${u_home}/.config/burn-my-windows/profiles"
        cp -f /etc/skel/.config/burn-my-windows/profiles/sinergia.conf "${u_home}/.config/burn-my-windows/profiles/sinergia.conf"
        chown -R "${u_owner}" "${u_home}/.config/burn-my-windows" 2>/dev/null || true
    done

    mkdir -p /etc/skel/.config/autostart
    cat >| /etc/skel/.config/autostart/sinergia-enable-extensions.desktop <<'EOF_GNOME_AUTO'
[Desktop Entry]
Type=Application
Name=Sinergia Enable GNOME Extensions
Exec=/bin/bash -c 'gsettings set org.gnome.shell disable-user-extensions false; for ext in dash-to-dock@micxgx.gmail.com compiz-alike-magic-lamp-effect@hermes83.github.com compiz-windows-effect@hermes83.github.com arcmenu@arcmenu.com monitor@astraext.github.io burn-my-windows@schneegans.github.com CoverflowAltTab@palatis.blogspot.com desktop-cube@schneegans.github.com tiling-assistant@leleat-on-github; do gnome-extensions enable "$ext" 2>/dev/null || true; done; bmw_schema="$HOME/.local/share/gnome-shell/extensions/burn-my-windows@schneegans.github.com/schemas"; [ -d "$bmw_schema" ] && [ -f "$HOME/.config/burn-my-windows/profiles/sinergia.conf" ] && gsettings --schemadir "$bmw_schema" set org.gnome.shell.extensions.burn-my-windows active-profile "$HOME/.config/burn-my-windows/profiles/sinergia.conf" 2>/dev/null || true; favs=""; for app in org.gnome.Nautilus.desktop org.gnome.Terminal.desktop; do if [ -f "/usr/share/applications/$app" ] || [ -f "/usr/local/share/applications/$app" ]; then favs="${favs:+$favs, }\x27$app\x27"; fi; done; b_found=""; for b in firefox.desktop chromium.desktop librewolf.desktop zen.desktop brave-browser.desktop; do if [ -f "/usr/share/applications/$b" ] || [ -f "/usr/local/share/applications/$b" ]; then b_found="$b"; break; fi; done; [ -z "$b_found" ] && b_found=$(find /usr/share/applications /usr/local/share/applications -maxdepth 1 \( -iname "*chromium*" -o -iname "*firefox*" -o -iname "*librewolf*" -o -iname "*brave*" -o -iname "*zen*" \) -name "*.desktop" 2>/dev/null | head -n1 | xargs -r basename); [ -n "$b_found" ] && favs="${favs:+$favs, }\x27$b_found\x27"; [ -n "$favs" ] && gsettings set org.gnome.shell favorite-apps "[$favs]" 2>/dev/null || true; tid=$(gsettings get org.gnome.Terminal.ProfilesList default 2>/dev/null | tr -d "\x27"); [ -z "$tid" ] && tid="b1dcc9dd-5262-4d8d-a863-c897e6d979b9"; dconf write "/org/gnome/terminal/legacy/profiles:/:$tid/use-transparent-background" true 2>/dev/null || true; dconf write "/org/gnome/terminal/legacy/profiles:/:$tid/background-transparency-percent" 12 2>/dev/null || true; icon_t="Vortex-Dark"; [ -d "/usr/share/icons/Conflux" ] && icon_t="Conflux"; gsettings set org.gnome.desktop.interface icon-theme "$icon_t" 2>/dev/null || true; mkdir -p "$HOME/.config/autostart"; printf "Hidden=true\n" >> "$HOME/.config/autostart/sinergia-enable-extensions.desktop"'
OnlyShowIn=GNOME;
NoDisplay=true
X-GNOME-Autostart-enabled=true
EOF_GNOME_AUTO
    chmod 0644 /etc/skel/.config/autostart/sinergia-enable-extensions.desktop

    for u_home in /home/*; do
        [[ -d "${u_home}" ]] || continue
        u_owner="$(stat -c '%U:%G' "${u_home}")"
        mkdir -p "${u_home}/.config/autostart"
        cp -f /etc/skel/.config/autostart/sinergia-enable-extensions.desktop "${u_home}/.config/autostart/sinergia-enable-extensions.desktop"
        chown -R "${u_owner}" "${u_home}/.config" 2>/dev/null || true
    done
fi
