"""A4 environment art: job tables (props, rooms, night battle stages) and prompt builders."""

from __future__ import annotations

from style import KEY_BG, STYLE

SCALE_NOTE = (
    "Seen from a baby's eye height in a giant house: everything is chunky, oversized, soft-cornered, "
    "with exaggerated cartoon perspective. "
)
VIEW = "three-quarter top-down view like a top-down adventure game object, front face visible, "

# id -> (natural w, natural h, description, wall)  (natural size = the old SVG viewBox)
PROPS: dict[str, tuple[int, int, str, bool]] = {
    "bathtub": (220, 140, "a fat white claw-foot bathtub full of pink bubbles with a chrome tap", False),
    "bed": (260, 200, "a parents' big double bed with a plump rose-pink quilt and two pillows", False),
    "blocks": (200, 120, "a messy pile of chunky alphabet-less toy building blocks in bright colours", False),
    "bookshelf": (260, 260, "a tall wooden kids' bookshelf stuffed with colourful picture books and a little toy on top", False),
    "bookshelf_night": (260, 260, "the same bookshelf at night, moonlit blue-purple tones, books glowing faintly", False),
    "bottle": (56, 112, "a baby milk bottle with a pink cap and a little milk level", False),
    "box_stack": (160, 140, "a wobbly stack of three cardboard moving boxes with tape", False),
    "cereal_box": (88, 128, "a cartoon cereal box with a grinning mascot burst (no readable text)", False),
    "chair": (120, 200, "a kitchen wooden chair with a cushion, seen from the front-side", False),
    "clothes_rack": (160, 200, "a rolling clothes rack hung with colourful tiny clothes", False),
    "cookie_jar": (100, 140, "a round ceramic cookie jar shaped like a smiling bear, lid on, cookies visible hint", False),
    "counter": (780, 260, "a long kitchen counter with cabinets, a sink, a toaster and a fruit bowl", False),
    "crib": (400, 300, "a big baby crib with wooden bars, a star mobile above and a plump blanket", False),
    "crib_night": (400, 300, "the same baby crib at night, moonlit blue tones, mobile glowing softly", False),
    "dog_bed": (240, 140, "a round fluffy dog bed with a bone-shaped cushion", False),
    "door": (152, 300, "a cheerful front door with a round window, a brass knob and a welcome mat", True),
    "flashlight": (72, 140, "a chunky yellow toy flashlight with a glowing lens", False),
    "frame": (120, 140, "a wall picture frame with a cute family doodle painting inside (no text)", True),
    "fridge": (200, 300, "a tall rounded retro fridge with magnets and a kid drawing on the door", False),
    "high_chair": (140, 220, "a baby high chair with a tray and a bib", False),
    "interact_ring": (256, 256, "a glowing flat sparkling selection ring seen as an ellipse on the floor, soft gold and white light, transparent look", True),
    "lamp": (112, 240, "a floor lamp with a big round frilly shade glowing warm", False),
    "laundry_basket": (160, 160, "a woven laundry basket overflowing with clothes and one sock hanging out", False),
    "nightstand": (100, 120, "a small bedside nightstand with a drawer and a tiny alarm clock", False),
    "night_light": (72, 88, "a plug-in moon shaped night light glowing soft yellow", True),
    "plant": (140, 240, "a leafy potted houseplant in a terracotta pot, big glossy leaves", False),
    "rug_round": (720, 440, "a round fluffy play rug seen from above with a rainbow ring pattern", True),
    "rug_runner": (1360, 96, "a long hallway runner rug seen from above, geometric pattern, fringe at ends", True),
    "sink": (140, 180, "a bathroom pedestal sink with a mirror-less tap and a toothbrush cup", False),
    "sofa": (440, 220, "a plump coral-red living room sofa with a yellow star cushion and a blue cushion", False),
    "sofa_night": (440, 220, "the same sofa at night, moonlit blue-purple tones", False),
    "sparkle": (96, 96, "a four-point glittering star sparkle, gold and white, bold", True),
    "stairs_gate": (240, 200, "a wooden baby safety gate in front of a staircase, latch visible", False),
    "table": (400, 260, "a kitchen table with a checked cloth, a plate and a cup", False),
    "toy_chest": (260, 200, "a big toy chest with a rounded lid, star decals and toys peeking out", False),
    "toy_chest_night": (260, 200, "the same toy chest at night, moonlit blue-purple tones", False),
    "toy_duck": (80, 80, "a yellow rubber duck toy with an orange beak", False),
    "toy_train": (180, 88, "a chunky wooden toy train with three carriages in primary colours", False),
    "tv_stand": (320, 200, "a TV stand with a chunky old TV showing a swirly cartoon screen and a toy on top", False),
    "vase": (88, 140, "a tall blue-and-white ceramic vase with painted flowers", False),
    "vase_broken": (140, 80, "the shattered pieces of a blue-and-white ceramic vase on the floor with a few flowers", False),
    "vase_table": (200, 180, "a small round side table holding a blue-and-white vase with flowers", False),
    "wall_clock": (112, 112, "a round wall clock with a smiling face and chunky hands (no numbers text)", True),
    "window_day": (260, 168, "a house window with sunny blue sky and fluffy clouds outside, curtains pulled back", True),
    "window_night": (260, 168, "the same window at night: big moon, stars, dark blue sky, curtains", True),
    # new props and state variants
    "blanket": (96, 64, "a folded fluffy baby blanket with a stitched edge and a star patch", False),
    "craft_table": (160, 120, "a low kids' craft table with a glue pot, scissors, crayons and a tower of coloured blocks", False),
    "memory_box": (120, 90, "a shoebox with a heart on its lid and a tiny sock and a photo hanging out", False),
    "toy_pile": (140, 90, "a heap of toys: teddy, ball, rattle, plush bunny", False),
    "cookie_jar_open": (100, 140, "the same smiling bear cookie jar with its lid off and cookies spilling out", False),
    "toy_chest_open": (260, 200, "the same toy chest with its lid open, toys overflowing, dark inside", False),
    "fridge_open": (200, 300, "the same fridge with its door open showing glowing shelves of snacks and a milk carton", False),
    "door_open": (152, 300, "the same front door swung open showing a sunny outdoor garden", True),
}

