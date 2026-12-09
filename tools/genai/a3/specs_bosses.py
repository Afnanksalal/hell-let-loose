"""Boss specs for A3. See common.py for the meaning of the fields."""

from __future__ import annotations

from moves import boss_moves

EXPR = {
    "idle": "menacing smug grin, one eyebrow raised, eyes wide open",
    "angry": "furious glare, brows slammed down, teeth bared, about to attack",
    "shout": "mouth stretched wide open mid-roar, eyes squeezed, attacking",
    "hurt": "wincing in pain, one eye squeezed shut, a comic sweat drop",
    "ko": "knocked out cold, spiral dizzy eyes, tongue lolling out",
}
HEAD_NAMES = ["idle", "angry", "shout", "hurt", "ko", "p2", "p3"]
PHASE_HEADS = {1: "idle", 2: "p2", 3: "p3"}
AURA_FOR = {1: "none", 2: "p2", 3: "p3"}


HEAD_ONLY = (" IMPORTANT: draw the HEAD ALONE, cut off cleanly at the neck, floating; absolutely no body, no coat, "
             "no arms, no legs, no shoes, no props below the neck. Same framing and size as a head part.")


def head_frames(base: str, p2: str, p3: str) -> dict:
    base = base + HEAD_ONLY
    fr = {k: f"{base}, expression: {EXPR[k]}" for k in EXPR}
    fr["p2"] = f"{base}, escalated second form: {p2}"
    fr["p3"] = f"{base}, final desperate third form: {p3}"
    return fr


def P(id, desc, h, pivot, at, z, parent="body", model="flash", mirror_of=None):
    return {"id": id, "desc": desc, "h": h, "pivot": pivot, "at": at, "z": z, "parent": parent, "model": model, "mirror_of": mirror_of}


def S(id, frames, default, h, pivot, at, z, parent="body", models=None):
    return {"id": id, "frames": frames, "default": default, "h": h, "pivot": pivot, "at": at, "z": z, "parent": parent, "models": models or {}}


def aura(p2: str, p3: str, h=700, z=-2, at=(0.5, 0.5)):
    return S("aura", {"none": None, "p2": p2, "p3": p3}, "none", h, (0.5, 0.5), at, z)


def weak(desc: str, at, h=150, z=9):
    return S("weak", {"closed": None, "open": desc}, "closed", h, (0.5, 0.5), at, z)


def head_swap(base, p2, p3, h, at, z=6, pivot=(0.5, 0.85)):
    fr = head_frames(base, p2, p3)
    return S("head", fr, "idle", h, pivot, at, z, models={"idle": "pro"})


def styles(boss: str, table: dict, default=("lunge",)) -> dict:
    out = {}
    for mid, surge in [(m, s) for m, s in boss_moves(boss)]:
        out[mid] = table.get(mid, ("surge", "arm_r", "arm_l") if surge else default)
    return out


def finish(spec: dict) -> dict:
    spec.setdefault("head_bone", "head")
    spec["phase_heads"] = PHASE_HEADS
    spec["aura_for"] = AURA_FOR
    spec["head_frames"] = list(HEAD_NAMES)
    return spec


SPECS: dict[str, dict] = {}

