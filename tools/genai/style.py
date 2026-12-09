"""Shared art direction prompts. Every asset prompt starts from these blocks."""

STYLE = (
    "Art style: premium hand-drawn 2D cartoon for a rhythm-battle game in the spirit of Friday Night Funkin' "
    "and Newgrounds flash cartoons, crossed with the bold graphic energy of Spider-Man: Into the Spider-Verse. "
    "Thick confident dark-purple ink outlines (#1d1330) with varied line weight, chunky exaggerated proportions, "
    "huge expressive eyes, squash-and-stretch friendly shapes, extremely vibrant saturated colours "
    "(hot pink, electric cyan, lime, tangerine, grape purple), cel shading with ONE hard shadow tone and one "
    "small rim highlight, a little halftone dot texture in the shadows. Funny, mischievous, lovable. "
    "NOT pixel art, NOT vector clip-art, NOT flat corporate illustration, NOT 3D render, NOT photo-real, "
    "NOT over-detailed painterly rendering. No text, no watermark, no signature."
)

KEY_BG = (
    "Background: a perfectly flat, uniform pure green (#00FF00) chroma-key background filling the whole "
    "image edge to edge, no gradient, no floor, no cast shadow, no other green anywhere on the subject."
)

PART_RULES = (
    "This is ONE separate cut-out animation part for a 2D skeletal rig. Draw only this part, complete and "
    "un-occluded, including the hidden overlap area that would normally be covered by the neighbouring part "
    "(extend the joint end into a rounded overlap cap so it can rotate without gaps). Neutral rest pose, "
    "straight-on, centred, fully inside the frame with margin. Same outline weight and shading as the reference."
)

FX_STYLE = (
    "Chunky retro pixel-art visual effect sprite, big readable pixels (about 64x64 pixel grid upscaled), "
    "limited bright palette, crisp hard edges, no anti-aliasing, high-energy cartoon impact. "
    "On a flat pure green (#00FF00) background."
)
