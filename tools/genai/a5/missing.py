"""Lists the inventory ids that have no PNG yet."""
import collections
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
sys.argv = ["x", "none"]
import ui_batch  # noqa: E402

out = ui_batch.OUT
ui_missing = [a[0] for a, _ in ui_batch.jobs if not (out / a[0]).exists()]
d = json.load(open(pathlib.Path(__file__).parent / "items.json", encoding="utf-8"))
items_missing = []
for kind in ["gear", "skills", "cosmetics", "ingredients", "states", "statuses", "moves", "rarities"]:
    for x in d[kind]:
        if not (out / "items" / kind / (x["id"] + ".png")).exists():
            items_missing.append(kind + "/" + x["id"])
print("ui missing", len(ui_missing), ui_missing)
print("items missing", len(items_missing), dict(collections.Counter(i.split("/")[0] for i in items_missing)))