# ------------------------------------------------------------------------------------------ sock
SPECS["mismatched_sock_monster"] = finish({
    "id": "mismatched_sock_monster",
    "concept": "two mismatched socks (one green with yellow stripes, one red with white polka dots) stacked inside a rumpled tan trench coat with popped collar and belt, short stubby sock legs in scuffed shoes, sleeves ending in floppy sock hands; furious and lonely, absurdly menacing",
    "lift": 150,
    "parts": [
        P("body", "the tan trench coat torso only: rumpled tall coat with popped collar, belt and buttons, an empty dark collar opening at the top, NO head, NO arms (sleeves are short stubs), NO legs, hem at the bottom", 430, (0.5, 0.95), None, 2, model="pro"),
        P("leg_r", "one short stubby leg: a wrinkled striped sock with a scuffed black shoe, hanging straight down, top end overlapped", 190, (0.5, 0.1), (0.62, 0.95), 1, model="flash"),
        P("leg_l", "", 190, (0.5, 0.1), (0.38, 0.95), 1, mirror_of="leg_r"),
        P("arm_r", "one long trench coat sleeve arm hanging straight down, ending in a floppy sock-puppet hand with a gaping mouth", 300, (0.5, 0.07), (0.84, 0.24), 3, model="pro"),
        P("arm_l", "ONE single tan trench-coat sleeve arm on its own (no coat body, no shoulder panel), hanging straight down, ending in a limp red polka-dot sock-puppet hand", 300, (0.5, 0.07), (0.16, 0.24), 0, model="pro"),
    ],
    "swaps": [
        head_swap("the head only, no body: a green yellow-striped tube sock puppet head with big mismatched googly eyes and a wide gaping mouth, a second red polka-dot sock peeking out behind it", "the sock is frizzed up with static electricity, hair-like lint standing on end, blue sparks, wild eyes", "the socks are tangled in soapy foam and a flying shirt, eyes bulging, screaming in panic", 330, (0.5, 0.16)),
        aura("a ring of crackling blue static lightning bolts and small flying fuzz balls surrounding an empty centre (no character)", "a swirling ring of soap foam bubbles, flying laundry (shirts, socks) and lint clouds surrounding an empty centre (no character)"),
        weak("a glowing pink and yellow bullseye target patch on a sock heel with radiating burst lines, game weak-point marker", (0.5, 0.5), h=230),
    ],
    "arms": ["arm_r", "arm_l"], "legs": ["leg_r", "leg_l"],
    "moves": None,
})
SPECS["mismatched_sock_monster"]["moves"] = styles("mismatched_sock_monster", {
    "pair_pressure": ("lunge", "arm_r"), "fuzz_fling": ("lob", "arm_r", "arm_l"), "toe_stub": ("kick", "leg_r"),
    "static_cling": ("slam", "arm_r", "arm_l"), "sleeve_slap": ("swing", "arm_r", "arm_l"),
    "spin_cycle_stomp": ("spin", "arm_r"), "hamper_slam": ("slam", "arm_r", "arm_l")})

# ------------------------------------------------------------------------------------------ dust bunny queen
SPECS["dust_bunny_queen"] = finish({
    "id": "dust_bunny_queen",
    "concept": "the Dust Bunny Swarm Queen: a huge fluffy grey dust-bunny made of lint and dust clumps with long floppy dusty ears, a crooked crown made of a bent paperclip and a bottle cap, a cobweb cape, small dusty arms holding a pencil scepter topped with a hairball, glowing red eyes, sneezy and regal",
    "lift": 40,
    "parts": [
        P("body", "ONE round fluffy grey dust-clump body blob on its own with a torn cobweb cape trim behind it, a smooth rounded top with NO neck and NO stump, NO head, NO ears, NO arms, NO hands, NO paws, NO scepter, nothing beside it", 440, (0.5, 0.9), None, 2, model="pro"),
        P("arm_r", "one small fluffy dust arm hanging down holding a long pencil scepter with a hairball on top, upright", 300, (0.5, 0.1), (0.85, 0.3), 3, model="pro"),
        P("arm_l", "one small fluffy dust arm hanging down with an open paw, clutching a bit of fluff", 220, (0.5, 0.1), (0.15, 0.3), 0),
    ],
    "swaps": [
        head_swap("the head only with its two long floppy dusty rabbit ears attached on top: a round fluffy grey dust-bunny face with glowing red eyes, a pink nose, a crooked crown of a bent paperclip and a bottle cap on top", "a bigger spikier crown, cobweb veil, eyes blazing orange, extra fluff mane", "enormous wild dust mane exploding outward, crown cracked, eyes glowing white, nose twitching with a huge sneeze coming", 380, (0.5, 0.12)),
        aura("a small swarm of tiny angry grey dust bunnies with red eyes orbiting in a ring around an empty centre (no large character)", "a huge swirling dust storm of lint, cobwebs and dozens of dust bunnies surrounding an empty centre (no large character)"),
        weak("a glowing pink sneeze-nose target with radiating burst lines, game weak-point marker", (0.5, 0.45)),
    ],
    "arms": ["arm_r", "arm_l"], "extra_bones": [], "sway_bones": [],
    "moves": None,
})
SPECS["dust_bunny_queen"]["moves"] = styles("dust_bunny_queen", {
    "scepter_sweep": ("swing", "arm_r", "arm_l"), "royal_decree": ("lob", "arm_r"), "bunny_barrage": ("spit", "arm_l"),
    "tumble_charge": ("spin", "arm_r"), "hairball": ("lob", "arm_r", "arm_l"), "royal_achoo": ("spit", "arm_l"),
    "bunny_dive": ("lunge", "arm_r")})

