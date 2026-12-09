"""Print worker A2's spend from the shared ledger."""

import json
from pathlib import Path

L = Path(r"D:\hll-genai\spend-ledger.jsonl")
rows = [json.loads(x) for x in L.read_text(encoding="utf-8").splitlines() if x.strip()]
mine = [r for r in rows if r.get("worker") == "a2"]
print(f"a2 ${sum(r['usd'] for r in mine):.2f} in {len(mine)} rows; total ${sum(r['usd'] for r in rows):.2f}")
for r in mine[-5:]:
    print(r["t"], r["usd"], r["label"])
