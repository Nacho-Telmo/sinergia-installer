import os, shutil, subprocess
from PyQt6.QtCore import QProcess
from PyQt6.QtGui import QColor
from PyQt6.QtWidgets import (
    QButtonGroup, QCheckBox, QComboBox, QFormLayout, QFrame, QGroupBox,
    QHBoxLayout, QHeaderView, QLabel, QMessageBox, QPushButton, QRadioButton,
    QSpinBox, QStackedWidget, QTableWidget, QTableWidgetItem, QVBoxLayout, QWidget,
)
from sinergia_installer.core.disks import (
    PartitionInfo, PhysicalDiskInfo, has_partition_manager, is_uefi_boot,
    list_partitions, list_physical_disks, validate_auto_assignment, validate_manual_entries,
)
from sinergia_installer.models.install_config import InstallConfig
from sinergia_installer.models.install_config import ManualPartitionAssignment
from sinergia_installer.ui.disk_preview import DiskLayoutPreview
import re

MOUNT_OPTIONS = [
    ("No usar", ""), ("Raiz (/)", "/"), ("EFI (/boot/efi)", "/boot/efi"),
    ("Boot (/boot)", "/boot"), ("Home (/home)", "/home"), ("Swap (swap)", "swap"),
]
FS_OPTIONS = [
    ("Mantener actual", "keep"), ("ext4", "ext4"), ("BTRFS", "btrfs"),
    ("FAT32 (vfat)", "vfat"), ("swap", "swap"),
]