# ------------------------------------------------------------------------------------------ vacuum wraith
SPECS["vacuum_wraith"] = finish({
    "id": "vacuum_wraith",
    "concept": "the Vacuum Wraith: a haunted upright vacuum cleaner in a ghostly tattered white sheet with glowing hollow eyes, a long ribbed hose arm ending in a toothy nozzle mouth, a frayed black power cord tail with a plug, a dusty see-through bag belly, little wheels",
    "lift": 70,
    "parts": [
        P("body", "the upright vacuum cleaner body: purple-blue plastic canister with a handle on top, little wheels at the bottom, a see-through dusty bag belly, tattered ghost-sheet fringe, NO hose, NO cord, NO face, the top is open where a head goes", 470, (0.5, 0.95), None, 2, model="pro"),
        P("hose", "one long coiled ribbed vacuum hose arm hanging down ending in a wide nozzle mouth with sharp metal teeth, upper end overlapped", 420, (0.5, 0.06), (0.15, 0.4), 3, model="pro"),
        P("cord", "one long frayed black power cord with a two-prong plug, curling like a tail, the end attached part at the top", 330, (0.5, 0.06), (0.85, 0.85), 1),
    ],
    "swaps": [
        head_swap("the head only: a ghostly white sheet hood draped over the vacuum top with glowing yellow hollow eyes and a jagged mouth, little headlamp on the front", "a turbo version: sheet streaming back in the wind, eyes blazing orange, headlamp blindingly bright, dust whirling", "a mega version: the sheet torn to ribbons, eyes burning white, mouth a gaping vortex pulling in dust", 290, (0.5, 0.2)),
        S("belly", {"empty": "a bright glowing cyan see-through vacuum dust bag with a thick hot-pink seam outline, nearly empty with a thin layer of grey dust at the bottom and a few crumbs, belly-sized, front view", "half": "a see-through vacuum dust bag half full of grey dust, crumbs and a lost toy, belly-sized, front view", "full": "a see-through vacuum dust bag stuffed to bursting with dust, crumbs and toys, stretched tight, seams about to burst, belly-sized, front view"}, "empty", 250, (0.5, 0.5), (0.5, 0.55), 4),
        aura("an orange glowing exhaust swoosh and speed lines whirling in a ring around an empty centre (no character)", "a swirling tornado of dust, crumbs, toys and sparks around an empty centre (no character)"),
        weak("a glowing pink dust-bag seam target with radiating burst lines, game weak-point marker", (0.5, 0.4)),
    ],
    "arms": ["hose", "cord"], "legs": [], "sway_bones": [],
    "phase_swaps": {"belly": {1: "empty", 2: "half", 3: "full"}},
    "moves": None,
})
SPECS["vacuum_wraith"]["moves"] = styles("vacuum_wraith", {
    "nozzle_nibble": ("lunge", "hose"), "hose_whip": ("swing", "hose", "cord"), "turbo_suck": ("spit", "hose"),
    "crumb_cannon": ("spit", "hose"), "cord_lash": ("swing", "cord", "hose"), "dust_spit": ("lob", "hose")})

