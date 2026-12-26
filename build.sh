#!/bin/sh
# Build the Ruztpi OS SD card image for Raspberry Pi 1 (BCM2835, ARMv6): Alpine Linux armhf
# with Ruztpi Desktop and its applications from apkrepo.
#
# Requirements on the build machine (any Linux, x86_64 or arm):
#   - root (for chroot and file ownership)
#   - qemu-user-static with binfmt registered for ARM (Debian/Ubuntu:
#     apt install qemu-user-static binfmt-support)
#   - curl, tar, sfdisk, mkfs.vfat (dosfstools), mtools, mke2fs (e2fsprogs >= 1.43)
#   - the boot splash program, built first:
#     cargo build --release --target arm-unknown-linux-musleabihf --manifest-path splash/Cargo.toml
#     with CARGO_TARGET_ARM_UNKNOWN_LINUX_MUSLEABIHF_LINKER=rust-lld
#
# Usage: sudo [OS_VERSION=v0.1.0] ./build.sh [output.img]
# The name comes from os.conf. The version is recorded in /etc/<id>-release and the login message.
set -eu

ALPINE_VER="${ALPINE_VER:-3.25}"
MIRROR="${MIRROR:-https://dl-cdn.alpinelinux.org/alpine}"
APKREPO="${APKREPO:-https://apkrepo.sutriadi.com}"
OS_VERSION="${OS_VERSION:-dev}"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/os.conf"
OUT="${1:-$OS_ID.img}"
SPLASH="${SPLASH:-$HERE/splash/target/arm-unknown-linux-musleabihf/release/ruztpi-splash}"
WORK="${WORK:-$(mktemp -d /tmp/pi1build.XXXXXX)}"
ROOT="$WORK/rootfs"
BOOT_MB=128

# Packages, grouped. Rust-written tools are marked (rs).
PKGS_BASE="alpine-base openrc busybox-openrc busybox-mdev-openrc eudev eudev-openrc
  linux-rpi raspberrypi-bootloader mkinitfs
  e2fsprogs e2fsprogs-extra dosfstools sfdisk partx
  chrony tzdata zram-init dbus dbus-x11 ca-certificates
  alsa-utils alsa-lib
  dropbear dropbear-openrc dropbear-scp openssh-sftp-server
  nano mc"
# USB drives: vfat, exFAT and NTFS are read and written by the kernel's own drivers. These packages
# recognise the filesystem type (util-linux mount, blkid, lsblk) and check or format it.
PKGS_FS="mount blkid lsblk exfatprogs ntfs-3g-progs"
PKGS_RUST="uutils-coreutils sudo-rs ripgrep fd bat eza bottom helix"   # (rs)
PKGS_X="xorg-server xf86-video-fbdev xf86-input-libinput xinit xrdb setxkbmap xset xsetroot
  icewm font-dejavu xdg-utils"
PKGS_APPS="xterm freerdp htop fastfetch"
# Ruztpi Desktop and its applications, from apkrepo. Every Ruztpi application goes in the image except
# the ArtCraft series (ruztpi-wordcraft, ruztpi-gridcraft, ruztpi-deckcraft); see CLAUDE.md.
PKGS_RUZTPI="rdesk rfm rcalc rcontrol rterm rpad rpv rpaint rbrowse rsol rblocks rmberry rpdf
  rclock rapk rtask rdisk rplay rmail rtype rshare rarena rscan"

EXTRA_PKGS="${EXTRA_PKGS:-}"
PKGS="$PKGS_BASE $PKGS_FS $PKGS_RUST $PKGS_X $PKGS_APPS $PKGS_RUZTPI $EXTRA_PKGS"

log() { printf '\n==> %s\n' "$*"; }

