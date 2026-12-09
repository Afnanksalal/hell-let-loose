"""Contact sheet of A2 portraits whose name starts with any argument (review only)."""

import sys
from pathlib import Path

from PIL import Image

D = Path(__file__).resolve().parents[2] / "assets" / "characters" / "portraits" / "grownups"
files = [f for f in sorted(D.glob("*.png")) if any(f.name.startswith(a) for a in sys.argv[1:])]
th = 160
cols = 8
rows = (len(files) + cols - 1) // cols
c = Image.new("RGB", (cols * th, max(1, rows) * th), (40, 30, 60))
for i, f in enumerate(files):
    im = Image.open(f).convert("RGBA")
    im.thumbnail((th, th))
    bg = Image.new("RGBA", im.size, (40, 30, 60, 255))
    bg.alpha_composite(im)
    c.paste(bg.convert("RGB"), ((i % cols) * th, (i // cols) * th))
out = Path(r"D:\hll-genai\a2") / f"portraits_{'_'.join(sys.argv[1:])[:40]}.png"
c.save(out)
print(out, len(files))