# ------------------------------------------------------------------------------------------ kraken
SPECS["bathtime_kraken"] = finish({
    "id": "bathtime_kraken",
    "concept": "the Bathtime Kraken: a big purple octopus kraken rising out of a pink clawfoot bathtub overflowing with bubble bath, a soap-suds beard, a yellow rubber duck on its head, four thick curly tentacles with suckers waving out, grumpy and slimy and silly",
    "lift": 20,
    "parts": [
        P("body", "the pink clawfoot bathtub full of bubbly foam suds, front 3/4 view, with the top foam edge empty where a creature rises (NO octopus, NO tentacles)", 380, (0.5, 0.92), None, 2, model="pro"),
        P("tent_r", "one long thick curly purple tentacle with pink suckers, hanging and curling, the base end overlapped and rounded", 460, (0.5, 0.05), (0.88, 0.82), 3, parent="head", model="pro"),
        P("tent_l", "", 460, (0.5, 0.05), (0.12, 0.82), 3, parent="head", mirror_of="tent_r"),
        P("tent_br", "one long thick curly purple tentacle with pink suckers, hanging and curling, base end overlapped and rounded, slightly darker shade", 400, (0.5, 0.05), (0.72, 0.75), 0, parent="head"),
        P("tent_bl", "", 400, (0.5, 0.05), (0.28, 0.75), 0, parent="head", mirror_of="tent_br"),
    ],
    "swaps": [
        head_swap("the head only: a big purple octopus head with a soap-suds beard, huge bulging eyes and a yellow rubber duck sitting on top", "the beard became a mountain of foam, three rubber ducks on its head, eyes glowing, steam rising", "gigantic, soaked and furious, dozens of tiny ducks swirling on its head, bathwater whirlpool in its mouth, eyes spinning", 340, (0.5, 0.08), pivot=(0.5, 0.9)),
        aura("a ring of floating rubber ducks and soap bubbles bobbing around an empty centre (no large character)", "a giant swirling whirlpool of bathwater with a drain plug on a chain, ducks and bubbles around an empty centre (no large character)"),
        weak("a glowing pink bubble target with radiating burst lines, game weak-point marker", (0.5, 0.35)),
    ],
    "arms": ["tent_r", "tent_l"], "sway_bones": ["tent_br", "tent_bl"],
    "moves": None,
})
SPECS["bathtime_kraken"]["moves"] = styles("bathtime_kraken", {
    "tentacle_tickle": ("swing", "tent_r", "tent_l"), "splash_slap": ("slam", "tent_r", "tent_l"), "shampoo_squirt": ("spit", "tent_l"),
    "duck_volley": ("lob", "tent_r", "tent_l"), "bubble_wrap": ("swing", "tent_l", "tent_r"), "whirlpool": ("spin", "tent_r"), "ink_squirt": ("spit", "tent_r")})

# ------------------------------------------------------------------------------------------ broccoli lich
SPECS["broccoli_lich"] = finish({
    "id": "broccoli_lich",
    "concept": "the Broccoli Lich: an undead sorcerer with a broccoli-head crown of florets and a skull face with glowing green eyes, a tattered dark-green hooded robe, bony hands, holding a giant dinner fork as a staff, dripping cheese sauce, spooky and funny",
    "lift": 40,
    "parts": [
        P("body", "the tattered dark-green robe torso and long ragged skirt hem only, with a bone-white rope belt, NO head, NO arms, empty hood-collar at the top", 460, (0.5, 0.95), None, 2, model="pro"),
        P("arm_r", "one bony skeletal arm in a ragged sleeve hanging down, hand gripping a giant dinner fork upright like a staff", 380, (0.5, 0.08), (0.85, 0.25), 3, model="pro"),
        P("arm_l", "one bony skeletal arm in a ragged sleeve hanging down, claw hand open, a small glowing green floret floating above the palm", 280, (0.5, 0.08), (0.15, 0.25), 0),
    ],
    "swaps": [
        head_swap("the head only: a skull face with glowing green eyes sprouting a big crown of broccoli florets as hair, a few cheese-sauce drips", "the florets bloom huge and dark, eyes blazing, steam pouring off", "overcooked: florets limp and burnt brown, mushy, jaw hanging open, eyes blazing white, steam screaming out", 330, (0.5, 0.16)),
        aura("floating dinner plates with peas and rising steam wisps orbiting an empty centre (no large character)", "a swirling green miasma with a flying spoon, hundreds of peas and steam around an empty centre (no large character)"),
        weak("a glowing pink floret target with radiating burst lines, game weak-point marker", (0.5, 0.35)),
    ],
    "arms": ["arm_r", "arm_l"], "sway_bones": [],
    "moves": None,
})
SPECS["broccoli_lich"]["moves"] = styles("broccoli_lich", {
    "floret_flick": ("lob", "arm_l", "arm_r"), "veggie_curse": ("lob", "arm_l"), "airplane_spoon": ("lob", "arm_r"),
    "mush_slam": ("slam", "arm_r", "arm_l"), "steam_scream": ("spit", "arm_l"), "fork_of_fate": ("swing", "arm_r", "arm_l"), "pea_storm": ("spit", "arm_l")})