ASPECTS = {
    "1:1": 1.0, "4:5": 0.8, "5:4": 1.25, "3:4": 0.75, "4:3": 1.333, "2:3": 0.667, "3:2": 1.5,
    "9:16": 0.5625, "16:9": 1.778, "21:9": 2.333,
}


def nearest_aspect(w: float, h: float) -> str:
    r = w / h
    return min(ASPECTS, key=lambda k: abs(ASPECTS[k] - r))


def prop_prompt(pid: str, has_ref: bool) -> str:
    w, h, desc, wall = PROPS[pid]
    ref = (
        "The reference image is the old placeholder drawing of this object: keep the same object, colours, "
        "proportions and pose, but redraw it as premium art in the style below. "
        if has_ref
        else ""
    )
    return (
        f"{ref}Draw exactly ONE game prop: {desc}. {SCALE_NOTE}"
        + ("Flat, front-facing, as hung on a wall. " if wall else VIEW)
        + "It is an inanimate object: it must NOT have a face, eyes, mouth or any character features. "
        "Any see-through gaps or holes in the object show the flat key colour. "
        "Whole object fully inside the frame with a margin, nothing cropped, no floor, no cast shadow, "
        "no other objects, no characters, no text. "
        + STYLE
        + " "
        + KEY_BG
    )


ROOMS = ["nursery", "hallway", "kitchen", "closet", "bathroom", "bedroom"]
ROOM_DESC = {
    "nursery": "a baby's nursery: pastel striped wallpaper with moons and stars on the upper wall band, a chunky baseboard, warm honey wood plank floor",
    "hallway": "a long cosy house hallway: warm cream wallpaper with picture-rail trim on the upper wall band, chunky baseboard, a polished wood floor",
    "kitchen": "a bright kitchen: mint-and-white tiled back wall on the upper band with a backsplash, chunky baseboard, big chequered cream-and-sage floor tiles",
    "closet": "a small walk-in closet: shelves-less lavender back wall band, scuffed wooden plank floor",
    "bathroom": "a small bathroom: aqua tiled back wall band, chunky baseboard, glossy aqua-and-white chequered floor tiles",
    "bedroom": "the parents' bedroom: dusty-rose wallpaper band, baseboard, a soft rose-pink wall-to-wall carpet floor",
}
ROOM_ASPECT = {"hallway": "21:9", "closet": "4:5", "bathroom": "4:5", "bedroom": "4:5"}
ROOM_WALL = {"nursery": "the top 18%", "kitchen": "the top 18%", "hallway": "the top 30%", "closet": "the top 10%", "bathroom": "the top 10%", "bedroom": "the top 10%"}


def room_back_prompt(room: str, night: bool, has_ref: bool) -> str:
    tod = (
        "NIGHT: lit only by cool moonlight, deep indigo and violet shadows, a few warm accent glows, still readable. "
        if night
        else "DAY: warm sunny light, honey and cream tones. "
    )
    ref = (
        "The first reference image is the old placeholder of this room: keep its exact layout "
        f"(wall band along the top, floor filling the rest). "
        if has_ref
        else ""
    )
    return (
        f"{ref}Background plate for a 2D game: {ROOM_DESC[room]}. Camera: three-quarter top-down view, the back wall is a "
        f"thin band across {ROOM_WALL[room]} of the image, the floor fills the rest and recedes with exaggerated cartoon perspective. "
        "The room is EMPTY: no furniture, no rugs, no windows, no pictures, no toys, no characters, no doors; only wall surface, "
        "baseboard and floor. Tileable-friendly edges: the left and right edges must continue seamlessly to neighbouring rooms. "
        f"{tod}Fill the whole image edge to edge. {STYLE}"
    )


