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
	return ""
