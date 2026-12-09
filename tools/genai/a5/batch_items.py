import json, sys, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import icons
d = json.load(open(pathlib.Path(__file__).parent / "items.json", encoding="utf-8"))
jobs = []
pre = {"gear": "Equipment item", "skills": "Skill emblem (a bold symbolic picture of the move or talent)", "cosmetics": "Dress-up cosmetic item",
       "ingredients": "Household crafting ingredient (a lovable everyday household object)", "states": "Body-state status badge (the funny condition shown as one clear symbolic picture)",
       "statuses": "Battle status-effect badge (one clear symbolic picture)", "moves": "Battle move icon (one clear symbolic picture of the attack)"}
for kind, p in pre.items():
    for x in d[kind]:
        jobs.append((f"items/{kind}/{x['id']}.png", f"{p}: {x['name']}. {x['flavor']}"))
if len(sys.argv) > 1 and sys.argv[1] == "reverse":
    jobs.reverse()
icons.run(jobs, 8)