class PartitionsPage(QWidget):
    def __init__(self, config: InstallConfig) -> None:
        super().__init__()
        self.config = config
        self._pm_process = None
        self._pm_fallback_tried = False
        self._disks = []
        self._partitions = []
        self._partitions_by_dev = {}
        self._row_widgets = []
        self._build_ui()
        self.refresh_partitions()

    def _build_ui(self) -> None:
        layout = QVBoxLayout(self)
        mode_txt = "Modo de arranque detectado: UEFI" if is_uefi_boot() else "Modo de arranque detectado: BIOS / Legacy"
        self.lbl_boot_mode = QLabel(mode_txt)
        layout.addWidget(self.lbl_boot_mode)
        self.sub_stack = QStackedWidget()
        layout.addWidget(self.sub_stack, stretch=1)

        ch = QWidget()
        cl = QVBoxLayout(ch)
        q = QLabel("Como queres preparar las particiones para Sinergia Linux?")
        q.setStyleSheet("font-size: 14px; font-weight: bold;")
        cl.addWidget(q)
        self.mode_group = QButtonGroup(self)

        mc = QFrame()
        mc.setFrameShape(QFrame.Shape.StyledPanel)
        mcl = QVBoxLayout(mc)
        self.radio_manual = QRadioButton("Particionado manual")
        self.mode_group.addButton(self.radio_manual)
        mcl.addWidget(self.radio_manual)
        mcl.addWidget(QLabel("Elegi vos mismo que particion va a /, /boot/efi, /home o swap."))
        cl.addWidget(mc)

        ac = QFrame()
        ac.setFrameShape(QFrame.Shape.StyledPanel)
        acl = QVBoxLayout(ac)
        self.radio_auto = QRadioButton("Particionado automatico (borrar disco)")
        self.radio_auto.setChecked(True)
        self.mode_group.addButton(self.radio_auto)
        acl.addWidget(self.radio_auto)
        acl.addWidget(QLabel("Crea tabla GPT, EFI/BIOS, swap opcional y / (con /home opcional) borrando el disco."))
        cl.addWidget(ac)

        brow = QHBoxLayout()
        brow.addStretch()
        self.btn_continue_choice = QPushButton("Continuar ->")
        self.btn_continue_choice.clicked.connect(self._open_selected_scheme)
        brow.addWidget(self.btn_continue_choice)
        cl.addLayout(brow)
        cl.addStretch()
        self.sub_stack.addWidget(ch)

        mp = QWidget()
        ml = QVBoxLayout(mp)
        tm = QHBoxLayout()
        b_back_m = QPushButton("<- Cambiar esquema")
        b_back_m.clicked.connect(self._go_to_choice)
        self.btn_open_pm = QPushButton("Abrir KDE Partition Manager")
        pm_ok = has_partition_manager()
        self.btn_open_pm.setEnabled(pm_ok)
        self.btn_open_pm.setToolTip("Abrir KDE Partition Manager" if pm_ok else "partitionmanager no disponible")
        self.btn_open_pm.clicked.connect(self.launch_partition_manager)
        self.btn_refresh = QPushButton("Actualizar particiones")
        self.btn_refresh.clicked.connect(self.refresh_partitions)
        for w in (b_back_m, self.btn_open_pm, self.btn_refresh):
            tm.addWidget(w)
        tm.addStretch()
        ml.addLayout(tm)

        mb = QGroupBox("Asignacion manual de particiones")
        mbl = QVBoxLayout(mb)
        self.table = QTableWidget(0, 4)
        self.table.setHorizontalHeaderLabels(["Particion", "Tamano / Actual", "Punto de montaje", "Sistema de archivos"])
        hdr = self.table.horizontalHeader()
        if hdr:
            hdr.setSectionResizeMode(0, QHeaderView.ResizeMode.ResizeToContents)
            hdr.setSectionResizeMode(1, QHeaderView.ResizeMode.Stretch)
            hdr.setSectionResizeMode(2, QHeaderView.ResizeMode.ResizeToContents)
            hdr.setSectionResizeMode(3, QHeaderView.ResizeMode.ResizeToContents)
        self.table.setMinimumHeight(220)
        mbl.addWidget(self.table)
        self.preview_manual = DiskLayoutPreview(self)
        ml.addWidget(self.preview_manual)
        ml.addWidget(mb)
        self.sub_stack.addWidget(mp)

        ap = QWidget()
        al = QVBoxLayout(ap)
        ta = QHBoxLayout()
        b_back_a = QPushButton("<- Cambiar esquema")
        b_back_a.clicked.connect(self._go_to_choice)
        ta.addWidget(b_back_a)
        ta.addStretch()
        al.addLayout(ta)

        ab = QGroupBox("Opciones de particionado automatico")
        abl = QVBoxLayout(ab)
        af = QFormLayout()
        self.combo_fs = QComboBox()
        self.combo_fs.addItem("ext4", "ext4")
        self.combo_fs.addItem("BTRFS (@ / @home, zstd)", "btrfs")
        af.addRow("Sistema de archivos:", self.combo_fs)

        self.combo_disk = QComboBox()
        self.combo_disk.currentIndexChanged.connect(self._on_disk_changed)
        af.addRow("Disco destino:", self.combo_disk)

        sr = QHBoxLayout()
        self.chk_auto_swap = QCheckBox("Crear swap")
        self.chk_auto_swap.setChecked(True)
        self.chk_auto_swap.toggled.connect(self._on_auto_swap_toggled)
        self.spin_swap_gib = QSpinBox()
        self.spin_swap_gib.setRange(1, 64)
        self.spin_swap_gib.setValue(4)
        self.spin_swap_gib.setSuffix(" GiB")
        sr.addWidget(self.chk_auto_swap)
        sr.addWidget(self.spin_swap_gib)
        sr.addStretch()
        af.addRow("Swap:", sr)

        self.chk_auto_home = QCheckBox("Separar /home en particion propia")
        af.addRow("/home:", self.chk_auto_home)
        abl.addLayout(af)

        self.lbl_auto_warn = QLabel("Advertencia: se borraran todos los datos del disco elegido.")
        self.lbl_auto_warn.setWordWrap(True)
        self.lbl_auto_warn.setStyleSheet("color: #c62828; font-weight: bold;")
        abl.addWidget(self.lbl_auto_warn)
        self.preview_auto = DiskLayoutPreview(self)
        al.addWidget(self.preview_auto)
        al.addWidget(ab)
        al.addStretch()
        self.sub_stack.addWidget(ap)

        if hasattr(self, "combo_disk"):
            self.combo_disk.currentIndexChanged.connect(self._sync_disk_preview)
        if hasattr(self, "combo_fs"):
            self.combo_fs.currentIndexChanged.connect(self._sync_disk_preview)
        if hasattr(self, "chk_auto_swap"):
            self.chk_auto_swap.toggled.connect(self._sync_disk_preview)
        if hasattr(self, "spin_swap_gib"):
            self.spin_swap_gib.valueChanged.connect(self._sync_disk_preview)
        if hasattr(self, "chk_auto_home"):
            self.chk_auto_home.toggled.connect(self._sync_disk_preview)


        self.lbl_error = QLabel("")
        self.lbl_error.setWordWrap(True)
        self.lbl_error.setStyleSheet("color: #c62828;")
        layout.addWidget(self.lbl_error)

    def _open_selected_scheme(self) -> None:
        self.lbl_error.setText("")
        self.sub_stack.setCurrentIndex(2 if self.radio_auto.isChecked() else 1)

        self.refresh_partitions()
        self._sync_disk_preview()

    def _go_to_choice(self) -> None:
        self.lbl_error.setText("")
        self.sub_stack.setCurrentIndex(0)

    def _current_fs(self) -> str:
        return str(self.combo_fs.currentData() or "ext4")

    def _on_auto_swap_toggled(self, checked: bool) -> None:
        self.spin_swap_gib.setEnabled(checked)

    def _on_disk_changed(self) -> None:
        idx = self.combo_disk.currentIndex()
        d = self._disks[idx] if 0 <= idx < len(self._disks) else None
        if d:
            self.lbl_auto_warn.setText(f"Advertencia: se borraran todos los datos de {d.path} ({d.model}, {d.size_human}).")
        else:
            self.lbl_auto_warn.setText("Advertencia: se borraran todos los datos del disco elegido.")
        self._sync_disk_preview()

    def _selected_disk(self):
        idx = self.combo_disk.currentIndex()
        return self._disks[idx] if 0 <= idx < len(self._disks) else None

    def launch_partition_manager(self) -> None:
        self.lbl_error.setText("")
        self.btn_open_pm.setEnabled(False)
        self._pm_fallback_tried = False
        self._launch_partition_manager(False)

    def _allow_root_xwayland(self, display: str) -> None:
        if not display or not shutil.which("xhost"):
            return
        try:
            st = os.stat("/run/user/1000") if os.path.isdir("/run/user/1000") else None
            cmd = (
                ["runuser", "-u", f"#{st.st_uid}", "--", "env", f"DISPLAY={display}", "xhost", "+SI:localuser:root"]
                if st and shutil.which("runuser")
                else ["env", f"DISPLAY={display}", "xhost", "+SI:localuser:root"]
            )
            subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3, check=False)
        except Exception:
            pass

    def _build_pm_env(self, use_xcb: bool) -> dict:
        if os.geteuid() != 0:
            return dict(os.environ)
        display = os.environ.get("DISPLAY") or (":0" if os.path.exists("/tmp/.X11-unix/X0") else "")
        if display:
            self._allow_root_xwayland(display)
        env = {
            "PATH": os.environ.get("PATH", "/usr/local/sbin:/usr/local/bin:/usr/bin"),
            "HOME": "/root",
            "XDG_RUNTIME_DIR": "/run/user/0" if os.path.isdir("/run/user/0") else "/tmp",
        }
        if display:
            env["DISPLAY"] = display
            env["QT_QPA_PLATFORM"] = "xcb"
            env["XDG_SESSION_TYPE"] = "x11"
        return env

    def _launch_partition_manager(self, use_dbus_session: bool) -> None:
        env_args = [f"{k}={v}" for k, v in self._build_pm_env(True).items()]
        if os.geteuid() == 0:
            tail = ["dbus-run-session", "--", "partitionmanager"] if use_dbus_session else ["partitionmanager"]
            prog, args = "env", [*env_args, *tail]
        else:
            prog, args = "partitionmanager", []
        self.lbl_error.clear()
        self._pm_process = QProcess(self)
        self._pm_process.errorOccurred.connect(self._on_pm_error)
        self._pm_process.finished.connect(self._on_pm_exit)
        self._pm_process.start(prog, args)

    def _on_pm_error(self, error) -> None:
        if os.geteuid() == 0 and not self._pm_fallback_tried:
            self._pm_fallback_tried = True
            self._launch_partition_manager(True)
            return
        self.btn_open_pm.setEnabled(has_partition_manager())
        self.lbl_error.setText(f"Error al lanzar KDE Partition Manager ({error.name}).")

    def _on_pm_exit(self, exit_code: int, _status) -> None:
        err = bytes(self._pm_process.readAllStandardError()).decode("utf-8", errors="ignore").strip() if self._pm_process else ""
        if os.geteuid() == 0 and exit_code != 0 and not self._pm_fallback_tried:
            self._pm_fallback_tried = True
            self._launch_partition_manager(True)
            return
        self.btn_open_pm.setEnabled(has_partition_manager())
        if exit_code != 0:
            det = f": {err.splitlines()[-1]}" if err else ""
            self.lbl_error.setText(f"KDE Partition Manager cerro con codigo {exit_code}{det}")
        self.refresh_partitions()

    def _detect_mountpoint(self, part, used_mps: set[str], uefi: bool) -> str:
        cf = (part.fstype or "").lower()
        lbl = f"{getattr(part, 'label', '')} {getattr(part, 'partlabel', '')}".lower()
        tokens = {t for t in re.split(r"[^a-z0-9_]+", lbl) if t}

        if cf in ("swap", "linux-swap") or "swap" in tokens:
            cand = "swap"
        elif ("efi" in tokens or "esp" in tokens) and uefi:
            cand = "/boot/efi"
        elif cf in ("vfat", "fat32", "fat16") and not part.mountpoint:
            cand = "/boot/efi" if (uefi and "/boot/efi" not in used_mps) else "/boot"
        elif "boot" in tokens:
            cand = "/boot"
        elif any(t in tokens for t in ("root", "sinergia", "sinergialinux", "raiz")):
            cand = "/"
        elif "home" in tokens:
            cand = "/home"
        else:
            cand = ""

        if cand and cand not in used_mps:
            used_mps.add(cand)
            return cand
        return ""

    def refresh_partitions(self) -> None:
        if shutil.which("udevadm"):
            for cmd in (
                ["udevadm", "trigger", "--subsystem-match=block"],
                ["udevadm", "settle", "--timeout=5"],
            ):
                try:
                    subprocess.run(cmd, capture_output=True, text=True, check=False, timeout=6)
                except Exception:
                    pass

        prev_mp = {
            dev_path: str(c_mp.currentData() or "")
            for dev_path, c_mp, _ in self._row_widgets
        }

        try:
            self._disks = list_physical_disks()
        except Exception:
            self._disks = []
        self.combo_disk.clear()
        for d in self._disks:
            self.combo_disk.addItem(f"{d.path} - {d.model} ({d.size_human}, {d.tran})", d.path)
        self._on_disk_changed()

        try:
            self._partitions = list_partitions()
        except Exception:
            self._partitions = []
        self._partitions_by_dev = {p.path: p for p in self._partitions}
        self._row_widgets.clear()
        self.table.setRowCount(len(self._partitions))

        uefi = is_uefi_boot()
        used_mps: set[str] = set()
        detected_mps: dict[str, str] = {}
        for part in self._partitions:
            mp_guess = self._detect_mountpoint(part, used_mps, uefi)
            if not mp_guess and part.path in prev_mp and prev_mp[part.path] and prev_mp[part.path] not in used_mps:
                mp_guess = prev_mp[part.path]
                used_mps.add(mp_guess)
            detected_mps[part.path] = mp_guess

        if "/" not in used_mps:
            for part in self._partitions:
                cf = (part.fstype or "").lower()
                lbl = f"{getattr(part, 'label', '')} {getattr(part, 'partlabel', '')}".lower()
                if cf in ("ext4", "btrfs", "f2fs") and not part.mountpoint and part.path not in detected_mps.values():
                    if not any(k in lbl for k in ("efi", "boot", "home", "swap")):
                        detected_mps[part.path] = "/"
                        used_mps.add("/")
                        break

        m_bg = QColor("#3b2f12")
        m_fg = QColor("#ffd54f")
        for r, part in enumerate(self._partitions):
            dev_it = QTableWidgetItem(part.path)
            meta = [part.size, part.fstype]
            plbl = getattr(part, "partlabel", "")
            flbl = getattr(part, "label", "")
            if flbl and flbl != plbl:
                meta.append(f"etiqueta:{flbl}")
            if plbl:
                meta.append(f"part:{plbl}")
            if part.mountpoint:
                meta.append(f"EN USO en {part.mountpoint}")
            meta_it = QTableWidgetItem(" · ".join(meta))
            if part.mountpoint:
                tip = f"Particion montada en {part.mountpoint}."
                for it in (dev_it, meta_it):
                    it.setBackground(m_bg)
                    it.setForeground(m_fg)
                    it.setToolTip(tip)

            c_mp = QComboBox()
            for lbl, v in MOUNT_OPTIONS:
                c_mp.addItem(lbl, v)
            c_fs = QComboBox()
            for lbl, v in FS_OPTIONS:
                c_fs.addItem(lbl, v)

            chosen_mp = detected_mps.get(part.path, "")
            if chosen_mp:
                c_mp.setCurrentIndex(next((i for i, (_, v) in enumerate(MOUNT_OPTIONS) if v == chosen_mp), 0))

            self.table.setItem(r, 0, dev_it)
            self.table.setItem(r, 1, meta_it)
            self.table.setCellWidget(r, 2, c_mp)
            self.table.setCellWidget(r, 3, c_fs)
            for _w in (c_mp, c_fs):
                try:
                    _w.currentIndexChanged.disconnect(self._sync_disk_preview)
                except TypeError:
                    pass
                _w.currentIndexChanged.connect(self._sync_disk_preview)
            self._row_widgets.append((part.path, c_mp, c_fs))
        self._sync_disk_preview()

    def _collect_manual_entries(self):
        out = []
        for dev_path, c_mp, c_fs in self._row_widgets:
            mp = str(c_mp.currentData() or "")
            fs = str(c_fs.currentData() or "keep")
            if mp:
                out.append(ManualPartitionAssignment(device=dev_path, mountpoint=mp, fstype=fs, format_part=fs != "keep"))
        return out


    def _sync_disk_preview(self, *_args) -> None:
        disk = self._selected_disk()
        parts = getattr(self, "_partitions", None)
        if parts is None:
            try:
                from sinergia_installer.core.disks import list_partitions
                parts = list_partitions()
            except Exception:
                parts = []
        manual_map = {}
        if hasattr(self, "_collect_manual_entries"):
            try:
                for e in self._collect_manual_entries():
                    dev = e.get("device") if isinstance(e, dict) else getattr(e, "device", "")
                    if dev:
                        manual_map[dev] = e if isinstance(e, dict) else {
                            "device": dev,
                            "mountpoint": getattr(e, "mountpoint", ""),
                            "fstype": getattr(e, "fstype", ""),
                            "format_part": getattr(e, "format_part", False),
                        }
            except Exception:
                manual_map = {}

        common_kwargs = dict(
            disk=disk,
            partitions=parts,
            is_uefi=getattr(self.config.partitions, "is_uefi", True),
            auto_swap=self.chk_auto_swap.isChecked() if hasattr(self, "chk_auto_swap") else True,
            auto_swap_gib=self.spin_swap_gib.value() if hasattr(self, "spin_swap_gib") else 4,
            auto_separate_home=self.chk_auto_home.isChecked() if hasattr(self, "chk_auto_home") else False,
            root_fs=self._current_fs() if hasattr(self, "_current_fs") else "ext4",
            home_fs=self._current_fs() if hasattr(self, "_current_fs") else "ext4",
            manual_assignments=manual_map,
        )
        if hasattr(self, "preview_manual"):
            self.preview_manual.update_preview(mode="manual", **common_kwargs)
        if hasattr(self, "preview_auto"):
            self.preview_auto.update_preview(mode="auto", **common_kwargs)

    def save_and_validate(self) -> bool:
        if self.sub_stack.currentIndex() == 0:
            self._open_selected_scheme()
            return False
        uefi = is_uefi_boot()
        fs = self._current_fs()
        if self.sub_stack.currentIndex() == 2:
            d = self._selected_disk()
            errs = validate_auto_assignment(
                d.path if d else "", d.size_bytes if d else 0,
                self.chk_auto_swap.isChecked(), int(self.spin_swap_gib.value()), self.chk_auto_home.isChecked(),
            )
            if errs:
                self.lbl_error.setText("\n".join(errs))
                QMessageBox.warning(self, "Revision de particionado automatico", "\n".join(errs))
                return False
            self.lbl_error.setText("")
            pr = self.config.partitions
            pr.mode, pr.target_disk = "auto", (d.path if d else "")
            pr.auto_swap, pr.auto_swap_gib = self.chk_auto_swap.isChecked(), int(self.spin_swap_gib.value())
            pr.auto_separate_home, pr.root_fs = self.chk_auto_home.isChecked(), fs
            pr.format_root, pr.format_efi = True, True
            pr.format_home, pr.format_swap, pr.is_uefi = pr.auto_separate_home, pr.auto_swap, uefi
            return True

        entries = self._collect_manual_entries()
        errs = validate_manual_entries(entries, uefi, self._partitions_by_dev)
        if errs:
            self.lbl_error.setText("\n".join(errs))
            QMessageBox.warning(self, "Revision de particiones", "\n".join(errs))
            return False
        self.lbl_error.setText("")
        pr = self.config.partitions
        pr.mode, pr.target_disk, pr.manual_assignments, pr.is_uefi = "manual", "", entries, uefi
        re = next((e for e in entries if e.mountpoint == "/"), None)
        be = next((e for e in entries if e.mountpoint in ("/boot/efi", "/boot")), None)
        he = next((e for e in entries if e.mountpoint == "/home"), None)
        se = next((e for e in entries if e.mountpoint == "swap"), None)
        pr.root_device = re.device if re else ""
        pr.format_root = bool(re and re.format_part)
        pr.root_fs = re.fstype if re and re.format_part and re.fstype != "keep" else "ext4"
        pr.efi_device = be.device if be else ""
        pr.format_efi = bool(be and be.format_part)
        pr.home_device = he.device if he else ""
        pr.format_home = bool(he and he.format_part)
        pr.home_fs = he.fstype if he and he.format_part and he.fstype != "keep" else "ext4"
        pr.swap_device = se.device if se else ""
        pr.format_swap = bool(se and se.format_part)
        return True
