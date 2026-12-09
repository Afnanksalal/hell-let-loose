"""List boss move ids (attacks and surges) from game/data/bosses/*.tres."""
import re
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]


def boss_moves(boss_id: str) -> list[tuple[str, bool]]:
    t = (REPO / "game" / "data" / "bosses" / f"{boss_id}.tres").read_text(encoding="utf-8")
    pat = r'script = ExtResource\("3_bmove"\)\nid = &"(\w+)"\nkind = (\d)'
    seen, out = set(), []
    for m in re.finditer(pat, t):
        if m.group(1) not in seen:
            seen.add(m.group(1))
            out.append((m.group(1), m.group(2) == "1"))
    return out


if __name__ == "__main__":
    for f in sorted((REPO / "game" / "data" / "bosses").glob("*.tres")):
        print(f.stem, [m + ("*" if s else "") for m, s in boss_moves(f.stem)])
