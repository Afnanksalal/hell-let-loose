class_name HllRigFixture
extends RefCounted
## The test rig in tests/fixtures/rig (made by tools/genai/make_rig_fixture.py).

const ROOT: String = "res://tests/fixtures/rig"
const CHARS: String = "res://tests/fixtures/rig/chars"
const DIR: String = "res://tests/fixtures/rig/chars/base_baby"
const PARTS: String = "res://tests/fixtures/rig/baby_parts"
const EXPECT: String = "res://tests/fixtures/rig/preview_expect.json"


## The fixture rig.json as a fresh dictionary, for tests that break one thing.
static func raw() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(DIR.path_join("rig.json")))


static func extra() -> Dictionary:
	return HllRigLibrary.swap_sets(PARTS.path_join("baby"))


static func data() -> HllRigData:
	return HllRigData.load_file(DIR.path_join("rig.json"), extra())


## Parses a changed copy of the fixture.
static func parse(changed: Dictionary) -> HllRigData:
	return HllRigData.parse(changed, DIR, extra())


static func joined(rig: HllRigData) -> String:
	return " | ".join(rig.problems)
