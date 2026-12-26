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

# Shutdown, reboot and USB eject from the IceWM menu: the commands, and the passwordless rule they need. The
# rule must be the last line (last match wins) and allow exactly these three commands.
[ "$(tail -n 1 "$R/etc/sudoers")" = '%wheel ALL=(root) NOPASSWD: /sbin/poweroff "", /sbin/reboot "", /usr/local/sbin/usbdisk-eject ""' ] || bad "the poweroff/reboot/eject rule is not the last line of /etc/sudoers"
[ "$(grep -c NOPASSWD "$R/etc/sudoers")" = 1 ] || bad "unexpected NOPASSWD rules in /etc/sudoers"
for k in reboot poweroff; do
	grep -qx "$k *= sudo -n /sbin/$k" "$R/etc/xdg/rdesk/rdesk.conf" || bad "rdesk.conf does not set the $k command"
done

# Root is locked, pi has the default password, and because that is public no SSH server may start by itself.
grep -qE '^root:[!*]' "$R/etc/shadow" || bad "root account is not locked"
grep -qx 'DEFAULT_PASSWORD=ruztpi' "$R/usr/local/sbin/ruztpi-first-boot" || bad "ruztpi-first-boot does not name the default password"
# has_password TEXT: pi's password is TEXT.
has_password() {
	hash=$(sed -n 's/^pi:\([^:]*\):.*/\1/p' "$R/etc/shadow")
	salt=$(echo "$hash" | sed -n 's/^\$6\$\([^$]*\)\$.*/\1/p')
	[ -n "$salt" ] && [ "$(printf '%s' "$1" | openssl passwd -6 -salt "$salt" -stdin)" = "$hash" ]
}
has_password ruztpi || bad "pi does not have the default password"
for l in "$R"/etc/runlevels/*/dropbear "$R"/etc/runlevels/*/sshd; do
	[ ! -L "$l" ] || bad "SSH must be off by default ($l)"
done
[ -e "$R/etc/ruztpi-first-boot" ] || bad "the first-boot password step is not armed"

# The first-boot step without a screen, so with the text prompt, on a copy of the account files:
# a new password is set, or the default one is kept, and the step disarms itself.
B=$(mktemp -d)
cp -a "$R/etc/shadow" "$R/etc/ruztpi-first-boot" "$B/"
printf '\n' | chroot "$R" /usr/local/sbin/ruztpi-first-boot >/dev/null 2>&1 || bad "ruztpi-first-boot failed without a new password"
has_password ruztpi || bad "skipping the new password did not keep the default one"
[ ! -e "$R/etc/ruztpi-first-boot" ] || bad "ruztpi-first-boot did not disarm itself after skipping"
cp -a "$B/ruztpi-first-boot" "$R/etc/"
printf 'y\nuji-Ruztpi-1\nuji-Ruztpi-1\n' | chroot "$R" /usr/local/sbin/ruztpi-first-boot >/dev/null 2>&1 || bad "ruztpi-first-boot failed"
has_password uji-Ruztpi-1 || bad "ruztpi-first-boot did not set the new password"
[ ! -e "$R/etc/ruztpi-first-boot" ] || bad "ruztpi-first-boot did not disarm itself"
cp -a "$B/shadow" "$B/ruztpi-first-boot" "$R/etc/"; rm -r "$B"; rm -f "$R/etc/shadow-"

# The desktop, the Ruztpi applications, and the splash.
for f in usr/bin/rdesk usr/bin/rfm usr/bin/rcalc usr/bin/rcontrol usr/bin/rterm usr/bin/rpad usr/bin/rpv \
         usr/bin/rpaint usr/bin/rbrowse usr/bin/rsol usr/bin/rblocks usr/bin/rmberry usr/bin/rpdf usr/bin/rclock \
         usr/bin/rapk usr/bin/rtask usr/bin/rdisk usr/bin/rplay usr/bin/rmail usr/bin/rtype usr/bin/rshare usr/bin/rarena usr/bin/rscan usr/bin/scanimage usr/bin/tesseract usr/bin/icewm usr/bin/sudo usr/bin/Xorg usr/bin/startx \
         usr/local/sbin/ruztpi-splash etc/skel/.xinitrc etc/skel/.profile etc/inittab etc/fstab; do
	[ -e "$R/$f" ] || [ -L "$R/$f" ] || bad "missing /$f"
done
chroot "$R" /usr/bin/rcontrol --help | grep -F 'welcome [USER [PASSWORD]]' >/dev/null || bad "rcontrol has no welcome window that can keep the default password (needs 0.7.0)"
grep -q 'rdesk --wm' "$R/home/pi/.xinitrc" || bad "the session does not start rdesk"
grep -q '@OS_ID@' "$R/etc/inittab" && bad "placeholder left in /etc/inittab"
[ "$(readlink "$R/bin/ls")" = uutils ] || bad "/bin/ls is not the uutils (Rust) coreutils"

