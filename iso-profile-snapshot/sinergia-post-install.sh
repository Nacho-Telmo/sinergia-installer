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
        mkdir -p /etc/sddm.conf.d
        cat >| /etc/sddm.conf.d/10-wayland.conf <<'EOF_SDDM_WAYLAND'
[General]
DisplayServer=wayland
GreeterEnvironment=QT_WAYLAND_FORCE_DPI=physical

[Wayland]
CompositorCommand=kwin_wayland --drm --no-lockscreen --no-global-shortcuts --locale1
EOF_SDDM_WAYLAND
        chmod 0644 /etc/sddm.conf.d/10-wayland.conf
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
# Asegurar ILoveCandy y ParallelDownloads = 10 en /etc/pacman.conf
if grep -qE '^\s*#?\s*ParallelDownloads\s*=' /etc/pacman.conf; then
    sed -i -E 's|^\s*#?\s*ParallelDownloads\s*=.*|ParallelDownloads = 10|' /etc/pacman.conf
else
    sed -i -E '/^\[options\]/a ParallelDownloads = 10' /etc/pacman.conf
fi
if ! grep -qE '^\s*ILoveCandy\s*$' /etc/pacman.conf; then
    sed -i -E '/^ParallelDownloads = 10/a ILoveCandy' /etc/pacman.conf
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
SINERGIA_KEY="33986859CBA9A0329EE9321E1AA165CC95EBE1F1"
if [[ -s /etc/pacman.d/sinergia-repo.asc ]]; then
    pacman-key --add /etc/pacman.d/sinergia-repo.asc || true
fi
for s_ring in /usr/share/pacman/keyrings/sinergia.gpg /etc/pacman.d/sinergia-keyring.gpg; do
    [[ -f "$s_ring" ]] && pacman-key --add "$s_ring" || true
done
pacman-key --lsign-key "${SINERGIA_KEY}" || true
[[ -f /usr/share/pacman/keyrings/sinergia.gpg ]] && pacman-key --populate sinergia || true

pacman -Syy --noconfirm || true
pacman -S --needed --noconfirm chaotic-keyring || true
pacman-key --populate chaotic archlinux || true
if ! pacman -S --needed --noconfirm sinergia-keyring; then
    echo "Aviso: reintentando sinergia-keyring tras refrescar clave ${SINERGIA_KEY}..."
    pacman-key --lsign-key "${SINERGIA_KEY}" || true
    pacman -Syy --noconfirm || true
    pacman -S --needed --noconfirm sinergia-keyring || echo "Aviso: no se pudo instalar sinergia-keyring"
fi
if ! pacman -S --needed --noconfirm sinergia-welcome; then
    echo "Aviso: reintentando sinergia-welcome..."
    pacman -S --needed --noconfirm sinergia-welcome || echo "Aviso: no se pudo instalar sinergia-welcome"
