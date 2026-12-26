#!/bin/sh
# Boot the image in QEMU (Raspberry Pi 1 model) and save screenshots: as shipped (splash and welcome
# window) and with the password step already done (desktop). The cards also test the Data
# partition: a new card, a small one, one with foreign data, the first one rewritten, and the system on a USB drive.
# QEMU's Pi 1 USB does not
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
	root=LABEL=pi1root usb=
	# With usb.img there, the system runs from that USB drive and sd.img only starts it. The dwc_otg
	# options are for the emulator, which has no FIQ.
	if [ -f "$1/usb.img" ]; then
		root="/dev/sda2 dwc_otg.fiq_enable=0 dwc_otg.fiq_fsm_enable=0"
		usb="-drive if=none,id=usb,file=$1/usb.img,format=raw -device usb-storage,drive=usb"
	fi
	# shellcheck disable=SC2086
	qemu-system-arm -M raspi1ap -m 512 -display none \
		-kernel "$OUT/vmlinuz-rpi" -initrd "$OUT/initramfs-rpi" -dtb "$OUT/qemu.dtb" \
		-drive "file=$1/sd.img,if=sd,format=raw" \
		-append "root=$root rootfstype=ext4 rootwait modules=sd-mod,mmc_block,ext4 console=ttyAMA0,115200 quiet loglevel=3 logo.nologo vt.global_cursor_default=0" \
		-serial "file:$1/serial.log" -monitor "unix:$1/mon.sock,server,nowait" $usb &
	q=$!
	r=0
	python3 -I "$HERE/screens.py" "$1" "$q" "$2" || r=1
	kill "$q" 2>/dev/null || true
	if grep -qiE 'kernel panic|Oops:' "$1/serial.log"; then echo "FAIL: kernel panic" >&2; r=1; fi
	return "$r"
}

# Reports on the serial port what became of the Data partition, and uses it as user pi would.
cat > "$OUT/99-ci.start" <<'EOT'
#!/bin/sh
{
	echo
	echo "CI-LOGO $(head -c 10 /home/pi/Gambar/logo-ruztpi-os.png | tr -cd 'a-zA-Z-')"
	echo "CI-DATA $(grep ' /home/pi/Data ' /proc/mounts | cut -d' ' -f1,3)"
	echo "CI-ROOT $(cat /sys/dev/block/$(mountpoint -d /)/size) $(df -Pm / | awk 'NR==2{print $2}')"
	echo "CI-LINK $(readlink /home/pi/Dokumen)"
	echo "CI-SAMPLE $(ls -L /home/pi/Gambar/logo-ruztpi-os.png /home/pi/Media/*.mp3 2>/dev/null | wc -l) $(ls /home/pi/Dokumen/*.docx /home/pi/Dokumen/*.xlsx /home/pi/Dokumen/*.pptx 2>/dev/null | wc -l)"
	echo "CI-MUSIC $(cat /home/pi/Media/lagu-lama.txt 2>/dev/null) $([ -e /home/pi/Data/Musik ] && echo Musik)"
	echo "CI-OLD $(cat /home/pi/Dokumen/uji.txt 2>/dev/null)"
	su pi -c 'echo isi-lama > /tmp/uji.txt && cp -p /tmp/uji.txt ~/Dokumen/uji.txt && mkdir -p ~/Unduhan/a && echo lagu > ~/Media/lagu-lama.txt && echo "CI-WRITE ok"'
	ls /home/pi/BACA-Partisi-Data.txt 2>/dev/null
	# Leave the first card as beta4 did, with the folder called Musik and a logo of the user's own.
	if [ -d /home/pi/Data/Media ]; then
		mv /home/pi/Data/Media /home/pi/Data/Musik
		echo milik-saya > /home/pi/Data/Gambar/logo-ruztpi-os.png
	fi
	sync
	echo "CI-DONE"
} > /dev/ttyAMA0 2>&1
exit 0
EOT
chmod 0755 "$OUT/99-ci.start"