# USB tethering from an Android phone: the drivers and the udev rule that starts DHCP.
K=$(ls -d "$R"/lib/modules/*/ 2>/dev/null | head -1)
for m in rndis_host cdc_ether cdc_ncm ipheth; do
  [ -n "$K" ] && find "$K" -name "$m.ko*" | grep -q . || bad "kernel module $m is missing"
done
[ -f "$R/etc/udev/rules.d/90-usb-tethering.rules" ] || bad "missing the USB tethering udev rule"
for f in usr/local/sbin/usbnet-hotplug etc/local.d/20-usbnet.start; do
  [ "$(stat -c '%a %u' "$R/$f" 2>/dev/null)" = "755 0" ] || bad "/$f must be 0755 root"
done

# Editors and file manager for the terminal.
for f in nano mc mcedit; do
  [ -e "$R/usr/bin/$f" ] || bad "missing /usr/bin/$f"
done

# USB drives: kernel drivers for vfat, exFAT and NTFS, and a mount that recognises them.
for m in exfat ntfs3; do
  [ -n "$K" ] && find "$K" -name "$m.ko*" | grep -q . || bad "kernel module $m is missing"
done
[ -n "$K" ] && grep -q '/vfat\.ko' "$K/modules.builtin" "$K/modules.dep" || bad "the kernel has no vfat driver"
[ -f "$R/bin/mount" ] && [ ! -L "$R/bin/mount" ] || bad "/bin/mount is not the util-linux mount"
for p in blkid lsblk mkfs.exfat fsck.exfat ntfsfix; do
  find "$R/bin" "$R/sbin" "$R/usr/bin" "$R/usr/sbin" -name "$p" | grep -q . || bad "$p is missing"
done

# USB drives are mounted when plugged in, and ejected from the menu.
[ -f "$R/etc/udev/rules.d/91-usb-disk.rules" ] || bad "missing the USB drive udev rule"
for f in usr/local/sbin/usbdisk-hotplug usr/local/sbin/usbdisk-eject usr/local/bin/lepas-flashdisk etc/local.d/30-usbdisk.start; do
  [ "$(stat -c '%a %u' "$R/$f" 2>/dev/null)" = "755 0" ] || bad "/$f must be 0755 root"
done

# The Data partition: tools and scripts. smoke-boot.sh tests what they do.
for f in usr/local/sbin/ruztpi-data etc/local.d/10-data.start; do
  [ "$(stat -c '%a %u' "$R/$f" 2>/dev/null)" = "755 0" ] || bad "/$f must be 0755 root"
done
for p in sfdisk partx resize2fs; do
  find "$R/sbin" "$R/usr/sbin" "$R/bin" "$R/usr/bin" -name "$p" | grep -q . || bad "$p is missing"
done
grep -qx 'DATA_START=8658944' "$R/usr/local/sbin/ruztpi-data" || bad "DATA_START changed: the Data partition of existing cards would be lost"

# neofetch and rfetch are fastfetch, with the Ruztpi logo and settings.
for f in neofetch rfetch; do
	[ "$(readlink "$R/usr/bin/$f")" = fastfetch ] || bad "/usr/bin/$f is not a link to fastfetch"
done
out=$(chroot "$R" /usr/bin/neofetch --pipe 2>&1) || bad "neofetch failed"
echo "$out" | grep -q '__\.\.--\.' && echo "$out" | grep -q 'Menyala' || bad "neofetch does not use the Ruztpi logo and settings"

# Sample files for the folders in /home/pi.
for f in Dokumen/*.docx Dokumen/*.xlsx Dokumen/*.pptx Gambar/logo-ruztpi-os.png Media/*id.mp3 Media/*en.mp3; do
  ls "$R"/usr/share/ruztpi-os/contoh/$f >/dev/null 2>&1 || bad "missing sample file $f"
done

# Indonesian by default, and no system log on the SD card.
[ "$(chroot "$R" /usr/bin/env -i /bin/sh -lc 'echo $LANG')" = id_ID.UTF-8 ] || bad "the default language is not id_ID.UTF-8"
grep -q '^SYSLOGD_OPTS=.*-C' "$R/etc/conf.d/syslog" || bad "syslog writes to the SD card"

# SSH: installed but off; host keys are never shipped in the image.
[ -x "$R/usr/sbin/dropbear" ] || bad "dropbear is not installed"
[ -x "$R/usr/lib/ssh/sftp-server" ] && [ -x "$R/usr/bin/scp" ] || bad "scp to the Pi needs sftp-server and scp"
[ ! -e "$R/etc/runlevels/default/dropbear" ] || bad "SSH must be off by default"
ls "$R"/etc/dropbear/dropbear_*_host_key >/dev/null 2>&1 && bad "SSH host keys must not be baked into the image"

# The package repository and its signing key.
grep -qx 'https://apkrepo.sutriadi.com/v[0-9.]*/main' "$R/etc/apk/repositories" || bad "apkrepo.sutriadi.com is not in /etc/apk/repositories"
[ -s "$R/etc/apk/keys/sutriadi-apkrepo.rsa.pub" ] || bad "the apkrepo public key is missing from /etc/apk/keys"

grep -q '^VERSION="' "$R/etc/ruztpi-os-release" || bad "/etc/ruztpi-os-release is missing or has no version"

[ "$fail" = 0 ] && echo "rootfs checks passed"
exit "$fail"
