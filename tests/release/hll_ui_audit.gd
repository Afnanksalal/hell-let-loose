class_name HllUiAudit
extends RefCounted
## Walks a screen's controls and reports what a keyboard or controller player would hit:
## a control that cannot take focus, a control focus never reaches, a screen that opens
## with nothing focused, a focus state that looks like the resting state, and text that
## does not come from the locale catalogue.
##
## "Interactive" means a control the player operates: a button, check box, slider, text
## field, list or tree that is visible and enabled.
##
## What it cannot see: text drawn with `draw_string` (the household HUD, the battle stage,
## the note highway) and widgets driven by input actions instead of focus (the move menu,
## the note lanes). Those are covered by the input-map test in test_ui_audit.gd.

const INTERACTIVE_TYPES: Array[String] = [
	"BaseButton", "Range", "LineEdit", "TextEdit", "ItemList", "Tree"
]
const MAX_FOCUS_STEPS: int = 300

var _catalogue: Array[RegEx] = []
var _exact: Dictionary = {}


func _init() -> void:
	var locale := HllContent.locale()
	for key in locale.keys():
		var text := locale.text(key)
		_exact[text] = true
		_catalogue.append(_pattern_for(text))
	for key: String in HllContent.UI_TEXTS:
		_exact[String(HllContent.UI_TEXTS[key])] = true


static func interactive_controls(root: Node) -> Array[Control]:
	var found: Array[Control] = []
	_collect(root, found)
	return found


static func is_interactive(control: Control) -> bool:
	if not control.is_visible_in_tree():
		return false
	if control is BaseButton and (control as BaseButton).disabled:
		return false
	# A SpinBox hands focus to the text field inside it, which is audited on its own.
	if control is SpinBox:
		return false
	for type_name in INTERACTIVE_TYPES:
		if control.is_class(type_name):
			return true
	return false


static func _collect(node: Node, out: Array[Control]) -> void:
	var control := node as Control
	if control != null and is_interactive(control):
		out.append(control)
	for child in node.get_children():
		_collect(child, out)


static func _text_of(control: Control) -> String:
	if control is RichTextLabel:
		return (control as RichTextLabel).get_parsed_text().strip_edges()
	if control is Label:
		return (control as Label).text.strip_edges()
	if control is BaseButton:
		return String(control.get("text")).strip_edges()
	if control is LineEdit:
		return (control as LineEdit).placeholder_text.strip_edges()
	return ""


static func _has_letters(text: String) -> bool:
	var letters := RegEx.create_from_string("[A-Za-z]{2}")
	return letters.search(text) != null


## A button's focus state must not be the resting art with nothing added.
static func _focus_is_visible(button: Button) -> bool:
	var focus := button.get_theme_stylebox("focus")
	var normal := button.get_theme_stylebox("normal")
	if focus == null or focus is StyleBoxEmpty:
		return false
	var focus_skin := focus as StyleBoxTexture
	var normal_skin := normal as StyleBoxTexture
	if focus_skin != null and normal_skin != null:
		return (
			focus_skin.texture != normal_skin.texture
			or focus_skin.modulate_color != normal_skin.modulate_color
		)
	return focus != normal


## A catalogue text as a pattern: `%s`, `%d` and `{name}` match any text, `%%` is a percent
## sign and every other character matches itself.
static func _pattern_for(text: String) -> RegEx:
	var out := "^"
	var named := RegEx.create_from_string("^\\{[a-z_]+\\}")
	var i := 0
	while i < text.length():
		var rest := text.substr(i)
		if rest.begins_with("%s") or rest.begins_with("%d"):
			out += "(.*)"
			i += 2
		elif rest.begins_with("%%"):
			out += "%"
			i += 2
		elif named.search(rest) != null:
			out += "(.*)"
			i += named.search(rest).get_string().length()
		else:
			var ch := text[i]
			out += "\\" + ch if ".*+?^$()[]|\\{}".contains(ch) else ch
			i += 1
	return RegEx.create_from_string(out + "$")


static func _describe(control: Control) -> String:
	var label := _text_of(control)
	return "%s '%s'" % [control.get_class(), label if not label.is_empty() else control.name]


## The problems of the screen under `root`: {"focus": Array[String], "text": Array[String],
## "interactive": int}. A screen a player lands on must open with something focused;
## `expect_focus` is false for developer tools.
func audit(root: Node, viewport: Viewport, expect_focus: bool = true) -> Dictionary:
	var controls := interactive_controls(root)
	return {
		"interactive": controls.size(),
		"focus": focus_problems(controls, viewport, expect_focus),
		"text": unkeyed_texts(root),
	}


func focus_problems(
	controls: Array[Control], viewport: Viewport, expect_focus: bool = true
) -> Array[String]:
	var problems: Array[String] = []
	if controls.is_empty():
		return problems
	for control in controls:
		if control.focus_mode != Control.FOCUS_ALL:
			problems.append("%s cannot take focus" % _describe(control))
		elif control is Button and not _focus_is_visible(control as Button):
			problems.append("%s shows no difference when focused" % _describe(control))
	var focusable: Array[Control] = []
	for control in controls:
		if control.focus_mode == Control.FOCUS_ALL:
			focusable.append(control)
	if focusable.is_empty():
		return problems
	var owner := viewport.gui_get_focus_owner()
	if owner == null or not controls.has(owner):
		if expect_focus:
			problems.append("the screen opens with nothing focused")
		focusable[0].grab_focus()
	var visited: Dictionary = {}
	var current := viewport.gui_get_focus_owner()
	var steps := 0
	while current != null and steps < MAX_FOCUS_STEPS:
		if visited.has(current):
			break
		visited[current] = true
		current = current.find_next_valid_focus()
		steps += 1
	for control in focusable:
		if not visited.has(control):
			problems.append("%s is not reached by moving focus" % _describe(control))
	return problems


## Texts shown on `root` that are not a locale catalogue entry (or a catalogue entry with
## its placeholders filled in). Only text with letters counts; numbers and symbols do not.
func unkeyed_texts(root: Node) -> Array[String]:
	var found: Array[String] = []
	_collect_texts(root, found)
	var unique: Array[String] = []
	for text in found:
		if not unique.has(text):
			unique.append(text)
	unique.sort()
	return unique


## A choice button shows its number first ("1. Stand tall."); the number is not text.
func is_keyed(text: String) -> bool:
	var numbered := RegEx.create_from_string("^\\d+\\. (.+)$").search(text)
	if numbered != null:
		return is_keyed(numbered.get_string(1))
	if _exact.has(text):
		return true
	for pattern in _catalogue:
		if pattern.search(text) != null:
			return true
	return false


func _collect_texts(node: Node, out: Array[String]) -> void:
	var control := node as Control
	if control != null and control.is_visible_in_tree():
		var text := _text_of(control)
		if _has_letters(text) and not is_keyed(text):
			out.append(text)
	for child in node.get_children():
		_collect_texts(child, out)
