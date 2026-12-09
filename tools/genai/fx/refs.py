"""Shape references for effects that carry an object (ghost, key, wrench...).

Image models do not keep frames consistent, so they never draw animation
frames here. Each reference is ONE object on green, drawn with FX_STYLE by
gemini-2.5-flash-image, then keyed, downscaled to the low-res grid and snapped
to the effect palette by ``pixgrid.stamp_from_image``. The resulting stamp
PNG (``tools/genai/fx/stamps/<name>.png``, a few hundred bytes) is committed
and edited by hand if needed; effects.py animates it procedurally.

Raw generations are kept outside the repo in D:\\hll-genai\\fx-refs.

Usage (paid, ~$0.04 per reference):
    set HLL_WORKER=fx & set HLL_WORKER_CAP_USD=20
    python tools/genai/fx/refs.py [name ...]      # generate missing raws
    python tools/genai/fx/refs.py --stamps        # rebuild stamps from raws, free
"""

from __future__ import annotations

import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import pixgrid  # noqa: E402
from style import FX_STYLE  # noqa: E402

RAW = Path(r"D:\hll-genai\fx-refs")
STAMPS = HERE / "stamps"

# name -> (subject, palette names, stamp size in cells)
REFS: dict[str, tuple[str, list[str], int]] = {
    "ghost": ("a cute round white bedsheet ghost with two big oval eyes and a wavy bottom edge, floating", ["white", "smoke", "smoke_dark", "lilac"], 18),
    "stink_cloud": ("a puffy lumpy yellow-green stink gas cloud with a few darker swirl lines, cartoon fart cloud", ["stink", "stink_dark", "lime", "cream"], 20),
    "wrench": ("a chunky cartoon toy wrench, orange handle and silver head, tilted 45 degrees", ["tangerine", "gold", "smoke", "smoke_dark", "white"], 16),
    "key": ("a chunky golden cartoon key with a round bow, tilted 45 degrees", ["gold", "yellow", "tangerine", "white"], 16),
    "shield": ("a round cartoon toy shield, cyan rim, blue centre, white star emblem", ["cyan", "blue", "white", "ice"], 16),
    "heart": ("a single plump glossy pink cartoon heart with a white shine spot", ["pink", "rose", "red", "white"], 12),
    "bottle": ("a cartoon baby milk bottle, white milk, pink cap, upright", ["white", "cream", "pink", "rose", "smoke_dark"], 14),
    "diaper": ("a folded white cartoon baby diaper with two pink tabs, front view, slightly squashed", ["white", "cream", "rose", "pink", "smoke_dark"], 14),
}


def prompt_for(subject: str) -> str:
    return (
        f"{FX_STYLE} Subject: {subject}. One single object only, centred, fully inside the frame with a wide "
        "margin, thick dark purple (#1d1330) outline around the whole shape, no text, no shadow, no ground."
    )


def generate(names: list[str]) -> None:
    import genai

    RAW.mkdir(parents=True, exist_ok=True)
    for name in names:
        out = RAW / f"{name}.png"
        if out.exists():
            print("exists", out)
            continue
        subject = REFS[name][0]
        genai.image(prompt_for(subject), out, label=f"fx ref {name}")
        print("made", out)


def stamps(names: list[str]) -> None:
    for name in names:
        raw = RAW / f"{name}.png"
        if not raw.exists():
            print("missing raw", raw)
            continue
        _, colors, cells = REFS[name]
        pal = pixgrid.Palette(colors)
        idx = pixgrid.stamp_from_image(raw, pal, cells)
        pixgrid.save_stamp(idx, pal, STAMPS / f"{name}.png")
        print("stamp", name, idx.shape)


def main(argv: list[str]) -> None:
    if "--stamps" in argv:
        rest = [a for a in argv if a != "--stamps"]
        stamps(rest or list(REFS))
        return
    names = argv or list(REFS)
    generate(names)
    stamps(names)


if __name__ == "__main__":
    main(sys.argv[1:])
