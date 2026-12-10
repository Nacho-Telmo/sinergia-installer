import shlex
from PyQt6.QtWidgets import (
    QGroupBox,
    QLabel,
    QPlainTextEdit,
    QVBoxLayout,
    QWidget,
)
from sinergia_installer.core.installer_engine import InstallerEngine
from sinergia_installer.models.install_config import InstallConfig


class SummaryPage(QWidget):
    def __init__(self, config: InstallConfig, engine: InstallerEngine) -> None:
        super().__init__()
        self.config = config
        self.engine = engine
        self._build_ui()

    def _build_ui(self) -> None:
        layout = QVBoxLayout(self)

        grp_summary = QGroupBox("Resumen de instalación")
        sum_layout = QVBoxLayout(grp_summary)
        self.lbl_summary = QLabel("")
        self.lbl_summary.setWordWrap(True)
        sum_layout.addWidget(self.lbl_summary)
        layout.addWidget(grp_summary)

        grp_plan = QGroupBox("Plan de comandos a ejecutar")
        plan_layout = QVBoxLayout(grp_plan)
        self.txt_plan = QPlainTextEdit()
        self.txt_plan.setReadOnly(True)
        self.txt_plan.setMaximumHeight(180)
        plan_layout.addWidget(self.txt_plan)
        layout.addWidget(grp_plan)

    def refresh_summary(self) -> None:
        c = self.config
        p = c.partitions
        fs_label = (p.root_fs or "ext4").upper()

        if p.mode == "auto":
            home_line = (
                f"Partición separada en {p.target_disk} ({fs_label})"
                if p.auto_separate_home
                else (
                    "Subvolumen @home (BTRFS)"
                    if p.root_fs == "btrfs"
                    else "Dentro de la partición raíz (/)"
                )
            )
            swap_line = f"{p.auto_swap_gib} GiB en {p.target_disk}" if p.auto_swap else "Ninguna"
            disk_lines = (
                f"<b>Esquema:</b> Automático — <b>Borrará {p.target_disk}</b><br>"
                f"<b>Sistema de archivos:</b> {fs_label}<br>"
                f"<b>/home:</b> {home_line}<br>"
                f"<b>Swap:</b> {swap_line}<br>"
            )
        else:
            entries = self.engine._effective_manual_entries(p)
            parts_html: list[str] = []
            for e in entries:
                action_txt = f"formatear {e.fstype}" if e.format_part and e.fstype != "keep" else "mantener"
                parts_html.append(f"<li><code>{e.device}</code> → <b>{e.mountpoint}</b> ({action_txt})</li>")
            list_html = "<ul>" + "".join(parts_html) + "</ul>" if parts_html else "Sin asignaciones<br>"
            disk_lines = f"<b>Esquema:</b> Manual{list_html}"

        de_names = {"plasma": "KDE Plasma", "gnome": "GNOME", "xfce": "Xfce"}
        mode_txt = (
            f"Online ({de_names.get(c.desktop_env, c.desktop_env)})"
            if c.install_mode == "online"
            else "Offline (plasma-desktop)"
        )
        self.lbl_summary.setText(
            f"<b>Tipo de instalación:</b> {mode_txt}<br>"
            f"<b>Modo arranque:</b> {'UEFI' if p.is_uefi else 'BIOS / Legacy'}<br>"
            f"{disk_lines}"
            f"<b>Idioma / Teclado / Zona:</b> {c.locale} · {c.keymap} · {c.timezone}<br>"
            f"<b>Usuario / Hostname:</b> {c.username} ({c.full_name}) en <code>{c.hostname}</code>"
            f"{' · <i>sudo sin contraseña</i>' if c.sudo_nopasswd else ''}"
            + (
                f"<br><b>Kernels Online:</b> {", ".join(getattr(c, "kernels", None) or ["linux"])}<br><b>Base/Extras Online:</b> "
                f"{', '.join(c.extra_packages) if c.extra_packages else 'Ninguno'}" "<br>"
                f"<b>Post-instalación (chaotic/repo):</b> "
                f"{', '.join(c.post_packages) if c.post_packages else 'Ninguno'}" " · "
                f"BT={'Sí' if c.enable_bluetooth else 'No'}, Impresión={'Sí' if c.enable_printing else 'No'}, Firewall={'Sí' if c.enable_firewall else 'No'}"
                if c.install_mode == "online" else ""
            )
        )

        steps = self.engine.build_plan(c)
        lines: list[str] = []
        for idx, (label, cmd) in enumerate(steps, start=1):
            lines.append(f"{idx}. {label}")
            lines.append(f"   $ {shlex.join(cmd)}")
        self.txt_plan.setPlainText("\n".join(lines))
