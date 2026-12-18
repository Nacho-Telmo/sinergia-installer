from dataclasses import dataclass, field


@dataclass
class ManualPartitionAssignment:
    device: str
    mountpoint: str = ""   # "" | "/" | "/boot/efi" | "/boot" | "/home" | "swap"
    fstype: str = "keep"     # "keep" | "ext4" | "btrfs" | "vfat" | "swap"
    format_part: bool = False


@dataclass
class PartitionAssignment:
    mode: str = "manual"  # "manual" | "auto"
    target_disk: str = ""
    auto_swap: bool = True
    auto_swap_gib: int = 4
    auto_separate_home: bool = False

    manual_assignments: list[ManualPartitionAssignment] = field(default_factory=list)

    root_device: str = ""
    format_root: bool = True
    root_fs: str = "ext4"  # "ext4" | "btrfs"
    efi_device: str = ""
    format_efi: bool = False
    home_device: str = ""
    format_home: bool = False
    home_fs: str = "ext4"
    swap_device: str = ""
    format_swap: bool = True
    is_uefi: bool = True


@dataclass
class InstallConfig:
    install_mode: str = "offline"  # "offline" | "online"
    desktop_env: str = "plasma"    # "plasma" | "gnome" | "xfce"
    locale: str = "es_AR.UTF-8"
    keymap: str = "us"
    timezone: str = "America/Argentina/Buenos_Aires"
    hostname: str = "sinergialinux"
    full_name: str = ""
    username: str = ""
    password: str = ""
    same_password_for_root: bool = True
    root_password: str = ""
    sudo_nopasswd: bool = False
    partitions: PartitionAssignment = field(default_factory=PartitionAssignment)
    enable_bluetooth: bool = False
    enable_printing: bool = False
    enable_firewall: bool = False
    kernels: list[str] = field(default_factory=lambda: ["linux"])
    extra_packages: list[str] = field(default_factory=list)
    custom_packages: list[str] = field(default_factory=list)
    post_packages: list[str] = field(default_factory=list)
    dry_run: bool = False
