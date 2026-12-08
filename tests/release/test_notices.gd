extends GdUnitTestSuite
## THIRD_PARTY.md and assets/provenance.md must account for what the repository ships:
## every plugin under addons/, every file under assets/, and the tool versions the
## workflows pin. A new addon or asset without a record fails here.

const THIRD_PARTY: String = "res://THIRD_PARTY.md"
const PROVENANCE: String = "res://assets/provenance.md"
const WORKFLOWS: String = "res://.github/workflows"
const ASSET_DIR: String = "res://assets"
## Files under assets/ that are not assets: documentation and import data the engine writes.
const NOT_ASSETS: Array[String] = ["README.md", "provenance.md"]
const IGNORED_SUFFIXES: Array[String] = [".import", ".uid"]


func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func _files(dir: String, out: Array[String]) -> void:
	for file in DirAccess.get_files_at(dir):
		var skip := file in NOT_ASSETS
		for suffix in IGNORED_SUFFIXES:
			skip = skip or file.ends_with(suffix)
		if not skip:
			out.append("%s/%s" % [dir, file])
	for sub in DirAccess.get_directories_at(dir):
		_files("%s/%s" % [dir, sub], out)


## The paths the provenance table names: the first cell of each row. A cell may list several
## files ("dir/a.gd, b.gd"), where a bare name belongs to the first path's folder, and may
## carry a note in parentheses.
func _provenance_paths() -> Array[String]:
	var paths: Array[String] = []
	var note := RegEx.create_from_string("\\([^)]*\\)")
	for line in _text(PROVENANCE).split("\n"):
		if not line.begins_with("| "):
			continue
		var cell := note.sub(line.split("|")[1], "", true).replace("`", "").strip_edges()
		if cell.is_empty() or cell == "Path" or cell.begins_with("---"):
			continue
		var folder := ""
		for part in cell.split(","):
			var name := part.strip_edges()
			if not name.contains("/") and not folder.is_empty():
				name = folder + "/" + name
			elif folder.is_empty():
				folder = name.get_base_dir()
			paths.append(name)
	return paths


func _covered(path: String, entries: Array[String]) -> bool:
	var relative := path.trim_prefix("res://")
	for entry in entries:
		if (
			relative == entry
			or relative.match(entry)
			or relative.begins_with(entry.trim_suffix("*"))
		):
			return true
	return false


func test_every_addon_is_in_the_notices() -> void:
	var notices := _text(THIRD_PARTY)
	var addons := DirAccess.get_directories_at("res://addons")
	assert_array(addons).is_not_empty()
	for addon in addons:
		assert_bool(notices.contains("addons/%s" % addon)).is_true()
		assert_bool(FileAccess.file_exists("res://addons/%s/LICENSE" % addon)).is_true()


func test_every_notice_row_names_a_version_source_and_license() -> void:
	var rows := 0
	for line in _text(THIRD_PARTY).split("\n"):
		if not line.begins_with("| ") or line.begins_with("| Name") or line.begins_with("| ---"):
			continue
		rows += 1
		var cells := line.split("|")
		assert_int(cells.size()).is_equal(7)
		for i in range(1, 6):
			assert_str(cells[i].strip_edges()).is_not_empty()
	assert_int(rows).is_greater_equal(4)


func test_every_asset_file_has_a_provenance_entry() -> void:
	var assets: Array[String] = []
	_files(ASSET_DIR, assets)
	assert_int(assets.size()).is_greater(20)
	var entries := _provenance_paths()
	var missing: Array[String] = []
	for path in assets:
		if not _covered(path, entries):
			missing.append(path.trim_prefix("res://"))
	assert_array(missing).is_empty()


func test_every_provenance_entry_names_something_that_exists() -> void:
	var stale: Array[String] = []
	for entry in _provenance_paths():
		var has_wildcard := entry.contains("*")
		var folder := entry.get_base_dir()
		if has_wildcard:
			if not DirAccess.dir_exists_absolute("res://" + folder):
				stale.append(entry)
		elif not (
			FileAccess.file_exists("res://" + entry)
			or DirAccess.dir_exists_absolute("res://" + entry)
		):
			stale.append(entry)
	assert_array(stale).is_empty()


func test_the_tool_versions_in_the_notices_match_the_pins() -> void:
	var notices := _text(THIRD_PARTY)
	var checks := _text(WORKFLOWS + "/checks.yml")
	for key in ["GDTOOLKIT_VERSION: ", "COVERAGE_PLUGIN_VERSION: "]:
		var start := checks.find(key)
		assert_int(start).is_greater(-1)
		var version := checks.substr(start + key.length()).split("\n")[0].strip_edges()
		assert_bool(notices.contains(version)).is_true()
	var godot := String(ProjectSettings.get_setting("application/config/features")[0])
	assert_bool(checks.contains("GODOT_VERSION: %s" % godot)).is_true()


func test_every_workflow_action_is_pinned_to_a_commit() -> void:
	var loose: Array[String] = []
	var pin := RegEx.create_from_string("uses:\\s+\\S+@([0-9a-f]{40})\\b")
	for file in DirAccess.get_files_at(WORKFLOWS):
		if not file.ends_with(".yml"):
			continue
		for line in _text("%s/%s" % [WORKFLOWS, file]).split("\n"):
			if line.contains("uses:") and pin.search(line) == null:
				loose.append("%s: %s" % [file, line.strip_edges()])
	assert_array(loose).is_empty()


func test_the_template_hash_is_the_same_in_the_workflow_and_the_build_document() -> void:
	var workflow := _text(WORKFLOWS + "/release-engineering.yml")
	var key := "TEMPLATES_SHA512: "
	var start := workflow.find(key)
	assert_int(start).is_greater(-1)
	var hash_text := workflow.substr(start + key.length()).split("\n")[0].strip_edges()
	assert_int(hash_text.length()).is_equal(128)
	assert_bool(_text("res://docs/release/builds.md").contains(hash_text)).is_true()