fi
if [[ -n "${POST_EXTRA_PKGS:-}" ]]; then
    read -r -a _post_pkgs <<< "${POST_EXTRA_PKGS}"
    if (( ${#_post_pkgs[@]} > 0 )); then
        echo "==> Instalando paquetes adicionales seleccionados: ${_post_pkgs[*]}"
        for _pkg in "${_post_pkgs[@]}"; do
            if pacman -Si "$_pkg" >/dev/null 2>&1; then
                if pacman -S --noconfirm --needed "$_pkg"; then
                    if [[ "$_pkg" == "balena-etcher" ]]; then
                        _etcher_bin=""
                        for _cand in /usr/lib/balena-etcher/balena-etcher /usr/bin/balena-etcher /opt/balenaEtcher/balena-etcher; do
                            if [[ -x "$_cand" && "$_cand" != "/usr/local/bin/balena-etcher" ]]; then
                                _etcher_bin="$_cand"
                                break
                            fi
                        done
                        if [[ -n "$_etcher_bin" ]]; then
                            cat >| /usr/local/bin/balena-etcher <<EOF_ETCHER
#!/usr/bin/env bash
exec "${_etcher_bin}" --ozone-platform=x11 --disable-gpu "\$@"
EOF_ETCHER
                            chmod 0755 /usr/local/bin/balena-etcher
                            echo "==> Wrapper XWayland/GPU configurado en /usr/local/bin/balena-etcher"
                        fi
                    fi
                else
                    echo "Aviso: falló la instalación de $_pkg"
                fi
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

    if [ -d /usr/share/backgrounds/sinergia ]; then
        mkdir -p /usr/share/gnome-background-properties
        {
            echo '<?xml version="1.0" encoding="UTF-8"?>'
            echo '<!DOCTYPE wallpapers SYSTEM "gnome-wp-list.dtd">'
            echo '<wallpapers>'
            for _bg in /usr/share/backgrounds/sinergia/sinergia*_fhd.{jpg,png}; do
                [ -f "$_bg" ] || continue
                _bname="$(basename "$_bg")"
                _stem="${_bname%.*}"
                printf '  <wallpaper deleted="false">\n'
                printf '    <name>%s</name>\n' "${_stem}"
                printf '    <filename>%s</filename>\n' "${_bg}"
                printf '    <options>zoom</options>\n'
                printf '    <shade_type>solid</shade_type>\n'
                printf '  </wallpaper>\n'
            done
            echo '</wallpapers>'
        } >| /usr/share/gnome-background-properties/sinergia.xml
    fi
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
    <property name="IconThemeName" type="string" value="Papirus-Dark"/>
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
    set +u
    for _u in /home/*; do
        [ -n "${_u:-}" ] && [ -d "${_u}" ] || continue
        _uname="$(basename "${_u}")"
        [ "${_uname:-}" = "root" ] && continue
        id "${_uname}" >/dev/null 2>&1 || continue
        mkdir -p "${_u}/.config/xfce4/xfconf/xfce-perchannel-xml"
        cp -f /etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml \
            "${_u}/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml"
        chown -R "${_uname}:$(id -gn "${_uname}")" "${_u}/.config/xfce4" 2>/dev/null || true
    done
    set -u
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
      <property name="position" type="string" value="p=8;x=0;y=0"/>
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
xfconf-query -c xsettings -p /Net/IconThemeName -s "Papirus-Dark" --create -t string 2>/dev/null || true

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
    "os",
    "kernel",
    "uptime",
    "packages",
    "shell",
    {
      "type": "display",
      "compactType": "original",
      "key": "Resolution"
    },
    "de",
    "wm",
    "wmtheme",
    "theme",
    "icons",
    "terminal",
    "cpu",
    "gpu",
    "memory"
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
          if [ "${a_id}" = "0" ] && { [ "${plugin}" = "org.kde.plasma.folder" ] || [ "${plugin}" = "org.kde.plasma.desktopcontainment" ]; } && [ -f /usr/share/backgrounds/sinergia/sinergia2_fhd.jpg ]; then
            kwriteconfig6 --file "${rc_file}"           --group Containments --group "${c_id}" --group Wallpaper --group "org.kde.image" --group General           --key Image "file:///usr/share/backgrounds/sinergia/sinergia2_fhd.jpg"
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
    local theme_src="/usr/share/grub/themes/sinergia"
    local theme_dst="/boot/grub/themes/sinergia"
    local theme_cfg=""

    if [[ -f "${theme_src}/theme.txt" ]]; then
        mkdir -p /boot/grub/themes
        rm -rf "${theme_dst}"
        cp -a "${theme_src}" "${theme_dst}"
        theme_cfg="${theme_dst}/theme.txt"
    elif [[ -f "${theme_dst}/theme.txt" ]]; then
        theme_cfg="${theme_dst}/theme.txt"
    fi

    if [[ -f /etc/default/grub && -n "${theme_cfg}" ]]; then
        cp -n /etc/default/grub /etc/default/grub.bak 2>/dev/null || true
        sed -i '/^#*GRUB_THEME=/d; /^#*GRUB_GFXMODE=/d; /^#*GRUB_GFXPAYLOAD_LINUX=/d' /etc/default/grub
        {
            echo "GRUB_THEME=\"${theme_cfg}\""
            echo "GRUB_GFXMODE=auto"
            echo "GRUB_GFXPAYLOAD_LINUX=keep"
        } >> /etc/default/grub
        grub-mkconfig -o /boot/grub/grub.cfg || true
    fi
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

# --- Instalar icono blanco Sinergia ArcMenu ---
install -d -m 0755 /usr/share/icons/hicolor/scalable/apps
cat >| /usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg <<'EOF_SINERGIA_ARCMENU_WHITE_SVG'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="64" height="64">
  <path id="Path 0-symbolic" fill="currentColor" fill-rule="evenodd" color="#e6e6e6" d="m 472.76765,43.825495 c 4.40745,-9.030832 7.9639,-14.733846 9.67861,-15.470539 1.47339,-0.660482 4.54717,-1.219352 6.82075,-1.270158 2.27359,-0.03811 4.53447,0.444555 5.02984,1.066933 0.49536,0.63508 -1.21935,6.350797 -3.81048,12.701592 -2.59112,6.363497 -4.71229,12.561874 -4.725,13.781227 0,1.219352 6.90967,16.219927 15.35622,33.341674 8.44656,17.121746 16.21994,33.113046 19.21751,40.010016 l 2.87057,-10.16127 c 1.5877,-5.5887 4.16612,-13.31128 5.71571,-17.14715 1.54959,-3.835879 4.25504,-9.843734 6.02055,-13.336673 1.75283,-3.492938 5.98246,-11.355223 15.61026,-28.57858 l -5.67761,-13.654211 c -3.12459,-7.506641 -5.70301,-14.3655 -5.71572,-15.24191 -0.0253,-1.130441 1.34637,-1.35907 4.725,-0.812902 2.61652,0.431855 5.76652,1.422578 6.99857,2.222778 1.21935,0.800201 10.08507,17.604406 19.68747,37.355381 9.6024,19.763678 17.74413,35.907397 18.08707,35.894697 0.34294,-0.0127 8.70059,-7.887684 18.56973,-17.490091 16.0167,-15.610251 18.44271,-18.55702 22.79935,-27.638662 2.68004,-5.588701 5.04253,-10.45341 5.25846,-10.796353 0.21593,-0.355645 1.96875,0.114314 3.87399,1.041531 3.16269,1.52419 3.39132,2.095761 2.56572,6.350795 -0.50807,2.565721 -3.1754,9.246758 -5.95705,14.835457 -3.63265,7.32882 -8.29414,13.705021 -16.71529,22.86287 -6.427,6.985873 -13.32397,15.127583 -15.31812,18.099763 -2.00686,2.97217 -3.9629,7.25261 -4.35665,9.5262 -0.54616,3.1881 0.45726,6.5159 4.44556,14.60683 2.83246,5.76652 5.58869,10.4915 6.10946,10.51691 0.52077,0.0255 3.51834,-1.87983 6.66834,-4.22963 3.14999,-2.3625 14.58143,-10.55502 25.40318,-18.21408 10.82175,-7.65907 28.83261,-20.25904 40.01001,-27.981606 11.17741,-7.722566 21.60541,-14.695737 23.18041,-15.483238 2.28629,-1.155846 3.65806,-1.003432 6.87156,0.774795 2.21007,1.219353 4.17882,2.794355 4.36935,3.492939 0.20323,0.698583 -2.88326,3.835882 -6.84616,6.985876 -3.9756,3.149994 -20.95763,16.575574 -37.77454,29.848734 -16.8042,13.27317 -35.84388,28.13402 -42.32169,33.02414 -7.86229,5.94435 -11.55845,9.52619 -11.1393,10.79635 0.34294,1.04154 4.52176,11.45683 17.93464,44.34126 l 3.17541,-2.05766 c 1.75281,-1.11774 11.17739,-8.42116 20.95762,-16.21994 9.78023,-7.79877 19.1032,-15.85158 20.71629,-17.89654 1.62581,-2.04495 3.73427,-6.57941 4.71229,-10.07235 0.96533,-3.49294 2.64193,-13.20967 3.72157,-21.59271 1.49879,-11.69817 2.54032,-15.83889 4.47096,-17.78223 1.38448,-1.39717 2.84516,-2.24818 3.26431,-1.90524 0.41916,0.34294 0.16512,8.63709 -0.55886,18.41731 -0.7367,9.78023 -1.05424,17.92194 -0.724,18.09976 0.33024,0.17783 2.61653,-1.82902 5.08064,-4.44555 2.4641,-2.61653 13.32397,-15.19111 24.13302,-27.9435 13.37477,-15.78808 20.46226,-23.1804 22.18968,-23.1804 1.39717,0 3.39132,0.8637 4.44556,1.90523 1.6004,1.6004 1.6385,2.26089 0.20322,4.12802 -0.93991,1.21936 -7.60825,9.65321 -14.83545,18.73485 -7.22721,9.08164 -17.71872,21.93565 -23.30742,28.57858 -5.58871,6.64293 -15.34353,17.71872 -21.68163,24.61568 -6.32538,6.90967 -20.08121,19.9161 -49.61241,45.23037 l 8.24334,25.08564 c 4.52176,13.80664 8.45925,25.39049 8.73869,25.73343 0.27944,0.34294 0.72399,0.0635 0.96533,-0.63509 0.25402,-0.69858 7.69715,-11.55844 16.53747,-24.13302 8.8403,-12.57458 26.3685,-37.72373 38.94308,-55.887 12.57457,-18.16328 29.91224,-43.17271 38.53662,-55.56946 13.20966,-18.98888 16.04211,-22.3675 17.90924,-21.41488 1.21935,0.60968 4.07722,2.89596 6.3508,5.08063 2.27359,2.17198 3.9121,4.38205 3.65806,4.90282 -0.25404,0.52076 -6.3381,10.66933 -13.51449,22.54532 -7.17641,11.87598 -19.72557,32.45256 -27.9054,45.72573 -8.16712,13.27316 -15.22921,24.84432 -15.69917,25.72072 -0.66048,1.25746 4.28044,1.44798 23.61226,0.88912 13.45099,-0.38105 26.16528,-0.93993 28.26104,-1.23206 3.42944,-0.49536 4.92822,-2.51492 15.19111,-20.57658 6.27458,-11.02498 14.18767,-25.18726 17.5917,-31.47454 3.41673,-6.28729 6.28729,-11.60926 6.4016,-11.83789 0.10161,-0.21593 1.47338,-0.0763 3.04839,0.31755 1.57499,0.40645 3.73427,2.00684 4.80119,3.58184 1.84174,2.71815 1.23206,4.25503 -12.04111,30.16628 -7.69716,15.01328 -13.99715,27.87999 -14.00985,28.57859 -0.0254,0.8383 12.0411,0.90181 35.8566,0.16512 19.73826,-0.60968 37.16485,-0.7494 38.73985,-0.31755 1.57499,0.43186 4.001,2.78165 5.39818,5.23306 1.39717,2.45141 2.4006,4.66148 2.22277,4.92821 -0.17782,0.26675 -10.03426,1.15585 -21.91025,1.96875 -11.87598,0.8129 -32.17312,2.3498 -45.09064,3.41674 -13.92095,1.15583 -24.06952,2.55301 -24.89512,3.42942 -0.7748,0.82561 -5.89354,10.07236 -11.36792,20.55118 -7.70987,14.77195 -9.39918,18.87456 -7.48125,18.26488 1.35907,-0.43185 8.7514,-2.68003 16.43586,-4.99172 12.95563,-3.88669 14.27659,-4.05181 18.15058,-2.37519 2.29899,0.99071 4.16612,2.09576 4.15342,2.4387 -0.0254,0.34294 -6.18567,3.06108 -13.70501,6.02055 -7.53205,2.95948 -16.82962,6.52862 -20.6655,7.92579 -3.83587,1.40989 -8.70059,3.68346 -10.79635,5.08064 -2.80705,1.85444 -7.54474,9.66591 -17.93465,29.5312 -7.77338,14.86087 -14.06066,27.15601 -13.97175,27.32113 0.0762,0.16512 6.71914,-0.58428 14.75925,-1.66391 8.04011,-1.09234 22.3294,-3.40403 31.75398,-5.14414 9.42458,-1.72742 18.29029,-3.8867 19.68747,-4.7758 1.39717,-0.88912 7.11289,-10.44071 12.70158,-21.21167 8.7768,-16.90581 11.45684,-20.90682 19.68748,-29.26446 9.14514,-9.29757 10.58042,-10.19938 35.88199,-22.54533 14.49251,-7.07478 26.92737,-12.57457 27.62597,-12.23163 0.69858,0.34295 1.27015,1.77822 1.27015,3.1754 0,1.575 -2.04495,3.89939 -5.39817,6.13487 -2.97218,1.98145 -10.82176,6.64293 -17.46469,10.3518 -6.64293,3.70886 -15.21651,8.8657 -19.05239,11.46953 -3.83588,2.60383 -9.29757,7.23991 -12.13002,10.301 -2.83245,3.06108 -6.66833,8.12902 -8.51007,11.27901 -1.85442,3.14999 -5.10603,9.99615 -7.2399,15.24191 -2.13387,5.23306 -3.73427,9.67862 -3.55644,9.85643 0.17781,0.17782 5.46167,-1.46068 11.74897,-3.65806 6.28728,-2.18467 19.154,-7.22721 28.57858,-11.2155 9.42458,-3.9883 24.57758,-11.06309 33.65922,-15.74997 9.08163,-4.67419 16.94392,-8.48467 17.46468,-8.47196 0.52077,0.0127 2.09577,1.87983 3.49293,4.15341 1.38449,2.27359 2.52763,4.83931 2.54032,5.71573 0,0.8764 -3.28971,3.77236 -7.30341,6.4524 -4.0137,2.68003 -13.87014,8.57357 -21.91025,13.10804 -8.0401,4.53447 -20.03041,10.82176 -26.67334,13.98446 -6.64293,3.16269 -15.77537,7.36691 -20.32254,9.34836 -4.54717,1.96875 -8.82761,4.05181 -9.52619,4.61068 -0.724,0.58428 3.32781,3.1881 9.52619,6.12217 5.93164,2.80706 15.66106,6.31269 21.59271,7.78608 8.90381,2.22277 11.63466,2.4387 15.55945,1.28286 2.98487,-0.88912 6.07136,-3.1373 8.25603,-6.04596 1.91794,-2.54032 5.49979,-6.87156 7.93849,-9.60241 2.62923,-2.93406 6.26188,-5.43627 8.89112,-6.09676 2.43871,-0.62237 5.01713,-0.8129 5.71571,-0.41915 0.69859,0.39375 -1.35907,3.36592 -4.58527,6.60483 -3.21351,3.2389 -7.78608,8.70058 -14.46712,18.3919 l 51.8352,-1.06693 1.16854,3.81047 c 0.64779,2.09576 0.99073,3.8867 0.7621,3.9756 -0.22862,0.10161 -8.70058,1.13045 -18.83645,2.29899 -10.13587,1.15584 -26.41932,2.4387 -36.19954,2.83246 -13.40018,0.54616 -20.67819,0.21592 -29.5312,-1.33367 -6.46511,-1.13045 -19.03969,-4.69959 -27.94351,-7.9385 -8.90381,-3.2262 -19.34452,-6.71914 -23.1804,-7.74796 -6.69374,-1.79093 -7.51934,-1.72742 -19.68747,1.61309 -6.98587,1.90524 -21.79593,4.96633 -53.11805,10.11047 l 11.12659,10.16127 c 6.12217,5.5887 14.93707,12.93023 19.57315,16.30885 4.64878,3.37862 8.44656,6.80805 8.44656,7.62095 0,0.8129 -2.27359,1.63851 -5.08064,1.84174 -3.44212,0.25402 -7.12559,-0.64778 -11.43143,-2.79436 -3.49294,-1.74011 -9.22136,-5.6268 -12.7397,-8.62437 -3.51833,-3.01029 -9.23405,-7.53205 -12.70158,-10.05967 -3.46754,-2.54032 -8.7387,-5.83003 -17.10905,-10.00885 l -6.51592,13.01913 c -3.59455,7.1637 -12.73969,24.59028 -20.32254,38.73986 -7.59555,14.14957 -13.79393,26.15257 -13.79393,26.67334 0.0127,0.52076 18.73485,-3.77238 41.59771,-9.55161 22.87556,-5.76651 71.0146,-18.17596 106.9982,-27.54975 35.98362,-9.38647 78.27992,-20.25903 93.99178,-24.17113 15.72457,-3.91208 29.15016,-6.88425 29.84875,-6.60482 0.69858,0.27944 1.70201,2.4387 2.22277,4.8139 0.66049,2.93408 0.45727,4.7631 -0.63507,5.71572 -0.87641,0.7748 -7.59556,3.51834 -14.92438,6.10946 -7.32882,2.59113 -32.7701,10.75825 -56.52207,18.15058 -23.75198,7.40502 -46.13219,14.3655 -49.72674,15.49595 -3.59455,1.11774 -6.88426,2.32438 -7.31611,2.66733 -0.41916,0.34294 4.52176,2.98487 10.98688,5.86813 6.4651,2.87056 15.76267,6.17298 20.65278,7.34152 4.89011,1.16855 24.61568,3.77237 43.82049,5.79192 31.24592,3.28972 35.158,3.9502 37.15215,6.3127 1.21936,1.44798 1.79094,3.30242 1.27017,4.12801 -0.71129,1.13045 -7.9639,1.28287 -28.89613,0.62238 -15.36892,-0.49535 -32.13502,-1.30826 -46.58943,-2.75624 l 2.84515,7.62095 c 1.5623,4.19153 4.64879,10.47881 6.85887,13.97175 2.22277,3.49294 8.42115,10.3518 13.79392,15.24192 5.37277,4.8901 9.76753,9.32297 9.76753,9.84373 -0.0127,0.52077 -2.43871,0.93991 -5.41088,0.91451 -2.98488,-0.0254 -7.10019,-1.09234 -9.20865,-2.4006 -2.09577,-1.29556 -7.44314,-6.27459 -11.876,-11.07578 -4.43285,-4.78851 -10.3772,-12.7143 -13.20965,-17.60441 -2.83245,-4.89012 -6.49052,-11.03768 -8.12902,-13.65421 -2.19737,-3.50565 -4.58527,-5.32197 -9.01813,-6.85887 -3.31511,-1.14314 -12.46026,-4.57257 -20.32255,-7.62095 -7.86228,-3.03568 -16.43586,-5.86814 -19.05238,-6.29999 -3.84859,-0.62238 -10.89797,1.25746 -36.51708,9.69132 -17.46469,5.75381 -32.04612,10.70744 -32.38905,11.01227 -0.34295,0.31755 0.72398,2.95948 2.4006,5.88085 1.66391,2.92136 6.02055,9.88183 9.67861,15.47053 3.65805,5.5887 9.01813,13.45098 17.13445,24.76811 h -5.08064 c -3.9248,0 -6.13487,-0.93992 -9.74212,-4.12802 -2.56572,-2.27359 -9.42458,-10.55502 -15.24191,-18.41731 -5.81733,-7.86228 -12.15543,-15.24191 -14.07336,-16.39775 -3.37862,-2.04496 -4.03911,-1.94335 -20.00501,3.30241 -9.08164,2.98487 -29.95035,10.23748 -46.36081,16.10562 -16.41046,5.88083 -30.42032,10.69473 -31.1189,10.70744 -0.69858,0 -8.40846,-5.80463 -17.14715,-12.90481 -8.726,-7.1002 -16.04211,-13.26047 -16.23263,-13.69232 -0.19053,-0.41916 7.81147,-2.97218 17.78222,-5.65222 9.97075,-2.68002 22.12617,-6.10945 35.85659,-10.36449 l 12.46027,-19.68747 c 6.85886,-10.82176 18.44271,-29.69632 25.73342,-41.91525 7.30342,-12.23163 13.14616,-22.4056 12.98103,-22.63423 -0.16512,-0.22864 -5.16955,0.24132 -11.10119,1.04153 -5.93164,0.8129 -18.51893,3.14999 -27.94351,5.22035 -9.42458,2.07036 -19.57314,4.89012 -22.54531,6.26188 -4.10262,1.89254 -6.88427,4.69959 -11.55845,11.69817 -3.39133,5.06793 -12.15543,18.63323 -19.45884,30.16628 -7.31612,11.53305 -15.53405,24.55218 -18.2903,28.94693 -2.74354,4.39475 -5.42358,7.9639 -5.94434,7.9385 -0.52077,-0.0255 -7.37963,-5.39818 -15.24191,-11.9268 -7.86229,-6.54132 -19.9161,-17.82034 -26.78765,-25.08564 -6.88427,-7.26532 -13.89554,-15.49595 -15.58485,-18.2903 -2.41331,-3.97559 -3.34053,-7.97659 -4.28044,-18.4173 -0.66049,-7.32882 -1.35908,-27.47355 -1.5623,-44.76042 -0.20323,-17.28686 -0.8002,-31.43643 -1.32097,-31.43643 -0.52077,-0.0127 -10.08507,8.99272 -21.24976,19.9923 -15.25461,15.03868 -20.30985,20.7925 -20.34795,23.18041 -0.0254,1.74012 0.93991,6.32539 2.14657,10.16127 1.21935,3.83588 5.57599,13.55259 9.70402,21.5927 4.11531,8.04011 10.98687,19.72558 15.28001,25.97476 4.29314,6.26188 12.09192,16.0167 17.32498,21.68162 5.24575,5.66491 14.4036,14.83545 20.37334,20.38606 5.96975,5.53788 21.64352,18.64593 34.84047,29.12474 13.18426,10.47881 32.02071,25.86044 41.86444,34.19269 9.83103,8.31954 25.02214,22.31669 33.77354,31.11889 8.73869,8.7895 20.23363,21.40219 25.5302,28.04512 5.29655,6.64293 12.49836,16.34695 16.00401,21.5927 3.50563,5.23306 9.27215,14.94978 12.8032,21.59271 3.54374,6.64293 8.24333,16.63908 10.44071,22.22778 2.21007,5.5887 5.90624,17.59171 8.21792,26.67335 2.31169,9.08163 4.57257,21.08464 5.01713,26.67334 0.45726,5.5887 1.30827,21.30057 1.90524,34.92938 0.67318,15.02598 1.95604,28.51507 3.28971,34.29429 1.79093,7.82418 3.01028,10.3264 6.80805,13.97176 3.98831,3.82317 6.4016,4.8266 17.31227,7.16369 6.97318,1.49879 20.67819,5.70302 30.45842,9.33567 9.78022,3.63266 21.4911,7.40503 26.03827,8.37035 4.54716,0.96532 11.54574,1.76552 15.55944,1.77822 4.01371,0.0127 11.73627,-0.88911 17.14716,-1.99415 5.41087,-1.11774 13.27316,-3.39133 17.46468,-5.06793 4.19153,-1.67661 7.76067,-2.76895 7.93849,-2.42601 0.17783,0.34294 -2.4895,3.61996 -5.90624,7.29071 -3.42942,3.67077 -9.85643,8.82762 -14.28928,11.46955 -4.43286,2.64193 -12.06652,6.02055 -16.95663,7.49394 -7.45584,2.26088 -10.73284,2.56571 -20.32254,1.87983 -6.2873,-0.44456 -16.00401,-1.95605 -21.59271,-3.35322 -5.5887,-1.39718 -14.16227,-2.54032 -19.05239,-2.54032 -4.89011,0.0127 -9.74212,0.54617 -10.79635,1.18125 -1.575,0.97802 -1.24476,1.6639 1.90523,4.001 2.09576,1.56229 7.83689,6.88426 12.76511,11.83788 4.99172,5.00443 10.30099,11.81249 11.97759,15.34352 1.66391,3.49294 3.27702,8.63709 3.59455,11.43144 0.31755,2.79435 -0.17781,7.36692 -1.10503,10.16127 -0.91451,2.79435 -3.70887,7.31611 -6.19837,10.05966 -2.48952,2.73084 -9.66592,8.31954 -15.95321,12.40945 -6.28728,4.08992 -11.59655,7.27802 -11.81248,7.08749 -0.20322,-0.19052 0.22863,-2.62922 0.95262,-5.42358 0.72399,-2.79434 1.33366,-9.08163 1.34637,-13.97175 0.0127,-7.2272 -0.63508,-10.18667 -3.49294,-15.78808 -1.93064,-3.79777 -5.51248,-8.52276 -7.95119,-10.51691 -2.4387,-1.98145 -9.86914,-6.26189 -16.51207,-9.50079 -6.64293,-3.23891 -15.21651,-7.9893 -19.05239,-10.58043 -3.83588,-2.57842 -10.04696,-8.0528 -13.78122,-12.18083 -3.86128,-4.22963 -9.29757,-12.43486 -18.2903,-30.34409 l 0.72399,12.70159 c 0.39375,6.98587 1.86714,17.84573 3.27701,24.13302 1.42258,6.28728 4.21693,16.29614 6.23648,22.22778 2.01956,5.93165 7.1256,18.22678 11.35523,27.30842 4.21693,9.08164 8.59897,19.23022 9.71671,22.54533 1.11775,3.31511 2.03227,9.32297 2.04496,13.33667 0,5.08064 -0.8637,9.01814 -2.85786,12.95563 -1.57499,3.11189 -3.58185,5.83003 -4.45826,6.03326 -1.00342,0.24132 -1.84173,-1.60041 -2.28629,-5.01713 -0.38104,-2.97218 -1.30826,-8.25604 -2.07035,-11.74898 -0.7621,-3.49294 -2.81975,-9.20865 -4.55987,-12.70159 -1.74012,-3.49294 -4.95363,-8.7768 -7.1256,-11.73627 -3.25161,-4.40746 -4.28043,-5.09334 -5.74111,-3.81047 -0.96533,0.8637 -5.32197,6.14756 -9.67862,11.73626 -4.34395,5.5887 -9.76753,13.87014 -12.04111,18.41731 -2.28628,4.54717 -5.44898,13.40018 -7.03668,19.68746 -2.81975,11.10121 -2.94677,11.31713 -4.39475,7.62096 -0.8256,-2.09576 -2.15927,-6.80805 -2.97218,-10.46611 -1.16854,-5.24576 -1.11774,-8.31954 0.24134,-14.60683 0.93992,-4.36935 3.1754,-10.80905 4.95362,-14.30199 1.77823,-3.49294 6.43971,-11.16471 10.3518,-17.03283 6.13487,-9.22136 7.1764,-11.66006 7.57014,-17.78224 0.38105,-6.13487 -0.25403,-8.64978 -4.73769,-18.53162 -2.84516,-6.28729 -5.19495,-12.43485 -5.20765,-13.65421 -0.0254,-1.21935 -0.60967,-2.51491 -1.30827,-2.85786 -0.69858,-0.34294 -3.27701,2.22278 -5.71571,5.71572 -2.43871,3.49293 -8.30684,10.42801 -13.01913,15.41974 -4.71229,4.97902 -15.43243,14.89896 -23.81548,22.04996 -8.38306,7.13829 -19.83989,17.78222 -25.45399,23.63766 -5.61411,5.86813 -12.53647,14.08606 -15.38163,18.27758 -2.85786,4.19154 -7.46854,12.19354 -10.25019,17.78224 -2.79435,5.5887 -6.65564,15.026 -8.58628,20.95764 -1.93064,5.93164 -4.15341,11.44413 -4.94091,12.24433 -0.7875,0.8002 -5.14415,1.84173 -17.94735,3.16269 l -0.96532,-6.10946 c -0.52077,-3.36592 -0.95262,-9.69132 -0.95262,-14.06066 0.0127,-4.36935 0.88911,-12.37136 1.95605,-17.78224 1.06693,-5.41088 1.79092,-9.98345 1.5877,-10.16128 -0.19053,-0.17781 -3.50565,1.02883 -7.34153,2.66734 -3.83588,1.65121 -13.27316,4.86471 -20.95762,7.12559 -7.68447,2.26089 -18.25219,6.09677 -23.49795,8.52277 -7.64636,3.54376 -11.90139,6.76996 -21.5927,16.35966 -6.64293,6.57942 -12.7778,11.9649 -13.65421,11.9776 -0.93992,0.0127 -1.6004,-1.6512 -1.61311,-4.10261 -0.0127,-2.27359 1.63851,-7.55745 3.68347,-11.74897 2.50221,-5.14414 6.33809,-9.99615 11.77437,-14.93709 4.43286,-4.0137 12.35865,-9.51349 17.5917,-12.21893 5.24577,-2.70543 15.24192,-6.78265 22.2278,-9.06894 6.98586,-2.27359 16.41044,-5.99515 20.95761,-8.26874 4.54718,-2.26088 11.68547,-6.70643 15.877,-9.86913 4.19152,-3.16269 12.61268,-11.66006 18.70944,-18.88726 6.10947,-7.2145 13.67961,-16.98203 16.82961,-21.69432 3.1627,-4.71229 5.72841,-8.71329 5.70301,-8.89112 -0.0127,-0.17782 -7.02398,3.12459 -15.55945,7.31612 -8.53546,4.20422 -20.23363,9.20866 -26.00016,11.11389 -5.76652,1.91794 -23.1931,6.03325 -38.73985,9.14515 -15.54674,3.12459 -32.26204,6.88426 -37.15216,8.38305 -4.89011,1.48608 -12.32053,4.50906 -16.51207,6.71914 -5.39816,2.83245 -12.8286,9.19596 -25.47939,21.78323 -10.56772,10.51692 -20.93221,19.59855 -25.37777,22.22778 -4.14072,2.43872 -10.38991,5.42358 -13.89554,6.63025 -3.50565,1.19395 -10.23749,2.19737 -14.94978,2.22277 -5.83003,0.0254 -11.72357,-0.99071 -18.41731,-3.1754 -5.41087,-1.77823 -14.69574,-5.69032 -31.43643,-14.16228 l 8.8911,-2.10846 c 4.89012,-1.15585 13.46369,-3.86129 19.05239,-6.00786 5.5887,-2.15927 14.45442,-6.13487 19.68747,-8.85301 5.24576,-2.71813 12.40945,-7.39232 15.9405,-10.3899 3.53104,-2.98487 10.74555,-10.30099 16.04211,-16.23263 5.29657,-5.93164 12.84131,-13.36208 16.7661,-16.51207 3.92479,-3.14999 10.70744,-7.87499 15.07679,-10.51692 4.36934,-2.64193 12.23163,-6.4524 17.46469,-8.47196 5.24575,-2.00685 22.67234,-7.10019 38.73985,-11.32981 16.06751,-4.21694 35.22152,-9.74213 42.55034,-12.29515 7.32882,-2.54032 17.62981,-6.60483 22.86286,-9.01813 5.24575,-2.426 14.09876,-7.45584 19.68746,-11.1647 5.62681,-3.74697 15.26732,-12.07921 21.59271,-18.67133 8.68789,-9.05624 12.85401,-14.64494 17.35037,-23.33283 3.25161,-6.27459 7.44314,-16.56287 9.31027,-22.85017 2.64194,-8.8911 3.55645,-15.2292 4.12802,-28.57858 0.45725,-11.06308 0.15241,-20.75439 -0.87641,-27.30842 -0.86371,-5.5887 -3.28971,-15.58485 -5.38547,-22.22778 -2.08307,-6.64293 -6.38891,-16.93123 -9.57701,-22.86287 -3.17539,-5.93164 -8.0782,-14.22578 -10.89796,-18.4173 -2.81975,-4.19153 -8.58628,-11.9141 -12.8032,-17.14715 -4.22964,-5.24577 -13.98446,-15.85159 -21.69432,-23.57416 -7.70987,-7.72257 -23.155,-21.44028 -34.33241,-30.48381 -11.1774,-9.04354 -24.57757,-19.878 -29.75982,-24.05683 -5.19495,-4.19152 -19.77638,-16.8296 -32.38906,-28.0705 -12.62538,-11.25361 -29.82334,-27.53706 -38.23179,-36.19954 -8.39575,-8.66249 -18.92538,-20.32255 -23.39634,-25.91125 -4.47096,-5.5887 -11.88869,-15.9913 -16.48666,-23.1169 -4.58528,-7.11289 -10.07236,-15.68646 -12.19352,-19.05239 -2.78165,-4.43285 -4.52177,-5.98244 -6.3508,-5.70301 -1.37178,0.21593 -8.21794,3.56915 -15.20381,7.44313 -6.98587,3.87399 -19.48424,11.9776 -27.77838,18.02356 -8.28144,6.03326 -29.42959,22.91367 -46.99588,37.5078 -17.55361,14.59413 -34.77696,28.43886 -38.2699,30.77595 -3.69616,2.46412 -9.27217,4.78851 -13.33668,5.55061 -4.72498,0.8764 -8.31953,0.8891 -11.11389,0.0254 -2.27358,-0.71129 -3.98829,-1.79092 -3.81048,-2.4006 0.17783,-0.62238 4.31855,-4.38205 9.20866,-8.37035 4.89011,-3.9756 15.03868,-12.90482 22.54533,-19.82718 7.50663,-6.93508 13.65421,-13.17156 13.65421,-13.87014 0,-0.69859 -4.71229,-2.4006 -10.47882,-3.79778 -5.76652,-1.38447 -11.62195,-2.87056 -13.01913,-3.28971 -1.81632,-0.54617 -6.16027,1.67661 -15.24191,7.82418 -6.98587,4.71229 -18.41731,11.58385 -25.40318,15.26731 -6.98588,3.67076 -16.27074,7.86229 -20.64009,9.31027 -4.36935,1.44798 -9.93263,2.62922 -12.38405,2.62922 -2.45141,0 -5.58869,-0.57157 -6.98587,-1.27015 -1.39718,-0.69858 -2.55303,-1.70202 -2.55303,-2.22277 -0.0127,-0.52077 2.98488,-1.76553 6.66835,-2.76896 3.67075,-1.00342 11.82517,-4.34395 18.11246,-7.43043 6.28728,-3.09918 13.99715,-7.37962 17.14715,-9.51349 3.14999,-2.13387 9.31026,-6.79535 13.69231,-10.35179 4.38206,-3.54375 7.81148,-6.90968 7.62096,-7.46854 -0.19052,-0.55888 -4.63608,-2.89597 -9.88184,-5.18225 -5.23306,-2.29899 -15.53405,-7.11289 -22.86287,-10.70744 -7.32882,-3.60726 -13.90823,-6.54132 -14.60683,-6.52862 -0.69858,0.0127 -5.55059,4.15342 -10.79634,9.20866 -5.23305,5.04253 -15.52135,14.20038 -22.86286,20.33524 -7.32882,6.13487 -18.76026,14.91167 -25.403193,19.52235 -6.630227,4.59797 -14.352797,9.48809 -17.147148,10.84716 -4.521765,2.22277 -5.563295,2.29899 -13.705015,-0.91452 L 80.085247,474.8159 c 6.922372,-5.5506 17.71872,-14.37821 24.006013,-19.62396 6.28728,-5.24576 17.29956,-15.28002 24.47596,-22.304 7.17641,-7.02398 13.05724,-13.33666 13.05724,-14.03526 0.0127,-0.69858 -6.99857,-5.06793 -15.58485,-9.70401 -8.57358,-4.63609 -24.45057,-13.71772 -35.285027,-20.18283 -10.821755,-6.46511 -23.612258,-14.3909 -28.413459,-17.61711 -8.21793,-5.51249 -8.662486,-6.05865 -7.874987,-9.6532 0.457257,-2.09577 1.092337,-3.9502 1.409877,-4.12803 0.330242,-0.17781 7.011278,3.1373 14.873564,7.36693 7.862284,4.22963 28.578579,14.74655 46.043272,23.37093 17.46469,8.63708 32.89712,16.0421 34.29429,16.46126 2.09577,0.63508 3.9883,-1.28286 10.79635,-10.98688 4.54717,-6.4651 13.89554,-20.04311 33.32898,-48.59628 l -39.20982,1.00342 c -21.5673,0.55887 -51.78438,1.52419 -67.153307,2.14657 -15.368923,0.62237 -28.362651,0.7494 -28.858013,0.26673 -0.508064,-0.48266 -0.368346,-3.02298 0.317539,-5.63951 0.673185,-2.61652 2.235481,-5.29655 3.454833,-5.94434 1.219353,-0.64778 28.807205,-3.55644 61.285178,-6.46511 32.47797,-2.90867 60.05312,-5.66491 61.24707,-6.12217 1.82903,-0.69858 0.63508,-2.68003 -6.98587,-11.64735 -5.04253,-5.93165 -11.16471,-13.57801 -18.06166,-23.12961 l -6.3508,0.80021 c -3.49293,0.43185 -12.63809,1.13044 -20.32255,1.54959 -9.98344,0.54617 -17.23605,0.20323 -25.40317,-1.21935 -6.2873,-1.07963 -14.149583,-3.14999 -17.464696,-4.58528 -3.365925,-1.46068 -5.842734,-3.31511 -5.601404,-4.20423 0.292137,-1.06692 2.883261,-1.52419 7.938496,-1.40987 4.128015,0.1016 14.365504,0.35564 22.748554,0.55887 9.39917,0.22862 19.02698,-0.33024 25.11104,-1.46069 5.42358,-1.00342 9.85644,-2.10845 9.84373,-2.4514 -0.0127,-0.34294 -2.09576,-3.49294 -4.62337,-6.98587 -2.52762,-3.49294 -9.66591,-13.92096 -15.877,-23.18041 -6.19837,-9.25946 -11.27901,-17.5409 -11.29171,-18.41731 0,-0.87641 0.85101,-2.87055 1.90524,-4.44556 1.05423,-1.57499 2.62923,-2.83245 3.50564,-2.80705 0.87641,0.0254 3.55645,2.74355 5.96975,6.03326 2.4133,3.28971 12.10462,15.69917 21.5546,27.57515 9.44997,11.87599 23.1931,27.61327 30.54732,34.96749 7.35422,7.35422 16.80421,15.9913 20.99574,19.1794 4.19152,3.20079 9.6278,6.87156 12.06651,8.16712 2.83245,1.48609 6.98587,2.31169 11.43142,2.27359 3.83589,-0.0381 17.70603,-0.86371 30.81407,-1.84174 13.09534,-0.97802 23.82818,-2.07036 23.82818,-2.4133 0,-0.34293 -6.18567,-7.78607 -13.74311,-16.51206 -12.53647,-14.47982 -14.51793,-16.23263 -22.55804,-19.86529 -4.85201,-2.18468 -17.68061,-6.82076 -28.50237,-10.2883 -10.82176,-3.46752 -21.54189,-7.2526 -23.81548,-8.39574 -2.27358,-1.15585 -5.29656,-3.67077 -6.70644,-5.5887 -1.42257,-1.91795 -2.56572,-4.20423 -2.54031,-5.08064 0.0253,-1.11774 6.31268,0.0381 21.31327,3.92479 11.69816,3.02298 23.12959,5.88083 25.40317,6.3508 4.05182,0.8256 3.9502,0.62237 -5.71571,-10.80906 -5.41087,-6.4016 -16.728,-19.40803 -25.13645,-28.89612 -8.40845,-9.48809 -19.77638,-22.67234 -25.27617,-29.31527 -5.49978,-6.64293 -10.61852,-13.34937 -11.38062,-14.92438 -1.19396,-2.4641 -0.86371,-3.40402 2.4133,-6.69373 2.09576,-2.10846 4.95362,-3.81048 6.35079,-3.77237 1.575,0.0508 16.21994,13.67961 74.60915,71.75129 l -0.85101,-6.3508 c -0.45725,-3.49293 -2.24817,-14.3528 -3.97559,-24.13303 -1.72741,-9.78022 -2.98487,-17.89654 -2.80706,-18.03625 0.19053,-0.13972 1.75283,0.43185 3.46754,1.27015 1.71472,0.83831 4.28044,3.23892 5.71572,5.33468 1.43528,2.09576 4.26774,10.94877 6.29999,19.68746 2.03226,8.72599 4.95361,19.58585 6.47781,24.13303 1.52419,4.53446 4.06451,10.82176 5.62681,13.97175 1.6258,3.2643 9.48809,12.40946 18.29029,21.28787 8.48466,8.56087 15.72457,15.55945 16.06751,15.54674 0.34294,0 0.63508,-21.80864 0.63508,-96.88774 l -3.81047,-1.6385 c -2.09578,-0.91452 -11.52036,-4.52177 -20.95763,-8.02741 -9.43729,-3.50564 -31.72858,-11.60926 -49.53622,-18.01086 -17.80762,-6.3889 -33.96405,-12.14272 -35.88199,-12.7524 -1.91793,-0.62237 -3.51834,-1.56229 -3.54374,-2.08305 -0.0255,-0.52077 1.48609,-2.52763 3.35322,-4.44556 q 3.39133,-3.49294 7.35422,-3.50565 c 2.17198,0 17.23606,4.00101 33.4814,8.89112 16.24534,4.90281 30.3949,8.90381 31.43643,8.90381 1.5877,0 1.77823,-1.46068 1.13045,-8.57357 -0.41916,-4.71229 -1.80363,-12.57457 -3.06109,-17.46469 -1.27015,-4.89011 -4.61068,-14.03525 -7.43042,-20.32254 -4.59799,-10.23749 -4.92823,-11.63466 -3.1881,-13.33667 1.74011,-1.702006 2.34978,-1.422576 5.71571,2.54032 2.07036,2.4387 6.84616,10.73284 10.61853,18.4173 5.09333,10.3518 7.46853,17.09635 9.19595,26.03827 1.28286,6.64293 3.2262,13.48909 4.33125,15.2419 1.27015,2.03226 4.47096,3.9756 8.853,5.38548 3.77237,1.20665 7.86228,2.21008 9.08164,2.22278 1.95605,0.0127 2.29899,-1.72742 2.81975,-14.27659 0.33024,-7.86229 0.88912,-29.72172 1.25746,-48.58359 0.64778,-33.684617 0.71129,-34.332399 3.53104,-36.605985 1.575,-1.270154 4.30584,-2.603824 6.04597,-2.959464 1.75281,-0.368344 3.2516,-0.469957 3.3278,-0.228625 0.0889,0.228625 0.85101,22.989873 1.70202,50.590434 0.86371,27.60056 1.93064,52.08922 2.3879,54.43902 0.7748,3.93749 1.44798,4.45825 8.45926,6.51592 4.19152,1.24475 18.18868,5.44898 31.1189,9.37377 12.93022,3.92479 23.9298,7.12559 24.45057,7.13829 0.52076,0.0127 -0.26673,-3.27701 -1.76552,-7.29072 -1.49879,-4.01369 -8.98003,-21.88484 -16.63909,-39.69246 -7.64636,-17.80764 -19.00159,-44.25235 -25.22536,-58.744859 -6.21108,-14.492522 -11.30442,-27.219513 -11.30442,-28.261044 0,-1.11774 2.12117,-2.565721 5.09334,-3.492937 4.31854,-1.346369 5.38547,-1.295563 6.96047,0.317539 1.02883,1.041531 8.68788,14.759252 17.02014,30.483822 8.34493,15.711859 15.63565,28.680189 16.21992,28.794499 0.58428,0.12702 5.51249,-8.73869 10.93607,-19.687466 5.42358,-10.948768 10.74555,-22.46911 11.81249,-25.619104 1.06693,-3.149994 2.4895,-11.57115 3.14999,-18.734848 0.66048,-7.163697 1.49879,-13.590702 1.84174,-14.28929 0.34294,-0.698588 2.07036,-1.270159 6.98587,-1.270159 l -0.38105,18.099768 c -0.31754,15.635654 -0.82561,19.395335 -3.68347,27.625964 -1.82903,5.23305 -6.4651,17.528195 -10.32639,27.308415 -3.84858,9.78022 -7.40502,19.77638 -7.90039,22.22778 -0.8129,3.9629 0.30484,6.71915 10.3772,25.70803 6.19838,11.69817 11.57116,21.27516 11.9141,21.28787 0.34294,0.0127 4.0264,-7.83689 8.17982,-17.45199 4.14072,-9.61511 13.18425,-29.77253 20.08122,-44.78581 6.89696,-15.02599 16.00401,-34.738852 20.24633,-43.820489 4.24233,-9.081637 10.84716,-22.951779 14.69575,-30.814063 z m 83.0557,27.156006 c -0.49536,-0.609676 -3.2262,3.391326 -6.08406,8.891107 -2.85786,5.512497 -7.26531,15.72457 -9.79292,22.710442 -2.52763,6.98588 -5.75382,17.5536 -7.151,23.49795 -1.39718,5.93164 -2.55302,13.65421 -2.56573,17.14714 -0.0254,4.30584 1.37178,9.81833 4.30584,17.14715 2.38791,5.93165 5.4871,14.79736 6.89697,19.68747 1.42258,4.89011 2.90866,10.46612 3.30242,12.38405 l 0.73669,3.49294 c 9.34837,-8.49736 19.9288,-16.79151 29.5312,-23.9044 9.6024,-7.11289 17.46468,-13.22235 17.46468,-13.5653 0,-0.34293 -3.93749,-10.21207 -8.73869,-21.91024 -4.8139,-11.69817 -12.85401,-30.99189 -17.88384,-42.867863 -5.01713,-11.875992 -9.52619,-22.088075 -10.02156,-22.710446 z m -77.4289,1.511485 c -0.48266,-0.482663 -8.56088,18.671338 -17.96005,42.550334 -9.41188,23.87898 -17.33767,44.56988 -17.61711,45.96706 -0.38104,1.82903 3.40403,7.01128 13.43829,18.4173 7.67176,8.726 15.47054,17.59171 17.29957,19.68747 l 3.34051,3.81048 c -0.50806,-41.83905 -0.35564,-54.00717 -0.0127,-54.01987 0.34294,-0.0255 1.65121,0.97802 2.90867,2.22278 1.56229,1.56229 2.61652,5.56329 3.42942,13.05723 0.63509,5.93165 1.75283,19.07779 2.47681,29.21366 1.10505,15.40703 1.84174,19.45884 4.48367,24.7681 1.74012,3.49294 8.16712,12.26974 14.30199,19.50966 7.45583,8.8149 11.40604,12.59997 11.9395,11.43142 0.43185,-0.95262 2.03225,-7.151 3.54374,-13.79393 1.51149,-6.64293 3.06109,-15.2165 3.45483,-19.05239 0.39376,-3.83587 0.0635,-11.55844 -0.72398,-17.14714 -0.7875,-5.5887 -2.50221,-14.45441 -3.81048,-19.68747 -1.30826,-5.24575 -5.37277,-17.80762 -9.03083,-27.94349 -3.65806,-10.13588 -12.04111,-31.8429 -18.62054,-48.26605 C 484.65637,86.794978 478.88984,72.975649 478.39448,72.492986 Z M 438.37174,174.34705 c -0.43186,0 -2.90867,6.3762 -5.49979,14.18767 -3.56915,10.70745 -4.66149,15.99131 -4.48367,21.5927 0.12702,4.06451 5.72842,31.27133 12.46027,60.43418 6.71914,29.16286 12.43486,53.16887 12.70159,53.34668 0.25403,0.17783 4.90281,-2.74354 10.3137,-6.49051 5.41087,-3.73427 16.70259,-11.10119 25.08563,-16.37235 8.38305,-5.25846 15.95321,-10.33909 16.82961,-11.29172 0.86371,-0.95262 1.96875,-4.87741 2.43871,-8.71329 0.73669,-6.07136 0.41916,-7.73527 -2.4006,-12.70159 -1.77823,-3.14999 -11.38062,-17.71871 -21.33868,-32.38905 -9.94534,-14.67035 -20.70359,-30.10277 -23.90439,-34.29431 -3.2008,-4.19152 -9.33567,-12.0538 -13.61611,-17.46468 -4.29314,-5.41088 -8.15442,-9.84373 -8.58627,-9.84373 z m 161.67856,3.81048 c -0.71129,0 -11.21551,9.85643 -23.33283,21.91024 -19.43344,19.31912 -22.58343,23.02799 -26.64794,31.43644 -2.52761,5.23305 -5.66491,13.80662 -6.96046,19.05239 -1.29557,5.23305 -2.73085,11.38062 -3.17541,13.65421 -0.44456,2.27358 -0.38105,4.14072 0.13972,4.14072 0.52077,0.0127 8.67519,-4.86472 18.09977,-10.84716 9.42458,-5.98246 25.92394,-16.14373 36.66949,-22.57073 l 19.50965,-11.68547 c -1.32096,-7.87498 -4.24233,-18.02356 -7.35422,-27.62596 -3.09919,-9.6024 -6.22379,-17.46468 -6.94777,-17.46468 z m -276.58986,22.85015 c -1.19395,0.0127 -1.46069,1.63851 -0.99073,6.04596 0.35565,3.31512 0.96533,12.32055 1.35907,20.00501 0.39375,7.68446 2.04496,28.83261 3.64536,46.99589 2.84516,32.03341 3.06108,33.30357 7.26531,42.38521 2.3879,5.14414 5.04253,9.85643 5.91895,10.47882 1.15583,0.8129 3.49293,-2.88327 8.70059,-13.80664 3.92478,-8.20523 13.06993,-28.21023 20.32254,-44.45556 7.26531,-16.24534 13.20965,-31.24593 13.20965,-33.34169 0,-2.33709 -1.34637,-5.34737 -3.49293,-7.79878 -2.08306,-2.38789 -9.13245,-6.69373 -17.46469,-10.69473 -7.68446,-3.68346 -19.11589,-8.7514 -25.40319,-11.26632 -6.28728,-2.50221 -12.16812,-4.55986 -13.06993,-4.54717 z m 444.6065,39.60357 c -1.21935,0.11432 -4.50906,0.43185 -7.30341,0.69858 -2.79435,0.26674 -12.51107,1.61311 -21.5927,2.99758 -9.08164,1.38447 -19.36994,3.34052 -22.86286,4.35664 -5.85544,1.70202 -6.85887,2.60384 -12.87942,11.71088 -3.59455,5.42358 -9.74212,15.153 -13.65422,21.6181 -3.92479,6.46511 -6.55401,11.74897 -5.85543,11.74897 0.6986,0 8.26874,-1.71471 16.82962,-3.81047 8.56087,-2.09576 17.13444,-3.81048 19.05237,-3.81048 3.0738,0 3.34053,0.30484 2.22279,2.54032 -0.69858,1.39717 -3.41673,3.60725 -6.03326,4.90282 -2.61653,1.29556 -10.19937,3.88668 -16.82961,5.75381 -6.64293,1.86714 -14.92436,4.7631 -18.4173,6.42701 -6.04596,2.87056 -7.01128,4.08992 -20.19553,25.66992 -7.62096,12.46025 -14.18768,23.48524 -14.60683,24.48867 -0.62238,1.49878 0.17781,1.68931 4.31853,0.99072 2.79436,-0.46996 15.9151,-1.575 29.15016,-2.47681 17.69331,-1.18125 24.67919,-2.12117 26.33039,-3.51834 1.23206,-1.04153 7.87499,-11.34252 14.75926,-22.86286 6.87156,-11.52035 20.89411,-35.67878 31.1443,-53.66423 10.26288,-17.98545 18.64594,-32.99873 18.64594,-33.34168 0,-0.34294 -1.00343,-0.53347 -2.22279,-0.41915 z m -148.54511,1.05423 c -0.55886,-0.0127 -3.02298,1.35907 -5.46168,3.03568 -2.43871,1.67661 -15.02598,10.3518 -27.9435,19.29372 -12.91752,8.92922 -27.79108,19.48424 -33.02414,23.43444 -5.24575,3.95019 -11.38062,9.28486 -13.65421,11.83787 -4.11532,4.62339 -4.12801,4.6742 -3.41672,15.11491 0.39374,5.76651 1.56229,19.62396 2.60382,30.80135 1.02882,11.1774 2.74354,29.18826 3.81047,40.01001 1.05424,10.82176 2.76896,25.69532 3.79778,33.02414 1.02883,7.32882 2.13387,13.62881 2.46411,13.97176 0.31754,0.34294 0.76209,0.34294 0.97803,0 0.22862,-0.34295 6.64293,-9.5008 14.26388,-20.32256 7.62095,-10.82175 20.39876,-28.55317 28.40076,-39.37493 8.002,-10.82176 19.49694,-26.54633 25.5302,-34.92937 6.04595,-8.38305 11.66006,-16.52478 12.47296,-18.09977 0.8256,-1.575 1.49879,-6.14757 1.49879,-10.16128 0,-4.0137 -1.16855,-14.4544 -2.57842,-23.1804 -1.42258,-8.7387 -3.9756,-22.304 -5.66491,-30.16628 -1.68931,-7.86229 -3.51834,-14.28929 -4.07722,-14.28929 z m -214.17423,16.7407 c -0.17783,-0.21593 -1.5369,2.64193 -2.99758,6.3508 -1.47338,3.72156 -5.23305,13.33666 -8.35764,21.36407 -3.13729,8.0274 -9.31027,24.89512 -13.71772,37.4697 -4.42016,12.57457 -8.06551,25.09834 -8.10362,27.81648 -0.0763,4.80121 0.69859,5.71572 23.42174,27.74028 12.91752,12.52376 24.7935,23.72657 26.3939,24.88242 1.5877,1.16854 3.15,1.82903 3.46754,1.48608 0.31753,-0.34294 0.0127,-3.78508 -0.68589,-7.62095 -0.71129,-3.83588 -3.59455,-23.84089 -6.4143,-44.45558 -2.81976,-20.61468 -6.82076,-50.3364 -8.90382,-66.04827 -2.07036,-15.72457 -3.92479,-28.75641 -4.10261,-28.98503 z m -147.88463,85.02445 c -3.31512,0.0889 -9.75482,0.68589 -14.28929,1.32097 -4.54717,0.63508 -11.68547,2.78164 -15.87699,4.75039 -4.19152,1.96875 -10.44071,6.09676 -13.88284,9.15785 -3.42943,3.06109 -11.72357,12.32055 -18.41731,20.57658 -6.68104,8.25604 -15.43244,19.11589 -19.43344,24.13302 -3.98829,5.01713 -6.84616,9.48809 -6.35079,9.93265 0.50807,0.43185 8.06551,3.65805 16.80421,7.1637 8.72599,3.50563 21.5927,8.20523 28.57858,10.428 6.98588,2.22278 17.84573,5.13145 24.13302,6.45241 6.28729,1.33366 15.80078,2.85785 21.14815,3.39133 l 9.72942,0.97802 c 19.91609,-19.68747 25.69532,-25.69532 25.69532,-26.03827 0,-0.34294 -5.86813,-2.48951 -13.04453,-4.75039 -7.17641,-2.26088 -16.76611,-4.67419 -21.30057,-5.36007 -6.00786,-0.90181 -11.54575,-0.7621 -20.32255,0.48266 -6.65563,0.93991 -12.63809,1.23206 -13.33667,0.63507 -0.69859,-0.59697 -0.8383,-1.95604 -0.31755,-3.02298 0.52077,-1.07963 3.9502,-2.79434 7.62097,-3.82317 3.67075,-1.02882 10.37719,-2.3752 14.92436,-3.01028 4.7758,-0.66048 12.00301,-0.68589 17.14715,-0.0508 4.89011,0.60968 13.74313,2.01955 19.68747,3.13729 5.93165,1.11774 13.99716,2.12116 17.90924,2.22277 3.9121,0.11432 7.9131,-0.41914 8.89112,-1.18124 0.97802,-0.76209 7.35422,-5.76653 14.16227,-11.11389 6.80805,-5.34737 12.35865,-10.44071 12.33325,-11.31712 -0.0381,-0.87641 -4.7504,-6.3635 -10.47882,-12.19353 -5.74111,-5.83003 -12.99372,-11.90139 -16.14371,-13.50179 -3.15,-1.6004 -10.00886,-3.81047 -15.24192,-4.92821 -5.24576,-1.11774 -15.10219,-2.61653 -21.91024,-3.32782 -6.80805,-0.71129 -15.1022,-1.21935 -18.41731,-1.14315 z m 329.70792,351.26252 c -0.11432,-1.63851 0.30483,-3.40404 0.93991,-3.95019 0.64778,-0.54617 2.08306,2.84515 3.28971,7.73526 1.34637,5.52519 2.15927,14.26389 2.22278,23.9425 0.0763,11.13929 -0.58428,18.06166 -2.43871,25.72072 -1.38447,5.76653 -4.12801,14.04797 -6.09676,18.41731 -1.96875,4.36935 -5.88084,11.36792 -8.70059,15.55945 -2.81975,4.19153 -8.87841,11.05039 -13.45098,15.24191 -4.57258,4.19152 -11.64737,9.62781 -15.72458,12.06651 -4.08991,2.43871 -11.72357,5.95705 -16.96932,7.79878 -5.24576,1.84173 -15.54675,4.35664 -22.87557,5.57599 -10.26288,1.71472 -17.42658,2.05767 -31.1189,1.5115 -10.09776,-0.40645 -23.54875,-1.87984 -31.1189,-3.40403 -7.32882,-1.47338 -17.90924,-3.03568 -23.49794,-3.46753 -6.14757,-0.46997 -13.41288,-0.17782 -18.41731,0.7748 -4.53446,0.851 -12.96832,3.79777 -18.73484,6.54132 -5.76653,2.74354 -12.7524,7.13829 -20.56389,14.51791 l 0.7621,13.33667 c 0.58428,10.21209 0.27944,15.2038 -1.30827,21.27517 -1.14314,4.36934 -3.49292,10.79636 -5.24575,14.28929 -1.74011,3.49294 -6.55402,9.91994 -10.68204,14.28929 -4.12802,4.36935 -7.81147,7.64635 -8.19252,7.30342 -0.38106,-0.34294 0.0508,-3.78508 0.96532,-7.62096 0.90181,-3.83588 3.2135,-10.69474 5.13144,-15.24191 1.90524,-4.54717 3.78508,-11.68546 4.16612,-15.87699 0.38105,-4.19153 0.33025,-10.33909 -0.91452,-19.68747 l -11.43142,10.79636 c -9.13245,8.62437 -13.79393,11.92679 -23.18041,16.41046 -6.46511,3.07378 -14.74654,6.22377 -18.41731,6.98587 -3.67076,0.74939 -10.52962,1.32097 -15.2419,1.24476 -4.71229,-0.0635 -9.99616,-0.55888 -14.92438,-2.05766 l 3.1754,-1.29556 c 1.75282,-0.71129 6.89697,-2.85786 11.43143,-4.7758 4.53447,-1.90524 11.97761,-5.34738 16.51208,-7.63366 4.53446,-2.28629 11.68546,-6.68104 15.87698,-9.76753 4.19153,-3.09919 13.90824,-12.89211 21.5927,-21.79593 7.68448,-8.89111 17.40119,-18.87456 21.59271,-22.20238 4.19153,-3.31511 9.90725,-7.39233 12.70159,-9.06893 4.53448,-2.71814 4.80121,-3.15 2.54032,-3.98831 -1.39717,-0.52076 -10.4026,-0.97802 -20.005,-1.02882 -11.38063,-0.0635 -20.89412,0.62237 -27.30843,1.94334 -5.41087,1.11774 -15.26731,3.9756 -21.91024,6.3635 -6.64293,2.3879 -14.06066,5.94434 -16.51207,7.91309 -2.45141,1.96875 -7.30342,7.22721 -10.79635,11.69816 -3.49294,4.45827 -9.78023,11.78708 -13.97175,16.27074 -4.19153,4.48367 -10.47882,10.00886 -13.97175,12.28245 -3.49294,2.27358 -9.78022,5.29655 -13.97176,6.70644 -4.19152,1.42257 -11.05038,2.99757 -15.2419,3.50563 -4.19152,0.50806 -8.48467,0.48266 -9.5262,-0.0761 -1.38447,-0.71129 0.50807,-2.23548 6.98588,-5.6014 4.89011,-2.54032 11.1774,-6.19838 13.97175,-8.11633 2.79435,-1.93064 8.16712,-6.4905 11.93949,-10.14856 3.75967,-3.64536 8.7514,-9.48809 11.0758,-12.98103 2.31168,-3.49294 4.08991,-6.47781 3.93748,-6.63024 -0.15241,-0.16512 -6.56672,1.15585 -14.25118,2.92137 -7.68446,1.77823 -19.97961,3.54375 -27.30842,3.92479 -9.39918,0.49537 -16.80421,0.1016 -25.08564,-1.34636 -6.46512,-1.11774 -14.46712,-2.94677 -17.78224,-4.06451 -3.31511,-1.10504 -9.46268,-3.70887 -13.65421,-5.79193 -4.19152,-2.07036 -10.03424,-5.5887 -12.98101,-7.82418 -2.94677,-2.22278 -5.36008,-4.34394 -5.36008,-4.68689 0,-0.34294 3.83589,0.35564 8.53547,1.57501 4.69959,1.21935 13.97174,3.12458 20.60198,4.24232 8.86571,1.49879 17.45199,1.87984 32.38906,1.47339 16.67719,-0.45726 22.48182,-1.14314 32.38905,-3.82318 6.64293,-1.80363 17.78223,-5.5506 24.76811,-8.31955 6.98588,-2.78164 20.70359,-8.28144 30.48381,-12.21892 9.78024,-3.9375 21.5038,-8.25604 26.03827,-9.57701 4.53447,-1.33366 13.40018,-3.31511 19.68746,-4.39474 6.74455,-1.16856 18.97618,-1.96875 29.84875,-1.98146 10.13587,0 28.13403,1.10505 40.01001,2.46412 11.87599,1.35907 25.31427,3.08649 29.84875,3.83587 4.53446,0.7494 15.68646,1.72742 24.7681,2.17197 12.68888,0.60968 19.59855,0.29215 29.84873,-1.39716 7.32882,-1.20666 18.48082,-3.9502 24.7681,-6.08407 6.2873,-2.14657 14.86087,-5.60141 19.05239,-7.69717 4.19153,-2.08305 10.77095,-5.81732 14.60683,-8.28143 3.83588,-2.47681 9.76753,-7.1129 13.15885,-10.31369 3.39133,-3.20081 8.05282,-8.38306 10.3645,-11.53305 2.31169,-3.14999 5.91895,-9.14514 8.01471,-13.33667 2.08305,-4.19153 4.99173,-12.33325 6.4524,-18.09976 1.46068,-5.76653 2.55302,-11.81249 2.43872,-13.43829 z"/>
</svg>
EOF_SINERGIA_ARCMENU_WHITE_SVG
chmod 0644 /usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f /usr/share/icons/hicolor 2>/dev/null || true

# --- Configurar XFCE: panel inferior y tema de iconos Papirus-Dark ---
mkdir -p /etc/xdg/xfce4/xfconf/xfce-perchannel-xml
cat >| /etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml <<'EOF_XFCE_XDG_XSETTINGS'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="IconThemeName" type="string" value="Papirus-Dark"/>
  </property>
</channel>
EOF_XFCE_XDG_XSETTINGS

for xfce_cfg_dir in /etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml /home/*/.config/xfce4/xfconf/xfce-perchannel-xml; do
  parent_dir="$(dirname "$xfce_cfg_dir")"
  if [ "$xfce_cfg_dir" = "/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml" ] || [ -d "$parent_dir" ]; then
    mkdir -p "$xfce_cfg_dir"

    if [ -f "$xfce_cfg_dir/xsettings.xml" ]; then
      python3 - "$xfce_cfg_dir/xsettings.xml" <<'PY_XSET'
import sys, xml.etree.ElementTree as ET
path = sys.argv[1]
try:
    tree = ET.parse(path)
    root = tree.getroot()
    found = False
    for prop in root.iter("property"):
        if prop.attrib.get("name") == "IconThemeName":
            prop.set("value", "Papirus-Dark")
            found = True
    if not found:
        net = None
        for prop in root.iter("property"):
            if prop.attrib.get("name") == "Net":
                net = prop
                break
        if net is None:
            net = ET.SubElement(root, "property", {"name": "Net", "type": "empty"})
        ET.SubElement(net, "property", {"name": "IconThemeName", "type": "string", "value": "Papirus-Dark"})
    tree.write(path, encoding="utf-8", xml_declaration=True)
except Exception:
    pass
PY_XSET
    else
      cat >| "$xfce_cfg_dir/xsettings.xml" <<'EOF_XFCE_XSETTINGS'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="IconThemeName" type="string" value="Papirus-Dark"/>
  </property>
</channel>
EOF_XFCE_XSETTINGS
    fi

    if [ -f "$xfce_cfg_dir/xfce4-panel.xml" ]; then
      sed -i 's/p=8;x=0;y=0/p=8;x=0;y=0/g' "$xfce_cfg_dir/xfce4-panel.xml"
    else
      cat >| "$xfce_cfg_dir/xfce4-panel.xml" <<'EOF_XFCE_PANEL'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="configver" type="int" value="2"/>
  <property name="panels" type="array">
    <value type="int" value="1"/>
    <property name="panel-1" type="empty">
      <property name="position" type="string" value="p=8;x=0;y=0"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="size" type="uint" value="32"/>
      <property name="length" type="uint" value="100"/>
    </property>
  </property>
</channel>
EOF_XFCE_PANEL
    fi
  fi
done




# --- Forzar icono blanco de Sinergia en ArcMenu (esquema + base dconf del sistema) ---
for arc_schema_dir in /etc/skel/.local/share/gnome-shell/extensions/arcmenu@arcmenu.com/schemas /home/*/.local/share/gnome-shell/extensions/arcmenu@arcmenu.com/schemas; do
  if [ -f "$arc_schema_dir/org.gnome.shell.extensions.arcmenu.gschema.xml" ]; then
    sed -i "s|<default>'resource:///org/gnome/shell/extensions/arcmenu/icons/scalable/actions/icon-arcmenu-logo-symbolic.svg'</default>|<default>'/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg'</default>|g" "$arc_schema_dir/org.gnome.shell.extensions.arcmenu.gschema.xml"
    glib-compile-schemas "$arc_schema_dir" 2>/dev/null || true
  fi
done

mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
touch /etc/dconf/profile/user
grep -qxF "user-db:user" /etc/dconf/profile/user || sed -i '1i user-db:user' /etc/dconf/profile/user
grep -qxF "system-db:local" /etc/dconf/profile/user || echo "system-db:local" >> /etc/dconf/profile/user

cat >| /etc/dconf/db/local.d/99-sinergia-arcmenu <<'EOF_DCONF_ARC'
[org/gnome/shell/extensions/arcmenu]
menu-button-appearance='Icon'
menu-button-icon='/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg'
EOF_DCONF_ARC
command -v dconf >/dev/null 2>&1 && dconf update 2>/dev/null || true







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
Exec=/bin/bash -c 'gsettings set org.gnome.shell disable-user-extensions false; for ext in dash-to-dock@micxgx.gmail.com compiz-alike-magic-lamp-effect@hermes83.github.com compiz-windows-effect@hermes83.github.com arcmenu@arcmenu.com monitor@astraext.github.io burn-my-windows@schneegans.github.com CoverflowAltTab@palatis.blogspot.com desktop-cube@schneegans.github.com tiling-assistant@leleat-on-github; do gnome-extensions enable "$ext" 2>/dev/null || true; done; bmw_schema="$HOME/.local/share/gnome-shell/extensions/burn-my-windows@schneegans.github.com/schemas"; [ -d "$bmw_schema" ] && [ -f "$HOME/.config/burn-my-windows/profiles/sinergia.conf" ] && gsettings --schemadir "$bmw_schema" set org.gnome.shell.extensions.burn-my-windows active-profile "$HOME/.config/burn-my-windows/profiles/sinergia.conf" 2>/dev/null || true; favs=""; for app in org.gnome.Nautilus.desktop org.gnome.Terminal.desktop; do if [ -f "/usr/share/applications/$app" ] || [ -f "/usr/local/share/applications/$app" ]; then favs="${favs:+$favs, }\x27$app\x27"; fi; done; b_found=""; for b in firefox.desktop chromium.desktop librewolf.desktop zen.desktop brave-browser.desktop; do if [ -f "/usr/share/applications/$b" ] || [ -f "/usr/local/share/applications/$b" ]; then b_found="$b"; break; fi; done; [ -z "$b_found" ] && b_found=$(find /usr/share/applications /usr/local/share/applications -maxdepth 1 \( -iname "*chromium*" -o -iname "*firefox*" -o -iname "*librewolf*" -o -iname "*brave*" -o -iname "*zen*" \) -name "*.desktop" 2>/dev/null | head -n1 | xargs -r basename); [ -n "$b_found" ] && favs="${favs:+$favs, }\x27$b_found\x27"; [ -n "$favs" ] && gsettings set org.gnome.shell favorite-apps "[$favs]" 2>/dev/null || true; tid=$(gsettings get org.gnome.Terminal.ProfilesList default 2>/dev/null | tr -d "\x27"); [ -z "$tid" ] && tid="b1dcc9dd-5262-4d8d-a863-c897e6d979b9"; dconf write "/org/gnome/terminal/legacy/profiles:/:$tid/use-transparent-background" true 2>/dev/null || true; dconf write "/org/gnome/terminal/legacy/profiles:/:$tid/background-transparency-percent" 12 2>/dev/null || true; icon_t="Vortex-Dark"; [ -d "/usr/share/icons/Conflux" ] && icon_t="Conflux"; gsettings set org.gnome.desktop.interface icon-theme "$icon_t" 2>/dev/null || true; (for _ in $(seq 1 30); do if gnome-extensions list --enabled 2>/dev/null | grep -q "arcmenu@arcmenu.com"; then break; fi; sleep 1; done; if [ -f "/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg" ] && command -v dconf >/dev/null 2>&1; then dconf write /org/gnome/shell/extensions/arcmenu/menu-button-appearance "'Icon'" 2>/dev/null || true; dconf write /org/gnome/shell/extensions/arcmenu/menu-button-icon "'/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg'" 2>/dev/null || true; gnome-extensions disable arcmenu@arcmenu.com 2>/dev/null || true; sleep 1; gnome-extensions enable arcmenu@arcmenu.com 2>/dev/null || true; fi) >/dev/null 2>&1 &  then dconf write /org/gnome/shell/extensions/arcmenu/menu-button-appearance "'Icon'" 2>/dev/null || true; dconf write /org/gnome/shell/extensions/arcmenu/menu-button-icon "'/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg'" 2>/dev/null || true; gnome-extensions disable arcmenu@arcmenu.com 2>/dev/null || true; sleep 1; gnome-extensions enable arcmenu@arcmenu.com 2>/dev/null || true; fi;  (for _ in $(seq 1 25); do if gnome-extensions list --enabled 2>/dev/null | grep -q "arcmenu@arcmenu.com"; then break; fi; sleep 1; done; if [ -f "/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg" ]; then dconf write /org/gnome/shell/extensions/arcmenu/menu-button-appearance "'Icon'" 2>/dev/null || true; dconf write /org/gnome/shell/extensions/arcmenu/menu-button-icon "'/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg'" 2>/dev/null || true; gnome-extensions disable arcmenu@arcmenu.com 2>/dev/null || true; sleep 1; gnome-extensions enable arcmenu@arcmenu.com 2>/dev/null || true; fi) >/dev/null 2>&1 &  (for _ in $(seq 1 20); do if gnome-extensions list --enabled 2>/dev/null | grep -q "arcmenu@arcmenu.com"; then break; fi; sleep 1; done; for arc_root in "$HOME/.local/share/gnome-shell/extensions/arcmenu@arcmenu.com" "/etc/skel/.local/share/gnome-shell/extensions/arcmenu@arcmenu.com"; do if [ -d "$arc_root/schemas" ] && [ -f "/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg" ]; then gsettings --schemadir "$arc_root/schemas" set org.gnome.shell.extensions.arcmenu menu-button-appearance "Icon" 2>/dev/null || true; gsettings --schemadir "$arc_root/schemas" set org.gnome.shell.extensions.arcmenu menu-button-icon "/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu-symbolic.svg" 2>/dev/null || true; gnome-extensions disable arcmenu@arcmenu.com 2>/dev/null || true; sleep 1; gnome-extensions enable arcmenu@arcmenu.com 2>/dev/null || true; break; fi; done) >/dev/null 2>&1 &  (sleep 2; for arc_sc in "$HOME/.local/share/gnome-shell/extensions/arcmenu@arcmenu.com/schemas" "/etc/skel/.local/share/gnome-shell/extensions/arcmenu@arcmenu.com/schemas"; do if [ -d "$arc_sc" ] && [ -f "/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu.svg" ]; then gsettings --schemadir "$arc_sc" set org.gnome.shell.extensions.arcmenu menu-button-appearance "Icon" 2>/dev/null || true; gsettings --schemadir "$arc_sc" set org.gnome.shell.extensions.arcmenu menu-button-icon "/usr/share/icons/hicolor/scalable/apps/sinergia-arcmenu.svg" 2>/dev/null || true; break; fi; done) >/dev/null 2>&1 &  break; fi; done;  mkdir -p "$HOME/.config/autostart"; printf "Hidden=true\n" >> "$HOME/.config/autostart/sinergia-enable-extensions.desktop"'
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
# ==> Configuracion automatica de virtualizacion (libvirt / VirtualBox)
_virt_groups=()
if command -v virsh >/dev/null 2>&1 || command -v virt-manager >/dev/null 2>&1 || pacman -Qi libvirt >/dev/null 2>&1; then
    for _grp in libvirt kvm; do
        if getent group "$_grp" >/dev/null 2>&1; then
            _virt_groups+=("$_grp")
        fi
    done
    if systemctl list-unit-files libvirtd.service >/dev/null 2>&1; then
        systemctl enable libvirtd.service 2>/dev/null || true
        echo "==> Servicio libvirtd.service habilitado"
    fi
fi

if command -v VBoxManage >/dev/null 2>&1 || pacman -Qi virtualbox >/dev/null 2>&1; then
    if getent group vboxusers >/dev/null 2>&1; then
        _virt_groups+=("vboxusers")
    fi
    mkdir -p /etc/modules-load.d
    cat >| /etc/modules-load.d/virtualbox.conf <<'EOF_VBOX_MOD'
vboxdrv
vboxnetadp
vboxnetflt
EOF_VBOX_MOD
    chmod 0644 /etc/modules-load.d/virtualbox.conf
    echo "==> Módulos de VirtualBox configurados en /etc/modules-load.d/virtualbox.conf"
fi

if (( ${#_virt_groups[@]} > 0 )) && id "${USERNAME:-}" >/dev/null 2>&1; then
    _csv_groups="$(IFS=,; echo "${_virt_groups[*]}")"
    usermod -aG "${_csv_groups}" "${USERNAME}"
    echo "==> Usuario '${USERNAME}' agregado a grupos de virtualización: ${_csv_groups}"
fi

if [ -d /usr/share/backgrounds/sinergia ]; then
    for _bg in /usr/share/backgrounds/sinergia/sinergia*_fhd.{jpg,png}; do
        [ -f "$_bg" ] || continue
        _bname="$(basename "$_bg")"
        _ext="${_bname##*.}"
        _stem="${_bname%.*}"
        _wp_dir="/usr/share/wallpapers/Sinergia-${_stem}"
        mkdir -p "${_wp_dir}/contents/images" "${_wp_dir}/contents/config"
        ln -sf "/usr/share/backgrounds/sinergia/${_bname}" "${_wp_dir}/contents/images/${_bname}"
        ln -sf "/usr/share/backgrounds/sinergia/${_bname}" "${_wp_dir}/contents/images/1920x1080.${_ext}"
        cat >| "${_wp_dir}/contents/config/main.xml" <<EOF_WP_POST_CFG
<?xml version="1.0" encoding="UTF-8"?>
<kcfg xmlns="http://www.kde.org/standards/kcfg/1.0"
      xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
      xsi:schemaLocation="http://www.kde.org/standards/kcfg/1.0
      http://www.kde.org/standards/kcfg/1.0/kcfg.xsd" >
  <kcfgfile name=""/>
  <group name="General">
    <entry name="Image" type="String">
      <default>file:///usr/share/backgrounds/sinergia/${_bname}</default>
    </entry>
  </group>
</kcfg>
EOF_WP_POST_CFG
        cat >| "${_wp_dir}/metadata.json" <<EOF_WP_POST_ITEM
{
    "KPlugin": {
        "Authors": [
            {
                "Name": "Sinergia Comunidad Linuxera"
            }
        ],
        "Id": "Sinergia-${_stem}",
        "License": "GPL-3.0-or-later",
        "Name": "${_stem}"
    }
}
EOF_WP_POST_ITEM
    done

fi