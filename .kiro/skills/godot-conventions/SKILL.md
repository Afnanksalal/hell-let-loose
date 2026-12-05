---
name: godot-conventions
description: Typed GDScript style, scene and Resource rules for Hell Let Loose. Use before writing or reviewing any .gd, .tscn or .tres file.
---

# Godot conventions

1. Type everything: variables, parameters, returns. Use `class_name` for reusable classes.
2. Files are snake_case. Nodes are PascalCase. Signals are past-tense verbs (`move_chosen`).
3. Put logic in `game/runtime/`, scenes in `game/scenes/`, definitions in `game/data/`.
4. Definitions (moves, items, story pieces, status effects) are `Resource` subclasses with a stable `id: StringName`. Never use display text as an id.
5. Keep game rules out of nodes. Pure functions on plain objects are easy to test.
6. Save data is separate from scene instances and carries a `version` int.
7. Before finishing: `python -m gdtoolkit.formatter <file>` then `python -m gdtoolkit.linter <file>`. Then add or run the GdUnit4 test for the change.
8. Never edit `addons/`.