def room_mid_prompt(room: str, night: bool) -> str:
    tod = "moonlight patches and cool shadow smudges" if night else "warm sunlight patches falling from windows"
    return (
        "Using the reference image as the room, draw ONLY a transparent-style decal overlay for its floor: "
        f"{tod}, scuffs, a few crumbs, chalk doodles, little toy shadows, soft stains, laid out where a floor would have them. "
        "No walls, no furniture, no characters. Sparse and subtle, about 15 percent coverage. Everything not a decal is the key colour. "
        + STYLE.split(" Thick")[0]
        + ". "
        + KEY_BG
    )


def room_fore_prompt(room: str, night: bool) -> str:
    items = {
        "nursery": "fat curtain edges hanging at the top left and right corners, a plush toy ear and a giant block corner peeking in at the bottom edge",
        "hallway": "a banister post and a plant leaf hanging in at the bottom corners, a hanging lamp cord and shade at the top",
        "kitchen": "a tea towel on a rail at the top left, a fruit bowl corner and a wooden spoon handle poking in at the bottom edge",
        "closet": "hanging coat sleeves at the top corners and a shoe toe poking in at the bottom",
        "bathroom": "a towel hanging from a rail at the top right and a bubble-bath bottle corner at the bottom edge",
        "bedroom": "bed curtain frills at the top corners and a slipper toe poking in at the bottom edge",
    }[room]
    return (
        "Using the reference image as the room, draw ONLY foreground occluder pieces that sit in front of the characters at the "
        f"frame edges: {items}. They hug the image border, the whole centre of the image stays the key colour. "
        + ("Night palette, cool violet-blue. " if night else "Warm daylight palette. ")
        + STYLE
        + " "
        + KEY_BG
    )


# ---- night battle stages -------------------------------------------------