# ------------------------------------------------------------------------------------------ banshee
SPECS["lullaby_banshee"] = finish({
    "id": "lullaby_banshee",
    "concept": "the Lullaby Banshee: a glowing ghost woman in a baby-blue nightgown that fades into wispy mist instead of legs, a huge flowing mane of moonlit lavender hair, eyes shut with glowing tears and a wide singing mouth, thin ghostly arms, tiny moon and star charms in her hair",
    "lift": 90,
    "parts": [
        P("body", "the baby-blue nightgown torso fading into wisps of mist at the bottom, NO head, NO hair, NO arms, empty neckline at the top", 480, (0.5, 0.9), None, 2, model="pro"),
        P("hair_r", "one long flowing lock of lavender hair with star charms, thick wavy ribbon, hanging down, top end overlapped", 460, (0.5, 0.05), (0.8, 0.12), 1, parent="head"),
        P("hair_l", "", 460, (0.5, 0.05), (0.2, 0.12), 1, parent="head", mirror_of="hair_r"),
        P("arm_r", "ONE single arm only, nothing else (no body, no head, no hair): a thin pale-blue ghostly arm in a short floaty baby-blue sleeve, hanging straight down from a rounded shoulder cap, long fingers", 320, (0.5, 0.07), (0.85, 0.15), 3, model="pro"),
        P("arm_l", "", 320, (0.5, 0.07), (0.15, 0.15), 0, mirror_of="arm_r"),
    ],
    "swaps": [
        head_swap("the head only, no body or hair: a pale glowing ghost woman's face with closed teary eyes, wide singing mouth, a tiny crescent moon hair clip", "hair-clip glowing, eyes wide open and glowing blue, mouth mid-high-note, cheeks sunken", "terrifying, eyes blazing white, mouth gaping impossibly wide, face cracked with light like a crib mobile smashing", 300, (0.5, 0.06)),
        aura("floating musical notes and small crescent moons orbiting an empty centre (no character)", "a giant glowing full moon halo with cracked crib bars and swirling dark musical notes around an empty centre (no character)"),
        weak("a glowing pink musical rest symbol target with radiating burst lines, game weak-point marker", (0.5, 0.3)),
    ],
    "arms": ["arm_r", "arm_l"], "sway_bones": ["hair_r", "hair_l"],
    "moves": None,
})
SPECS["lullaby_banshee"]["moves"] = styles("lullaby_banshee", {
    "hush_little_baby": ("lob", "arm_r", "arm_l"), "off_key_wail": ("spit", "arm_r"), "rock_a_bye": ("slam", "arm_r", "arm_l"),
    "high_note": ("spit", "arm_l"), "goodnight_moon": ("lob", "arm_l", "arm_r"), "sleepy_sob": ("lunge", "arm_r")})

