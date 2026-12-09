class_name HllGameChecks
extends RefCounted
## What the headless smoke test (`--smoke-test`) checks before the game says it is ready.


## "" when the game can start, else the first thing that is wrong.
static func smoke_problem(selector: HllStorySelector) -> String:
	for action in [&"move_left", &"move_right", &"move_up", &"move_down", &"interact", &"confirm"]:
		if InputMap.action_get_events(action).is_empty():
			return "Missing input binding: %s" % action
	if selector.storylets.size() < 10:
		return "Story content did not load"
	var problems := HllBattleData.check()
	if not problems.is_empty():
		return "Content problems:\n%s" % "\n".join(problems)
	var rigs := rig_problem()
	if not rigs.is_empty():
		return rigs
	return ""


## "" when every shipped character rig (assets/characters/**/rig.json) and identity swap
## set is valid, else the problems. A character without a rig is fine: it keeps its old art.
static func rig_problem(
	root: String = HllRigLibrary.CHAR_DIR, parts_root: String = HllRigLibrary.PARTS_DIR
) -> String:
	var problems := HllRigLibrary.shipped_problems(root, parts_root)
	if problems.is_empty():
		return ""
	return "Rig problems:\n%s" % "\n".join(problems)
