"""A2 one-off part regenerations (paid, through a2_build.gen). Existing raw files are never overwritten."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import a2_build as b  # noqa: E402
from style import KEY_BG, PART_RULES, STYLE  # noqa: E402

RAW = b.RAW


def redo(cid: str, part: str, what: str) -> None:
    raw = RAW / cid / "raw"
    old = raw / f"{part}.png"
    if old.exists():
        old.replace(raw / f"{part}_rejected.png")
    name = b.HUMANS[cid]["desc"].split(",")[0]
    b.gen(old, b._human_prompt(name, what, b.HUMANS[cid]["tint"], part), [raw / "master.png"], b.FLASH)


if __name__ == "__main__":
    redo("neighbour_clipboard", "leg_upper",
         "the THIGH only (hip to knee) of the dark grape-purple pressed trousers with a crease, standing straight vertical and "
         "LARGE, a rounded cap at each end. It STOPS AT THE KNEE: absolutely NO shin, NO ankle, NO shoe, NO foot")
    redo("neighbour_clipboard", "leg_lower",
         "the SHIN only (knee to ankle) of the same dark grape-purple pressed trousers, standing straight vertical, a rounded cap at "
         "each end, hem at the bottom. Absolutely NO shoe, NO foot, NO sock")
    glasses = RAW / "neighbour_clipboard" / "raw" / "glasses.png"
    b.gen(glasses, b._face_prompt("THE CLIPBOARD NEIGHBOUR", "the pair of TINY RECTANGULAR GLASSES (both lenses and the bridge, "
                                  "thin dark frames, lenses clear and see-through so nothing is drawn inside them; front view)"),
          [RAW / "neighbour_clipboard" / "raw" / "master.png"], b.FLASH)
    redo("mentor_sneaky_aunt", "foot",
         "ONE FOOT only: a small cyan sneaking sock-shoe seen from the front three-quarters, toes pointing right, a short ankle "
         "stub on top, SMALL and neat, about as long as it is tall")
