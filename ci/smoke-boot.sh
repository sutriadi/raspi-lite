#!/bin/sh
# Boot the image in QEMU (Raspberry Pi 1 model) twice, side by side, and save screenshots: first as shipped (splash
# and password screen), then with the password step already done (desktop). QEMU's Pi 1 USB does not
# deliver key presses, so verify-rootfs.sh tests the password step itself in a chroot. Needs qemu-system-arm, device-tree-compiler, mtools, python3.
# Usage: sh ci/smoke-boot.sh image.img outdir
#
# QEMU lacks the BCM2835 ASB register block the kernel's power driver maps, so the
# device tree is patched for the emulator only (the image's own files are not touched).
set -eu
IMG="${1:?image}"; OUT="${2:?output dir}"
mkdir -p "$OUT"
OFFSET=$((4 * 1024 * 1024))   # boot partition starts at 4 MiB (see build.sh)
ROOT_OFFSET=$((OFFSET + 128 * 1024 * 1024))   # then BOOT_MB of FAT
HERE="$(cd "$(dirname "$0")" && pwd)"
export MTOOLS_SKIP_CHECK=1
for f in vmlinuz-rpi initramfs-rpi bcm2708-rpi-b-plus.dtb; do
	mcopy -n -i "$IMG@@$OFFSET" "::$f" "$OUT/$f"
done
cp "$OUT/bcm2708-rpi-b-plus.dtb" "$OUT/qemu.dtb"
fdtput -t x "$OUT/qemu.dtb" /soc/watchdog@7e100000 reg 7e100000 114
fdtput -t s "$OUT/qemu.dtb" /soc/watchdog@7e100000 reg-names pm
# boot DIR STEP: boot DIR/sd.img and wait for the screens of STEP (see screens.py).
boot() {
	qemu-system-arm -M raspi1ap -m 512 -display none \
		-kernel "$OUT/vmlinuz-rpi" -initrd "$OUT/initramfs-rpi" -dtb "$OUT/qemu.dtb" \
		-drive "file=$1/sd.img,if=sd,format=raw" \
		-append "root=LABEL=pi1root rootfstype=ext4 rootwait modules=sd-mod,mmc_block,ext4 console=ttyAMA0,115200 quiet loglevel=3 logo.nologo vt.global_cursor_default=0" \
		-serial "file:$1/serial.log" -monitor "unix:$1/mon.sock,server,nowait" &
	q=$!
	r=0
	python3 -I "$HERE/screens.py" "$1" "$q" "$2" || r=1
	kill "$q" 2>/dev/null || true
	if grep -qiE 'kernel panic|Oops:' "$1/serial.log"; then echo "FAIL: kernel panic" >&2; r=1; fi
	return "$r"
}

for step in first-boot desktop; do
	mkdir -p "$OUT/$step"
	rm -f "$OUT/$step"/*
	cp "$IMG" "$OUT/$step/sd.img"
	truncate -s 2G "$OUT/$step/sd.img"   # QEMU wants a power-of-two SD size
done
debugfs -w -R 'rm /etc/ruztpi-first-boot' "$OUT/desktop/sd.img?offset=$ROOT_OFFSET" 2>/dev/null

boot "$OUT/first-boot" first-boot & a=$!
boot "$OUT/desktop" desktop & b=$!
ok=0
wait "$a" || ok=1
wait "$b" || ok=1
cp "$OUT"/*/*.png "$OUT/" 2>/dev/null || true
rm -f "$OUT"/*/sd.img
[ "$ok" = 0 ] && echo "smoke boot passed"
exit "$ok"
