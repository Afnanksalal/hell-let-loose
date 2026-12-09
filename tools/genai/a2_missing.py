"""List, per A2 character, which raw images are still missing."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import a2_build as b  # noqa: E402

for cid, sp in b.HUMANS.items():
    raw = b.RAW / cid / "raw"
    need = ["master", "head"] + (["hair"] if sp["tint"] else [])
    parts = dict(b.HUMAN_PARTS)
    if "parent" in sp["extra"]:
        parts.update(b.PARENT_PARTS)
    need += list(parts)
    need += [f"eyes_{k}" for k in b.EYES] + [f"brows_{k}" for k in b.BROWS] + [f"mouth_{k}" for k in b.MOUTHS]
    if "parent" in sp["extra"]:
        need += [f"mouth_{k}" for k in b.PARENT_MOUTHS]
    miss = [n for n in need if not (raw / f"{n}.png").exists()]
    print(cid, f"{len(need) - len(miss)}/{len(need)}", " ".join(miss))
raw = b.RAW / "biscuit" / "raw"
need = ["master"] + list(b.DOG_PARTS) + [f"head_{k}" for k in b.DOG_HEADS]
print("biscuit", " ".join(n for n in need if not (raw / f"{n}.png").exists()))
raw = b.RAW / "narrator" / "raw"
need = ["master"] + [f"emo_{k}" for k in b.NARRATOR["emotions"] if k != "neutral"]
print("narrator", " ".join(n for n in need if not (raw / f"{n}.png").exists()))
