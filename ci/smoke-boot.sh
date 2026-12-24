#!/bin/sh
# Boot the image in QEMU (Raspberry Pi 1 model), set the first-boot password on the emulated
# keyboard, and save screenshots of the splash, the password screen and the desktop. Needs qemu-system-arm, device-tree-compiler, mtools, python3.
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
qemu-system-arm -M raspi1ap -m 512 -display none -usb -device usb-kbd \
	-kernel "$OUT/vmlinuz-rpi" -initrd "$OUT/initramfs-rpi" -dtb "$OUT/qemu.dtb" \
	-drive "file=$OUT/sd.img,if=sd,format=raw" \
	-append "root=LABEL=pi1root rootfstype=ext4 rootwait modules=sd-mod,mmc_block,ext4 console=ttyAMA0,115200 quiet loglevel=3" \
	-serial "file:$OUT/serial.log" -monitor "unix:$OUT/mon.sock,server,nowait" &
QPID=$!
trap 'kill $QPID 2>/dev/null || true' EXIT

python3 -I - "$OUT" "$QPID" <<'PY'
import os, socket, struct, sys, time, zlib

out, qpid = sys.argv[1], int(sys.argv[2])
BURGUNDY, FACE = (140, 24, 66), (206, 215, 197)

def monitor(cmd, wait=0.3):
    s = socket.socket(socket.AF_UNIX)
    s.connect(out + "/mon.sock")
    time.sleep(0.2)
    s.sendall((cmd + "\n").encode())
    time.sleep(wait)
    s.close()

def serial():
    try:
        return open(out + "/serial.log", errors="replace").read()
    except OSError:
        return ""

def fail(msg):
    print(serial()[-2000:], file=sys.stderr)
    sys.exit("FAIL: " + msg)

def screen():
    """Width, height and RGB bytes of the emulated display, or None before it exists."""
    path = out + "/screen.ppm"
    if os.path.exists(path):
        os.unlink(path)
    monitor("screendump " + path, 2)
    try:
        head, body = open(path, "rb").read().split(b"\n255\n", 1)
    except (OSError, ValueError):
        return None
    w, h = map(int, head.split()[1:3])
    return (w, h, body) if len(body) >= w * h * 3 else None

def share(shot, colour):
    w, h, body = shot
    hit = total = 0
    for i in range(0, w * h * 3, 3 * 101):
        total += 1
        hit += all(abs(body[i + k] - colour[k]) <= 8 for k in range(3))
    return hit / total

def save(shot, name):
    w, h, body = shot
    def chunk(t, b):
        return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xFFFFFFFF)
    rows = b"".join(b"\0" + body[y * w * 3:(y + 1) * w * 3] for y in range(h))
    open(f"{out}/{name}.png", "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows, 6)) + chunk(b"IEND", b""))
    print(f"{name}: {w}x{h}")

def wait_for(what, seconds, test, step=5):
    end = time.time() + seconds
    while time.time() < end:
        try:
            os.kill(qpid, 0)
        except OSError:
            fail("QEMU exited")
        shot = screen()
        if shot and test(shot):
            return shot
        time.sleep(step)
    if shot:
        save(shot, "failed")
    fail(f"no {what} after {seconds} s")

save(wait_for("splash", 420, lambda s: share(s, BURGUNDY) > 0.8, 3), "splash")
# The password screen replaces the splash: black with a little text.
wait_for("password screen", 420, lambda s: share(s, (0, 0, 0)) > 0.8 and "is starting up Linux" in serial())
time.sleep(30)
save(screen(), "first-boot")
for _ in range(2):
    for key in "smoketest1":
        monitor("sendkey " + key)
    monitor("sendkey ret", 8)
desktop = wait_for("desktop", 420, lambda s: share(s, BURGUNDY) > 0.6 and share(s, FACE) > 0.01, 10)
time.sleep(30)
save(screen() or desktop, "screen")
PY
grep -qiE 'kernel panic|Oops:' "$OUT/serial.log" && { echo "FAIL: kernel panic" >&2; exit 1; }
echo "smoke boot passed"