# card DIR SIZE STEP: the image as written to a card of SIZE (QEMU wants a power of two). An existing
# card is rewritten the way Raspberry Pi Imager does: first and last MiB erased, then the image.
card() {
	sd="$OUT/$1/sd.img"
	mkdir -p "$OUT/$1"
	find "$OUT/$1" -type f ! -name sd.img -delete
	truncate -s "$2" "$sd"
	dd if=/dev/zero of="$sd" bs=1M count=1 conv=notrunc status=none
	dd if=/dev/zero of="$sd" bs=1M count=1 seek=$(($(stat -c %s "$sd") / 1048576 - 1)) conv=notrunc status=none
	dd if="$IMG" of="$sd" bs=4M conv=notrunc,sparse status=none
	fs="$sd?offset=$ROOT_OFFSET"
	debugfs -w -R "write $OUT/99-ci.start /etc/local.d/99-ci.start" "$fs" 2>/dev/null
	debugfs -w -R 'set_inode_field /etc/local.d/99-ci.start mode 0100755' "$fs" 2>/dev/null
	if [ "$3" = desktop ]; then debugfs -w -R 'rm /etc/ruztpi-first-boot' "$fs" 2>/dev/null; fi
}
# expect DIR TEXT...: lines the report must contain.
expect() {
	d=$1; shift
	for t; do
		tr -d '\r' < "$OUT/$d/serial.log" | grep -qx "$t" || { echo "FAIL: $d: no '$t' in the report:" >&2; grep -a CI- "$OUT/$d/serial.log" >&2; ok=1; }
	done
}

rm -rf "$OUT/first-boot" "$OUT/small" "$OUT/unsure" "$OUT/desktop" "$OUT/from-usb"
ok=0
card first-boot 8G first-boot   # a new card
card small 2G desktop           # too small for a Data partition
card unsure 8G desktop          # some other filesystem where Data belongs: must survive
DATA_OFFSET=$(($(sed -n 's/^DATA_START=//p' "$HERE/../overlay/usr/local/sbin/ruztpi-data") * 512))
mke2fs -q -F -L FOREIGN -E "offset=$DATA_OFFSET" "$OUT/unsure/sd.img" 1G
# The system on a USB drive, started by a card with the same image: everything happens on the drive.
card from-usb 8G desktop
mv "$OUT/from-usb/sd.img" "$OUT/from-usb/usb.img"
cp --sparse=always "$IMG" "$OUT/from-usb/sd.img"; truncate -s 8G "$OUT/from-usb/sd.img"
boot "$OUT/first-boot" first-boot & a=$!
boot "$OUT/small" desktop & b=$!
boot "$OUT/unsure" desktop & c=$!
boot "$OUT/from-usb" desktop & d=$!
wait "$a" || ok=1
wait "$b" || ok=1
wait "$c" || ok=1
wait "$d" || ok=1
expect from-usb 'CI-DATA /dev/sda3 exfat' 'CI-ROOT 8388608 .*' 'CI-LINK Data/Dokumen' 'CI-WRITE ok' 'CI-SAMPLE 3 3' 'CI-DONE'
# The card that only started it is left as it was.
[ "$(sfdisk -d "$OUT/from-usb/sd.img" | grep -c 'start=')" = 2 ] || { echo "FAIL: from-usb: the card in the slot was repartitioned" >&2; ok=1; }
expect first-boot 'CI-DATA /dev/mmcblk0p3 exfat' 'CI-ROOT 8388608 .*' 'CI-LINK Data/Dokumen' 'CI-OLD ' 'CI-WRITE ok' 'CI-SAMPLE 3 3' 'CI-LOGO PNG.*' 'CI-DONE'
expect small 'CI-DATA ' 'CI-ROOT 3923968 .*' 'CI-LINK ' 'CI-WRITE ok' 'CI-SAMPLE 3 3'
expect unsure 'CI-DATA ' 'CI-ROOT 8388608 .*' 'CI-WRITE ok' '/home/pi/BACA-Partisi-Data.txt'
e2fsck -fn "$OUT/unsure/sd.img?offset=$DATA_OFFSET" >/dev/null 2>&1 || { echo "FAIL: the foreign filesystem was damaged" >&2; ok=1; }

# The first card again, with the image rewritten: the file written above must still be there.
mv "$OUT/first-boot/sd.img" "$OUT/sd.img"; mkdir -p "$OUT/desktop"; mv "$OUT/sd.img" "$OUT/desktop/sd.img"
card desktop 8G desktop
boot "$OUT/desktop" desktop || ok=1
expect desktop 'CI-DATA /dev/mmcblk0p3 exfat' 'CI-ROOT 8388608 .*' 'CI-LINK Data/Dokumen' 'CI-OLD isi-lama' 'CI-WRITE ok' 'CI-SAMPLE 3 3' 'CI-MUSIC lagu ' 'CI-LOGO milik-saya'

cp "$OUT/first-boot/"*.png "$OUT/desktop/"*.png "$OUT/" 2>/dev/null || true
rm -f "$OUT"/*/sd.img "$OUT"/*/usb.img
[ "$ok" = 0 ] && echo "smoke boot passed"
exit "$ok"
