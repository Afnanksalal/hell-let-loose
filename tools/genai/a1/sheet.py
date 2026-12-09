"""Contact sheet of raw generations for review: python sheet.py <age> [out.png]"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

from common import RAW

age = sys.argv[1]
files = sorted((RAW / age / "parts").glob("*.png"))
T = 220
cols = 6
rows = (len(files) + cols - 1) // cols
im = Image.new("RGB", (cols * T, rows * (T + 16)), (30, 30, 30))
d = ImageDraw.Draw(im)
for i, f in enumerate(files):
    t = Image.open(f).convert("RGB").resize((T, T))
    x, y = (i % cols) * T, (i // cols) * (T + 16)
    im.paste(t, (x, y))
    d.text((x + 4, y + T + 2), f.stem, fill=(255, 255, 255))
out = Path(sys.argv[2]) if len(sys.argv) > 2 else RAW / f"sheet_{age}.png"
im.save(out)
print(out, len(files))
