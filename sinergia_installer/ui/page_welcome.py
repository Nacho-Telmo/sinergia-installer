import urllib.request
from PyQt6.QtWidgets import (
    QButtonGroup,
    QGroupBox,
    QHBoxLayout,
    QLabel,
    QMessageBox,
    QPushButton,
    QRadioButton,
    QVBoxLayout,
    QWidget,
)
from sinergia_installer.models.install_config import InstallConfig


class WelcomePage(QWidget):
    def __init__(self, config: InstallConfig) -> None:
        super().__init__()
        self.config = config
        self._build_ui()
        self._sync_state()

    def _build_ui(self) -> None:
        layout = QVBoxLayout(self)
        layout.setSpacing(12)

        lbl_title = QLabel("<b>¿Cómo querés instalar Sinergia Linux?</b>")
        lbl_title.setWordWrap(True)
        layout.addWidget(lbl_title)

        grp_mode = QGroupBox("Origen de la instalación")
        mode_layout = QVBoxLayout(grp_mode)
        mode_layout.setSpacing(6)

        self.rb_offline = QRadioButton("Offline — Sin internet (rápida, con plasma-desktop)")
        lbl_off = QLabel(
            "Usa la imagen local del medio Live. No requiere red y deja KDE Plasma "
            "preconfigurado con los llaveros locales ya listos."
        )
        lbl_off.setWordWrap(True)
        lbl_off.setContentsMargins(24, 0, 0, 6)

        self.rb_online = QRadioButton("Online — Con internet (descarga paquetes y permite elegir escritorio)")
        lbl_on = QLabel(
            "Descarga los paquetes desde los repositorios (archlinux, sinergia-repo y chaotic-aur) "
            "e instala el entorno de escritorio que elijas."
        )
        lbl_on.setWordWrap(True)
        lbl_on.setContentsMargins(24, 0, 0, 2)

        self.mode_group = QButtonGroup(self)
        self.mode_group.addButton(self.rb_offline)
        self.mode_group.addButton(self.rb_online)

        if self.config.install_mode == "online":
            self.rb_online.setChecked(True)
        else:
            self.rb_offline.setChecked(True)

        self.rb_offline.toggled.connect(self._sync_state)
        self.rb_online.toggled.connect(self._sync_state)

        mode_layout.addWidget(self.rb_offline)
        mode_layout.addWidget(lbl_off)
        mode_layout.addWidget(self.rb_online)
        mode_layout.addWidget(lbl_on)
        layout.addWidget(grp_mode)

        self.grp_desktop = QGroupBox("Escritorio para instalación Online")
        de_layout = QVBoxLayout(self.grp_desktop)
        de_layout.setSpacing(6)

        self.rb_plasma = QRadioButton("KDE Plasma  —  Escritorio completo y moderno (SDDM)")
        self.rb_gnome = QRadioButton("GNOME       —  Interfaz limpia y fluida (GDM)")
        self.rb_xfce = QRadioButton("Xfce        —  Liviano, clásico y de bajo consumo (LightDM)")

        self.de_group = QButtonGroup(self)
        self.de_group.addButton(self.rb_plasma)
        self.de_group.addButton(self.rb_gnome)
        self.de_group.addButton(self.rb_xfce)

        if self.config.desktop_env == "gnome":
            self.rb_gnome.setChecked(True)
        elif self.config.desktop_env == "xfce":
            self.rb_xfce.setChecked(True)
        else:
            self.rb_plasma.setChecked(True)

        de_layout.addWidget(self.rb_plasma)
        de_layout.addWidget(self.rb_gnome)
        de_layout.addWidget(self.rb_xfce)

        net_row = QHBoxLayout()
        self.btn_check_net = QPushButton("Comprobar internet")
        self.btn_check_net.clicked.connect(self._on_check_net_clicked)
        self.lbl_net_status = QLabel("Solo necesaria para el modo Online.")
        net_row.addWidget(self.btn_check_net)
        net_row.addWidget(self.lbl_net_status, stretch=1)
        de_layout.addLayout(net_row)

        layout.addWidget(self.grp_desktop)
        layout.addStretch()

    def _sync_state(self) -> None:
        is_online = self.rb_online.isChecked()
        self.grp_desktop.setEnabled(is_online)
        if not is_online:
            self.rb_plasma.setChecked(True)
            self.lbl_net_status.setText("Modo Offline activo: no se necesita internet.")
        else:
            self.lbl_net_status.setText("Verificá tu conexión antes de continuar.")

    def _has_internet(self) -> bool:
        for url in ("https://archlinux.org", "https://geo.mirror.pkgbuild.com"):
            try:
                with urllib.request.urlopen(url, timeout=4):
                    return True
            except Exception:
                continue
        return False

    def _on_check_net_clicked(self) -> None:
        self.lbl_net_status.setText("Comprobando conexión...")
        self.lbl_net_status.repaint()
        if self._has_internet():
            self.lbl_net_status.setText("Internet disponible.")
        else:
            self.lbl_net_status.setText("Sin conexión a internet.")

    def save_and_validate(self) -> bool:
        if self.rb_online.isChecked():
            if not self._has_internet():
                QMessageBox.warning(
                    self,
                    "Sin conexión a internet",
                    "Elegiste la instalación Online, pero no hay conexión a internet.\n\n"
                    "Conectate a red o seleccioná la instalación Offline.",
                )
                return False
            self.config.install_mode = "online"
            if self.rb_gnome.isChecked():
                self.config.desktop_env = "gnome"
            elif self.rb_xfce.isChecked():
                self.config.desktop_env = "xfce"
            else:
                self.config.desktop_env = "plasma"
        else:
            self.config.install_mode = "offline"
            self.config.desktop_env = "plasma"
        return True
