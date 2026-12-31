class_name ChallengeCollection
extends RefCounted


const MANIFEST_FILENAME := "challenge-collection.yml"
const MANIFEST_ALT_FILENAME := "challenge-collection.yaml"
const ICON_FILENAME := "icon.png"

var path: String = ""
var is_default: bool = false
var exists: bool = false
var has_manifest: bool = false

var name: String = ""
var version: String = ""
var author: String = ""
var description: String = ""
var icon_texture: Texture2D = null


static func load_from_directory(dir_path: String, default_dir: String = "") -> ChallengeCollection:
	var col := ChallengeCollection.new()
	var clean := dir_path.strip_edges().simplify_path()
	while clean.length() > 1 and (clean.ends_with("/") or clean.ends_with("\\")):
		clean = clean.substr(0, clean.length() - 1)

	var clean_default := default_dir.strip_edges().simplify_path()
	while clean_default.length() > 1 and (clean_default.ends_with("/") or clean_default.ends_with("\\")):
		clean_default = clean_default.substr(0, clean_default.length() - 1)

	col.path = clean
	col.is_default = (not clean_default.is_empty() and clean == clean_default)
	col.exists = DirAccess.dir_exists_absolute(clean)

	# Default display name fallback if no challenge-collection.yml provides one
	if col.is_default:
		col.name = "Default Collection"
	else:
		var folder_name := clean.get_file()
		col.name = folder_name if not folder_name.is_empty() else clean

	if not col.exists:
		return col

	# Parse optional challenge-collection.yml (or .yaml)
	var manifest_path := clean.path_join(MANIFEST_FILENAME)
	if not FileAccess.file_exists(manifest_path):
		var alt_path := clean.path_join(MANIFEST_ALT_FILENAME)
		if FileAccess.file_exists(alt_path):
			manifest_path = alt_path

	if FileAccess.file_exists(manifest_path):
		var text := FileAccess.get_file_as_string(manifest_path)
		var parsed: Variant = MiniYamlParser.parse(text)
		if parsed is Dictionary:
			var root: Dictionary = parsed
			col.has_manifest = true
			var parsed_name := str(root.get("name", "")).strip_edges()
			if not parsed_name.is_empty():
				col.name = parsed_name
			col.version = str(root.get("version", "")).strip_edges()
			col.author = str(root.get("author", "")).strip_edges()
			col.description = str(root.get("description", root.get("details", ""))).strip_edges()

	# Load optional root icon.png
	var icon_path := clean.path_join(ICON_FILENAME)
	if FileAccess.file_exists(icon_path):
		var bytes := FileAccess.get_file_as_bytes(icon_path)
		if not bytes.is_empty():
			var img := Image.new()
			if img.load_png_from_buffer(bytes) == OK:
				col.icon_texture = ImageTexture.create_from_image(img)

	return col


func get_metadata_summary() -> String:
	var parts: PackedStringArray = []
	if not version.is_empty():
		parts.append("v%s" % version if not version.to_lower().begins_with("v") else version)
	if not author.is_empty():
		parts.append("by %s" % author)
	if is_default:
		parts.append("Default")
	return " · ".join(parts)
