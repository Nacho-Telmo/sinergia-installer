from PyQt6.QtCore import QProcess, Qt, QTimer
from PyQt6.QtWidgets import (
    QCheckBox,
    QGroupBox,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QListWidget,
    QListWidgetItem,
    QMessageBox,
    QPushButton,
    QTabWidget,
    QVBoxLayout,
    QWidget,
)
from sinergia_installer.models.install_config import InstallConfig


class SoftwarePage(QWidget):
    def __init__(self, config: InstallConfig) -> None:
        super().__init__()
        self.config = config
        self._pkg_index: list[tuple[str, str]] = []
        self._search_proc: QProcess | None = None
        self._custom_selected: list[str] = []
        self._search_timer = QTimer(self)
        self._search_timer.setSingleShot(True)
        self._search_timer.setInterval(250)
        self._search_timer.timeout.connect(self._apply_pkg_filter)

        self._build_ui()
        self._connect_size_signals()
        self.sync_from_config()

    def _i18n_suffix(self) -> str | None:
        loc = (self.config.locale or "es_AR.UTF-8").split(".")[0].strip()
        if not loc or loc.startswith("en_"):
            return None
        mapping = {
            "es_AR": "es-ar",
            "es_ES": "es-es",
            "es_MX": "es-mx",
            "es_CL": "es-cl",
            "pt_BR": "pt-br",
            "pt_PT": "pt-pt",
            "fr_FR": "fr",
            "de_DE": "de",
            "it_IT": "it",
        }
        if loc in mapping:
            return mapping[loc]
        if loc.startswith("es_"):
            return "es-es"
        return loc.split("_")[0].lower()

    def _libreoffice_lang_pkg(self) -> str | None:
        code = (self.config.locale or "es_AR.UTF-8").split(".")[0].strip()
        if not code or code.startswith("en_"):
            return None
        mapping = {
            "es_AR": "libreoffice-fresh-es",
            "es_ES": "libreoffice-fresh-es",
            "es_MX": "libreoffice-fresh-es",
            "es_CL": "libreoffice-fresh-es",
            "es_CO": "libreoffice-fresh-es",
            "es_UY": "libreoffice-fresh-es",
            "es_PE": "libreoffice-fresh-es",
            "pt_BR": "libreoffice-fresh-pt-br",
            "pt_PT": "libreoffice-fresh-pt",
            "fr_FR": "libreoffice-fresh-fr",
            "de_DE": "libreoffice-fresh-de",
            "it_IT": "libreoffice-fresh-it",
        }
        if code in mapping:
            return mapping[code]
        if code.startswith("es_"):
            return "libreoffice-fresh-es"
        return f"libreoffice-fresh-{code.split('_')[0].lower()}"

    def _firefox_pkgs_and_label(self) -> tuple[list[str], str]:
        suffix = self._i18n_suffix()
        if suffix:
            i18n_pkg = f"firefox-i18n-{suffix}"
            return ["firefox", i18n_pkg], f"Mozilla Firefox + idioma — firefox, {i18n_pkg} (repositorio extra)"
        return ["firefox"], "Mozilla Firefox — firefox (repositorio extra)"

    def _thunderbird_pkgs_and_label(self) -> tuple[list[str], str]:
        suffix = self._i18n_suffix()
        if suffix:
            i18n_pkg = f"thunderbird-i18n-{suffix}"
            return ["thunderbird", i18n_pkg], f"Mozilla Thunderbird + idioma — thunderbird, {i18n_pkg}"
        return ["thunderbird"], "Mozilla Thunderbird — thunderbird"

    def _pdf_pkg_and_label(self) -> tuple[str, str]:
        if self.config.desktop_env == "plasma":
            return "okular", "Lector de PDF: Okular (okular)"
        return "evince", "Lector de PDF: Evince (evince)"

    def _scanner_pkg_and_label(self) -> tuple[str, str]:
        if self.config.desktop_env == "plasma":
            return "skanpage", "Escáneres — SANE + Skanpage (sane, skanpage)"
        return "simple-scan", "Escáneres — SANE + Simple Scan (sane, simple-scan)"

    def _archive_mgr_and_label(self) -> tuple[str, str]:
        if self.config.desktop_env == "plasma":
            return "ark", "Gestor de archivos comprimidos: Ark + p7zip, unrar, unzip (ark)"
        return "file-roller", "Gestor de archivos comprimidos: File Roller + p7zip, unrar, unzip (file-roller)"

    def _transmission_pkg_and_label(self) -> tuple[str, str]:
        if self.config.desktop_env == "plasma":
            return "transmission-qt", "Transmission (Qt) — transmission-qt"
        return "transmission-gtk", "Transmission (GTK) — transmission-gtk"

    def _build_ui(self) -> None:
        layout = QVBoxLayout(self)
        layout.setSpacing(10)

        lbl_title = QLabel(
            "<b>Servicios, navegadores, ofimática, mensajería, multimedia y juegos (instalación Online)</b>"
        )
        lbl_title.setWordWrap(True)
        layout.addWidget(lbl_title)

        lbl_sub = QLabel(
            "Seleccioná los componentes opcionales que querés incluir. Los paquetes oficiales "
            "se instalan en la base y los de chaotic-aur en la etapa posterior."
        )
        lbl_sub.setWordWrap(True)
        layout.addWidget(lbl_sub)

        self.lbl_size_estimate = QLabel("")
        self.lbl_size_estimate.setWordWrap(True)
        layout.addWidget(self.lbl_size_estimate)

        self.tabs = QTabWidget()
        self.tabs.setUsesScrollButtons(True)
        self.tabs.setStyleSheet(
            "QTabBar::tab { padding: 5px 8px; font-size: 11px; }"
        )

        # Pestaña 1: Servicios y Hardware
        tab_hw = QWidget()
        hw_layout = QVBoxLayout(tab_hw)
        grp_hw = QGroupBox("Servicios, periféricos y seguridad")
        grp_hw_l = QVBoxLayout(grp_hw)
        self.chk_bluetooth = QCheckBox(
            "Bluetooth — Soporte y gestión inalámbrica (bluez, bluez-utils, blueman y applet)"
        )
        self.chk_printing = QCheckBox(
            "Impresión CUPS — Servidor CUPS, impresora PDF y descubrimiento en red"
        )
        self.chk_hplip = QCheckBox(
            "Impresoras HP — Controladores y utilidades HP (hplip, python-pyqt5)"
        )
        self.chk_scanner = QCheckBox("")
        self.chk_firewall = QCheckBox(
            "Firewall listo para usar — UFW + interfaz gráfica (ufw, gufw y servicio activo)"
        )
        grp_hw_l.addWidget(self.chk_bluetooth)
        grp_hw_l.addWidget(self.chk_printing)
        grp_hw_l.addWidget(self.chk_hplip)
        grp_hw_l.addWidget(self.chk_scanner)
        grp_hw_l.addWidget(self.chk_firewall)
        hw_layout.addWidget(grp_hw)
        grp_kernel = QGroupBox("Kernels del sistema (instalación Online)")
        grp_kernel_l = QVBoxLayout(grp_kernel)
        self.chk_kernel_std = QCheckBox("Linux estándar — linux, linux-headers (recomendado)")
        self.chk_kernel_lts = QCheckBox("Linux LTS (soporte extendido / estabilidad) — linux-lts, linux-lts-headers")
        self.chk_kernel_zen = QCheckBox("Linux Zen (escritorio / baja latencia / juegos) — linux-zen, linux-zen-headers")
        self.chk_kernel_hardened = QCheckBox("Linux Hardened (seguridad reforzada) — linux-hardened, linux-hardened-headers")
        grp_kernel_l.addWidget(self.chk_kernel_std)
        grp_kernel_l.addWidget(self.chk_kernel_lts)
        grp_kernel_l.addWidget(self.chk_kernel_zen)
        grp_kernel_l.addWidget(self.chk_kernel_hardened)
        hw_layout.addWidget(grp_kernel)

        hw_layout.addStretch()
        self.tabs.addTab(tab_hw, "Hardware")

        # Pestaña 2: Navegadores (todos opcionales)
        tab_br = QWidget()
        br_layout = QVBoxLayout(tab_br)
        grp_br = QGroupBox("Navegadores web opcionales")
        grp_br_l = QVBoxLayout(grp_br)
        self.chk_firefox = QCheckBox("")
        self.chk_chromium = QCheckBox("Chromium — chromium (repositorio extra)")
        self.chk_librewolf = QCheckBox("LibreWolf — librewolf (repositorio extra)")
        self.chk_zen = QCheckBox("Zen Browser — zen-browser-bin (post-instalación / chaotic-aur)")
        self.chk_brave = QCheckBox("Brave Browser — brave-bin (post-instalación / chaotic-aur)")
        self.chk_vivaldi = QCheckBox("Vivaldi — Navegador personalizable basado en Chromium (vivaldi, post-instalación / chaotic-aur)")
        grp_br_l.addWidget(self.chk_firefox)
        grp_br_l.addWidget(self.chk_chromium)
        grp_br_l.addWidget(self.chk_librewolf)
        grp_br_l.addWidget(self.chk_zen)
        grp_br_l.addWidget(self.chk_brave)
        grp_br_l.addWidget(self.chk_vivaldi)
        br_layout.addWidget(grp_br)
        br_layout.addStretch()
        self.tabs.addTab(tab_br, "Navegadores")

        # Pestaña 3: Ofimática y Correo
        tab_of = QWidget()
        of_layout = QVBoxLayout(tab_of)
        grp_of = QGroupBox("Suites ofimáticas, PDF y correo")
        grp_of_l = QVBoxLayout(grp_of)
        self.chk_onlyoffice = QCheckBox(
            "ONLYOFFICE Desktop Editors — onlyoffice-bin (post-instalación / chaotic-aur)"
        )
        lo_lang = self._libreoffice_lang_pkg()
        lo_desc = f"libreoffice-fresh, {lo_lang}" if lo_lang else "libreoffice-fresh"
        self.chk_libreoffice = QCheckBox(
            f"LibreOffice Fresh — {lo_desc}"
        )
        self.chk_pdf_viewer = QCheckBox("")
        self.chk_thunderbird = QCheckBox("")
        grp_of_l.addWidget(self.chk_onlyoffice)
        grp_of_l.addWidget(self.chk_libreoffice)
        grp_of_l.addWidget(self.chk_pdf_viewer)
        grp_of_l.addWidget(self.chk_thunderbird)
        of_layout.addWidget(grp_of)
        of_layout.addStretch()
        self.tabs.addTab(tab_of, "Ofimática")

        # Pestaña 4: Mensajería
        tab_msg = QWidget()
        msg_layout = QVBoxLayout(tab_msg)
        grp_msg = QGroupBox("Clientes de mensajería y comunicación")
        grp_msg_l = QVBoxLayout(grp_msg)
        self.chk_telegram = QCheckBox("Telegram Desktop — telegram-desktop (repositorio extra)")
        self.chk_discord = QCheckBox("Discord — discord (repositorio extra)")
        self.chk_zapzap = QCheckBox("ZapZap (WhatsApp) — zapzap (post-instalación)")
        self.chk_signal = QCheckBox("Signal Desktop — signal-desktop (repositorio extra)")
        self.chk_zoom = QCheckBox("Zoom — zoom (post-instalación)")
        for w in (
            self.chk_telegram,
            self.chk_discord,
            self.chk_zapzap,
            self.chk_signal,
            self.chk_zoom,
        ):
            grp_msg_l.addWidget(w)
        msg_layout.addWidget(grp_msg)
        msg_layout.addStretch()
        self.tabs.addTab(tab_msg, "Mensajería")

        # Pestaña 5: Multimedia
        tab_mm = QWidget()
        mm_layout = QVBoxLayout(tab_mm)

        grp_player = QGroupBox("Reproductores de audio y video")
        grp_player_l = QVBoxLayout(grp_player)
        self.chk_vlc = QCheckBox("VLC Media Player — vlc")
        self.chk_haruna = QCheckBox("Haruna Video Player — haruna")
        grp_player_l.addWidget(self.chk_vlc)
        grp_player_l.addWidget(self.chk_haruna)

        grp_torrent = QGroupBox("Clientes BitTorrent")
        grp_torrent_l = QVBoxLayout(grp_torrent)
        self.chk_qbittorrent = QCheckBox("qBittorrent — qbittorrent")
        self.chk_transmission = QCheckBox("")
        self.chk_fragments = QCheckBox("Fragments (cliente BitTorrent GNOME) — fragments")
        grp_torrent_l.addWidget(self.chk_qbittorrent)
        grp_torrent_l.addWidget(self.chk_transmission)
        grp_torrent_l.addWidget(self.chk_fragments)

        grp_audio_player = QGroupBox("Reproductores de audio")
        grp_audio_player_l = QVBoxLayout(grp_audio_player)
        self.chk_strawberry = QCheckBox("Strawberry — strawberry (repositorio extra)")
        self.chk_elisa = QCheckBox("Elisa — elisa (repositorio extra)")
        self.chk_amberol = QCheckBox("Amberol — amberol (repositorio extra, ideal para GNOME)")
        self.chk_audacious = QCheckBox("Audacious — audacious (repositorio extra, muy liviano)")
        for w in (
            self.chk_strawberry,
            self.chk_elisa,
            self.chk_amberol,
            self.chk_audacious,
        ):
            grp_audio_player_l.addWidget(w)

        grp_audio_edit = QGroupBox("Edición de audio")
        grp_audio_edit_l = QVBoxLayout(grp_audio_edit)
        self.chk_audacity = QCheckBox("Audacity — audacity (repositorio extra)")
        grp_audio_edit_l.addWidget(self.chk_audacity)

        grp_music_streaming = QGroupBox("Streaming de música")
        grp_music_streaming_l = QVBoxLayout(grp_music_streaming)
        self.chk_spotify = QCheckBox("Spotify — spotify (post-instalación)")
        grp_music_streaming_l.addWidget(self.chk_spotify)

        mm_layout.addWidget(grp_player)
        mm_layout.addWidget(grp_audio_player)
        mm_layout.addWidget(grp_torrent)
        mm_layout.addWidget(grp_audio_edit)
        mm_layout.addWidget(grp_music_streaming)
        mm_layout.addStretch()
        self.tabs.addTab(tab_mm, "Multimedia")

        # Pestaña 6: Gráficos y edición
        tab_gfx = QWidget()
        gfx_layout = QVBoxLayout(tab_gfx)
        grp_gfx = QGroupBox("Diseño gráfico, ilustración, video y 3D")
        grp_gfx_l = QVBoxLayout(grp_gfx)
        self.chk_gimp = QCheckBox("GIMP — Edición fotográfica y de imágenes (gimp)")
        self.chk_inkscape = QCheckBox("Inkscape — Ilustración y diseño vectorial (inkscape)")
        self.chk_krita = QCheckBox("Krita — Pintura digital e ilustración (krita)")
        self.chk_obs = QCheckBox("OBS Studio — Grabación y streaming (obs-studio)")
        self.chk_kdenlive = QCheckBox("Kdenlive — Edición de video (kdenlive)")
        self.chk_blender = QCheckBox("Blender — Modelado 3D y animación (blender)")
        self.chk_koko = QCheckBox("Koko — Visor de imágenes y galería para KDE Plasma (koko)")
        self.chk_gwenview = QCheckBox("Gwenview — Visor rápido de imágenes para KDE Plasma (gwenview)")
        for w in (
            self.chk_gimp,
            self.chk_inkscape,
            self.chk_krita,
            self.chk_obs,
            self.chk_kdenlive,
            self.chk_koko,
            self.chk_gwenview,
            self.chk_blender,
        ):
            grp_gfx_l.addWidget(w)
        gfx_layout.addWidget(grp_gfx)
        gfx_layout.addStretch()
        self.tabs.addTab(tab_gfx, "Gráficos")

        # Pestaña 7: Utilidades y Respaldo
        tab_util = QWidget()
        util_layout = QVBoxLayout(tab_util)

        grp_sys = QGroupBox("Respaldo, discos y limpieza del sistema")
        grp_sys_l = QVBoxLayout(grp_sys)
        self.chk_bleachbit = QCheckBox("BleachBit — Limpieza de archivos temporales y caché (bleachbit)")
        self.chk_gparted = QCheckBox("GParted — Editor gráfico de particiones (gparted)")
        self.chk_gnome_disks = QCheckBox("Discos (GNOME Disks) — Gestión y diagnóstico de unidades (gnome-disk-utility)")
        self.chk_flatpak = QCheckBox("Flatpak + Flathub — Soporte de aplicaciones Flatpak sin Discover (flatpak)")
        self.chk_htop = QCheckBox("htop — Monitor interactivo de procesos en terminal (htop)")
        self.chk_btop = QCheckBox("btop — Monitor de recursos del sistema en terminal (btop)")
        self.chk_ventoy = QCheckBox("Ventoy — Unidades USB booteables multiboot (ventoy-bin, post-instalación / chaotic-aur)")
        self.chk_etcher = QCheckBox("balenaEtcher — Grabador de imágenes ISO y SD (balena-etcher, post-instalación / chaotic-aur)")
        for w in (self.chk_bleachbit, self.chk_gparted, self.chk_gnome_disks, self.chk_flatpak, self.chk_htop, self.chk_btop, self.chk_ventoy, self.chk_etcher):
            grp_sys_l.addWidget(w)

        grp_aur = QGroupBox("Ayudantes de AUR")
        grp_aur_l = QVBoxLayout(grp_aur)
        lbl_aur_info = QLabel(
            "Para el correcto funcionamiento de sinergia-welcome y sinergia-store "
            "es necesario elegir al menos un helper de AUR (yay o paru)."
        )
        lbl_aur_info.setWordWrap(True)
        lbl_aur_info.setStyleSheet("color: #b8c4d0; font-size: 12px;")
        grp_aur_l.addWidget(lbl_aur_info)
        self.chk_yay = QCheckBox("yay — Ayudante de AUR en Go (yay, post-instalación)")
        self.chk_paru = QCheckBox("paru — Ayudante de AUR en Rust (paru, post-instalación)")
        for w in (self.chk_yay, self.chk_paru):
            grp_aur_l.addWidget(w)

        grp_daily = QGroupBox("Contraseñas y lectura")
        grp_daily_l = QVBoxLayout(grp_daily)
        self.chk_keepassxc = QCheckBox("KeePassXC — Gestor de contraseñas local y cifrado (keepassxc)")
        self.chk_bitwarden = QCheckBox("Bitwarden — Gestor de contraseñas (bitwarden)")
        self.chk_calibre = QCheckBox("Calibre — Biblioteca y lector de libros electrónicos y cómics (calibre)")
        for w in (self.chk_keepassxc, self.chk_bitwarden, self.chk_calibre):
            grp_daily_l.addWidget(w)

        util_layout.addWidget(grp_sys)
        util_layout.addWidget(grp_aur)
        util_layout.addWidget(grp_daily)
        util_layout.addStretch()
        self.tabs.addTab(tab_util, "Utilidades")

        # Pestaña 8: Productividad y Acceso
        tab_prod = QWidget()
        prod_layout = QVBoxLayout(tab_prod)

        grp_notes = QGroupBox("Toma de notas y compresión")
        grp_notes_l = QVBoxLayout(grp_notes)
        self.chk_obsidian = QCheckBox("Obsidian — Notas y base de conocimiento en Markdown (obsidian)")
        self.chk_joplin = QCheckBox("Joplin Desktop — Notas open source (joplin-desktop, post-instalación / chaotic-aur)")
        self.chk_archive = QCheckBox("")
        for w in (self.chk_obsidian, self.chk_joplin, self.chk_archive):
            grp_notes_l.addWidget(w)

        grp_fonts_rem = QGroupBox("Fuentes para documentos de Office y acceso remoto")
        grp_fonts_rem_l = QVBoxLayout(grp_fonts_rem)
        self.chk_office_fonts = QCheckBox(
            "Fuentes base de compatibilidad Office — ttf-liberation, noto-fonts-emoji (repositorio extra)"
        )
        self.chk_win_fonts = QCheckBox(
            "Fuentes Core de Microsoft — Arial, Times New Roman, Verdana y más (ttf-ms-fonts)"
        )
        self.chk_rustdesk = QCheckBox(
            "RustDesk — Escritorio remoto open source (rustdesk-bin, post-instalación / chaotic-aur)"
        )
        self.chk_remmina = QCheckBox(
            "Remmina — Cliente RDP / VNC / SSH (remmina, freerdp en repositorio extra)"
        )
        for w in (self.chk_office_fonts, self.chk_win_fonts, self.chk_rustdesk, self.chk_remmina):
            grp_fonts_rem_l.addWidget(w)

        prod_layout.addWidget(grp_notes)
        prod_layout.addWidget(grp_fonts_rem)
        prod_layout.addStretch()
        self.tabs.addTab(tab_prod, "Productividad")

        # Pestaña 9: Gamer
        tab_gm = QWidget()
        gm_layout = QVBoxLayout(tab_gm)
        grp_gm = QGroupBox("Plataformas, compatibilidad y rendimiento en juegos")
        grp_gm_l = QVBoxLayout(grp_gm)
        self.chk_steam = QCheckBox("Steam — steam (repositorio multilib)")
        self.chk_lutris = QCheckBox("Lutris — lutris (repositorio extra)")
        self.chk_heroic = QCheckBox("Heroic Games Launcher — heroic-games-launcher-bin (post-instalación / chaotic-aur)")
        self.chk_wine = QCheckBox("Wine Staging + Winetricks — wine-staging, winetricks (repositorio extra)")
        self.chk_gamemode = QCheckBox("GameMode — gamemode, lib32-gamemode (extra y multilib)")
        self.chk_mangohud = QCheckBox("MangoHud — mangohud (repositorio extra)")
        for w in (
            self.chk_steam,
            self.chk_lutris,
            self.chk_heroic,
            self.chk_wine,
            self.chk_gamemode,
            self.chk_mangohud,
        ):
            grp_gm_l.addWidget(w)
        gm_layout.addWidget(grp_gm)
        gm_layout.addStretch()
        self.tabs.addTab(tab_gm, "Gamer")

        # Pestaña 10: Desarrollo
        tab_dev = QWidget()
        dev_layout = QVBoxLayout(tab_dev)
        grp_dev = QGroupBox("Editores y herramientas de desarrollo")
        grp_dev_l = QVBoxLayout(grp_dev)
        self.chk_vscode = QCheckBox("Visual Studio Code — code (repositorio extra)")
        self.chk_meld = QCheckBox("Meld — meld (repositorio extra)")
        grp_dev_l.addWidget(self.chk_vscode)
        grp_dev_l.addWidget(self.chk_meld)
        dev_layout.addWidget(grp_dev)
        dev_layout.addStretch()
        self.tabs.addTab(tab_dev, "Desarrollo")

        # Pestaña 11: Virtualización
        tab_virt = QWidget()
        virt_layout = QVBoxLayout(tab_virt)
        grp_virt = QGroupBox("Máquinas virtuales e hipervisores")
        grp_virt_l = QVBoxLayout(grp_virt)
        self.chk_virt_qemu = QCheckBox(
            "QEMU / KVM + Virt-Manager — qemu-full, virt-manager, libvirt, dnsmasq, edk2-ovmf (repositorio extra)"
        )
        self.chk_virt_vbox = QCheckBox("VirtualBox — virtualbox, virtualbox-host-dkms (repositorio extra)")
        self.chk_virt_boxes = QCheckBox("GNOME Boxes — gnome-boxes (repositorio extra)")
        for w in (self.chk_virt_qemu, self.chk_virt_vbox, self.chk_virt_boxes):
            grp_virt_l.addWidget(w)
        virt_layout.addWidget(grp_virt)
        virt_layout.addStretch()
        self.tabs.addTab(tab_virt, "Virtualización")

        # Pestaña 12: Buscador de paquetes (solo Online)
        tab_search = QWidget()
        search_layout = QVBoxLayout(tab_search)

        self.lbl_search_mode_hint = QLabel(
            "La búsqueda y selección de paquetes extra está disponible solo en modo <b>Online</b>. "
            "En modo <b>Offline</b> se despliega el entorno KDE Plasma incluido en el Live."
        )
        self.lbl_search_mode_hint.setWordWrap(True)
        self.lbl_search_mode_hint.setStyleSheet("color: #f59e0b; font-size: 12px;")
        search_layout.addWidget(self.lbl_search_mode_hint)

        self.grp_pkg_search = QGroupBox("Buscar paquetes adicionales (pacman -Sl)")
        pkg_l = QVBoxLayout(self.grp_pkg_search)

        top_bar = QHBoxLayout()
        self.txt_pkg_search = QLineEdit()
        self.txt_pkg_search.setPlaceholderText("Escribí el nombre del paquete (ej. neovim, zsh, mpv, steam)...")
        self.txt_pkg_search.textChanged.connect(lambda _t: self._search_timer.start())
        self.txt_pkg_search.returnPressed.connect(self._add_selected_result)

        self.btn_sync_dbs = QPushButton("Cargar / Sincronizar BD")
        self.btn_sync_dbs.clicked.connect(lambda: self._start_pkg_index_load(sync_first=True))

        self.btn_load_cache = QPushButton("Leer caché local")
        self.btn_load_cache.clicked.connect(lambda: self._start_pkg_index_load(sync_first=False))

        top_bar.addWidget(self.txt_pkg_search, 1)
        top_bar.addWidget(self.btn_load_cache)
        top_bar.addWidget(self.btn_sync_dbs)
        pkg_l.addLayout(top_bar)

        self.lbl_search_status = QLabel("Índice no cargado. Usá 'Leer caché local' o 'Cargar / Sincronizar BD'.")
        self.lbl_search_status.setStyleSheet("color: #b8c4d0; font-size: 12px;")
        pkg_l.addWidget(self.lbl_search_status)

        lists_row = QHBoxLayout()

        left_box = QVBoxLayout()
        left_box.addWidget(QLabel("Resultados (repo/paquete):"))
        self.lst_pkg_results = QListWidget()
        self.lst_pkg_results.itemDoubleClicked.connect(lambda _item: self._add_selected_result())
        left_box.addWidget(self.lst_pkg_results)
        self.btn_add_pkg = QPushButton("Agregar paquete →")
        self.btn_add_pkg.clicked.connect(self._add_selected_result)
        left_box.addWidget(self.btn_add_pkg)

        right_box = QVBoxLayout()
        right_box.addWidget(QLabel("Seleccionados para instalación Online:"))
        self.lst_custom_pkgs = QListWidget()
        self.lst_custom_pkgs.itemDoubleClicked.connect(lambda _item: self._remove_selected_custom())
        right_box.addWidget(self.lst_custom_pkgs)
        self.btn_remove_pkg = QPushButton("← Quitar seleccionado")
        self.btn_remove_pkg.clicked.connect(self._remove_selected_custom)
        right_box.addWidget(self.btn_remove_pkg)

        lists_row.addLayout(left_box, 3)
        lists_row.addLayout(right_box, 2)
        pkg_l.addLayout(lists_row)

        search_layout.addWidget(self.grp_pkg_search)
        self.tabs.addTab(tab_search, "Buscar paquetes")

        layout.addWidget(self.tabs)

    def _refresh_custom_list(self) -> None:
        self.lst_custom_pkgs.clear()
        for pkg in self._custom_selected:
            self.lst_custom_pkgs.addItem(pkg)
        self._update_size_estimate()

    def _start_pkg_index_load(self, sync_first: bool = False) -> None:
        if (self.config.install_mode or "offline") != "online":
            return
        if self._search_proc and self._search_proc.state() != QProcess.ProcessState.NotRunning:
            return

        self.btn_sync_dbs.setEnabled(False)
        self.btn_load_cache.setEnabled(False)
        self.lbl_search_status.setText(
            "Sincronizando bases y leyendo pacman -Sl..." if sync_first else "Leyendo índice local con pacman -Sl..."
        )
        cmd = "pacman -Sy --noconfirm >/dev/null 2>&1; pacman -Sl" if sync_first else "pacman -Sl"
        self._search_proc = QProcess(self)
        self._search_proc.setProcessChannelMode(QProcess.ProcessChannelMode.MergedChannels)
        self._search_proc.finished.connect(self._on_pkg_index_finished)
        self._search_proc.start("bash", ["-c", cmd])

    def _on_pkg_index_finished(self, exit_code: int, _status: QProcess.ExitStatus) -> None:
        proc = self._search_proc
        self._search_proc = None
        is_online = (self.config.install_mode or "offline") == "online"
        self.btn_sync_dbs.setEnabled(is_online)
        self.btn_load_cache.setEnabled(is_online)

        if proc is None:
            return
        raw = bytes(proc.readAllStandardOutput()).decode("utf-8", errors="replace")
        if exit_code != 0 and not raw.strip():
            self.lbl_search_status.setText(
                "No se pudo consultar pacman -Sl (verificá conexión o bases sincronizadas)."
            )
            return

        entries: list[tuple[str, str]] = []
        seen: set[tuple[str, str]] = set()
        for line in raw.splitlines():
            parts = line.split()
            if len(parts) >= 2:
                repo, pkg = parts[0].strip(), parts[1].strip()
                key = (repo, pkg)
                if key not in seen:
                    seen.add(key)
                    entries.append(key)

        self._pkg_index = entries
        self.lbl_search_status.setText(f"Índice cargado: {len(self._pkg_index)} paquetes disponibles.")
        self._apply_pkg_filter()

    def _apply_pkg_filter(self) -> None:
        query = (self.txt_pkg_search.text() or "").strip().lower()
        self.lst_pkg_results.clear()
        if not self._pkg_index:
            return

        matches = [
            (repo, pkg)
            for repo, pkg in self._pkg_index
            if not query or query in pkg.lower() or query in repo.lower()
        ]
        limit = 250
        for repo, pkg in matches[:limit]:
            item = QListWidgetItem(f"{repo}/{pkg}")
            item.setData(Qt.ItemDataRole.UserRole, pkg)
            self.lst_pkg_results.addItem(item)

        suffix = f" (mostrando los primeros {limit})" if len(matches) > limit else ""
        self.lbl_search_status.setText(f"Coincidencias: {len(matches)}{suffix}.")

    def _add_selected_result(self) -> None:
        if (self.config.install_mode or "offline") != "online":
            return
        item = self.lst_pkg_results.currentItem()
        if item is None:
            return
        pkg = (item.data(Qt.ItemDataRole.UserRole) or "").strip()
        if pkg and pkg not in self._custom_selected:
            self._custom_selected.append(pkg)
            self._refresh_custom_list()

    def _remove_selected_custom(self) -> None:
        row = self.lst_custom_pkgs.currentRow()
        if 0 <= row < len(self._custom_selected):
            self._custom_selected.pop(row)
            self._refresh_custom_list()

    def sync_from_config(self) -> None:
        _, ff_label = self._firefox_pkgs_and_label()
        _, tb_label = self._thunderbird_pkgs_and_label()
        pdf_pkg, pdf_label = self._pdf_pkg_and_label()
        scan_pkg, scan_label = self._scanner_pkg_and_label()
        tr_pkg, tr_label = self._transmission_pkg_and_label()
        arch_pkg, arch_label = self._archive_mgr_and_label()
        self.chk_archive.setText(arch_label)

        self.chk_firefox.setText(ff_label)
        self.chk_thunderbird.setText(tb_label)
        self.chk_pdf_viewer.setText(pdf_label)
        self.chk_scanner.setText(scan_label)
        self.chk_transmission.setText(tr_label)
        is_gnome = self.config.desktop_env == "gnome"
        self.chk_fragments.setVisible(is_gnome)
        self.chk_fragments.setEnabled(is_gnome)
        is_plasma = self.config.desktop_env == "plasma"
        self.chk_koko.setVisible(is_plasma)
        self.chk_koko.setEnabled(is_plasma)
        self.chk_gwenview.setVisible(is_plasma)
        self.chk_gwenview.setEnabled(is_plasma)

        pkgs = set(self.config.extra_packages) | set(self.config.post_packages)
        selected_kernels = set(getattr(self.config, "kernels", None) or ["linux"])
        self.chk_kernel_std.setChecked("linux" in selected_kernels)
        self.chk_kernel_lts.setChecked("linux-lts" in selected_kernels)
        self.chk_kernel_zen.setChecked("linux-zen" in selected_kernels)
        self.chk_kernel_hardened.setChecked("linux-hardened" in selected_kernels)
        self.chk_bluetooth.setChecked(bool(self.config.enable_bluetooth))
        self.chk_printing.setChecked(bool(self.config.enable_printing))
        self.chk_hplip.setChecked("hplip" in pkgs)
        self.chk_scanner.setChecked("sane" in pkgs or scan_pkg in pkgs)
        self.chk_firewall.setChecked(bool(self.config.enable_firewall) or "ufw" in pkgs)

        self.chk_firefox.setChecked("firefox" in pkgs)
        self.chk_chromium.setChecked("chromium" in pkgs)
        self.chk_librewolf.setChecked("librewolf" in pkgs or "librewolf-bin" in pkgs)
        self.chk_zen.setChecked("zen-browser-bin" in pkgs)
        self.chk_brave.setChecked("brave-bin" in pkgs)

        self.chk_vivaldi.setChecked("vivaldi" in pkgs)
        self.chk_onlyoffice.setChecked("onlyoffice-bin" in pkgs)
        self.chk_libreoffice.setChecked("libreoffice-fresh" in pkgs)
        self.chk_pdf_viewer.setChecked(
            pdf_pkg in pkgs or any(p in pkgs for p in ("okular", "evince"))
        )
        self.chk_thunderbird.setChecked("thunderbird" in pkgs)

        self.chk_telegram.setChecked("telegram-desktop" in pkgs)
        self.chk_discord.setChecked("discord" in pkgs)
        self.chk_zapzap.setChecked("zapzap" in pkgs)
        self.chk_signal.setChecked("signal-desktop" in pkgs)
        self.chk_zoom.setChecked("zoom" in pkgs)

        self.chk_gimp.setChecked("gimp" in pkgs)
        self.chk_inkscape.setChecked("inkscape" in pkgs)
        self.chk_krita.setChecked("krita" in pkgs)
        self.chk_obs.setChecked("obs-studio" in pkgs)
        self.chk_kdenlive.setChecked("kdenlive" in pkgs)
        self.chk_blender.setChecked("blender" in pkgs)
        self.chk_koko.setChecked("koko" in pkgs)
        self.chk_gwenview.setChecked("gwenview" in pkgs)

        self.chk_steam.setChecked("steam" in pkgs)
        self.chk_lutris.setChecked("lutris" in pkgs)
        self.chk_heroic.setChecked("heroic-games-launcher-bin" in pkgs)
        self.chk_wine.setChecked("wine-staging" in pkgs or "winetricks" in pkgs)
        self.chk_gamemode.setChecked("gamemode" in pkgs or "lib32-gamemode" in pkgs)
        self.chk_mangohud.setChecked("mangohud" in pkgs)

        self.chk_vlc.setChecked("vlc" in pkgs)
        self.chk_haruna.setChecked("haruna" in pkgs)
        self.chk_strawberry.setChecked("strawberry" in pkgs)
        self.chk_elisa.setChecked("elisa" in pkgs)
        self.chk_amberol.setChecked("amberol" in pkgs)
        self.chk_audacious.setChecked("audacious" in pkgs)
        self.chk_audacity.setChecked("audacity" in pkgs)
        self.chk_spotify.setChecked("spotify" in pkgs)
        self.chk_qbittorrent.setChecked("qbittorrent" in pkgs)
        self.chk_transmission.setChecked(
            tr_pkg in pkgs or any(p in pkgs for p in ("transmission-qt", "transmission-gtk"))
        )
        self.chk_fragments.setChecked("fragments" in pkgs)
        self.chk_vscode.setChecked("code" in pkgs)
        self.chk_meld.setChecked("meld" in pkgs)
        self.chk_virt_qemu.setChecked(
            any(p in pkgs for p in ("qemu-full", "virt-manager", "libvirt"))
        )
        self.chk_virt_vbox.setChecked(
            any(p in pkgs for p in ("virtualbox", "virtualbox-host-dkms"))
        )
        self.chk_virt_boxes.setChecked("gnome-boxes" in pkgs)
        self.chk_bleachbit.setChecked("bleachbit" in pkgs)
        self.chk_gparted.setChecked("gparted" in pkgs)
        self.chk_gnome_disks.setChecked("gnome-disk-utility" in pkgs)
        self.chk_flatpak.setChecked("flatpak" in pkgs)
        self.chk_htop.setChecked("htop" in pkgs)
        self.chk_btop.setChecked("btop" in pkgs)
        self.chk_ventoy.setChecked("ventoy-bin" in pkgs)
        self.chk_etcher.setChecked("balena-etcher" in pkgs)
        self.chk_yay.setChecked("yay" in pkgs)
        self.chk_paru.setChecked("paru" in pkgs)
        self.chk_keepassxc.setChecked("keepassxc" in pkgs)
        self.chk_bitwarden.setChecked("bitwarden" in pkgs)
        self.chk_calibre.setChecked("calibre" in pkgs)

        self.chk_obsidian.setChecked("obsidian" in pkgs)
        self.chk_joplin.setChecked("joplin-desktop" in pkgs)
        self.chk_archive.setChecked(
            arch_pkg in pkgs
            or any(p in pkgs for p in ("ark", "file-roller", "p7zip", "unrar", "unzip"))
        )
        self.chk_office_fonts.setChecked("ttf-liberation" in pkgs or "noto-fonts-emoji" in pkgs)
        self.chk_win_fonts.setChecked("ttf-ms-fonts" in pkgs)
        self.chk_rustdesk.setChecked("rustdesk-bin" in pkgs)
        self.chk_remmina.setChecked("remmina" in pkgs or "freerdp" in pkgs)

        is_online = (self.config.install_mode or "offline") == "online"
        self.grp_pkg_search.setEnabled(is_online)
        self.lbl_search_mode_hint.setVisible(not is_online)
        self._custom_selected = list(dict.fromkeys(getattr(self.config, "custom_packages", []) or []))
        self._refresh_custom_list()

        self._update_size_estimate()

    def _desktop_base_mib(self) -> int:
        de = (self.config.desktop_env or "plasma").lower()
        return {
            "plasma": 1950,
            "gnome": 1850,
            "xfce": 1250,
        }.get(de, 1600)

    def _selected_optional_mib(self) -> int:
        weights = [
            (getattr(self, "chk_bluetooth", None), 90),
            (getattr(self, "chk_printing", None), 120),
            (getattr(self, "chk_hplip", None), 260),
            (getattr(self, "chk_scanner", None), 85),
            (getattr(self, "chk_firewall", None), 25),
            (getattr(self, "chk_firefox", None), 260),
            (getattr(self, "chk_chromium", None), 320),
            (getattr(self, "chk_brave", None), 350),
            (getattr(self, "chk_vivaldi", None), 360),
            (getattr(self, "chk_thunderbird", None), 220),
            (getattr(self, "chk_libreoffice", None), 680),
            (getattr(self, "chk_onlyoffice", None), 780),
            (getattr(self, "chk_discord", None), 240),
            (getattr(self, "chk_signal", None), 220),
            (getattr(self, "chk_zoom", None), 260),
            (getattr(self, "chk_telegram", None), 120),
            (getattr(self, "chk_steam", None), 950),
            (getattr(self, "chk_lutris", None), 250),
            (getattr(self, "chk_heroic", None), 240),
            (getattr(self, "chk_gamemode", None), 20),
            (getattr(self, "chk_mangohud", None), 35),
            (getattr(self, "chk_vscode", None), 420),
            (getattr(self, "chk_meld", None), 35),
            (getattr(self, "chk_virt_qemu", None), 1200),
            (getattr(self, "chk_virt_vbox", None), 550),
            (getattr(self, "chk_virt_boxes", None), 260),
            (getattr(self, "chk_vlc", None), 160),
            (getattr(self, "chk_haruna", None), 90),
            (getattr(self, "chk_strawberry", None), 60),
            (getattr(self, "chk_elisa", None), 45),
            (getattr(self, "chk_amberol", None), 25),
            (getattr(self, "chk_audacious", None), 20),
            (getattr(self, "chk_audacity", None), 80),
            (getattr(self, "chk_spotify", None), 220),
            (getattr(self, "chk_qbittorrent", None), 45),
            (getattr(self, "chk_transmission", None), 35),
            (getattr(self, "chk_fragments", None), 30),
            (getattr(self, "chk_gimp", None), 240),
            (getattr(self, "chk_inkscape", None), 180),
            (getattr(self, "chk_krita", None), 260),
            (getattr(self, "chk_obs", None), 220),
            (getattr(self, "chk_kdenlive", None), 340),
            (getattr(self, "chk_blender", None), 650),
            (getattr(self, "chk_bleachbit", None), 15),
            (getattr(self, "chk_gparted", None), 45),
            (getattr(self, "chk_gnome_disks", None), 35),
            (getattr(self, "chk_flatpak", None), 80),
            (getattr(self, "chk_htop", None), 5),
            (getattr(self, "chk_btop", None), 15),
            (getattr(self, "chk_keepassxc", None), 55),
            (getattr(self, "chk_bitwarden", None), 230),
            (getattr(self, "chk_calibre", None), 320),
            (getattr(self, "chk_obsidian", None), 250),
            (getattr(self, "chk_joplin", None), 260),
            (getattr(self, "chk_archive", None), 65),
            (getattr(self, "chk_office_fonts", None), 140),
            (getattr(self, "chk_win_fonts", None), 180),
            (getattr(self, "chk_rustdesk", None), 95),
            (getattr(self, "chk_remmina", None), 75),
        ]
        total = 0
        for chk, mib in weights:
            if chk is not None and chk.isChecked():
                total += mib
        total += len(self._custom_selected) * 45
        return total

    def _update_size_estimate(self) -> None:
        if not hasattr(self, "lbl_size_estimate"):
            return
        total_mib = self._desktop_base_mib() + self._selected_optional_mib()
        dl_gib = (total_mib * 0.72) / 1024.0
        inst_gib = (total_mib * 1.35) / 1024.0
        self.lbl_size_estimate.setText(
            f"<b>Estimación orientativa:</b> ~{dl_gib:.1f} GiB de descarga aprox. · "
            f"~{inst_gib:.1f} GiB en disco instalado (varía según espejos, versiones y caché)."
        )

    def _connect_size_signals(self) -> None:
        for attr, val in self.__dict__.items():
            if isinstance(val, QCheckBox):
                val.toggled.connect(self._update_size_estimate)

    def save_and_validate(self) -> bool:
        de = self.config.desktop_env
        ff_pkgs, _ = self._firefox_pkgs_and_label()
        tb_pkgs, _ = self._thunderbird_pkgs_and_label()
        pdf_pkg, _ = self._pdf_pkg_and_label()
        scan_pkg, _ = self._scanner_pkg_and_label()
        tr_pkg, _ = self._transmission_pkg_and_label()
        arch_pkg, _ = self._archive_mgr_and_label()
        en_bt = self.chk_bluetooth.isChecked()
        en_pr = self.chk_printing.isChecked()
        en_fw = self.chk_firewall.isChecked()

        chosen_kernels: list[str] = []
        if self.chk_kernel_std.isChecked():
            chosen_kernels.append("linux")
        if self.chk_kernel_lts.isChecked():
            chosen_kernels.append("linux-lts")
        if self.chk_kernel_zen.isChecked():
            chosen_kernels.append("linux-zen")
        if self.chk_kernel_hardened.isChecked():
            chosen_kernels.append("linux-hardened")

        if not chosen_kernels:
            QMessageBox.warning(
                self,
                "Selección de kernel",
                "Seleccioná al menos un kernel para el sistema (por ejemplo, linux).",
            )
            return False

        pacstrap_pkgs: list[str] = []
        post_pkgs: list[str] = []

        # Hardware y servicios
        if en_bt:
            pacstrap_pkgs.extend(["bluez", "bluez-utils", "blueman"])
            if de == "plasma":
                pacstrap_pkgs.append("bluedevil")

        if en_pr:
            pacstrap_pkgs.extend(["cups", "cups-pdf", "system-config-printer", "nss-mdns"])
            if de == "plasma":
                pacstrap_pkgs.append("print-manager")

        if self.chk_hplip.isChecked():
            pacstrap_pkgs.extend(["hplip", "python-pyqt5"])

        if self.chk_scanner.isChecked():
            pacstrap_pkgs.extend(["sane", scan_pkg])

        if en_fw:
            pacstrap_pkgs.extend(["ufw", "gufw"])

        # Navegadores (todos opcionales)
        if self.chk_firefox.isChecked():
            pacstrap_pkgs.extend(ff_pkgs)
        if self.chk_chromium.isChecked():
            pacstrap_pkgs.append("chromium")
        if self.chk_librewolf.isChecked():
            pacstrap_pkgs.append("librewolf")
        if self.chk_zen.isChecked():
            post_pkgs.append("zen-browser-bin")
        if self.chk_brave.isChecked():
            post_pkgs.append("brave-bin")
        if self.chk_vivaldi.isChecked():
            post_pkgs.append("vivaldi")

        # Ofimática y correo
        if self.chk_onlyoffice.isChecked():
            post_pkgs.append("onlyoffice-bin")
        if self.chk_libreoffice.isChecked():
            pacstrap_pkgs.append("libreoffice-fresh")
            lo_lang = self._libreoffice_lang_pkg()
            if lo_lang and lo_lang not in pacstrap_pkgs:
                pacstrap_pkgs.append(lo_lang)
            loc = (self.config.locale or "es_AR.UTF-8").split(".")[0].strip()
            h_map = {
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
            }
            h_pkg = h_map.get(loc, "hunspell-es_ar" if loc.startswith("es_") else None)
            if h_pkg and h_pkg not in pacstrap_pkgs:
                pacstrap_pkgs.append(h_pkg)
        if self.chk_pdf_viewer.isChecked():
            pacstrap_pkgs.append(pdf_pkg)
        if self.chk_thunderbird.isChecked():
            pacstrap_pkgs.extend(tb_pkgs)

        # Mensajería y videollamadas
        if self.chk_telegram.isChecked():
            pacstrap_pkgs.append("telegram-desktop")
        if self.chk_discord.isChecked():
            pacstrap_pkgs.append("discord")
        if self.chk_zapzap.isChecked():
            post_pkgs.append("zapzap")
        if self.chk_signal.isChecked():
            pacstrap_pkgs.append("signal-desktop")
        if self.chk_zoom.isChecked():
            post_pkgs.append("zoom")

        # Gráficos y edición
        if self.chk_gimp.isChecked():
            pacstrap_pkgs.append("gimp")
        if self.chk_inkscape.isChecked():
            pacstrap_pkgs.append("inkscape")
        if self.chk_krita.isChecked():
            pacstrap_pkgs.append("krita")
        if self.chk_obs.isChecked():
            pacstrap_pkgs.append("obs-studio")
        if self.chk_kdenlive.isChecked():
            pacstrap_pkgs.append("kdenlive")
        if self.chk_blender.isChecked():
            pacstrap_pkgs.append("blender")
        if de == "plasma":
            if self.chk_koko.isChecked():
                pacstrap_pkgs.append("koko")
            if self.chk_gwenview.isChecked():
                pacstrap_pkgs.append("gwenview")

        # Gamer
        if self.chk_steam.isChecked():
            pacstrap_pkgs.append("steam")
        if self.chk_lutris.isChecked():
            pacstrap_pkgs.append("lutris")
        if self.chk_heroic.isChecked():
            post_pkgs.append("heroic-games-launcher-bin")
        if self.chk_wine.isChecked():
            pacstrap_pkgs.extend(["wine-staging", "winetricks"])
        if self.chk_gamemode.isChecked():
            pacstrap_pkgs.extend(["gamemode", "lib32-gamemode"])
        if self.chk_mangohud.isChecked():
            pacstrap_pkgs.append("mangohud")

        # Multimedia (reproductores y torrents)
        if self.chk_vlc.isChecked():
            pacstrap_pkgs.append("vlc")
        if self.chk_haruna.isChecked():
            pacstrap_pkgs.append("haruna")
        if self.chk_qbittorrent.isChecked():
            pacstrap_pkgs.append("qbittorrent")
        if self.chk_transmission.isChecked():
            pacstrap_pkgs.append(tr_pkg)
        if de == "gnome" and self.chk_fragments.isChecked():
            pacstrap_pkgs.append("fragments")
        if self.chk_strawberry.isChecked():
            pacstrap_pkgs.append("strawberry")
        if self.chk_elisa.isChecked():
            pacstrap_pkgs.append("elisa")
        if self.chk_amberol.isChecked():
            pacstrap_pkgs.append("amberol")
        if self.chk_audacious.isChecked():
            pacstrap_pkgs.append("audacious")
        if self.chk_audacity.isChecked():
            pacstrap_pkgs.append("audacity")
        if self.chk_spotify.isChecked():
            post_pkgs.append("spotify")

        # Desarrollo
        if self.chk_vscode.isChecked():
            pacstrap_pkgs.append("code")
        if self.chk_meld.isChecked():
            pacstrap_pkgs.append("meld")

        # Virtualización
        if self.chk_virt_qemu.isChecked():
            pacstrap_pkgs.extend(["qemu-full", "virt-manager", "libvirt", "dnsmasq", "edk2-ovmf"])
        if self.chk_virt_vbox.isChecked():
            pacstrap_pkgs.extend(["virtualbox", "virtualbox-host-dkms"])
        if self.chk_virt_boxes.isChecked():
            pacstrap_pkgs.append("gnome-boxes")

        # Utilidades y respaldo
        if self.chk_bleachbit.isChecked():
            pacstrap_pkgs.append("bleachbit")
        if self.chk_gparted.isChecked():
            pacstrap_pkgs.append("gparted")
        if self.chk_gnome_disks.isChecked():
            pacstrap_pkgs.append("gnome-disk-utility")
        if self.chk_flatpak.isChecked():
            pacstrap_pkgs.append("flatpak")
        if self.chk_htop.isChecked():
            pacstrap_pkgs.append("htop")
        if self.chk_btop.isChecked():
            pacstrap_pkgs.append("btop")
        if self.chk_ventoy.isChecked():
            post_pkgs.append("ventoy-bin")
        if self.chk_etcher.isChecked():
            post_pkgs.append("balena-etcher")
        if self.chk_yay.isChecked():
            post_pkgs.append("yay")
        if self.chk_paru.isChecked():
            post_pkgs.append("paru")
        if self.chk_keepassxc.isChecked():
            pacstrap_pkgs.append("keepassxc")
        if self.chk_bitwarden.isChecked():
            pacstrap_pkgs.append("bitwarden")
        if self.chk_calibre.isChecked():
            pacstrap_pkgs.append("calibre")

        # Productividad y acceso
        if self.chk_obsidian.isChecked():
            pacstrap_pkgs.append("obsidian")
        if self.chk_joplin.isChecked():
            post_pkgs.append("joplin-desktop")
        if self.chk_archive.isChecked():
            pacstrap_pkgs.extend([arch_pkg, "p7zip", "unrar", "unzip"])
        if self.chk_office_fonts.isChecked():
            pacstrap_pkgs.extend(["ttf-liberation", "noto-fonts-emoji"])
        if self.chk_win_fonts.isChecked():
            post_pkgs.append("ttf-ms-fonts")
        if self.chk_rustdesk.isChecked():
            post_pkgs.append("rustdesk-bin")
        if self.chk_remmina.isChecked():
            pacstrap_pkgs.extend(["remmina", "freerdp"])

        already = set(pacstrap_pkgs) | set(post_pkgs)
        custom_clean = [p for p in dict.fromkeys(self._custom_selected) if p not in already]

        self.config.kernels = chosen_kernels
        self.config.enable_bluetooth = en_bt
        self.config.enable_printing = en_pr
        self.config.enable_firewall = en_fw
        self.config.extra_packages = list(dict.fromkeys(pacstrap_pkgs))
        self.config.custom_packages = custom_clean
        self.config.post_packages = list(dict.fromkeys(post_pkgs))
        return True