# ------------------------------------------------------------------------------------------ mirror baby
SPECS["mirror_baby"] = finish({
    "id": "mirror_baby",
    "concept": "Mirror Baby: a creepy-cute pale blue-silver doll baby with huge unblinking glossy eyes inside a tall ornate cracked silver hand-mirror frame, reversed cool colours, pale baby arms reaching out of the glass, shards of mirror around, no diaper pin",
    "lift": 30,
    "parts": [
        P("body", "a tall ornate silver mirror frame with a glossy pale-cyan glass pane, small cracks at the corners, the glass empty and blank (NO baby), standing upright with a little pedestal foot", 640, (0.5, 0.95), None, 2, model="pro"),
        P("arm_r", "one pale blue-silver doll baby arm with a chubby hand reaching down, the shoulder end fading into glassy ripples, hanging down", 220, (0.5, 0.07), (0.88, 0.5), 3, model="pro"),
        P("arm_l", "", 220, (0.5, 0.07), (0.12, 0.5), 3, mirror_of="arm_r"),
    ],
    "swaps": [
        head_swap("the head only: a pale blue-silver doll baby head with huge unblinking glossy eyes, a tiny curl of hair, rosy cheeks, slightly cracked like glass", "the face fractures into two overlapping reflections, eyes glowing violet, a second tiny mouth on the cheek", "the face is shattered into floating glass shards, three eyes, a manic giggle, reflections everywhere", 250, (0.5, 0.32), pivot=(0.5, 0.5)),
        aura("an orbiting ring of extra pale baby hands reaching out and small mirror shards around an empty centre (no large character)", "a huge swarm of dozens of pale baby hands and many reflections of a baby face and flying glass shards around an empty centre (no large character)"),
        S("crack", {"none": None, "c1": "a few thin glowing white crack lines across a mirror pane, nothing else, transparent glass", "c2": "many spreading cracks across a mirror pane with chipped corners, nothing else", "c3": "only shattered glass inside a pane: a big jagged hole in the middle and radiating cracks with glowing white edges and a few hanging shards, absolutely NO frame, NO border, NO handle, NO mirror outline"}, "none", 470, (0.5, 0.5), (0.5, 0.45), 3),
        weak("a glowing pink cracked-mirror shard target with radiating burst lines, game weak-point marker", (0.5, 0.8)),
    ],
    "arms": ["arm_r", "arm_l"], "sway_bones": [],
    "phase_swaps": {"crack": {1: "c1", 2: "c2", 3: "c3"}},
    "moves": None,
})
SPECS["mirror_baby"]["moves"] = styles("mirror_baby", {
    "mb_stare": ("lunge", "arm_r"), "mb_babble": ("spit", "arm_r"), "mb_copy": ("swing", "arm_r", "arm_l"), "mb_crawl": ("lunge", "arm_l"),
    "mb_giggle": ("spit", "arm_l"), "mb_copy_two": ("swing", "arm_l", "arm_r"), "mb_shard": ("lob", "arm_r", "arm_l"),
    "mb_hug": ("slam", "arm_r", "arm_l"), "mb_copy_three": ("swing", "arm_r", "arm_l")})

# ------------------------------------------------------------------------------------------ dentist
SPECS["dentist_phantom"] = finish({
    "id": "dentist_phantom",
    "concept": "the Dentist Phantom: a translucent ghostly dentist in a white lab coat that fades into mist below the waist, a surgical mask with a huge toothy grin drawn on it, a glowing round head mirror and headlamp, blue rubber gloves, holding a screaming drill and a tiny mouth mirror, a floating exam lamp beside him",
    "lift": 90,
    "parts": [
        P("body", "the white lab coat torso fading into wispy mist at the bottom, with a pocket full of tools, NO head, NO arms, empty collar at the top", 470, (0.5, 0.9), None, 2, model="pro"),
        P("arm_r", "ONE single arm only (no coat body, no torso, no second hand): a white coat sleeve hanging straight down from a rounded shoulder cap to a blue rubber glove gripping a dental drill with a spinning bit", 360, (0.5, 0.07), (0.85, 0.2), 3, model="pro"),
        P("arm_l", "ONE single arm only (no coat body, no torso, no second hand): a white coat sleeve hanging straight down from a rounded shoulder cap to a blue rubber glove holding a tiny round dental mouth mirror on a stick", 330, (0.5, 0.07), (0.15, 0.2), 0),
        P("lamp", "a floating articulated dental exam lamp on a bent arm with a big glowing yellow lamp head, base end overlapped", 300, (0.5, 0.92), (0.1, 0.0), 4, parent="body"),
    ],
    "swaps": [
        head_swap("the head only: a pale ghost face wearing a surgical mask drawn with a huge toothy grin, round head mirror with a glowing headlamp on the forehead, bushy white eyebrows over huge eyes", "mask torn open showing too many teeth, headlamp blazing, eyes glowing blue", "face is a giant gaping mouth full of enormous teeth with tiny eyes above it, lamp shattered, dark cavity mist pouring out", 310, (0.5, 0.06)),
        aura("floating teeth, dental picks and a ring of cold blue glow orbiting an empty centre (no large character)", "a thin ring of flying teeth, spinning drills and wisps of purple cavity smoke around a large completely EMPTY green centre (the middle must stay plain green, no disc, no mouth, no character)"),
        weak("a glowing pink cavity-tooth target with radiating burst lines, game weak-point marker", (0.5, 0.4)),
    ],
    "arms": ["arm_r", "arm_l"], "extra_bones": ["lamp"], "sway_bones": [],
    "moves": None,
})
SPECS["dentist_phantom"]["moves"] = styles("dentist_phantom", {
    "dp_drill_hum": ("lunge", "arm_r"), "dp_lamp_glare": ("spit", "lamp"), "dp_floss_flail": ("swing", "arm_l", "arm_r"), "dp_polish": ("swing", "arm_r"),
    "dp_scrape": ("swing", "arm_r", "arm_l"), "dp_spit_sink": ("spit", "arm_l"), "dp_x_ray": ("spit", "lamp"), "dp_numbing": ("lob", "arm_l", "arm_r"),
    "dp_gas": ("spit", "arm_l"), "dp_wiggle": ("lunge", "arm_l")})










