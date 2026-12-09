"""G3: generate raw UI art (buttons, bars, banners, hold trails, cursors) into D:/hll-genai/g3/raw.

usage: python g3_ui_gen.py [name-filter]
Env: HLL_WORKER=g3 HLL_WORKER_CAP_USD=40
Skips files that already exist. Post-processing lives in g3_ui_post.py.
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import genai  # noqa: E402
from style import KEY_BG, STYLE  # noqa: E402

RAW = Path(r"D:\hll-genai\g3\raw")
NOTE_DIR = Path(__file__).resolve().parents[2] / "assets" / "ui"

NINE = (
    "This art will be used as a NINE-SLICE (nine-patch) stretchable UI piece: the middle must be one flat "
    "uniform colour with no gradient, pattern, gloss blob or decoration so it can stretch; all decoration "
    "lives only in a thin uniform border and the four rounded corners. Perfectly symmetric, straight edges, "
    "consistent border width all around, nothing outside the shape."
)

JOBS: dict[str, tuple[str, str, list[str]]] = {
    "button": (
        "Draw one wide chunky game button, a rounded rectangle about 3 times wider than tall, seen straight "
        "on. Flat solid tangerine-yellow (#ffc83d) face, thick dark-purple ink outline, a darker orange "
        "bottom lip like a chunky 3D key, one thin white highlight line along the top inside edge, small "
        "round corners. No text, no icon, no ornament, no sparkles. " + NINE,
        "3:2",
        [],
    ),
    "bar_frame": (
        "Draw one very wide thin health-bar frame, a capsule (pill) about 7 times wider than tall, straight "
        "on. A thick cream border with dark-purple ink outline on both outer and inner edges, and the inside "
        "channel is a flat solid deep indigo (#2a1c55). Small round end caps. No text, no icons, no fill "
        "inside. " + NINE,
        "21:9",
        [],
    ),
    "bar_fill": (
        "Draw one very wide thin glossy candy fill strip, a capsule about 15 times wider than tall, straight "
        "on. Flat solid near-white lilac (#f4eeff) body (it will be colour-tinted in game), a thin darker "
        "lilac shade line along the bottom inside, one thin white highlight line on top, thick dark-purple "
        "ink outline. No text, no pattern. " + NINE,
        "21:9",
        [],
    ),
    "bar_lag": (
        "Draw one very wide thin ghost-trail strip, a capsule about 15 times wider than tall, straight on. "
        "Flat solid pale cream-white (#fff6e0) body with a thick dark-purple ink outline and a thin darker "
        "cream shade line along the bottom inside. No text, no pattern, no highlight blob. " + NINE,
        "21:9",
        [],
    ),
    "cursor_default": (
        "Draw one cartoon mouse-cursor arrow pointing up-left, chunky and friendly, hot pink body with a "
        "white highlight stripe, thick dark-purple ink outline, small drop shadow shape. Centred, large.",
        "1:1",
        [],
    ),
    "cursor_pointer": (
        "Draw one cartoon white glove hand with the index finger pointing up-left, chunky, thick dark-purple "
        "ink outline, a little cel shadow, cuff at the bottom right. Centred, large.",
        "1:1",
        [],
    ),
    "cursor_grab": (
        "Draw one cartoon white glove hand as a closed fist grabbing, seen from the front, chunky, thick "
        "dark-purple ink outline, a little cel shadow, cuff at the bottom. Centred, large.",
        "1:1",
        [],
    ),
}

BANNERS = {
    "card_morning": "a sunny morning: warm peach and yellow sky gradient strip, a smiling rising sun with rays on the right, a steaming coffee mug and a tiny baby bottle on the left, cream ribbon with orange folded tails",
    "card_day": "bright midday: cyan sky with fluffy white clouds, a toy block tower and a rubber duck on the left, a big sun on the right, cream ribbon with teal folded tails",
    "card_bedtime": "golden-hour bedtime: pink and lavender dusk sky, a crescent moon and a sleepy teddy bear, a few stars, cream ribbon with magenta folded tails",
    "card_night": "spooky-cute night: deep indigo sky, a big pale crescent moon on the left, two friendly little teal ghosts on the right, stars, cream ribbon with dark violet folded tails",
}
for _n, _d in BANNERS.items():
    JOBS[_n] = (
        "Draw a wide horizontal title banner for a time-of-day card: a cream ribbon banner with swallow-tail "
        "ends spanning almost the full image width, occupying only the vertical middle band of the image "
        "(top and bottom quarter of the image empty background). Inside the ribbon is a scene strip: "
        + _d
        + ". Keep the centre third of the strip calm and low-detail (soft sky only) because a title is "
        "printed there. Thick dark-purple ink outline.",
        "21:9",
        [],
    )

HOLDS = {"up": "golden-orange", "down": "mint-green", "left": "lilac-purple", "right": "pink"}
for _d, _c in HOLDS.items():
    JOBS[f"hold_{_d}"] = (
        f"Draw a rhythm-game HOLD TRAIL segment: a tall straight vertical bar (about 1 wide to 4 tall), "
        f"{_c} flat body matching the reference arrow's colour, thick dark-purple ink outline on the left "
        "and right sides, one thin white highlight stripe down the left, one darker shade stripe on the "
        "right. The bar is perfectly uniform from top to bottom (no chevrons, no end caps, nothing that "
        "changes along its length) and runs off the top and bottom of the image. Match the reference's "
        "colour and outline.",
        "1:1",
        [f"note_{_d}.png"],
    )


def main() -> None:
    flt = sys.argv[1] if len(sys.argv) > 1 else ""
    for name, (prompt, aspect, refs) in JOBS.items():
        if flt and flt not in name:
            continue
        out = RAW / f"{name}.png"
        if out.exists():
            print("skip", name)
            continue
        key = KEY_BG
        full = f"{STYLE} {prompt} {key}"
        try:
            genai.image(
                full,
                out,
                refs=[NOTE_DIR / r for r in refs],
                aspect=aspect,
                label=f"g3 {name}",
            )
            print("ok", name)
        except genai.BudgetExceeded as e:
            print("BUDGET", e)
            return
        except genai.GenError as e:
            print("FAIL", name, str(e)[:200])


if __name__ == "__main__":
    main()
