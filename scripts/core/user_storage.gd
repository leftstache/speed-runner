class_name UserStorage
extends RefCounted


const SETTINGS_PATH := "user://settings.json"
const LEADERBOARDS_PATH := "user://leaderboards.json"

var _settings: Dictionary = {}
var _leaderboards: Dictionary = {}


func load_all() -> void:
	_load_settings()
	_load_leaderboards()


func _load_settings() -> void:
	_settings = {
		"rom_directories": [],
		"challenge_directory": CoreResolver.get_app_data_dir(),
	}
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var text := FileAccess.get_file_as_string(SETTINGS_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		if parsed.has("rom_directories") and parsed["rom_directories"] is Array:
			_settings["rom_directories"] = parsed["rom_directories"]
		if parsed.has("challenge_directory") and not str(parsed["challenge_directory"]).strip_edges().is_empty():
			_settings["challenge_directory"] = str(parsed["challenge_directory"]).strip_edges()


func save_settings() -> Error:
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(_settings, "\t"))
	file.close()
	return OK


func get_rom_directories() -> PackedStringArray:
	var out: PackedStringArray = []
	var raw: Variant = _settings.get("rom_directories", [])
	if raw is Array:
		for item in raw:
			var p := str(item).strip_edges()
			if not p.is_empty():
				out.append(p)
	return out


func has_rom_directories() -> bool:
	return not get_rom_directories().is_empty()


func add_rom_directory(dir_path: String) -> bool:
	var clean := dir_path.strip_edges().simplify_path()
	if clean.is_empty():
		return false
	var dirs := get_rom_directories()
	if dirs.has(clean):
		return false
	dirs.append(clean)
	_settings["rom_directories"] = Array(dirs)
	save_settings()
	return true


func remove_rom_directory(dir_path: String) -> bool:
	var clean := dir_path.strip_edges().simplify_path()
	var dirs := get_rom_directories()
	var idx := dirs.find(clean)
	if idx < 0:
		return false
	dirs.remove_at(idx)
	_settings["rom_directories"] = Array(dirs)
	save_settings()
	return true


func get_challenge_directory() -> String:
	var path := str(_settings.get("challenge_directory", CoreResolver.get_app_data_dir())).strip_edges()
	if path.is_empty():
		path = CoreResolver.get_app_data_dir()
	DirAccess.make_dir_recursive_absolute(path)
	return path


func set_challenge_directory(dir_path: String) -> void:
	var clean := dir_path.strip_edges().simplify_path()
	if clean.is_empty():
		return
	_settings["challenge_directory"] = clean
	DirAccess.make_dir_recursive_absolute(clean)
	save_settings()


func open_challenge_directory() -> Error:
	var dir_path := get_challenge_directory()
	return OS.shell_open(dir_path)


func _load_leaderboards() -> void:
	_leaderboards = {}
	if not FileAccess.file_exists(LEADERBOARDS_PATH):
		return
	var text := FileAccess.get_file_as_string(LEADERBOARDS_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_leaderboards = parsed


func save_leaderboards() -> Error:
	var file := FileAccess.open(LEADERBOARDS_PATH, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(_leaderboards, "\t"))
	file.close()
	return OK


func clear_leaderboard(challenge_id: String) -> void:
	if _leaderboards.has(challenge_id):
		_leaderboards.erase(challenge_id)
		save_leaderboards()


func get_top_times(challenge_id: String, limit: int = 5) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var entries: Variant = _leaderboards.get(challenge_id, [])
	if not (entries is Array):
		return out
	var count := mini(limit, entries.size())
	for i in range(count):
		if entries[i] is Dictionary:
			out.append(entries[i])
	return out


func record_time(challenge_id: String, time_ms: int) -> Dictionary:
	var entries: Array = []
	var raw: Variant = _leaderboards.get(challenge_id, [])
	if raw is Array:
		entries = raw.duplicate(true)

	var new_entry := {
		"time_ms": time_ms,
		"timestamp": int(Time.get_unix_time_from_system()),
	}

	var insert_idx := entries.size()
	for i in range(entries.size()):
		if int(entries[i].get("time_ms", 0)) > time_ms:
			insert_idx = i
			break
	entries.insert(insert_idx, new_entry)
	_leaderboards[challenge_id] = entries
	save_leaderboards()

	var window_start := maxi(0, insert_idx - 5)
	var window_end := mini(entries.size(), insert_idx + 6)
	var window: Array[Dictionary] = []
	for i in range(window_start, window_end):
		var row: Dictionary = entries[i].duplicate()
		row["rank"] = i + 1
		row["is_current"] = (i == insert_idx)
		window.append(row)

	return {
		"rank": insert_idx + 1,
		"total": entries.size(),
		"window": window,
	}


static func format_time_ms(time_ms: int) -> String:
	var clamped := maxi(0, time_ms)
	@warning_ignore("integer_division")
	var total_sec := clamped / 1000
	var ms := clamped % 1000
	if total_sec >= 60:
		@warning_ignore("integer_division")
		var minutes := total_sec / 60
		var secs := total_sec % 60
		return "%d:%02d.%03d" % [minutes, secs, ms]
	return "%d.%03ds" % [total_sec, ms]
