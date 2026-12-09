"""The track list: one entry per piece of music in the game, with the prompt that makes it.

Every entry is editable source. `bpm` and `key` are stated in the Lyria prompt and checked
against the audio afterwards. `use` says where the game plays it (see game/runtime/audio/
hll_music_cues.gd). `kind` is "battle" for tracks that get a beatmap.
"""

from __future__ import annotations

from dataclasses import dataclass, field

NEGATIVE = (
    "vocals, singing, lyrics, choir words, spoken voice, generic background music, stock library music, "
    "corporate, elevator music, lofi study beat, ambient drone, sound effects, silence, tempo changes, "
    "key changes, fade out, fade in"
)

# Shared identity of the whole game: funny, spooky-cute, Friday Night Funkin' energy.
FLAVOUR = "funny spooky-cute cartoon haunted-house mood with a memorable catchy hook that repeats"


@dataclass
class Track:
    id: str
    use: str
    bpm: int
    key: str
    prompt: str
    kind: str = "loop"  # "battle" tracks also get beatmaps
    clips: int = 5  # candidates generated per track
    join: int = 3  # clips joined into the final loop
    seed: int = 1000
    negative_extra: str = ""
    notes: list[str] = field(default_factory=list)

    def full_prompt(self) -> str:
        return (
            f"{self.prompt} Tempo exactly {self.bpm} BPM, steady 4/4, key of {self.key}. "
            f"Instrumental. Strong identity, {FLAVOUR}."
        )

    def negative(self) -> str:
        return NEGATIVE + (", " + self.negative_extra if self.negative_extra else "")


