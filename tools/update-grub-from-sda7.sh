#!/usr/bin/env bash
# Run this while booted into Debian on /dev/sda7, after `sudo bootc upgrade`.
# It regenerates the managed GRUB block on sda3 for BOTH bootc installs.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"

SDA3=/dev/sda3
mnt3=$(findmnt -no TARGET "$SDA3" 2>/dev/null | head -1 || true)
if [ -n "$mnt3" ]; then
    mount -o remount,rw "$mnt3"
else
    mnt3=$(mktemp -d /tmp/sda3-XXXXXX)
    mount -o ro "$SDA3" "$mnt3"
    mount -o remount,rw "$mnt3"
fi
script3="$mnt3/ostree/deploy/default/var/lib/konica-grub/update-konica-grub.sh"
[ -x "$script3" ] || { echo "Cannot find $script3" >&2; exit 1; }

view=$(mktemp -d /var/tmp/sda7view-XXXXXX)
cleanup() {
    umount "$view/boot" 2>/dev/null || true
    umount "$view/ostree" 2>/dev/null || true
    rmdir "$view/boot" "$view/ostree" "$view" 2>/dev/null || true
}
trap cleanup EXIT

unshare -m --propagation private bash -c '
    set -e
    mnt3="$1"; script3="$2"; view="$3"
    mkdir -p "$view/boot" "$view/ostree"
    # Capture a read-only view of the running sda7 root BEFORE /boot is replaced.
    mount --bind /boot "$view/boot"
    mount --bind /ostree "$view/ostree"
    # Make sda3\x27s /boot appear as /boot so the script\x27s identity guard passes.
    mount --bind "$mnt3/boot" /boot
    SDA7_VIEW="$view" "$script3" --from-sda7 --force
' bash "$mnt3" "$script3" "$view"

echo
echo "Done. Reboot and select a GRUB entry:"
echo "  - Debian GNU/Linux 13 (trixie) (sda7)"
echo "  - BlueBuild OS ... (sda6)"
echo "Verify afterwards with: cat /etc/os-release ; bootc status"
