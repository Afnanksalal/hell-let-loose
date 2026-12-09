"""Character specs for worker A2 (grown-ups and animals). See decisions D220-D229."""

from __future__ import annotations

# body: template name in a2_build.TEMPLATES. tint: True gives the hair and the
# outfit as separate light-grey parts the engine tints with identity colours.
# extra: additional anim sets ("parent" = patrol/flashlight/suspicious/catch,
# "battle" = battle_idle/attack/hurt/ko/victory/special).

HUMANS: dict[str, dict] = {
    "mom": {
        "body": "giant",
        "tint": False,
        "extra": ["parent"],
        "desc": (
            "MOM, the baby's mother, seen from a baby's point of view: a comically huge, towering tall woman "
            "with long legs and a big head, exhausted and suspicious. Messy tangerine-orange hair piled in a "
            "lopsided bun with a pencil stuck in it, heavy sleepy half-lidded eyes with dark bags, one eyebrow "
            "raised in suspicion, warm peach skin. Wears an oversized grape-purple bathrobe over hot-pink "
            "pyjamas with white polka dots, fluffy cyan slippers."
        ),
        "voice_tones": ["dry", "worried", "smug", "sleepy", "giddy", "dramatic"],
    },
    "dad": {
        "body": "giant_wide",
        "tint": False,
        "extra": ["parent"],
        "desc": (
            "DAD, the baby's father, seen from a baby's point of view: a comically huge, towering, broad and "
            "pear-shaped man with a big round head, permanently sleepy and suspicious. Scruffy dark-brown "
            "bed-head hair sticking up, thick stubble, droopy tired eyes with bags, a squinting suspicious "
            "look, tan skin. Wears a stretched lime-green t-shirt with a coffee stain, electric-cyan plaid "
            "pyjama trousers, one sock half off, big brown slippers."
        ),
        "voice_tones": ["dry", "worried", "smug", "sleepy", "giddy", "dramatic"],
    },
    # Mentors double as the elders of earlier generations (D222): bald head + separate tintable hair,
    # outfit drawn light grey so identity colours of the generation-1 baby carry the family look.
    "mentor_grumpy_grandpa": {
        "body": "elder",
        "tint": True,
        "extra": ["battle"],
        "desc": (
            "GRUMPY GRANDPA, an old man mentor: short and hunched, huge bushy eyebrows, a big round nose, "
            "a magnificent droopy moustache, wrinkly face, permanently scowling. Wears a cardigan with "
            "elbow patches, baggy trousers, and old-man slippers."
        ),
        "hair": "a horseshoe fringe of fluffy hair around a bald crown plus the droopy moustache",
    },
    "mentor_sneaky_aunt": {
        "body": "slim",
        "tint": True,
        "extra": ["battle"],
        "desc": (
            "SNEAKY AUNT, a mischievous grown woman mentor: tall and slinky, sly half-smile, cat-eye "
            "sunglasses pushed up on her head, long pointed nose. Wears a turtleneck sweater with "
            "deep pockets bulging with stolen biscuits, slim trousers and soft sneaking socks."
        ),
        "hair": "a long sleek swooping ponytail", "hair_behind": True,
    },
    "mentor_dog_whisperer": {
        "body": "adult",
        "tint": True,
        "extra": ["battle"],
        "desc": (
            "THE DOG WHISPERER NEXT DOOR, a gentle round grown man mentor: soft chubby build, kind droopy "
            "eyes, big ears, dog hair stuck all over his clothes. Wears a fleece vest with paw prints over "
            "a shirt, cargo shorts with treat pouches, hiking sandals with socks."
        ),
        "hair": "a fluffy shaggy mop of hair on top and over the ears only, NO beard, NO moustache", "hair_behind": True, "beard": "a full fluffy short beard that wraps the jaw and chin, with no mouth in it (a clear gap where the mouth goes) and nothing above the cheeks",
    },
    "mentor_drill_nanny": {
        "body": "adult",
        "tint": True,
        "extra": ["battle"],
        "desc": (
            "DRILL NANNY, a strict grown woman mentor: square-jawed, ramrod straight posture, piercing eyes, "
            "a whistle on a cord around her neck. Wears a crisp nanny uniform dress with a starched apron "
            "and a tiny peaked cap, sturdy lace-up boots."
        ),
        "hair": "a tight severe bun with two crossed hair pins", "hair_behind": True,
    },
    "mentor_gossip_granny": {
        "body": "elder_round",
        "tint": True,
        "extra": ["battle"],
        "desc": (
            "GOSSIP GRANNY, an old woman mentor: tiny, round and bouncy, huge round glasses, a wide "
            "delighted gossiping grin, rosy cheeks, pearl necklace. Wears a floral cardigan over a "
            "dress, carries nothing, comfy orthopaedic shoes."
        ),
        "hair": "a big puffy cloud perm", "hair_behind": True,
    },
    # Elders: the grown-up baby of an earlier generation (D222). Bald head + tintable hair and outfit; shared
    # round big eyes, small button nose and rosy cheeks as the family resemblance with the babies.
    "elder_soft": {
        "body": "elder_round",
        "tint": True,
        "extra": [],
        "desc": (
            "A SOFT GROWN-UP, the baby of an earlier generation grown old: short and cuddly, round face, "
            "big kind round eyes, small button nose, rosy cheeks, gentle smile, small round glasses. Wears a "
            "cosy knitted cardigan over a plain dress shirt, comfy trousers and slippers."
        ),
        "hair": "a short soft curly cap of hair", "hair_behind": True,
    },
    "elder_stern": {
        "body": "elder",
        "tint": True,
        "extra": [],
        "desc": (
            "A STERN GROWN-UP, the baby of an earlier generation grown old: tall and straight, a long face "
            "with big round eyes, small button nose, a firm line of a mouth, one raised eyebrow. Wears a "
            "buttoned waistcoat over a shirt, neat trousers and polished shoes, a pocket watch chain."
        ),
        "hair": "neat short swept-back hair", "hair_behind": True,
    },
    "elder_wild": {
        "body": "slim",
        "tint": True,
        "extra": [],
        "desc": (
            "A WILD GROWN-UP, the baby of an earlier generation grown old: wiry and lively, big round eyes "
            "with a cheeky glint, small button nose, rosy cheeks, a crooked grin with a missing tooth. Wears "
            "a patched jacket over a striped jumper, baggy trousers and mismatched boots."
        ),
        "hair": "a big wild untidy tuft of hair sticking in all directions", "hair_behind": True,
    },    # Neighbours (visitor_neighbour_*). Five distinct designs (D223).
    "neighbour_borrow": {
        "body": "slim",
        "tint": False,
        "extra": [],
        "desc": (
            "THE BORROWING NEIGHBOUR, a lanky grinning young man who never returns anything: "
            "gap-toothed sheepish grin, messy electric-cyan hair, a hoodie with a garden rake logo, "
            "ripped jeans, mismatched sneakers, lime skin-tight beanie."
        ),
    },
    "neighbour_casserole": {
        "body": "round",
        "tint": False,
        "extra": [],
        "desc": (
            "THE CASSEROLE NEIGHBOUR, a big round cheerful woman: huge welcoming smile, rosy cheeks, "
            "tight hot-pink curls, oven-mitt on one hand, a frilly tangerine apron over a polka-dot dress, "
            "fluffy house slippers. Dark brown skin."
        ),
    },
    "neighbour_clipboard": {
        "body": "adult",
        "tint": False,
        "extra": [],
        "desc": (
            "THE CLIPBOARD NEIGHBOUR, a fussy rule-obsessed man from the residents' committee: neat "
            "side-parted grape-purple hair, thin pencil moustache, tiny rectangular glasses, judgemental "
            "pinched face. Wears a buttoned cardigan vest, a bow tie, pressed trousers with a crease, "
            "shiny loafers. Pale skin."
        ),
    },
    "neighbour_gossip": {
        "body": "slim",
        "tint": False,
        "extra": [],
        "desc": (
            "THE GOSSIP NEIGHBOUR, a dramatic middle-aged woman always leaning over the hedge: enormous "
            "lime-green hair rollers, a mud face-mask half peeled, wide nosy eyes, a leopard-print robe, "
            "fuzzy hot-pink slippers. Olive skin."
        ),
    },
    "neighbour_parrot": {
        "body": "round",
        "tint": False,
        "extra": [],
        "desc": (
            "THE PARROT NEIGHBOUR, an eccentric chubby old sailor man: bushy white beard, captain's cap, "
            "a bright red-and-cyan parrot perched on his shoulder (drawn as part of the torso), "
            "a striped tangerine-and-white shirt, rolled trousers, rubber boots."
        ),
    },
    # Other visitors that speak in the day phase (game/data/world/parts/visitor_*.tres).
    "visitor_grandma": {
        "body": "elder_round",
        "tint": False,
        "extra": [],
        "desc": (
            "GRANDMA WITH A PURSE FULL OF MINTS: a sweet tiny old lady with a lavender perm, cat-eye "
            "glasses on a chain, a huge mint-green handbag on her arm (part of the torso), "
            "a knitted cardigan in hot pink, sensible shoes. Soft brown skin."
        ),
    },
    "visitor_babysitter": {
        "body": "slim",
        "tint": False,
        "extra": [],
        "desc": (
            "THE BABYSITTER, a bored teenage girl: phone-glazed half-lidded eyes, big headphones around "
            "the neck, cyan-and-pink dyed pigtails, an oversized band t-shirt, striped knee socks, "
            "chunky sneakers. Light brown skin."
        ),
    },
    "visitor_daycare_teacher": {
        "body": "adult",
        "tint": False,
        "extra": [],
        "desc": (
            "THE DAYCARE TEACHER, an endlessly patient young man: huge calm smile, round glasses, "
            "tangerine curly hair, a lanyard with a name badge (no readable text), a rainbow jumper "
            "smeared with finger paint, corduroy trousers. Dark skin."
        ),
    },
}

DOG = {
    "id": "biscuit",
    "desc": (
        "BISCUIT, the family dog: a scruffy, lovable, slightly dim medium-sized mutt with golden "
        "biscuit-coloured fur, big floppy ears, one ear inside-out, a huge black nose, a waggy tail, "
        "a hot-pink collar with a bone-shaped tag (no text). Side view, facing right, standing on four legs."
    ),
}

NARRATOR = {
    "id": "narrator",
    "desc": (
        "THE NARRATOR of the game, a theatrical old storyteller owl wearing a tiny grape-purple velvet "
        "smoking jacket, a monocle, a loosened bow tie, holding an open storybook, feathers in tangerine "
        "and cream, huge expressive eyes, bust portrait from the chest up, facing three-quarters toward "
        "the viewer."
    ),
    "emotions": {
        "neutral": "calm knowing look, slight smile",
        "amused": "eyes squeezed with laughter, beak open chuckling",
        "dramatic": "wing raised theatrically, wide eyes, beak open declaiming",
        "worried": "brows tilted up, sweat drop, nervous beak",
        "sleepy": "drooping heavy eyelids, little yawn, monocle slipping",
        "smug": "one brow raised, sly half smile, monocle gleam",
    },
}
