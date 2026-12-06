class_name HllEnding
extends Resource
## The core of one campaign ending. It qualifies when every requirement holds against the
## party's reputation and the campaign facts; HllEndingJudge decides between the ones that
## qualify. Exactly one ending is the fallback: it has no requirements and plays only when
## nothing else qualifies, so every campaign state has an ending.
##
## The three core texts are variants of the opening paragraph. Tokens in braces are filled
## by HllEndingComposer (see HllEndingComposer.TOKENS).

@export var id: StringName = &""
@export var title: String = ""
@export var requirements: Array[Dictionary] = []
## axis id -> weight inside -5..5. The score of an ending is the sum of weight times the
## party's value on that axis, plus REQUIREMENT_BONUS per requirement.
@export var affinity: Dictionary = {}
## Breaks a tie in score. Higher wins.
@export var priority: int = 0
@export var fallback: bool = false
@export_multiline var core_a: String = ""
@export_multiline var core_b: String = ""
@export_multiline var core_c: String = ""


func cores() -> Array[String]:
	return [core_a, core_b, core_c]
