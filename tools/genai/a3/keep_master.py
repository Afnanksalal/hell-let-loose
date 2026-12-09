"""Copy a boss's approved raw master into assets/characters/<id>/source/master.png (under 1 MiB)."""
import sys
from pathlib import Path

from PIL import Image

REPO = Path(__file__).resolve().parents[3]
RAW = Path(r"D:\hll-genai\a3\raw")

for cid in sys.argv[1:]:
    dst = REPO / "assets" / "characters" / cid / "source" / "master.png"
    dst.parent.mkdir(parents=True, exist_ok=True)
    im = Image.open(RAW / cid / "master.png").convert("RGB").quantize(colors=256).convert("RGB")
    im.save(dst, optimize=True)
    print(dst, dst.stat().st_size)