# ------------------------------------------------------------------------------------------ older enemies (D238)
# These have no move data of their own (HllBattleArt uses them as stand-in art), so each gets
# three named moves: two attacks and a room surge.
SPECS["haunted_mobile"] = finish({
    "id": "haunted_mobile",
    "concept": "the Haunted Mobile: a possessed baby crib mobile hanging from a hook: a wooden cross-bar painted with stars, a sinister grinning crescent-moon face hub in the middle, plush giraffes with grim little faces and felt stars dangling on strings from the bar ends, glowing purple haunted wisps",
    "lift": 0,
    "parts": [
        P("body", "the wooden cross-bar top of a crib mobile only: two crossed painted wooden bars with star decals and a metal hanging hook and ring on top, NO face, NO hanging toys, NO strings", 260, (0.5, 0.2), None, 2, model="pro"),
        P("giraffe_r", "EXACTLY ONE single small plush giraffe toy (one animal only, nothing else in the image: NO crossbar, NO moon, NO stars, NO other giraffes, NO hook) with a grim scowling little face, a short string stub at the very top, dangling straight down, front view, tall narrow shape", 190, (0.5, 0.02), (0.95, 0.62), 3, model="pro"),
        P("giraffe_l", "", 300, (0.5, 0.02), (0.05, 0.62), 3, mirror_of="giraffe_r"),
        P("star_r", "ONE felt star ornament with stitched angry eyebrows hanging from a short string at the top, dangling straight down", 140, (0.5, 0.02), (0.75, 0.45), 1, model="pro"),
        P("star_l", "", 220, (0.5, 0.02), (0.25, 0.45), 1, mirror_of="star_r"),
    ],
    "swaps": [
        head_swap("the hub ornament only: a wooden crescent-moon with a sinister grinning cartoon face, hanging from a short string at the top", "the moon glows purple, eyes burning, the string crackling with ghost wisps", "the moon cracked and blazing, mouth gaping, tiny ghost giraffes swirling around it", 260, (0.5, 0.55), pivot=(0.5, 0.05)),
        aura("purple ghost wisps and floating musical notes orbiting an empty centre (no character)", "a whirling storm of purple ghost fire, spinning stars and tiny screaming giraffes around an empty centre (no character)"),
        weak("a glowing pink frayed-string target with radiating burst lines, game weak-point marker", (0.5, 0.2), h=140),
    ],
    "arms": ["giraffe_r", "giraffe_l"], "sway_bones": ["star_r", "star_l"],
    "moves": {"mobile_spin": ("spin", "giraffe_r"), "toy_drop": ("lob", "giraffe_r", "giraffe_l"),
              "lullaby_drone": ("surge", "giraffe_r", "giraffe_l")},
})

