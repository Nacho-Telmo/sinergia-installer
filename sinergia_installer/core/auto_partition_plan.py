from dataclasses import dataclass

MIB = 1024 ** 2
GIB = 1024 ** 3


@dataclass(frozen=True)
class AutoPartSpec:
    name: str
    kind: str
    size_bytes: int
    label: str
    sgdisk_type: str | None = None
    sgdisk_size: str | None = None


def compute_auto_plan(
    total_bytes: int,
    *,
    is_uefi: bool = True,
    auto_swap: bool = True,
    auto_swap_gib: int = 4,
    auto_separate_home: bool = False,
    root_fs: str = "ext4",
    home_fs: str = "ext4",
) -> list[AutoPartSpec]:
    total = max(0, int(total_bytes or 0))
    remaining = total
    specs: list[AutoPartSpec] = []

    if is_uefi:
        efi_bytes = min(512 * MIB, remaining)
        specs.append(AutoPartSpec("EFI", "efi", efi_bytes, "vfat /boot/efi", "ef00", "+512M"))
        remaining -= efi_bytes
    else:
        bios_bytes = min(2 * MIB, remaining)
        specs.append(AutoPartSpec("BIOS_BOOT", "efi", bios_bytes, "bios grub", "ef02", "+2M"))
        remaining -= bios_bytes

    if auto_swap and int(auto_swap_gib) > 0 and remaining > 0:
        swap_bytes = min(int(auto_swap_gib) * GIB, remaining)
        specs.append(
            AutoPartSpec("Swap", "swap", swap_bytes, "linux-swap", "8200", f"+{int(auto_swap_gib)}G")
        )
        remaining -= swap_bytes

    if remaining > 0:
        if auto_separate_home:
            disk_gib = total // GIB
            root_gib = 40
            if disk_gib < 90:
                root_gib = disk_gib * 40 // 100
            if root_gib < 20:
                root_gib = 20
            root_bytes = min(root_gib * GIB, remaining)
            home_bytes = max(0, remaining - root_bytes)
            specs.append(AutoPartSpec("/", "root", root_bytes, root_fs, "8300", f"+{root_gib}G"))
            if home_bytes > 0:
                specs.append(AutoPartSpec("/home", "home", home_bytes, home_fs, "8302", "0"))
        else:
            specs.append(AutoPartSpec("/", "root", remaining, root_fs, "8300", "0"))

    return specs
