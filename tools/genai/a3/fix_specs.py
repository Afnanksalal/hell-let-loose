"""One-off spec edits for the flaw-fix pass (kept for the record)."""
from pathlib import Path

p = Path(__file__).with_name("specs_bosses.py")
t = p.read_text(encoding="utf-8")
R = [
    ('P("body", "the round fluffy dust-clump body with a torn cobweb cape trim, NO head, NO ears, NO arms", 440,',
     'P("body", "ONE round fluffy grey dust-clump body blob on its own with a torn cobweb cape trim behind it, a smooth rounded top with NO neck and NO stump, NO head, NO ears, NO arms, NO hands, NO paws, NO scepter, nothing beside it", 440,'),
    ('"a see-through vacuum dust bag mostly empty with a few grey crumbs, belly-sized, front view"',
     '"a bright glowing cyan see-through vacuum dust bag with a thick hot-pink seam outline, nearly empty with a thin layer of grey dust at the bottom and a few crumbs, belly-sized, front view"'),
    ('"empty", 200, (0.5, 0.5), (0.5, 0.55), 4),', '"empty", 250, (0.5, 0.5), (0.5, 0.55), 4),'),
    ('(0.5, 0.05), (0.92, 0.35), 3, model="pro"),', '(0.5, 0.05), (0.88, 0.82), 3, parent="head", model="pro"),'),
    ('P("tent_l", "", 460, (0.5, 0.05), (0.08, 0.35), 3, mirror_of="tent_r"),',
     'P("tent_l", "", 460, (0.5, 0.05), (0.12, 0.82), 3, parent="head", mirror_of="tent_r"),'),
    ('(0.5, 0.05), (0.75, 0.2), 0),', '(0.5, 0.05), (0.72, 0.75), 0, parent="head"),'),
    ('P("tent_bl", "", 400, (0.5, 0.05), (0.25, 0.2), 0, mirror_of="tent_br"),',
     'P("tent_bl", "", 400, (0.5, 0.05), (0.28, 0.75), 0, parent="head", mirror_of="tent_br"),'),
    ('"a giant gaping dark mouth shadow with flying teeth and drills and cavity-dark mist around an empty centre (no large character)"',
     '"a thin ring of flying teeth, spinning drills and wisps of purple cavity smoke around a large completely EMPTY green centre (the middle must stay plain green, no disc, no mouth, no character)"'),
]
for a, b in R:
    assert a in t, a[:60]
    t = t.replace(a, b)
i = t.index('"c3": "')
j = t.index('"', i + 7)
t = t[:i] + '"c3": "only shattered glass inside a pane: a big jagged hole in the middle and radiating cracks with glowing white edges and a few hanging shards, absolutely NO frame, NO border, NO handle, NO mirror outline' + t[j:]
p.write_text(t, encoding="utf-8")
print("ok")
