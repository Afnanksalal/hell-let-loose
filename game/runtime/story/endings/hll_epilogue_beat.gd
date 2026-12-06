class_name HllEpilogueBeat
extends Resource
## One line of a generation-end epilogue about one subject. An epilogue is the ending core
## followed by one beat per slot: the parents, each baby, the dog, the neighbours, each
## defeated boss, what each baby grows up into, and a closing line.
##
## Conditions use HllEndingRules. For BABY and LEGACY beats the axes and tags are that
## baby's own; for the other subjects they are the party's. `endings` limits the beat to
## those endings; empty means any ending.

enum Subject { PARENTS, BABY, DOG, NEIGHBOURS, BOSS, LEGACY, CLOSING }

@export var id: StringName = &""
@export var subject: Subject = Subject.PARENTS
@export var conditions: Array[Dictionary] = []
@export var endings: Array[StringName] = []
## Relative chance among eligible beats, 1..10.
@export var weight: int = 1
@export_multiline var text: String = ""