SPECS["closet_shadow"] = finish({
    "id": "closet_shadow",
    "concept": "the Closet Shadow: a tall inky-black shadow monster oozing out of a half-open closet, a smoky wispy body with a long trailing tail of shadow, long thin arms with oversized curled claw fingers, glowing yellow eyes and a huge crooked toothy grin, a coat hanger stuck on its head like a crown",
    "lift": 40,
    "parts": [
        P("body", "the smoky inky-black shadow torso fading into a long wispy trailing tail at the bottom, with a deep violet rim light, NO head, NO arms", 440, (0.5, 0.9), None, 2, model="pro"),
        P("arm_r", "ONE long thin inky shadow arm hanging straight down from a rounded shoulder cap, ending in an oversized hand with long curled claw fingers, violet rim light", 380, (0.5, 0.05), (0.85, 0.15), 3, model="pro"),
        P("arm_l", "", 380, (0.5, 0.05), (0.15, 0.15), 0, mirror_of="arm_r"),
    ],
    "swaps": [
        head_swap("the head only: an inky smoky shadow head with glowing yellow eyes, a huge crooked toothy grin and a wire coat hanger perched on top like a crown", "eyes blazing orange, the grin wider, the hanger bent into horns, smoke curling up", "three glowing eyes, the mouth a gaping void full of jagged teeth, the shadow splitting into tendrils", 300, (0.5, 0.06)),
        aura("drifting shadow tendrils and floating coat hangers around an empty centre (no character)", "a swirling vortex of black smoke, clutching shadow hands and flying clothes around an empty centre (no character)"),
        weak("a glowing pink nightlight-bulb target with radiating burst lines, game weak-point marker", (0.5, 0.35)),
    ],
    "arms": ["arm_r", "arm_l"], "sway_bones": [],
    "moves": {"shadow_swipe": ("swing", "arm_r", "arm_l"), "closet_lunge": ("lunge", "arm_r"),
              "lights_out": ("surge", "arm_r", "arm_l")},
})

SPECS["dust_bunny_king"] = finish({
    "id": "dust_bunny_king",
    "concept": "the Dust Bunny King: a plump grumpy grey dust-bunny made of lint clumps with a sewing-thimble crown, a bristly broom-straw beard, a cape made of an old sock, little dusty arms holding a toothbrush scepter, droopy dusty ears, beady red eyes",
    "lift": 40,
    "parts": [
        P("body", "the round plump fluffy grey dust-clump body with an old striped sock draped as a cape behind it, smooth rounded top with NO neck stump, NO head, NO ears, NO arms, NO hands, NO paws", 420, (0.5, 0.9), None, 2, model="pro"),
        P("arm_r", "ONLY a single fluffy grey dust-bunny arm and paw, cropped at the shoulder, nothing else: NO head, NO ears, NO body, NO crown, NO cape, NO face; the paw grips an upright toothbrush, arm hanging straight down, tall narrow shape", 290, (0.5, 0.08), (0.86, 0.32), 3, model="pro"),
        P("arm_l", "ONE short fluffy grey dust arm on its own hanging down from a rounded shoulder cap with an open empty paw", 210, (0.5, 0.08), (0.14, 0.32), 0, model="pro"),
    ],
    "swaps": [
        head_swap("the head only with its two droopy dusty rabbit ears attached on top: a round grumpy grey dust-bunny face with beady red eyes, a bristly broom-straw beard and a silver sewing-thimble crown", "the thimble crown glowing, beard bristling outward, eyes blazing orange", "the beard exploded into a huge dust cloud, the thimble dented, eyes glowing white, a massive sneeze building", 360, (0.5, 0.12)),
        aura("a few small dust bunnies and lint tufts hopping in a ring around an empty centre (no large character)", "a swirling ring of dust clouds, lint and dozens of tiny dust bunnies around an empty centre (no large character)"),
        weak("a glowing pink tickly-nose target with radiating burst lines, game weak-point marker", (0.5, 0.45)),
    ],
    "arms": ["arm_r", "arm_l"], "sway_bones": [],
    "moves": {"royal_flop": ("slam", "arm_r", "arm_l"), "lint_sneeze": ("spit", "arm_l"),
              "dust_storm": ("surge", "arm_r", "arm_l")},
})
