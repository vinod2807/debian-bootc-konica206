#!/usr/bin/env bash
# Regenerate the managed bootc GRUB entries in sda3's /boot/grub2/custom.cfg
# from the deployments on /dev/sda6 (Fedora BlueBuild) and /dev/sda7 (Debian bootc).
#
# The Ubuntu entries in custom.cfg are deliberately NOT managed here: they use
# Ubuntu's stable /boot/vmlinuz and /boot/vmlinuz.old symlinks and need no updates.
#
# Run from the sda3 system (it owns GRUB), normally after a bootc upgrade:
#   ~/update-konica-grub.sh [--dry-run] [--force] [--quiet]
set -euo pipefail

DEV6=/dev/sda6
SDA6_UUID=660beaae-fbd2-44a1-a014-3d54f017cbe2       # konica206 root (GRUB search)
DEV7=/dev/sda7
SDA7_UUID=bec96eaa-8dbb-4069-85c0-06f60ce7baf5                                # filled in after install
SDA3_BOOT_UUID=bdb69dd9-b75f-4f70-82f3-e387dd006d42  # sda3 /boot (identity guard)
CFG=/boot/grub2/custom.cfg
BEGIN='# BEGIN konica206 (managed by ~/update-konica-grub.sh) - do not edit between markers'
END='# END konica206 (managed by ~/update-konica-grub.sh)'

dry_run=0; force=0; quiet=0; from_sda7=0; clean_mnt7=1
for arg in "$@"; do
    case "$arg" in
        --dry-run)  dry_run=1 ;;
        --force)    force=1 ;;
        --quiet)    quiet=1 ;;
        --from-sda7) from_sda7=1 ;;   # booted from sda7; use a read-only view via $SDA7_VIEW
        *) echo "usage: $0 [--dry-run] [--force] [--quiet] [--from-sda7]" >&2; exit 2 ;;
    esac
done

if [ "$(id -u)" -eq 0 ]; then SUDO=(); else SUDO=(sudo); fi
say() { [ "$quiet" -eq 1 ] || echo "$*"; }

# Only meaningful on the sda3 system that actually owns GRUB.
if [ "$(findmnt -T /boot -no UUID 2>/dev/null | tail -1)" != "$SDA3_BOOT_UUID" ]; then
    say "Not the sda3 /boot filesystem - skipping"
    exit 0
fi
[ -r "$CFG" ] || { echo "Cannot read $CFG" >&2; exit 1; }

MNT6=$(mktemp -d /tmp/konica-grub6-XXXXXX)
if [ "$from_sda7" -eq 1 ]; then
    [ -n "${SDA7_VIEW:-}" ] || { echo "--from-sda7 requires SDA7_VIEW" >&2; exit 2; }
    MNT7="$SDA7_VIEW"
    clean_mnt7=0
else
    MNT7=$(mktemp -d /tmp/konica-grub7-XXXXXX)
fi
ENTRIES=$(mktemp)
NEWCFG=$(mktemp)
cleanup() {
    mountpoint -q "$MNT6" && "${SUDO[@]}" umount "$MNT6" >/dev/null 2>&1 || true
    if [ "$clean_mnt7" -eq 1 ]; then
        mountpoint -q "$MNT7" && "${SUDO[@]}" umount "$MNT7" >/dev/null 2>&1 || true
        rmdir "$MNT7" >/dev/null 2>&1 || true
    fi
    rmdir "$MNT6" >/dev/null 2>&1 || true
    rm -f "$ENTRIES" "$NEWCFG"
}
trap cleanup EXIT

# ---------------------------------------------------------------- sda6 (Fedora bootc)
# Intentionally disabled: sda6 now boots from bootc-maintained bootsum
# symlinks in /ostree/boot.1/default/<bootsum>/0. Regenerating here would
# reintroduce stale boot.0/<deployment-checksum> entries, and no updategrub
# run is needed for this install any more.
if false; then

"${SUDO[@]}" mount -o rw "$DEV6" "$MNT6"
DEPLOY6="$MNT6/ostree/deploy/default/deploy"
BLS6="$MNT6/boot/loader.0/entries"
[ -d "$DEPLOY6" ] || { echo "No bootc deployments found on $DEV6" >&2; exit 1; }

BASEOPTS6='root=UUID='"$SDA6_UUID"' rw intel_idle.max_cstate=1 snd_hda_intel.power_save=0 snd_hda_intel.power_save_controller=0'
oldest6=$(find "$BLS6" -maxdepth 1 -name 'ostree-*.conf' 2>/dev/null | sort | head -1)
if [ -n "$oldest6" ] && [ -r "$oldest6" ]; then
    prev=$(awk '$1=="options" {$1=""; sub(/^ /,""); print; exit}' "$oldest6")
    [ -n "$prev" ] && BASEOPTS6=$(sed -E 's/[[:space:]]*ostree=[^[:space:]]+//g' <<<"$prev")
