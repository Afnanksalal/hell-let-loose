"""Stack effect previews into contact sheets for visual review (not shipped).

    python tools/genai/fx/contact.py id1 id2 ... -o out.png
"""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw

PREVIEW = Path(r"D:\hll-genai\fx-preview")


def main(argv: list[str]) -> None:
    k = argv.index("-o")
    out = Path(argv[k + 1])
    ids = argv[:k] + argv[k + 2 :]
    imgs = [Image.open(PREVIEW / f"{i}.png") for i in ids]
    width = 1600
    rows = []
    for fx_id, im in zip(ids, imgs):
        s = min(1.0, width / im.width)
        if s < 1.0:
            im = im.resize((int(im.width * s), int(im.height * s)), Image.Resampling.NEAREST)
        rows.append((fx_id, im))
    h = sum(im.height + 18 for _, im in rows)
    sheet = Image.new("RGBA", (width, h), (30, 24, 48, 255))
    d = ImageDraw.Draw(sheet)
    y = 0
    for fx_id, im in rows:
        d.text((4, y + 2), fx_id, fill=(255, 255, 255, 255))
        sheet.paste(im, (0, y + 16))
        y += im.height + 18
    sheet.save(out)


if __name__ == "__main__":
    main(sys.argv[1:])
