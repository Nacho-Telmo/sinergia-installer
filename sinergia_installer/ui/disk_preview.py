from __future__ import annotations

from dataclasses import dataclass
from PyQt6.QtCore import Qt, QRectF
from PyQt6.QtGui import QBrush, QColor, QFont, QPainter, QPen
from PyQt6.QtWidgets import QHBoxLayout, QLabel, QSizePolicy, QVBoxLayout, QWidget


@dataclass
class DiskSegment:
    label: str
    size_bytes: int
    kind: str  # "efi" | "root" | "home" | "swap" | "windows" | "other" | "free"
    detail: str = ""


KIND_COLORS: dict[str, QColor] = {
    "efi": QColor("#d97706"),      # ámbar
    "root": QColor("#00acc1"),     # cyan Sinergia
    "home": QColor("#2e7d32"),     # verde
    "swap": QColor("#7e57c2"),     # violeta
    "windows": QColor("#1e88e5"),  # azul
    "other": QColor("#607d8b"),    # gris azulado
    "free": QColor("#2b303a"),     # espacio libre
}


def _parse_size_bytes(part) -> int:
    val = getattr(part, "size_bytes", None)
    if isinstance(val, (int, float)) and val > 0:
        return int(val)
    raw = str(getattr(part, "size", "") or "").strip().replace(",", ".")
    if not raw:
        return 0
    import re
    m = re.match(r"^([0-9]+(?:\.[0-9]+)?)\s*([KMGTP]?i?B?)?$", raw, re.I)
    if not m:
        return 0
    num = float(m.group(1))
    unit = (m.group(2) or "").upper()
    mult = {
        "": 1, "B": 1,
        "K": 1024, "KB": 1000, "KIB": 1024,
        "M": 1024**2, "MB": 1000**2, "MIB": 1024**2,
        "G": 1024**3, "GB": 1000**3, "GIB": 1024**3,
        "T": 1024**4, "TB": 1000**4, "TIB": 1024**4,
    }.get(unit, 1)
    return int(num * mult)


def _fmt_size(num_bytes: int) -> str:
    if num_bytes <= 0:
        return "0 B"
    gib = num_bytes / (1024 ** 3)
    if gib >= 1:
        return f"{gib:.1f} GiB"
    mib = num_bytes / (1024 ** 2)
    return f"{mib:.0f} MiB"


class DiskBarWidget(QWidget):
    def __init__(self, parent: QWidget | None = None) -> None:
        super().__init__(parent)
        self._segments: list[DiskSegment] = []
        self._total_bytes: int = 0
        self.setMinimumHeight(44)
        self.setMaximumHeight(52)
        self.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Fixed)

    def set_segments(self, segments: list[DiskSegment], total_bytes: int) -> None:
        self._segments = [s for s in segments if s.size_bytes > 0]
        self._total_bytes = max(total_bytes, sum(s.size_bytes for s in self._segments), 1)
        lines = [f"{s.label}: {_fmt_size(s.size_bytes)}" + (f" ({s.detail})" if s.detail else "")
                 for s in self._segments]
        self.setToolTip("\n".join(lines))
        self.update()

    def paintEvent(self, event) -> None:  # noqa: N802
        painter = QPainter(self)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)

        rect = QRectF(1, 1, self.width() - 2, self.height() - 2)
        painter.setPen(QPen(QColor("#454c59"), 1.2))
        painter.setBrush(QBrush(QColor("#1c2026")))
        painter.drawRoundedRect(rect, 6, 6)

        if not self._segments:
            painter.setPen(QColor("#9aa5b1"))
            painter.drawText(rect, Qt.AlignmentFlag.AlignCenter, "Sin datos de particiones")
            return

        # Calcular anchos proporcionales con piso visual para EFI/swap
        min_w = 26.0
        raw_widths = [max(min_w, (s.size_bytes / self._total_bytes) * rect.width()) for s in self._segments]
        scale = rect.width() / sum(raw_widths)
        widths = [w * scale for w in raw_widths]

        x = rect.left()
        font = QFont(painter.font())
        font.setPointSize(max(8, font.pointSize() - 1))
        font.setBold(True)
        painter.setFont(font)

        for seg, w in zip(self._segments, widths):
            seg_rect = QRectF(x, rect.top(), w, rect.height())
            color = KIND_COLORS.get(seg.kind, KIND_COLORS["other"])

            if seg.kind == "free":
                painter.setBrush(QBrush(color, Qt.BrushStyle.DiagCrossPattern))
            else:
                painter.setBrush(QBrush(color))

            painter.setPen(QPen(QColor("#12151a"), 1))
            painter.drawRect(seg_rect)

            if w >= 54:
                painter.setPen(QColor("#ffffff"))
                text = f"{seg.label}\n{_fmt_size(seg.size_bytes)}"
                painter.drawText(seg_rect.adjusted(4, 2, -4, -2), Qt.AlignmentFlag.AlignCenter, text)

            x += w


