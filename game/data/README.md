# Game data

Authored items, moves, customization definitions and story events belong here. Evaluate Godot Resource definitions against JSON for authored and localized content. Definitions need stable identifiers, validation and save-version compatibility; avoid encoding progression through file order.

`identity/parts/` holds character parts and `identity/poses/` holds poses, both Resources with an `id` equal to the file name ([identity engine](../../docs/architecture/identity.md)).

Moves, statuses, enemies and storylets are Resources with a stable `id` equal to the file name. `HllContent.load_all()` reads them into an `HllRegistry`, which reports duplicate ids and references to ids that do not exist, and `locale/en.json` holds their localization keys and texts. See the [foundation core](../../docs/architecture/foundation-core.md).
