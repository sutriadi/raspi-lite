#!/bin/sh
# Boot the image in QEMU (Raspberry Pi 1 model), wait for the root filesystem and the desktop,
# and save a screenshot. Needs qemu-system-arm, device-tree-compiler, mtools, python3.
# Usage: sh ci/smoke-boot.sh image.img outdir
#
# QEMU lacks the BCM2835 ASB register block the kernel's power driver maps, so the
# device tree is patched for the emulator only (the image's own files are not touched).
set -eu
IMG="${1:?image}"; OUT="${2:?output dir}"
mkdir -p "$OUT"
OFFSET=$((4 * 1024 * 1024))   # boot partition starts at 4 MiB (see build.sh)
export MTOOLS_SKIP_CHECK=1
for f in vmlinuz-rpi initramfs-rpi bcm2708-rpi-b-plus.dtb; do
	mcopy -n -i "$IMG@@$OFFSET" "::$f" "$OUT/$f"
done
cp "$OUT/bcm2708-rpi-b-plus.dtb" "$OUT/qemu.dtb"
fdtput -t x "$OUT/qemu.dtb" /soc/watchdog@7e100000 reg 7e100000 114
fdtput -t s "$OUT/qemu.dtb" /soc/watchdog@7e100000 reg-names pm
cp "$IMG" "$OUT/sd.img"; truncate -s 2G "$OUT/sd.img"   # QEMU wants a power-of-two SD size

rm -f "$OUT/serial.log" "$OUT/mon.sock"
qemu-system-arm -M raspi1ap -m 512 -display none \
	-kernel "$OUT/vmlinuz-rpi" -initrd "$OUT/initramfs-rpi" -dtb "$OUT/qemu.dtb" \
	-drive "file=$OUT/sd.img,if=sd,format=raw" \
	-append "root=LABEL=pi1root rootfstype=ext4 rootwait modules=sd-mod,mmc_block,ext4 console=ttyAMA0,115200 quiet loglevel=3" \
	-serial "file:$OUT/serial.log" -monitor "unix:$OUT/mon.sock,server,nowait" &
QPID=$!
trap 'kill $QPID 2>/dev/null || true' EXIT

# OpenRC starts from the root filesystem, so this line means /dev/mmcblk0p2 was found and mounted.
i=0
until grep -q 'is starting up Linux' "$OUT/serial.log" 2>/dev/null; do
	i=$((i + 5)); [ "$i" -le 420 ] || { echo "FAIL: root filesystem not mounted in 420 s" >&2; tail -20 "$OUT/serial.log" >&2; exit 1; }
	kill -0 $QPID 2>/dev/null || { echo "FAIL: QEMU exited" >&2; tail -20 "$OUT/serial.log" >&2; exit 1; }
	sleep 5
done
echo "root mounted after about $i s of wall time"

# Give OpenRC, X and IceWM time (about 80 s of emulated time), then look at the screen.
sleep 240
python3 - "$OUT" <<'PY'
import socket, sys, time
out = sys.argv[1]
s = socket.socket(socket.AF_UNIX); s.connect(out + "/mon.sock"); time.sleep(1)
s.sendall(f"screendump {out}/screen.ppm\n".encode()); time.sleep(3)
d = open(out + "/screen.ppm", "rb").read()
head, body = d.split(b"\n255\n", 1)
w, h = map(int, head.split()[1:3])
colours = {body[i:i + 3] for i in range(0, len(body) - 2, 3 * 7)}
print(f"screen {w}x{h}, {len(colours)} distinct colours")
import struct, zlib
def chunk(t, b):
    return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xFFFFFFFF)
rows = b"".join(b"\0" + body[y * w * 3:(y + 1) * w * 3] for y in range(h))
open(out + "/screen.png", "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows, 6)) + chunk(b"IEND", b""))
if len(colours) < 8:
    sys.exit("FAIL: the screen is blank, the desktop did not start")
PY
grep -qiE 'kernel panic|Oops:' "$OUT/serial.log" && { echo "FAIL: kernel panic" >&2; exit 1; }
echo "smoke boot passed"