class DiskLayoutPreview(QWidget):
    def __init__(self, parent: QWidget | None = None) -> None:
        super().__init__(parent)
        root = QVBoxLayout(self)
        root.setContentsMargins(0, 6, 0, 6)
        root.setSpacing(6)

        self.lbl_current = QLabel("Estado actual del disco")
        self.lbl_current.setStyleSheet("font-weight: 600;")
        self.bar_current = DiskBarWidget()

        self.lbl_target = QLabel("Cómo quedará con SinergiaLinux")
        self.lbl_target.setStyleSheet("font-weight: 600;")
        self.bar_target = DiskBarWidget()

        legend = QHBoxLayout()
        legend.setSpacing(12)
        for text, kind in [
            ("EFI", "efi"),
            ("Raíz (/)", "root"),
            ("/home", "home"),
            ("Swap", "swap"),
            ("Windows/Otro", "windows"),
            ("Libre", "free"),
        ]:
            dot = QLabel("■")
            dot.setStyleSheet(f"color: {KIND_COLORS[kind].name()};")
            lbl = QLabel(text)
            lbl.setStyleSheet("color: #c5ccd4; font-size: 11px;")
            legend.addWidget(dot)
            legend.addWidget(lbl)
        legend.addStretch()

        root.addWidget(self.lbl_current)
        root.addWidget(self.bar_current)
        root.addWidget(self.lbl_target)
        root.addWidget(self.bar_target)
        root.addLayout(legend)

    @staticmethod
    def _classify_existing(part) -> str:
        fstype = (getattr(part, "fstype", "") or "").lower()
        mp = (getattr(part, "mountpoint", "") or "").lower()
        if mp in ("/boot/efi", "/efi") or fstype in ("vfat", "fat32"):
            return "efi"
        if mp == "/":
            return "root"
        if mp == "/home":
            return "home"
        if fstype == "swap" or mp == "swap":
            return "swap"
        if fstype in ("ntfs", "exfat"):
            return "windows"
        return "other"

    def update_preview(
        self,
        disk,
        partitions: list,
        mode: str,
        *,
        is_uefi: bool = True,
        auto_swap: bool = True,
        auto_swap_gib: int = 4,
        auto_separate_home: bool = False,
        root_fs: str = "ext4",
        home_fs: str = "ext4",
        manual_assignments: dict | None = None,
    ) -> None:
        if disk is None:
            self.bar_current.set_segments([], 1)
            self.bar_target.set_segments([], 1)
            return

        total = int(getattr(disk, "size_bytes", 0) or 0)
        disk_path = getattr(disk, "path", "")
        disk_parts = [p for p in partitions if getattr(p, "parent", "") == disk_path or getattr(p, "path", "").startswith(disk_path)]

        # 1. Barra superior: estado actual
        current_segs: list[DiskSegment] = []
        used = 0
        for p in disk_parts:
            sz = _parse_size_bytes(p)
            if sz <= 0:
                continue
            used += sz
            name = getattr(p, "name", "") or getattr(p, "path", "").split("/")[-1]
            fstype = getattr(p, "fstype", "") or "raw"
            current_segs.append(DiskSegment(name, sz, self._classify_existing(p), fstype))
        if total > used:
            current_segs.append(DiskSegment("Libre", total - used, "free", "sin asignar"))
        self.lbl_current.setText(f"Estado actual — {disk_path} ({_fmt_size(total)})")
        self.bar_current.set_segments(current_segs, total)

        # 2. Barra inferior: simulación según modo
        target_segs: list[DiskSegment] = []
        if mode == "auto":
            remaining = total
            if is_uefi:
                efi_sz = min(512 * 1024 * 1024, remaining)
                target_segs.append(DiskSegment("EFI", efi_sz, "efi", "vfat /boot/efi"))
                remaining -= efi_sz
            if auto_swap and remaining > 0:
                swap_sz = min(int(auto_swap_gib) * (1024 ** 3), remaining)
                target_segs.append(DiskSegment("Swap", swap_sz, "swap", "linux-swap"))
                remaining -= swap_sz
            if remaining > 0:
                if auto_separate_home:
                    root_sz = int(remaining * 0.45)
                    home_sz = remaining - root_sz
                    target_segs.append(DiskSegment("/", root_sz, "root", root_fs))
                    target_segs.append(DiskSegment("/home", home_sz, "home", home_fs))
                else:
                    target_segs.append(DiskSegment("/", remaining, "root", root_fs))
            self.lbl_target.setText(f"Resultado con SinergiaLinux (Automático — borrar {disk_path})")
        else:
            assignments = manual_assignments or {}
            used_m = 0
            for p in disk_parts:
                sz = _parse_size_bytes(p)
                if sz <= 0:
                    continue
                used_m += sz
                dev = getattr(p, "path", "")
                cfg = assignments.get(dev)
                name = getattr(p, "name", "") or dev.split("/")[-1]
                if cfg and cfg.get("mountpoint"):
                    mp = cfg["mountpoint"]
                    fs = cfg.get("fstype") or getattr(p, "fstype", "")
                    kind = {
                        "/boot/efi": "efi",
                        "/boot": "efi",
                        "/": "root",
                        "/home": "home",
                        "swap": "swap",
                    }.get(mp, self._classify_existing(p))
                    tag = f"{mp} (formatear)" if cfg.get("format_part") else f"{mp} (conservar)"
                    target_segs.append(DiskSegment(mp, sz, kind, f"{fs} · {tag}"))
                else:
                    target_segs.append(DiskSegment(name, sz, self._classify_existing(p), "sin asignar"))
            if total > used_m:
                target_segs.append(DiskSegment("Libre", total - used_m, "free", "sin asignar"))
            self.lbl_target.setText(f"Resultado con SinergiaLinux (Manual — {disk_path})")

        self.bar_target.set_segments(target_segs, total)