fi

"${SUDO[@]}" mkdir -p "$BLS6"
"${SUDO[@]}" rm -f "$BLS6"/ostree-*.conf

idx=0
for dep in $(find "$DEPLOY6" -maxdepth 1 -mindepth 1 -type d -name '*.*' | sort -t. -k2,2n); do
    name=$(basename "$dep")
    sum=${name%.*}; serial=${name##*.}
    kdir=$(find "$dep/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -1)
    [ -n "$kdir" ] || { say "sda6: skip $name: no kernel modules"; continue; }
    kver=$(basename "$kdir")
    [ -f "$kdir/vmlinuz" ] && [ -f "$kdir/initramfs.img" ] || { say "sda6: skip $name: missing kernel/initramfs"; continue; }

    bootdir="$MNT6/boot/ostree/default-$sum"
    "${SUDO[@]}" mkdir -p "$bootdir"
    if [ ! -f "$bootdir/vmlinuz-$kver" ] || \
       [ "$(stat -c %s "$bootdir/vmlinuz-$kver")" != "$(stat -c %s "$kdir/vmlinuz")" ]; then
        "${SUDO[@]}" cp -f "$kdir/vmlinuz" "$bootdir/vmlinuz-$kver"
    fi
    if [ ! -f "$bootdir/initramfs-$kver.img" ] || \
       [ "$(stat -c %s "$bootdir/initramfs-$kver.img")" != "$(stat -c %s "$kdir/initramfs.img")" ]; then
        "${SUDO[@]}" cp -f "$kdir/initramfs.img" "$bootdir/initramfs-$kver.img"
    fi
    "${SUDO[@]}" chmod 644 "$bootdir/vmlinuz-$kver" "$bootdir/initramfs-$kver.img"

    linkdir="$MNT6/ostree/boot.0/default/$sum"
    "${SUDO[@]}" mkdir -p "$linkdir"
    "${SUDO[@]}" ln -sfn "../../../deploy/default/deploy/$sum.$serial" "$linkdir/0"

    conf="$BLS6/ostree-$idx.conf"
    "${SUDO[@]}" tee "$conf" >/dev/null <<EOF
title BlueBuild OS (FROM Fedora base-atomic) (ostree:$idx)
version $idx
options $BASEOPTS6 ostree=/ostree/boot.0/default/$sum/0
linux /boot/ostree/default-$sum/vmlinuz-$kver
initrd /boot/ostree/default-$sum/initramfs-$kver.img
EOF
    say "  sda6: synced $sum.$serial -> ostree-$idx.conf"
    idx=$((idx + 1))
done
[ "$idx" -gt 0 ] || { echo "No usable deployments on $DEV6" >&2; exit 1; }

for f in "$BLS6"/ostree-*.conf; do
    [ -e "$f" ] || continue
    title=$(awk '$1=="title"   {$1=""; sub(/^ /,""); print; exit}' "$f")
    linux=$(awk '$1=="linux"   {print $2; exit}' "$f")
    initrd=$(awk '$1=="initrd" {print $2; exit}' "$f")
    opts=$(awk  '$1=="options" {$1=""; sub(/^ /,""); print; exit}' "$f")
    i=$(basename "$f" .conf); i=${i#ostree-}
    [ -n "$linux" ] && [ -n "$initrd" ] || continue
    title=${title//\'/}
    printf 'sda6\t%s\t%s\t%s\t%s\t%s\n' "$i" "$title" "$linux" "$initrd" "$opts" >>"$ENTRIES"
done
fi

# ---------------------------------------------------------------- sda7 (Debian bootc)
if [ "$from_sda7" -eq 0 ]; then
    "${SUDO[@]}" mount -o rw "$DEV7" "$MNT7"
fi
# bootc has used both loader.1 and loader.0 for sda7 depending on version.
BLS7=""
for d in "$MNT7/boot/loader.0/entries" "$MNT7/boot/loader.1/entries"; do
    [ -d "$d" ] && BLS7="$d" && break
done
[ -n "$BLS7" ] || { echo "No BLS entries found on $DEV7" >&2; exit 1; }

for f in $(find "$BLS7" -maxdepth 1 -name 'ostree-*.conf' 2>/dev/null | sort -t- -k2,2n); do
    title=$(awk '$1=="title"   {$1=""; sub(/^ /,""); print; exit}' "$f")
    linux=$(awk '$1=="linux"   {print $2; exit}' "$f")
    initrd=$(awk '$1=="initrd" {print $2; exit}' "$f")
    opts=$(awk  '$1=="options" {$1=""; sub(/^ /,""); print; exit}' "$f")
    [ -n "$linux" ] && [ -n "$initrd" ] || continue

    # /boot/ostree/default-<boot-sum>/vmlinuz-<kver>  ->  deployment's /usr/lib/modules
    bootsum=$(sed -n -E 's#.*/boot/ostree/default-([^/]+)/.*#\1#p' <<<"$linux" | head -1)
    bootn=$(sed -n -E 's#.*ostree=/ostree/boot\.([0-9]+)/default/.*#\1#p' <<<"$opts" | head -1)
    [ -n "$bootn" ] || bootn=1
    dep=$(readlink -f "$MNT7/ostree/boot.$bootn/default/$bootsum/0" 2>/dev/null || true)
    # When running from sda7 itself the booted root is read-only; bootc has
    # already written the artifacts for staged deployments, so only read here.
    if [ "$from_sda7" -eq 0 ] && [ -n "$dep" ] && [ -d "$dep/usr/lib/modules" ]; then
        kdir=$(find "$dep/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -1)
        target="$MNT7$linux"
        src="$kdir/vmlinuz"
        [ -f "$target" ] || { "${SUDO[@]}" mkdir -p "$(dirname "$target")"; "${SUDO[@]}" cp -f "$src" "$target"; }
        target="$MNT7$initrd"
        src="$kdir/initramfs.img"
        [ -f "$target" ] || { "${SUDO[@]}" mkdir -p "$(dirname "$target")"; "${SUDO[@]}" cp -f "$src" "$target"; }
    fi

    i=$(basename "$f" .conf); i=${i#ostree-}
    title=${title//\'/}
    printf 'sda7\t%s\t%s\t%s\t%s\t%s\n' "$i" "$title" "$linux" "$initrd" "$opts" >>"$ENTRIES"
    say "  sda7: synced $(basename "$f")"
done

# ---------------------------------------------------------------- managed GRUB block
BLOCK=$(mktemp)
{
    echo "$BEGIN"
    while IFS=$'\t' read -r host i title linux initrd opts; do
        case "$host" in
            sda6) uuid="$SDA6_UUID"; class=fedora ;;
            sda7) uuid="$SDA7_UUID"; class=debian ;;
            *) continue ;;
        esac
        printf "menuentry '%s (%s)' --class %s --class gnu-linux --class gnu --class os --id konica206-%s-%s {\n" "$title" "$host" "$class" "$host" "$i"
        echo '    load_video'
        echo '    insmod gzio'
        echo '    insmod part_msdos'
        echo '    insmod ext2'
        echo "    search --no-floppy --fs-uuid --set=root $uuid"
        echo "    linux $linux $opts"
        echo "    initrd $initrd"
        echo '}'
        echo
    done < <(sort -t $'\t' -k1,1 -k2,2n "$ENTRIES")
    echo "$END"
} >"$BLOCK"
trap 'rm -f "$ENTRIES" "$NEWCFG" "$BLOCK"; mountpoint -q "$MNT6" && "${SUDO[@]}" umount "$MNT6" >/dev/null 2>&1 || true; if [ "$clean_mnt7" -eq 1 ]; then mountpoint -q "$MNT7" && "${SUDO[@]}" umount "$MNT7" >/dev/null 2>&1 || true; rmdir "$MNT7" >/dev/null 2>&1 || true; fi; rmdir "$MNT6" >/dev/null 2>&1 || true' EXIT

if [ "$dry_run" = 1 ]; then
    cat "$BLOCK"
    exit 0
fi

grep -qF "$BEGIN" "$CFG" && grep -qF "$END" "$CFG" || {
    echo "Managed markers missing in $CFG - refusing to rewrite it" >&2
    exit 1
}
cur=$(awk -v b="$BEGIN" -v e="$END" '$0==b,$0==e' "$CFG" | sha256sum | awk '{print $1}')
new=$(sha256sum <"$BLOCK" | awk '{print $1}')
if [ "$force" -eq 0 ] && [ "$cur" = "$new" ]; then
    say "konica206 GRUB entries already up to date"
    exit 0
fi

awk -v b="$BEGIN" -v e="$END" -v bf="$BLOCK" '
    BEGIN { while ((getline line < bf) > 0) blk = blk line ORS }
    $0 == b { inside=1; printf "%s", blk; next }
    $0 == e { inside=0; next }
    !inside { print }
' "$CFG" >"$NEWCFG"

"${SUDO[@]}" mount -o remount,rw /boot
"${SUDO[@]}" install -m 644 -o root -g root "$NEWCFG" "$CFG"
"${SUDO[@]}" mount -o remount,bind,ro /boot

say "Updated $CFG from $DEV6 and $DEV7:"
while IFS=$'\t' read -r host i title rest; do
    say "  $host/$i: $title"
done < <(sort -t $'\t' -k1,1 -k2,2n "$ENTRIES")