TRACKS: list[Track] = [
    # ---- screens -------------------------------------------------------------------------
    Track(
        "menu_theme", "title screen and lobby", 112, "C major",
        "Cheeky title-screen theme. A toy piano and celesta play a bouncy hook, a wobbly theremin answers it, "
        "plucked pizzicato strings, a tuba oom-pah bass, finger snaps and a tiny shaker. Playful, grinning, a little creepy.",
        seed=2100,
    ),
    Track(
        "shop_theme", "workshop and shop", 108, "F major",
        "Shopkeeper theme for a crafting workshop. Honky-tonk piano riff, wood blocks, a slide whistle, "
        "bouncy upright bass, brushed swing drums, little bells that sound like a shop door. Busy, tinkering, mischievous.",
        seed=2200,
    ),
    Track(
        "night_theme", "night phase", 76, "A minor",
        "Spooky-cute night theme. Celesta melody over creeping pizzicato bass, a soft heartbeat kick, "
        "a tiny friendly ghost theremin, wood-block tip-toe steps, a distant music box. Hushed but with a clear sing-along motif.",
        seed=2300, negative_extra="loud drums, distorted guitar",
    ),
    Track(
        "bedtime_theme", "bedtime in the house", 68, "D major",
        "Sleepy bedtime lullaby with a wink. Music box carrying a simple memorable melody, warm cello, "
        "soft brushed shaker, a slow yawning trombone, glockenspiel twinkles. Cozy and a bit eerie at the edges.",
        seed=2400, clips=9, negative_extra="loud drums, distorted guitar",
    ),
    Track(
        "results_theme", "morning results screen", 110, "G major",
        "Morning tally theme. Upbeat toy-band shuffle, ukulele strum, whistling-style lead, kazoo, "
        "hand claps, bouncy bass. Cheerful bragging energy.",
        seed=2500,
    ),
    Track(
        "ending_theme", "the ending", 84, "E-flat major",
        "Bittersweet funny ending theme. Warm piano arpeggio and a singing cello melody with a goofy bassoon counter-line, "
        "soft strings swelling, gentle kick and rim shot, music box. Heart-warming, a little silly, a grand last-day feeling.",
        seed=2600, negative_extra="heavy drums",
    ),
    Track(
        "epilogue_theme", "epilogue card", 72, "C major",
        "Gentle epilogue. Solo piano and celesta with a tender memorable theme, light pizzicato, a soft clarinet, "
        "tiny wind chimes. Reflective, fond, with a smile.",
        seed=2700, negative_extra="drums, heavy bass",
    ),
    Track(
        "handoff_theme", "generation handoff", 96, "G major",
        "Passing-the-torch theme. A rolling warm piano ostinato, a folk acoustic guitar, a fiddle melody with a hopeful hook, "
        "stomp and clap rhythm that builds, a toy glockenspiel. Fresh start, family, a nod to what came before.",
        seed=2800,
    ),
    # ---- day theme per age stage --------------------------------------------------------
    Track(
        "day_theme", "day, baby stage", 100, "F major",
        "Crawling-baby day theme. Music box and kazoo play a mischievous nursery-rhyme hook, strummed ukulele, "
        "squeaky-toy percussion, rattles, a bouncing pizzicato bass, a baby-gate creak groove.",
        seed=3100,
    ),
    Track(
        "day_toddler", "day, toddler stage", 118, "G major",
        "Waddling toddler parade. A toy marching band: glockenspiel hook, kazoo, tuba bounce, snare rolls and cymbal crashes "
        "that keep tumbling over, whistle, a stompy run-around rhythm.",
        seed=3200,
    ),
    Track(
        "day_kid", "day, kid stage", 126, "D major",
        "Playground afternoon. Twangy surf guitar hook, hand claps, a recess-bell glockenspiel, bouncy bass, "
        "a skipping-rope drum beat, cheeky whistle. Sneaky and energetic.",
        seed=3300,
    ),
    Track(
        "day_teen", "day, teen stage", 100, "E minor",
        "Moody-cute teenager theme. Detuned synth arpeggios, a sarcastic wobbly bass, snappy half-time drums with trap hi-hats, "
        "a sulky but catchy electric piano hook, record scratch accents.",
        seed=3400,
    ),
    Track(
        "day_adult", "day, adult stage", 92, "B-flat major",
        "Tired-but-cozy grown-up theme, dad-jazz. Warm Rhodes keys, a walking upright bass, brushed drums, "
        "a smoky saxophone hook that sighs, finger snaps, a coffee-mug clink rhythm.",
        seed=3500,
    ),
    # ---- minion fights (battle music, beatmapped) ---------------------------------------
    Track(
        "battle_01", "minion fight A", 128, "C minor",
        "Friday-Night-Funkin' style battle. Punchy funk-rock drums with a hard snare on 2 and 4, a catchy brass-and-chiptune lead hook "
        "that you can hum, slapped bass, spooky organ stabs. High energy, clear beat for rhythm play.",
        kind="battle", clips=6, seed=4100,
    ),
    Track(
        "battle_02", "minion fight B", 138, "G minor",
        "Ska-punk battle theme for a rhythm game. Upstroke guitar skank, bright trumpet and trombone hook, "
        "driving punk drums with snare on 2 and 4, walking bass. Silly spooky organ run. Clear beat, high energy.",
        kind="battle", clips=6, seed=4200,
    ),
    Track(
        "battle_03", "minion fight C", 148, "D minor",
        "Chiptune electro battle for a rhythm game. Square-wave lead with a catchy hook, pulse bass, four-on-the-floor kick with snare on 2 and 4, "
        "arpeggio runs, a haunted music-box bridge. Fast, punchy, clear beat.",
        kind="battle", clips=6, seed=4300,
    ),
    # ---- bosses (battle music, beatmapped) ----------------------------------------------
    Track(
        "boss_mismatched_sock_monster", "boss: Mismatched Sock Monster", 140, "E minor",
        "Squelchy funk boss battle. Wah guitar riff, slide-whistle lead hook, wobbly synth bass, punchy drums with snare on 2 and 4, "
        "clown-horn stabs. Goofy menace, clear beat for a rhythm game.",
        kind="battle", clips=6, seed=5100,
    ),
    Track(
        "boss_bathtime_kraken", "boss: Bathtime Kraken", 150, "D minor",
        "Surf-rock sea-shanty boss battle. Tremolo reverb guitar hook, a squeaky rubber-duck lead melody, thundering toms, "
        "hard snare on 2 and 4, bubbly synth, accordion stabs. Splashy and huge, clear beat for a rhythm game.",
        kind="battle", clips=6, seed=5200,
    ),
    Track(
        "boss_broccoli_lich", "boss: Broccoli Lich", 160, "C-sharp minor",
        "Cartoon-metal boss battle. Baroque harpsichord hook, church pipe organ, galloping double kick, crunchy rhythm guitar, "
        "snare on 2 and 4, evil-laugh brass stabs. Dramatic but funny, clear beat for a rhythm game.",
        kind="battle", clips=6, seed=5300,
    ),
    Track(
        "boss_dentist_phantom", "boss: Dentist Phantom", 168, "G minor",
        "Horror-ska-punk boss battle. Buzzing drill-like tremolo strings, a creepy waltz theme turned into a fast 4/4 punk beat, "
        "bright staccato brass hook, snare on 2 and 4, a theremin screech. Frantic, clear beat for a rhythm game.",
        kind="battle", clips=6, seed=5400,
    ),
    Track(
        "boss_dust_bunny_queen", "boss: Dust Bunny Queen", 132, "F-sharp minor",
        "Regal trap-orchestra boss battle. A proud brass fanfare hook with sneezy staccato stabs, harpsichord, "
        "heavy 808 kick, rolling hi-hats, snare on 2 and 4, swirling strings. Royal and dusty, clear beat for a rhythm game.",
        kind="battle", clips=6, seed=5500,
    ),
    Track(
        "boss_lullaby_banshee", "boss: Lullaby Banshee", 144, "A minor",
        "Drum-and-bass-flavoured boss battle built on a twisted music-box lullaby hook. Wailing theremin, hard breakbeat drums with snare on 2 and 4, "
        "growling bass, eerie bells. Beautiful and terrifying, clear beat for a rhythm game.",
        kind="battle", clips=6, seed=5600,
    ),
    Track(
        "boss_mirror_baby", "boss: Mirror Baby", 156, "B minor",
        "Glitchy electro-swing boss battle with call-and-response melodies that echo each other like a mirror. Stuttering synth lead, "
        "swung brass, punchy drums with snare on 2 and 4, bright bass. Uncanny and playful, clear beat for a rhythm game.",
        kind="battle", clips=6, seed=5700,
    ),
    Track(
        "boss_vacuum_wraith", "boss: Vacuum Wraith", 174, "E minor",
        "Frantic breakbeat-chiptune boss battle. A roaring distorted bass that sounds like a vacuum cleaner, whirring filter sweeps, "
        "a fast square-wave hook, snare on 2 and 4, siren stabs. Loud and relentless, clear beat for a rhythm game.",
        kind="battle", clips=6, seed=5800,
    ),
]

BY_ID = {t.id: t for t in TRACKS}
