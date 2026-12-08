from PyQt6.QtWidgets import (
    QCheckBox,
    QGroupBox,
    QLabel,
    QTabWidget,
    QMessageBox,
    QVBoxLayout,
    QWidget,
)
from sinergia_installer.models.install_config import InstallConfig


class SoftwarePage(QWidget):
    def __init__(self, config: InstallConfig) -> None:
        super().__init__()
        self.config = config
        self._build_ui()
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

        self.tabs = QTabWidget()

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
        self.tabs.addTab(tab_hw, "Servicios y Hardware")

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
        grp_br_l.addWidget(self.chk_firefox)
        grp_br_l.addWidget(self.chk_chromium)
        grp_br_l.addWidget(self.chk_librewolf)
        grp_br_l.addWidget(self.chk_zen)
        grp_br_l.addWidget(self.chk_brave)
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
        self.chk_libreoffice = QCheckBox(
            "LibreOffice Fresh + español — libreoffice-fresh, libreoffice-fresh-es"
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
        self.chk_zapzap = QCheckBox("ZapZap (WhatsApp) — zapzap (post-instalación / chaotic-aur)")
        grp_msg_l.addWidget(self.chk_telegram)
        grp_msg_l.addWidget(self.chk_discord)
        grp_msg_l.addWidget(self.chk_zapzap)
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
        grp_torrent_l.addWidget(self.chk_qbittorrent)
        grp_torrent_l.addWidget(self.chk_transmission)

        mm_layout.addWidget(grp_player)
        mm_layout.addWidget(grp_torrent)
        mm_layout.addStretch()
        self.tabs.addTab(tab_mm, "Multimedia")

        # Pestaña 6: Gamer
        tab_gm = QWidget()
        gm_layout = QVBoxLayout(tab_gm)
        grp_gm = QGroupBox("Plataformas de videojuegos")
        grp_gm_l = QVBoxLayout(grp_gm)
        self.chk_steam = QCheckBox("Steam — steam (repositorio multilib)")
        grp_gm_l.addWidget(self.chk_steam)
        gm_layout.addWidget(grp_gm)
        gm_layout.addStretch()
        self.tabs.addTab(tab_gm, "Gamer")

        layout.addWidget(self.tabs)

    def sync_from_config(self) -> None:
        _, ff_label = self._firefox_pkgs_and_label()
        _, tb_label = self._thunderbird_pkgs_and_label()
        pdf_pkg, pdf_label = self._pdf_pkg_and_label()
        scan_pkg, scan_label = self._scanner_pkg_and_label()
        tr_pkg, tr_label = self._transmission_pkg_and_label()

        self.chk_firefox.setText(ff_label)
        self.chk_thunderbird.setText(tb_label)
        self.chk_pdf_viewer.setText(pdf_label)
        self.chk_scanner.setText(scan_label)
        self.chk_transmission.setText(tr_label)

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

        self.chk_onlyoffice.setChecked("onlyoffice-bin" in pkgs)
        self.chk_libreoffice.setChecked("libreoffice-fresh" in pkgs)
        self.chk_pdf_viewer.setChecked(
            pdf_pkg in pkgs or any(p in pkgs for p in ("okular", "evince"))
        )
        self.chk_thunderbird.setChecked("thunderbird" in pkgs)

        self.chk_telegram.setChecked("telegram-desktop" in pkgs)
        self.chk_discord.setChecked("discord" in pkgs)
        self.chk_zapzap.setChecked("zapzap" in pkgs)

        self.chk_steam.setChecked("steam" in pkgs)

        self.chk_vlc.setChecked("vlc" in pkgs)
        self.chk_haruna.setChecked("haruna" in pkgs)
        self.chk_qbittorrent.setChecked("qbittorrent" in pkgs)
        self.chk_transmission.setChecked(
            tr_pkg in pkgs or any(p in pkgs for p in ("transmission-qt", "transmission-gtk"))
        )

    def save_and_validate(self) -> bool:
        de = self.config.desktop_env
        ff_pkgs, _ = self._firefox_pkgs_and_label()
        tb_pkgs, _ = self._thunderbird_pkgs_and_label()
        pdf_pkg, _ = self._pdf_pkg_and_label()
        scan_pkg, _ = self._scanner_pkg_and_label()
        tr_pkg, _ = self._transmission_pkg_and_label()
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

        # Ofimática y correo
        if self.chk_onlyoffice.isChecked():
            post_pkgs.append("onlyoffice-bin")
        if self.chk_libreoffice.isChecked():
            pacstrap_pkgs.extend(["libreoffice-fresh", "libreoffice-fresh-es"])
        if self.chk_pdf_viewer.isChecked():
            pacstrap_pkgs.append(pdf_pkg)
        if self.chk_thunderbird.isChecked():
            pacstrap_pkgs.extend(tb_pkgs)

        # Mensajería
        if self.chk_telegram.isChecked():
            pacstrap_pkgs.append("telegram-desktop")
        if self.chk_discord.isChecked():
            pacstrap_pkgs.append("discord")
        if self.chk_zapzap.isChecked():
            post_pkgs.append("zapzap")

        # Gamer
        if self.chk_steam.isChecked():
            pacstrap_pkgs.append("steam")

        # Multimedia (reproductores y torrents)
        if self.chk_vlc.isChecked():
            pacstrap_pkgs.append("vlc")
        if self.chk_haruna.isChecked():
            pacstrap_pkgs.append("haruna")
        if self.chk_qbittorrent.isChecked():
            pacstrap_pkgs.append("qbittorrent")
        if self.chk_transmission.isChecked():
            pacstrap_pkgs.append(tr_pkg)

        self.config.kernels = chosen_kernels
        self.config.enable_bluetooth = en_bt
        self.config.enable_printing = en_pr
        self.config.enable_firewall = en_fw
        self.config.extra_packages = list(dict.fromkeys(pacstrap_pkgs))
        self.config.post_packages = list(dict.fromkeys(post_pkgs))
        return True
