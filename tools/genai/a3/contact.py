"""Contact sheet of a raw folder: python contact.py <char_id> -> D:\\hll-genai\\a3\\<id>_raw.png"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

RAW = Path(r"D:\hll-genai\a3\raw")
cid = sys.argv[1]
fs = sorted(f for f in (RAW / cid).glob("*.png") if ".cut" not in f.name and f.name not in ("sheet.png", "combos.png"))
cols = 6
rows = (len(fs) + cols - 1) // cols
sh = Image.new("RGB", (200 * cols, 214 * rows), (0, 0, 0))
d = ImageDraw.Draw(sh)
for i, f in enumerate(fs):
    im = Image.open(f).convert("RGB")
    im.thumbnail((200, 200))
    x, y = (i % cols) * 200, (i // cols) * 214
    sh.paste(im, (x, y))
    d.text((x + 2, y + 200), f.stem, fill=(255, 255, 255))
out = RAW.parent / f"{cid}_raw.png"
sh.save(out)
print(out)
