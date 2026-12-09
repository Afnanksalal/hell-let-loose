"""A5 UI batch: logo, fight icons, notes, grades, panels, buttons, bubbles, icons, badges."""
from __future__ import annotations
import sys, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import icons, genai, cutout
from icons import OUT, RAW, STYLE, KEY_BG, ICON_RULES
from PIL import Image

FLASH, PRO = "gemini-2.5-flash-image", "gemini-3-pro-image"

def gen(rel, body, model=FLASH, aspect="1:1", out_size=None, rules=None, force=False):
    """Generate `body` prompt, key out the background, fit (contain) into out_size on transparency."""
    dst = OUT / rel
    if dst.exists() and not force:
        return "skip " + rel
    raw = RAW / (rel.replace("/", "__").removesuffix(".png") + f"_{model[7:12]}.png")
    if force or not raw.exists():
        icons.image(f"{STYLE}\n{rules if rules is not None else ICON_RULES}\nSubject: {body}\n{KEY_BG}", raw, model=model, aspect=aspect, label="a5 " + rel)
    tmp = raw.with_suffix(".cut.png")
    cutout.cut(raw, tmp, pad=2)
    im = Image.open(tmp).convert("RGBA")
    w, h = out_size or (256, 256)
    k = min(w * 0.96 / im.width, h * 0.96 / im.height)
    im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.Resampling.LANCZOS)
    fin = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    fin.paste(im, ((w - im.width) // 2, (h - im.height) // 2))
    dst.parent.mkdir(parents=True, exist_ok=True)
    fin.save(dst, optimize=True)
    return "ok " + rel

FRAME = ("This is ONE game UI frame, drawn flat and front-on, filling the image edge to edge with a thin even margin. "
         "The INSIDE of the frame is a plain, perfectly flat single colour with NO decoration, NO pattern, NO text, so it can be stretched. "
         "Decoration lives only on the thick dark-purple outline border and the four corners.")
SIM = "Arrow-shaped rhythm-game note"

jobs = []
def J(*a, **k): jobs.append((a, k))

# title logo and fight icons (pro)
J("logo.png", "A game title logo reading exactly HELL LET LOOSE on two lines (HELL LET on top, LOOSE below), fat bubbly hot-pink letters with a cream outer outline and dark-purple ink, glossy highlights, a cute pacifier on the left and a grumpy purple striped monster with a little crown peeking on the right, tiny sparkles. Spell the words exactly.", PRO, "16:9", (1200, 400), rules="This is a title logo. No other text than the title.")
fights = {
 "chord": "a three-note musical chord of big fat notes stacked, with a lightning zap, meaning 'hit several keys at once'",
 "crawl": "a chubby baby crawling fast on hands and knees with speed lines, seen from the side",
 "dodge": "a baby diaper-bum ducking under three flying toy stars and bouncing balls, swoosh arrows pointing sideways",
 "mash": "a cartoon big red round button being smashed by a tiny fist with impact lines and a burst",
 "needle": "a big round gauge dial with a sweet-spot wedge and a swinging needle pointing at it",
 "rhythm": "four fat colourful arrow notes (left, down, up, right) with a drum stick, musical rhythm game",
 "simon": "four chunky colour pads (pink, cyan, lime, purple) in a 2x2 square, one lit up with glow, memory game",
 "throw": "a chubby fist throwing a bouncing ball in an arc with a dotted trajectory and a target",
}
for k, v in fights.items():
    J(f"icons/fight_{k}.png", v, PRO)

# notes and receptors
cols = {"left": ("purple #c77dff", "left"), "down": ("cyan #4cc9f0", "down"), "up": ("lime green #80ed99", "up"), "right": ("hot pink #ff5d8f", "right")}
for d, (c, w) in cols.items():
    J(f"note_{d}.png", f"A chunky rhythm-game arrow pointing {w}, filled {c} with a cream highlight, thick dark ink outline, glossy. One arrow only, centred, plain shape, no extra decoration.", FLASH, "1:1", (256, 256))
    J(f"receptor_{d}_pressed.png", f"A rhythm-game target receptor: a bold arrow pointing {w} in {c}, glowing brightly as if just pressed, with a white inner glow and small spark lines around it. One arrow, centred.", FLASH, "1:1", (256, 256))

# grades
for g, t, c in [("perfect", "PERFECT!", "gold yellow with hot pink outline"), ("good", "GOOD!", "electric cyan"), ("ok", "OK", "lime green"), ("miss", "MISS", "grey purple with a sad droopy look")]:
    J(f"grade_{g}.png", f"A sticker-style rhythm game judgement badge that reads exactly {t} in fat bubbly {c} letters with a cream sticker border, burst or ribbon behind it. Spell it exactly. No other text.", PRO, "16:9", (800, 320), rules="This is a sticker badge with one word.")

# frames
J("panel.png", "A cream-coloured rounded rectangle UI panel, dark-purple thick outline, a subtle stitched dashed line just inside the border, soft pink corner stars. Inside is flat plain cream.", FLASH, "1:1", (192, 192), rules=FRAME)
J("panel_night.png", "A deep indigo night-time rounded rectangle UI panel, dark-purple thick outline, a subtle dashed stitched line inside the border in lavender, tiny star sparkles in the corners. Inside is flat plain indigo.", FLASH, "1:1", (192, 192), rules=FRAME)
J("button.png", "A wide chunky pill-shaped yellow button, very wide and short (3 to 1 ratio), thick dark-purple outline, glossy top highlight, orange bottom shade. Inside is flat plain yellow, no text.", FLASH, "16:9", (480, 160), rules=FRAME)
for n, d in [("move_card", "cream with a pink border"), ("move_card_selected", "cream with a glowing gold border and little sparkle stars"), ("move_card_forgotten", "faded grey-lilac with a dashed border, looks dusty and sleepy")]:
    J(f"{n}.png", f"A tall portrait battle move card frame, 5 to 7 ratio, rounded corners, {d}, thick dark-purple outline. Inside is flat plain colour for text.", FLASH, "3:4", (400, 560), rules=FRAME)
for n, d in [("speech_bubble", "white cream"), ("speech_bubble_night", "pale lavender")]:
    J(f"{n}.png", f"A cartoon speech bubble, {d} fill, thick dark-purple outline, small tail at bottom left. Inside is flat plain colour, no text.", FLASH, "4:3", (240, 200), rules=FRAME)

# 18 UI icons
ic = {"back": "a chunky left-pointing curved back arrow", "clue": "a magnifying glass with a question mark inside", "cookie": "a chocolate chip cookie with a bite taken out",
 "crib_strike": "a baby crib with a big red X strike mark", "crib_strike_empty": "an empty outline of a baby crib with a faded dashed X", "dog_paw": "a dog paw print (one pad, four toes) in warm brown",
 "flashlight": "a flashlight shining a yellow cone of light", "haunt": "a cute spooky ghost with a mischievous grin", "heart": "a glossy red heart", "memory": "a fuzzy cloud memory bubble with a tiny star inside",
 "moon": "a smiling crescent moon with a sleepy nightcap", "music": "two joined fat musical eighth notes", "pause": "two fat pause bars", "play": "a fat right-pointing play triangle",
 "players": "two cute baby heads side by side", "settings": "a chunky cog gear", "sfx": "a loudspeaker with sound waves", "sun": "a happy sun with chunky rays", "suspicion": "a worried eye with a sweat drop",
 "vase": "a wobbly flower vase with a crack and tulips"}
for k, v in ic.items():
    J(f"icons/{k}.png", v)

# rarity badges, keepsakes, tokens, resources, upgrades
rar = {"crusty": "dull tan-grey", "shiny": "bright cyan with sparkle", "fancy": "grape purple with a little crown", "magnificent": "radiant gold with rays", "legendary": "rainbow prismatic"}
import json
d = json.load(open(pathlib.Path(__file__).parent / "items.json", encoding="utf-8"))
for r in d["rarities"]:
    J(f"items/rarities/{r['id']}.png", f"A rarity gem badge: a faceted cartoon gem in a round ornate setting, tier colour {r['id']} ({r['name']}); {r['flavor']}")
for k, v in {"photo": "a crumpled slightly blurry instant photo of two babies", "toy": "a well-loved squeaky toy duck with a chewed ear", "blanket": "a soft patchwork security blanket folded", "scribble": "a crayon scribble drawing of a family, on paper"}.items():
    J(f"items/keepsakes/{k}.png", f"Keepsake: {v}")
for k, v in {"token": "a shiny story token coin with a little book on it", "force_storylet": "a big golden pointing finger on a token (steer the story)", "reroll": "two curved arrows making a circle around dice (reroll)", "call_mentor": "a small bell with a graduation cap (call a mentor)",
  "sticker": "a shiny gold star sticker peeling at the corner", "trust": "two small hands (one baby, one adult) joined around a heart", "trust_broken": "a cracked heart with a plaster", "memory_star": "a glowing star inside a thought bubble",
  "toy_parts": "a pile of colourful chunky toy building bricks, gears and a screw", "nightmare_essence": "a swirling purple wisp of nightmare essence in a tiny glass jar with a spooky face", "stickers": "a sheet of three shiny round stickers (star, heart, smiley)", "rattle": "a baby rattle with a smiling face", "toy_wagon": "a little red toy wagon with a handle", "rattle_shockwave": "a baby rattle sending out a big ring shockwave", "wagon_hitch": "a toy wagon hitch with a hook and a chain link", "wagon_lantern": "a tiny glowing lantern hanging on a toy wagon"}.items():
    J(f"icons/{k}.png", v)

if __name__ == "__main__":
    only = sys.argv[1] if len(sys.argv) > 1 else ""
    sel = [j for j in jobs if only in j[0][0]]
    import concurrent.futures as cf
    with cf.ThreadPoolExecutor(6) as ex:
        futs = {ex.submit(gen, *a, **k): a for a, k in sel}
        for f in cf.as_completed(futs):
            try: print(f.result(), flush=True)
            except genai.BudgetExceeded as e: print("BUDGET", e, flush=True); ex.shutdown(cancel_futures=True); break
            except Exception as e: print("FAIL", futs[f][0], str(e)[:150], flush=True)


