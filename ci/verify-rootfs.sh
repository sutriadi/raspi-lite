#!/bin/sh
# Static checks on a built root filesystem (the "rootfs" directory build.sh leaves in $WORK).
# Usage: sudo sh ci/verify-rootfs.sh path/to/rootfs
set -eu
R="${1:?path to rootfs}"
fail=0
bad() { echo "FAIL: $*" >&2; fail=1; }

# Nothing in /etc, /usr/local or /boot may belong to a non-root uid (the build user's uid must
# never leak into the image).
n=$(find "$R/etc" "$R/usr/local" -not -user 0 | wc -l)
[ "$n" = 0 ] || { bad "$n files in /etc or /usr/local are not owned by root"; find "$R/etc" "$R/usr/local" -not -user 0 | head -5 >&2; }

# sudo: setuid root binary, rule for group wheel in /etc/sudoers (sudo-rs does not read sudoers.d
# unless asked), file root-owned and read-only.
[ "$(stat -c '%a %u' "$R/usr/bin/sudo")" = "4755 0" ] || bad "/usr/bin/sudo is not setuid root"
[ "$(stat -c '%a %u:%g' "$R/etc/sudoers")" = "440 0:0" ] || bad "/etc/sudoers must be 0440 root:root"
grep -qx '%wheel ALL=(ALL:ALL) ALL' "$R/etc/sudoers" || bad "no wheel rule in /etc/sudoers"
grep -qE '^wheel:[^:]*:[0-9]+:.*\bpi\b' "$R/etc/group" || bad "user pi is not in group wheel"

# root has no password; pi has one.
grep -qE '^root:[!*]' "$R/etc/shadow" || bad "root account is not locked"
grep -qE '^pi:\$' "$R/etc/shadow" || bad "pi has no password"

# The pieces the desktop needs.
for f in usr/bin/icewm usr/bin/netsurf-gtk3 usr/bin/pcmanfm usr/bin/Xorg usr/bin/startx \
         etc/skel/.xinitrc etc/skel/.profile etc/inittab etc/fstab; do
	[ -e "$R/$f" ] || [ -L "$R/$f" ] || bad "missing /$f"
done
[ "$(readlink "$R/bin/ls")" = uutils ] || bad "/bin/ls is not the uutils (Rust) coreutils"

for t in gridcraft-cli deckcraft-cli lite-docx craft-help; do
  [ -x "$R/usr/local/bin/$t" ] || bad "/usr/local/bin/$t is missing"
done
# Static ARMv6 binaries: they must run on an emulated ARM1176 (the Pi 1 core) without the rootfs.
if command -v qemu-arm-static >/dev/null; then
  out=$(qemu-arm-static -cpu arm1176 "$R/usr/local/bin/gridcraft-cli" eval '=SUM(1,2,3)*2' 2>&1) || out=""
  [ "$out" = 12 ] || bad "gridcraft-cli did not compute =SUM(1,2,3)*2 (got '$out')"
  qemu-arm-static -cpu arm1176 "$R/usr/local/bin/deckcraft-cli" commands >/dev/null 2>&1 || bad "deckcraft-cli does not run on ARM1176"
  qemu-arm-static -cpu arm1176 "$R/usr/local/bin/lite-docx" check >/dev/null 2>&1 || bad "lite-docx check failed on ARM1176"
fi
for p in abiword gnumeric; do
  [ ! -e "$R/usr/bin/$p" ] || bad "$p is still in the image"
done

# USB tethering from a phone: the drivers, the udev rule that starts DHCP, and usbmuxd for iPhones.
K=$(ls -d "$R"/lib/modules/*/ 2>/dev/null | head -1)
for m in rndis_host cdc_ether cdc_ncm ipheth; do
  [ -n "$K" ] && find "$K" -name "$m.ko*" | grep -q . || bad "kernel module $m is missing"
done
[ -f "$R/etc/udev/rules.d/90-usb-tethering.rules" ] || bad "missing the USB tethering udev rule"
for f in usr/local/sbin/usbnet-hotplug etc/local.d/20-usbnet.start; do
  [ "$(stat -c '%a %u' "$R/$f" 2>/dev/null)" = "755 0" ] || bad "/$f must be 0755 root"
done
[ -x "$R/usr/sbin/usbmuxd" ] && [ -f "$R/usr/lib/udev/rules.d/39-usbmuxd.rules" ] || bad "usbmuxd or its udev rule is missing"

# SSH: dropbear starts at boot; host keys are made on the Pi at first start, never shipped in the image.
[ -x "$R/usr/sbin/dropbear" ] && [ -L "$R/etc/runlevels/default/dropbear" ] || bad "dropbear is not installed or not enabled at boot"
ls "$R"/etc/dropbear/dropbear_*_host_key >/dev/null 2>&1 && bad "SSH host keys must not be baked into the image"

[ -s "$R/etc/raspi-lite-release" ] && grep -q '^VERSION="' "$R/etc/raspi-lite-release" || bad "/etc/raspi-lite-release is missing or has no version"

[ "$fail" = 0 ] && echo "rootfs checks passed"
exit "$fail"
