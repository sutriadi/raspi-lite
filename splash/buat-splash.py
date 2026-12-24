#!/usr/bin/env python3
"""Draws splash.ppm from the name in ../os.conf. Run it again after renaming the OS.
Needs Pillow and the DejaVu fonts."""
import pathlib, re
from PIL import Image, ImageDraw, ImageFont

here = pathlib.Path(__file__).resolve().parent
name = re.search(r'^OS_NAME="(.*)"$', (here.parent / "os.conf").read_text(), re.M)[1]
fonts = pathlib.Path("/usr/share/fonts/truetype/dejavu")
big = ImageFont.truetype(str(fonts / "DejaVuSans-Bold.ttf"), 52)
small = ImageFont.truetype(str(fonts / "DejaVuSans.ttf"), 15)
bg, cream, green = "#8c1842", "#ced7c5", "#296931"
img = Image.new("RGB", (480, 180), bg)
d = ImageDraw.Draw(img)
d.text((240, 70), name, font=big, fill=cream, anchor="mm")
d.rectangle((120, 112, 359, 115), fill=green)
d.text((240, 142), "Memulai... / Starting...", font=small, fill=cream, anchor="mm")
img.save(here / "splash.ppm")
