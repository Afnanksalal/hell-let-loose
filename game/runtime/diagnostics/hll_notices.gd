class_name HllNotices
extends RefCounted
## The engine's own license notices, as text. A distributed build must carry them (Godot's
## MIT license and the licenses of the libraries inside the engine). The exported game
## prints them with `--print-notices` and the export job saves the output next to the
## build, so the notice file comes from the engine that is in the build.

const ARGUMENT: String = "--print-notices"


static func requested(args: PackedStringArray) -> bool:
	return ARGUMENT in args


## The engine version, its license, the copyright of every bundled component and the text
## of every license those components use.
static func engine_notice() -> String:
	var lines: Array[String] = []
	lines.append("Godot Engine %s" % String(Engine.get_version_info().get("string", "")))
	lines.append("")
	lines.append(Engine.get_license_text())
	lines.append("")
	lines.append("Components of the engine and their copyright holders")
	lines.append("")
	for component: Dictionary in Engine.get_copyright_info():
		lines.append(String(component.get("name", "")))
		for part: Dictionary in component.get("parts", []):
			lines.append("  license: %s" % String(part.get("license", "")))
			for holder: String in part.get("copyright", []):
				lines.append("  copyright: %s" % holder)
		lines.append("")
	lines.append("License texts")
	lines.append("")
	var licenses: Dictionary = Engine.get_license_info()
	var names: Array = licenses.keys()
	names.sort()
	for license_name: String in names:
		lines.append("== %s ==" % license_name)
		lines.append(String(licenses[license_name]))
		lines.append("")
	return "\n".join(lines)
