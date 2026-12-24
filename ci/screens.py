"""Used by smoke-boot.sh: waits for an expected screen in QEMU and saves it as PNG.
Usage: screens.py outdir qemu-pid first-boot|desktop"""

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
    try:
        monitor("screendump " + path, 2)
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

started = lambda s: "is starting up Linux" in serial()
if sys.argv[3] == "first-boot":
    save(wait_for("splash", 420, lambda s: share(s, BURGUNDY) > 0.8, 2), "splash")
    # The welcome window covers half of the small emulated screen. The text prompt that replaces it
    # when it cannot start would be black.
    wait_for("welcome window", 420, lambda s: share(s, FACE) > 0.25 and started(s))
    time.sleep(10)
    save(screen(), "first-boot")
else:
    # Burgundy alone would be the splash; the taskbar's colour tells the desktop apart.
    wait_for("desktop", 600, lambda s: share(s, BURGUNDY) > 0.6 and share(s, FACE) > 0.02, 10)
    time.sleep(30)
    save(screen(), "screen")