# id -> (art id used by the game, description, [(piece id, description, anim, px, py, scale_note)])
STAGES: dict[str, dict] = {
    "battle_nursery": {
        "scene": "a giant nursery floor at night: huge toy blocks, a crib's wooden bars towering on the left, a moonlit window",
        "pieces": [
            ("crib_mobile", "a hanging baby crib mobile with moon, star and cloud shapes on strings", "sway"),
            ("moon_curtain", "a long window curtain hanging, moonlight glow", "sway"),
            ("block_tower", "a wobbly tower of giant toy blocks", "wobble"),
        ],
    },
    "battle_hallway": {
        "scene": "a long dark hallway at night: tall doors, a runner rug, a distant night light glowing",
        "pieces": [
            ("hall_lamp", "a hanging ceiling lamp with a frilly shade, dimly lit", "sway"),
            ("coat_hooks", "a wall coat hook board with scary coats hanging", "sway"),
            ("door_gap", "a slightly open dark door with eerie light spilling", "flicker"),
        ],
    },
    "battle_closet": {
        "scene": "inside a giant dark closet: a clothes rail with oversized hanging clothes, a pile of shoes, glowing eyes in the dark",
        "pieces": [
            ("hanging_coats", "three oversized coats hanging from hangers", "sway"),
            ("shoe_pile", "a heap of giant sneakers and a slipper", "wobble"),
            ("glow_eyes", "two spooky glowing eyes in darkness", "flicker"),
        ],
    },
    "mismatched_sock_monster": {
        "scene": "a laundry room at night, giant mismatched socks hung on a washing line across the back, a huge laundry basket and a washing machine porthole glowing",
        "pieces": [
            ("sock_line", "a washing line with giant mismatched socks and clothes pegs hanging", "sway"),
            ("washer_porthole", "a front-load washing machine with a swirling glowing porthole", "pulse"),
            ("lint_drift", "a cluster of drifting lint fluff and one lost sock", "drift"),
        ],
    },
    "dust_bunny_queen": {
        "scene": "under a giant bed at night: wooden bed slats overhead, a lost slipper and a forgotten toy, cobwebs, dust clumps everywhere, a sliver of moonlight from the side",
        "pieces": [
            ("dust_clumps", "a drifting cloud of dust bunnies and fluff", "drift"),
            ("cobweb", "a big sparkling cobweb in a corner with a tiny spider", "sway"),
            ("lost_slipper", "a lost fluffy slipper and a lonely ball", "wobble"),
        ],
    },
    "vacuum_wraith": {
        "scene": "a utility closet at night: a vacuum cleaner hose coiled, plug sockets, mops and brooms leaning, dusty beams of light, cables on the floor",
        "pieces": [
            ("hose_coil", "a coiled vacuum hose snaking up like a serpent", "sway"),
            ("mop_broom", "a leaning mop and a broom with long shadows", "wobble"),
            ("socket_sparks", "a wall socket with a dangling plug and crackling blue sparks", "flicker"),
        ],
    },
    "bathtime_kraken": {
        "scene": "a bathroom at night with a giant overflowing bathtub, bubbles, aqua tiles, soap puddles on the floor, moonlit window",
        "pieces": [
            ("tub_tentacle_bubbles", "a big foamy bubble mountain spilling over a tub edge with floating bubbles", "bob"),
            ("rubber_ducks", "a flotilla of rubber ducks bobbing", "bob"),
            ("shower_curtain", "a shower curtain with a spooky shadow, hanging rings", "sway"),
        ],
    },
    "broccoli_lich": {
        "scene": "a kitchen at night: a glowing open fridge on the right, a towering high chair, a tiled floor, green mist",
        "pieces": [
            ("fridge_glow", "an open fridge door with eerie green light and shelves of veg", "pulse"),
            ("high_chair", "a looming baby high chair with a tray of squashed peas", "wobble"),
            ("broccoli_forest", "a clump of giant broccoli trees with wispy spore mist", "sway"),
        ],
    },
    "lullaby_banshee": {
        "scene": "a nursery at night with a huge moon in the window, a rocking chair, floating musical notes, a cradle, soft lullaby fog",
        "pieces": [
            ("rocking_chair", "an old rocking chair rocking back and forth", "rock"),
            ("music_notes", "floating glowing lullaby music notes and a tiny moon", "bob"),
            ("moon_window", "a big round window with a huge moon and a spooky tree branch", "pulse"),
        ],
    },
    "mirror_baby": {
        "scene": "the parents' bedroom at night: a giant standing mirror, a vanity table with perfume bottles, rose carpet, moonlight",
        "pieces": [
            ("big_mirror", "a tall ornate standing mirror whose glass swirls silver and violet", "pulse"),
            ("vanity_bottles", "a vanity table with sparkling bottles and a hand mirror", "wobble"),
            ("bed_curtain", "a heavy bed curtain with tassels", "sway"),
        ],
    },
    "dentist_phantom": {
        "scene": "a nightmare dentist room at night: a huge tooth-shaped sink, a dental chair silhouette, a giant toothbrush stand, white-and-teal tiles, cold light",
        "pieces": [
            ("dentist_lamp", "a big articulated dentist lamp glowing, hanging on a swing arm", "sway"),
            ("toothbrush_cup", "a giant cup of toothbrushes with minty foam", "wobble"),
            ("tooth_drill", "a dental drill arm with a spinning tip hanging low, dripping minty light", "flicker"),
        ],
    },
}


def stage_back_prompt(stage: str, has_ref: bool) -> str:
    d = STAGES[stage]
    ref = (
        "The reference image is the old placeholder of this stage: keep its composition (side-on stage, the floor in the lower 40 percent). "
        if has_ref
        else ""
    )
    return (
        f"{ref}Battle stage backdrop for a turn-based rhythm battle: {d['scene']}. Side-on theatrical view with exaggerated cartoon "
        "perspective at a baby's eye level, everything towering and oversized. Night: deep indigo, violet and teal, with one vivid "
        "accent glow colour. Layout: details concentrated on the left and right edges and the upper half; keep the centre and the "
        "lower-centre floor open and uncluttered because two fighters stand there (left-bottom and right-middle). The floor occupies "
        "the lower 40 percent. No characters, no text. Fill the whole image edge to edge. " + STYLE
    )


def stage_floor_prompt(stage: str) -> str:
    return (
        "Using the reference image (a battle stage), draw ONLY its floor surface as a separate layer: the exact same floor, same "
        "material and colours, same perspective, occupying the lower 40 percent of the image at the same place as in the reference, "
        "with a soft shaded far edge. Everything above the floor, the entire wall and background, is the key colour. No objects "
        "on the floor, no characters. " + STYLE + " " + KEY_BG
    )


def stage_piece_prompt(stage: str, desc: str) -> str:
    return (
        f"Using the reference image as the style and palette of the stage, draw ONE separate set piece cut-out: {desc}. "
        "Complete, un-occluded, whole object fully inside the frame with margin, designed to be animated as its own layer "
        "(a clean silhouette). Night colours matching the stage. No floor, no cast shadow, no characters, no text. "
        + STYLE
        + " "
        + KEY_BG
    )
