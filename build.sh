#!/bin/sh
# Build an SD card image for Raspberry Pi 1 (BCM2835, ARMv6) based on
# Alpine Linux armhf, with an IceWM desktop.
#
# Requirements on the build machine (any Linux, x86_64 or arm):
#   - root (for chroot and file ownership)
#   - qemu-user-static with binfmt registered for ARM (Debian/Ubuntu:
#     apt install qemu-user-static binfmt-support)
#   - curl, tar, sfdisk, mkfs.vfat (dosfstools), mtools, mke2fs (e2fsprogs >= 1.43)
#
# Usage: sudo [RASPI_LITE_VERSION=v0.1.0] ./build.sh [output.img]
# The version is recorded in /etc/raspi-lite-release and shown in the login message.
set -eu

ALPINE_VER="${ALPINE_VER:-3.25}"
MIRROR="${MIRROR:-https://dl-cdn.alpinelinux.org/alpine}"
OUT="${1:-pi1-desktop.img}"
RASPI_LITE_VERSION="${RASPI_LITE_VERSION:-dev}"
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="${WORK:-$(mktemp -d /tmp/pi1build.XXXXXX)}"
ROOT="$WORK/rootfs"
BOOT_MB=128

# Packages, grouped. Rust-written tools are marked (rs).
PKGS_BASE="alpine-base openrc busybox-openrc busybox-mdev-openrc eudev eudev-openrc
  linux-rpi raspberrypi-bootloader mkinitfs
  e2fsprogs e2fsprogs-extra dosfstools cloud-utils-growpart sfdisk
  chrony tzdata zram-init dbus dbus-x11 ca-certificates
  alsa-utils alsa-lib
  usbmuxd usbmuxd-udev libimobiledevice-progs
  dropbear dropbear-openrc"   # iPhone USB tethering (pairing via usbmuxd)
PKGS_RUST="uutils-coreutils sudo-rs ripgrep fd bat eza bottom helix"   # (rs)
PKGS_X="xorg-server xf86-video-fbdev xf86-input-libinput xinit xrdb setxkbmap xset xsetroot
  icewm font-dejavu adwaita-icon-theme xdg-utils"
PKGS_APPS="xterm pcmanfm mousepad netsurf dillo
  mupdf-x11 gpicview mpg123 freerdp htop"

# ARMv6 command-line tools from the Craft "lite" ports (built and checked by their own workflows).
# Pinned releases; each file is verified against the SHA256SUMS-cli published with it.
GRIDCRAFT_VER="${GRIDCRAFT_VER:-v0.1.0}"   # isutriadi/gridcraft-lite: gridcraft-cli (spreadsheets)
DECKCRAFT_VER="${DECKCRAFT_VER:-v0.1.0}"   # isutriadi/deckcraft-lite: deckcraft-cli (presentations)
WORDCRAFT_VER="${WORDCRAFT_VER:-v0.1.0}"   # isutriadi/wordcraft-lite: lite_docx (DOCX <-> text)

EXTRA_PKGS="${EXTRA_PKGS:-}"
PKGS="$PKGS_BASE $PKGS_RUST $PKGS_X $PKGS_APPS $EXTRA_PKGS"

log() { printf '\n==> %s\n' "$*"; }

