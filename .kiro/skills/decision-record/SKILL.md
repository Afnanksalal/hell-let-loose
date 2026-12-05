---
name: decision-record
description: How to record or change a design decision in decisions/register.md. Use whenever a design or tech choice is made or changes.
---

# Decision record

1. Open `decisions/register.md`. Find the row, or add the next free ID (`D0xx`).
2. Status is one of: Open, Draft, Target, Partial, Accepted, Retired.
3. Write the chosen option and what stays open, in one row. Plain words.
4. Link the issue in the PR. Update the subsystem doc under `docs/`.
5. Keep a retired option if its tradeoff explains the outcome.
6. Never mark a draft Accepted because it appears in a file.
7. If a new decision conflicts with another row (for example D004 and D011), fix both rows in the same change.
