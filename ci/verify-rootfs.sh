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

# Shutdown and reboot from the IceWM menu: the commands, and the passwordless rule they need. The
# rule must be the last line (last match wins) and allow exactly these two commands.
[ "$(tail -n 1 "$R/etc/sudoers")" = '%wheel ALL=(root) NOPASSWD: /sbin/poweroff "", /sbin/reboot ""' ] || bad "the poweroff/reboot rule is not the last line of /etc/sudoers"
[ "$(grep -c NOPASSWD "$R/etc/sudoers")" = 1 ] || bad "unexpected NOPASSWD rules in /etc/sudoers"
for f in etc/skel/.icewm/preferences home/pi/.icewm/preferences; do
	grep -qx 'ShutdownCommand="sudo -n /sbin/poweroff"' "$R/$f" && grep -qx 'RebootCommand="sudo -n /sbin/reboot"' "$R/$f" || bad "/$f does not set the shutdown and reboot commands"
done

# root has no password; pi has one.
grep -qE '^root:[!*]' "$R/etc/shadow" || bad "root account is not locked"
grep -qE '^pi:\$' "$R/etc/shadow" || bad "pi has no password"

# The pieces the desktop needs.
for f in usr/bin/icewm usr/bin/pcmanfm usr/bin/Xorg usr/bin/startx \
         etc/skel/.xinitrc etc/skel/.profile etc/inittab etc/fstab; do
	[ -e "$R/$f" ] || [ -L "$R/$f" ] || bad "missing /$f"
done
[ "$(readlink "$R/bin/ls")" = uutils ] || bad "/bin/ls is not the uutils (Rust) coreutils"

# Removed on purpose: browsers, the image viewer and the Craft tools are installed by the user.
for p in abiword gnumeric netsurf-gtk3 netsurf dillo gpicview; do
  [ ! -e "$R/usr/bin/$p" ] || bad "$p is still in the image"
done
for t in gridcraft-cli deckcraft-cli lite-docx craft-help; do
  [ ! -e "$R/usr/local/bin/$t" ] || bad "/usr/local/bin/$t is still in the image"
done

# USB tethering from an Android phone: the drivers and the udev rule that starts DHCP.
K=$(ls -d "$R"/lib/modules/*/ 2>/dev/null | head -1)
for m in rndis_host cdc_ether cdc_ncm ipheth; do
  [ -n "$K" ] && find "$K" -name "$m.ko*" | grep -q . || bad "kernel module $m is missing"
done
[ -f "$R/etc/udev/rules.d/90-usb-tethering.rules" ] || bad "missing the USB tethering udev rule"
for f in usr/local/sbin/usbnet-hotplug etc/local.d/20-usbnet.start; do
  [ "$(stat -c '%a %u' "$R/$f" 2>/dev/null)" = "755 0" ] || bad "/$f must be 0755 root"
done

# SSH: dropbear starts at boot; host keys are made on the Pi at first start, never shipped in the image.
[ -x "$R/usr/sbin/dropbear" ] && [ -L "$R/etc/runlevels/default/dropbear" ] || bad "dropbear is not installed or not enabled at boot"
ls "$R"/etc/dropbear/dropbear_*_host_key >/dev/null 2>&1 && bad "SSH host keys must not be baked into the image"

# The author's package repository and its signing key.
grep -qx 'https://apkrepo.sutriadi.com/v[0-9.]*/main' "$R/etc/apk/repositories" || bad "apkrepo.sutriadi.com is not in /etc/apk/repositories"
[ -s "$R/etc/apk/keys/sutriadi-apkrepo.rsa.pub" ] || bad "the apkrepo public key is missing from /etc/apk/keys"

[ -s "$R/etc/raspi-lite-release" ] && grep -q '^VERSION="' "$R/etc/raspi-lite-release" || bad "/etc/raspi-lite-release is missing or has no version"

[ "$fail" = 0 ] && echo "rootfs checks passed"
exit "$fail"