[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
if [ "$(uname -m)" != armv6l ] && [ "$(uname -m)" != armv7l ]; then
	grep -q '^enabled' /proc/sys/fs/binfmt_misc/qemu-arm 2>/dev/null || {
		echo "binfmt for qemu-arm is not enabled" >&2; exit 1; }
fi

mkdir -p "$ROOT" "$WORK/dl"
cd "$WORK"

log "Fetching apk.static ($ALPINE_VER)"
HOSTARCH="$(uname -m)"; [ "$HOSTARCH" = armv6l ] && HOSTARCH=armhf
curl -fsSL "$MIRROR/v$ALPINE_VER/main/$HOSTARCH/APKINDEX.tar.gz" | tar xzO APKINDEX > dl/APKINDEX
APKV="$(awk '$0=="P:apk-tools-static"{f=1;next} f&&/^V:/{print substr($0,3);exit}' dl/APKINDEX)"
curl -fsSL "$MIRROR/v$ALPINE_VER/main/$HOSTARCH/apk-tools-static-$APKV.apk" | tar xz -C dl sbin/apk.static 2>/dev/null
APK="$WORK/dl/sbin/apk.static"
REPOS="-X $MIRROR/v$ALPINE_VER/main -X $MIRROR/v$ALPINE_VER/community"

log "Bootstrapping keys"
# alpine-keys is fetched unsigned once; every later package is verified with it.
$APK --arch armhf $REPOS -U --allow-untrusted --root "$ROOT" --initdb add alpine-keys

mkdir -p "$ROOT/etc/apk" "$ROOT/etc/mkinitfs"
printf '%s\n' "$MIRROR/v$ALPINE_VER/main" "$MIRROR/v$ALPINE_VER/community" > "$ROOT/etc/apk/repositories"
# initramfs only needs to find an ext4 root on the SD card
echo 'features="base ext4 mmc"' > "$ROOT/etc/mkinitfs/mkinitfs.conf"

log "Installing packages"
# /proc and /dev are needed by some install scripts
mkdir -p "$ROOT/proc" "$ROOT/dev" "$ROOT/sys"
mount -t proc proc "$ROOT/proc"
mount --bind /dev "$ROOT/dev"
trap 'umount "$ROOT/proc" "$ROOT/dev" 2>/dev/null || true' EXIT
# shellcheck disable=SC2086
$APK --arch armhf --root "$ROOT" -U --no-cache add $PKGS

log "Fetching the Craft ARMv6 tools"
fetch_tool() {  # repo version asset installed-name
  d="$WORK/tools/$1"; mkdir -p "$d"
  for f in "$3" SHA256SUMS-cli; do
    curl -fsSL -o "$d/$f" "https://github.com/isutriadi/$1/releases/download/$2/$f"
  done
  (cd "$d" && grep " $3\$" SHA256SUMS-cli | sha256sum -c -)
  install -D -m 0755 "$d/$3" "$ROOT/usr/local/bin/$4"
}
fetch_tool gridcraft-lite "$GRIDCRAFT_VER" gridcraft-cli-armv6-musl gridcraft-cli
fetch_tool deckcraft-lite "$DECKCRAFT_VER" deckcraft-cli-armv6-musl deckcraft-cli
fetch_tool wordcraft-lite "$WORDCRAFT_VER" lite_docx-armv6-musl lite-docx

log "Applying overlay"
# Never carry the build user's uid/gid into the image: files in /etc and /usr/local/bin that are
# owned by uid 1000 would belong to user "pi" on the Pi and allow privilege escalation.
cp -a --no-preserve=ownership "$HERE/overlay/." "$ROOT/"
chown -R 0:0 "$ROOT/etc" "$ROOT/usr/local"
chmod 0755 "$ROOT/usr/local/bin/"* "$ROOT/usr/local/sbin/"* "$ROOT/etc/local.d/"*.start

log "Recording version $RASPI_LITE_VERSION"
printf 'NAME="raspi-lite"\nVERSION="%s"\nBASE="Alpine Linux %s"\n' "$RASPI_LITE_VERSION" "$ALPINE_VER" > "$ROOT/etc/raspi-lite-release"
printf 'GRIDCRAFT_LITE="%s"\nDECKCRAFT_LITE="%s"\nWORDCRAFT_LITE="%s"\n' "$GRIDCRAFT_VER" "$DECKCRAFT_VER" "$WORDCRAFT_VER" >> "$ROOT/etc/raspi-lite-release"
printf '\nraspi-lite %s\n' "$RASPI_LITE_VERSION" >> "$ROOT/etc/motd"
chmod 0644 "$ROOT/etc/raspi-lite-release" "$ROOT/etc/motd"

log "Configuring system"
chroot "$ROOT" /bin/sh -eu <<'EOF'
for s in devfs dmesg; do rc-update add $s sysinit; done
for s in udev udev-trigger udev-settle; do rc-update add $s sysinit; done
for s in modules sysctl hostname bootmisc syslog swclock networking seedrng; do rc-update add $s boot; done
for s in udev-postmount chronyd dbus dropbear zram-init local; do rc-update add $s default; done
for s in mount-ro killprocs savecache; do rc-update add $s shutdown; done

# sudo-rs only reads /etc/sudoers; the rule lives there, root-owned and read-only
printf 'root ALL=(ALL:ALL) ALL\n%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers
chmod 0440 /etc/sudoers
adduser -D -s /bin/ash -G users pi
for g in wheel audio video input netdev; do addgroup pi $g 2>/dev/null || true; done
echo 'pi:raspberry' | chpasswd
passwd -l root
cp -a /etc/skel/. /home/pi/ 2>/dev/null || true
chown -R pi:pi /home/pi 2>/dev/null || chown -R pi /home/pi
ln -sf /usr/share/zoneinfo/Asia/Makassar /etc/localtime
EOF

log "Building partitions"
umount "$ROOT/proc" "$ROOT/dev"; trap - EXIT
mkdir -p "$WORK/bootfs"
mv "$ROOT/boot/"* "$WORK/bootfs/"
cp "$HERE/boot/"* "$WORK/bootfs/"
# FAT cannot hold the "boot -> ." symlink; config.txt points at the files directly
rm -f "$WORK/bootfs/boot"

ROOT_MB=$(( $(du -sm "$ROOT" | cut -f1) * 13 / 10 + 200 ))
IMG_MB=$(( 4 + BOOT_MB + ROOT_MB ))

truncate -s 0 "$OUT"; truncate -s "${IMG_MB}M" "$OUT"
printf 'label: dos\nstart=8192, size=%s, type=c, bootable\nstart=%s, type=83\n' \
	$((BOOT_MB * 2048)) $((8192 + BOOT_MB * 2048)) | sfdisk -q "$OUT"

rm -f "$WORK/boot.vfat"
mkfs.vfat -n PI1BOOT -C "$WORK/boot.vfat" $((BOOT_MB * 1024)) >/dev/null
MTOOLS_SKIP_CHECK=1 mcopy -s -i "$WORK/boot.vfat" "$WORK/bootfs/"* ::/
dd if="$WORK/boot.vfat" of="$OUT" bs=1M seek=4 conv=notrunc status=none

rm -f "$WORK/root.ext4"
mke2fs -q -t ext4 -L pi1root -O ^metadata_csum_seed -d "$ROOT" "$WORK/root.ext4" "${ROOT_MB}M"
dd if="$WORK/root.ext4" of="$OUT" bs=1M seek=$((4 + BOOT_MB)) conv=notrunc status=none

log "Done: $OUT (${IMG_MB} MB). Root filesystem used: $(du -sm "$ROOT" | cut -f1) MB"
echo "Work dir: $WORK"
