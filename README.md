QEMULIVE

A pure Bash TUI for booting physical disks, USB drives, and disk images in QEMU on Linux.

Features

Zero TUI dependencies: Uses standard ANSI escape sequences in Bash 4.3+. No dialog, whiptail, or fzf needed.

Live disk scanning: Refreshes connected block devices every 2 seconds so newly plugged USB drives appear automatically.

Supported media:

Physical block devices (/dev/sdX, /dev/nvmeXn1, etc.)

Ventoy drives (detected automatically)

Image files: .iso, .img, .qcow2, .vmdk, .vdi, .vhd, .vhdx

Safety checks:

Host system drives (/, /boot, /home, etc.) are locked to read-only (snapshot=on).

Warns before booting mounted partitions and offers to unmount them.

Requires typing OUI to confirm read-write access on physical drives.

Auto-configuration:

Detects GPT/MBR partition tables to suggest UEFI (OVMF) or BIOS (SeaBIOS).

Configures RAM, CPU cores, and KVM acceleration automatically.

Saves preferences and last target in ~/.config/qemulive/config for quick relaunching.

Requirements

Bash >= 4.3

util-linux (lsblk, findmnt, blkid)

qemu-system-x86_64

ovmf / edk2-ovmf (optional, for UEFI boot)

If QEMU or OVMF is missing, the script can install them via apt, dnf, pacman, zypper, apk, or xbps.

Usage

chmod +x qemuboot.sh
./qemuboot.sh


Controls

↑ / ↓ or j / k: Move selection

Enter / →: Confirm / Next

Esc / ←: Back

Ctrl+Alt+G: Release mouse/keyboard grab in QEMU

Configuration

Settings can be changed in the Réglages menu and are stored in ~/.config/qemulive/config:

Memory: auto (available RAM minus 4 GB, clamped between 2 GB and 20 GB) or 2 GB to 32 GB

Cores: auto (all host threads) or 1 to 16

Disk bus: sata, ide, usb, nvme, virtio

GPU: virtio, std, vmware

Display: gtk, sdl

KVM: auto or off

Permissions

If your user lacks read/write access to /dev/kvm or raw block devices, QEMULIVE invokes sudo while preserving DISPLAY, WAYLAND_DISPLAY, and XAUTHORITY (and handles xhost if available) so the QEMU window can open under Wayland/X11.

last information : I propose place it in the home directory, or create an alias pointing to the correct folder so that you can call it directly.