[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
[ -x "$SPLASH" ] || { echo "splash program not built: $SPLASH (see the top of this script)" >&2; exit 1; }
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
# The Ruztpi package repository. It is public; trust comes from the signed
# APKINDEX, so its public key (overlay/etc/apk/keys/sutriadi-apkrepo.rsa.pub) is installed with the overlay.
echo "$APKREPO/v$ALPINE_VER/main" >> "$ROOT/etc/apk/repositories"
# apk already checks that repository's signature while the packages below are installed, before the
# overlay is copied, so the key has to be in place now.
mkdir -p "$ROOT/etc/apk/keys"
cp "$HERE/overlay/etc/apk/keys/"*.rsa.pub "$ROOT/etc/apk/keys/"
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

log "Applying overlay"
# Never carry the build user's uid/gid into the image: files in /etc and /usr/local/bin that are
# owned by uid 1000 would belong to user "pi" on the Pi and allow privilege escalation.
cp -a --no-preserve=ownership "$HERE/overlay/." "$ROOT/"
install -m 0755 "$SPLASH" "$ROOT/usr/local/sbin/ruztpi-splash"
install -D -m 0644 "$HERE/splash/splash.ppm" "$ROOT/usr/share/$OS_ID/splash.ppm"
sed -i "s|@OS_ID@|$OS_ID|g" "$ROOT/etc/inittab"
chown -R 0:0 "$ROOT/etc" "$ROOT/usr/local" "$ROOT/usr/share/$OS_ID"
chmod 0755 "$ROOT/usr/local/bin/"* "$ROOT/usr/local/sbin/"* "$ROOT/etc/local.d/"*.start

# The system summary (overlay/etc/xdg/fastfetch) under the name people know, and under our own.
ln -s fastfetch "$ROOT/usr/bin/neofetch"
ln -s fastfetch "$ROOT/usr/bin/rfetch"

log "Recording version $OS_VERSION"
printf 'NAME="%s"\nID=%s\nVERSION="%s"\nBASE="Alpine Linux %s"\nHOME_URL="%s"\n' \
	"$OS_NAME" "$OS_ID" "$OS_VERSION" "$ALPINE_VER" "$OS_URL" > "$ROOT/etc/$OS_ID-release"
cat > "$ROOT/etc/motd" <<EOF
$OS_NAME $OS_VERSION (Alpine Linux armhf)
Pasang aplikasi: sudo apk add <nama>   Perbarui: sudo apk update && sudo apk upgrade
SSH mati. Menyalakan: sudo rc-update add dropbear && sudo rc-service dropbear start
EOF
echo "$OS_NAME" > "$ROOT/etc/ruztpi-name"
# The first login shows the welcome step before anything else (usr/local/bin/autologin).
touch "$ROOT/etc/ruztpi-first-boot"
chmod 0644 "$ROOT/etc/$OS_ID-release" "$ROOT/etc/motd" "$ROOT/etc/ruztpi-name" "$ROOT/etc/ruztpi-first-boot"

log "Configuring system"
DEFAULT_PASSWORD=$(sed -n 's/^DEFAULT_PASSWORD=//p' "$HERE/overlay/usr/local/sbin/ruztpi-first-boot")
chroot "$ROOT" /usr/bin/env DEFAULT_PASSWORD="$DEFAULT_PASSWORD" /bin/sh -eu <<'EOF'
for s in devfs dmesg; do rc-update add $s sysinit; done
for s in udev udev-trigger udev-settle; do rc-update add $s sysinit; done
for s in modules sysctl hostname bootmisc syslog swclock networking seedrng; do rc-update add $s boot; done
for s in udev-postmount chronyd dbus zram-init local; do rc-update add $s default; done
for s in mount-ro killprocs savecache; do rc-update add $s shutdown; done

# sudo-rs only reads /etc/sudoers; the rule lives there, root-owned and read-only
printf 'root ALL=(ALL:ALL) ALL\n%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers
# Lets the desktop shut down, reboot and eject USB drives without a password. Must come after the %wheel
# rule (last match wins); the trailing "" allows no arguments at all.
echo '%wheel ALL=(root) NOPASSWD: /sbin/poweroff "", /sbin/reboot "", /usr/local/sbin/usbdisk-eject ""' >> /etc/sudoers
chmod 0440 /etc/sudoers
adduser -D -s /bin/ash -G users pi
for g in wheel audio video input netdev; do addgroup pi $g 2>/dev/null || true; done
# The default password is public, so SSH stays off until the owner turns it on. Root has none.
echo "pi:$DEFAULT_PASSWORD" | chpasswd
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
# The image must end before the Data partition, or rewriting it would damage the user's files.
DATA_START=$(sed -n 's/^DATA_START=//p' "$HERE/overlay/usr/local/sbin/ruztpi-data")
[ $((IMG_MB * 2048)) -le "$DATA_START" ] || { echo "image (${IMG_MB} MB) reaches into the Data partition" >&2; exit 1; }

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
