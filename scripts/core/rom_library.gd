class_name RomLibrary
extends RefCounted


const CACHE_PATH := "user://rom_sha_cache.json"
const HASH_CHUNK_SIZE := 65536
const MAX_ROM_BYTES := 67108864 # 64 MB
const PROGRESS_INTERVAL_MSEC := 60

const ROM_EXTENSIONS := [
	"nes", "fds", "unf",
	"sfc", "smc",
	"gb", "gbc", "gba",
	"bin", "rom",
]

# path -> { "sha256": String, "size": int, "mtime": int }
var _path_cache: Dictionary = {}
# sha256 (lowercase) -> absolute file path
var _sha_to_path: Dictionary = {}
var cache_path: String = CACHE_PATH


func load_cache() -> void:
	_path_cache = {}
	_sha_to_path = {}
	if not FileAccess.file_exists(cache_path):
		return
	var text := FileAccess.get_file_as_string(cache_path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_path_cache = parsed
		_rebuild_sha_index()


func save_cache() -> Error:
	var file := FileAccess.open(cache_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(_path_cache))
	file.close()
	return OK


func get_cache_snapshot() -> Dictionary:
	return _path_cache.duplicate(true)


func scan_directories(directories: PackedStringArray) -> Dictionary:
	var result := scan_directories_into_snapshot(directories, _path_cache.duplicate(true))
	return apply_scan_result(result)


static func scan_directories_into_snapshot(
	directories: PackedStringArray,
	initial_cache: Dictionary,
	progress_cb: Callable = Callable()
) -> Dictionary:
	var working_cache: Dictionary = initial_cache
	var seen_paths: Dictionary = {}
	var all_files: PackedStringArray = []
	var scanned_dirs := 0

	for dir_path in directories:
		var clean := dir_path.strip_edges().simplify_path()
		if clean.is_empty() or not DirAccess.dir_exists_absolute(clean):
			continue
		scanned_dirs += 1
		var files := _collect_rom_files_recursive(clean)
		for f in files:
			all_files.append(f)

	var total_files := all_files.size()
	var hashed_now := 0
	var cached_hits := 0
	var last_progress_msec := Time.get_ticks_msec()

	if progress_cb.is_valid():
		progress_cb.call(0, total_files, 0)

	for i in range(total_files):
		var file_path := all_files[i]
		seen_paths[file_path] = true

		var size := _get_file_size(file_path)
		if size <= 0 or size > MAX_ROM_BYTES:
			continue
		var mtime := FileAccess.get_modified_time(file_path)

		var cached: Variant = working_cache.get(file_path, null)
		if cached is Dictionary \
				and int(cached.get("size", -1)) == size \
				and int(cached.get("mtime", -1)) == mtime \
				and not str(cached.get("sha256", "")).is_empty():
			cached_hits += 1
		else:
			var sha := compute_file_sha256(file_path)
			if not sha.is_empty():
				working_cache[file_path] = {
					"sha256": sha,
					"size": size,
					"mtime": mtime,
				}
				hashed_now += 1

		if progress_cb.is_valid():
			var now := Time.get_ticks_msec()
			if now - last_progress_msec >= PROGRESS_INTERVAL_MSEC:
				last_progress_msec = now
				progress_cb.call(i + 1, total_files, hashed_now)

	# Prune entries no longer present in the configured ROM directories.
	var stale_keys: Array[String] = []
	for path_key in working_cache.keys():
		if not seen_paths.has(path_key):
			stale_keys.append(str(path_key))
	for stale in stale_keys:
		working_cache.erase(stale)

	if progress_cb.is_valid():
		progress_cb.call(total_files, total_files, hashed_now)

	var changed := (hashed_now > 0) or (not stale_keys.is_empty())
	return {
		"path_cache": working_cache,
		"changed": changed,
		"summary": {
			"total_roms": working_cache.size(),
			"hashed_now": hashed_now,
			"cached_hits": cached_hits,
			"pruned_count": stale_keys.size(),
			"directories_scanned": scanned_dirs,
			"changed": changed,
		},
	}


func apply_scan_result(result: Dictionary) -> Dictionary:
	var new_cache: Variant = result.get("path_cache", null)
	if new_cache is Dictionary:
		_path_cache = new_cache
		_rebuild_sha_index()
	var changed := bool(result.get("changed", false))
	if changed or not FileAccess.file_exists(cache_path):
		save_cache()
	var summary: Variant = result.get("summary", {})
	return summary if summary is Dictionary else {}


func find_rom_by_sha256(sha256: String) -> String:
	var key := sha256.strip_edges().to_lower()
	if key.is_empty():
		return ""
	var found := str(_sha_to_path.get(key, ""))
	if not found.is_empty() and FileAccess.file_exists(found):
		return found
	return ""


func get_rom_count() -> int:
	return _path_cache.size()


func get_all_roms() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for path_key in _path_cache.keys():
		var file_path := str(path_key)
		var entry: Variant = _path_cache[path_key]
		if not (entry is Dictionary):
			continue
		var filename := file_path.get_file()
		out.append({
			"path": file_path,
			"filename": filename,
			"system": infer_system_label(filename),
			"core": CoreResolver.infer_core_for_rom(file_path),
			"size": int(entry.get("size", 0)),
			"sha256": str(entry.get("sha256", "")).to_lower(),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := str(a["system"])
		var sb := str(b["system"])
		if sa != sb:
			return sa < sb
		return str(a["filename"]).to_lower() < str(b["filename"]).to_lower()
	)
	return out


static func infer_system_label(filename: String) -> String:
	match filename.get_extension().to_lower():
		"nes", "fds", "unf":
			return "NES"
		"sfc", "smc":
			return "SNES"
		"gb":
			return "GB"
		"gbc":
			return "GBC"
		"gba":
			return "GBA"
		_:
			return "ROM"


static func format_bytes(byte_count: int) -> String:
	if byte_count < 1024:
		return "%d B" % byte_count
	if byte_count < 1048576:
		return "%.1f KB" % (float(byte_count) / 1024.0)
	return "%.2f MB" % (float(byte_count) / 1048576.0)


func _rebuild_sha_index() -> void:
	_sha_to_path.clear()
	for path_key in _path_cache.keys():
		var entry: Variant = _path_cache[path_key]
		if entry is Dictionary:
			var sha := str(entry.get("sha256", "")).to_lower()
			if not sha.is_empty() and not _sha_to_path.has(sha):
				_sha_to_path[sha] = str(path_key)


static func _collect_rom_files_recursive(root_dir: String) -> PackedStringArray:
	var found: PackedStringArray = []
	var queue: Array[String] = [root_dir]
	while not queue.is_empty():
		var current: String = queue.pop_back()
		var dir := DirAccess.open(current)
		if dir == null:
			continue
		dir.list_dir_begin()
		while true:
			var entry := dir.get_next()
			if entry.is_empty():
				break
			if entry.begins_with("."):
				continue
			var full_path := current.path_join(entry)
			if dir.current_is_dir():
				queue.append(full_path)
			elif _is_rom_filename(entry):
				found.append(full_path)
		dir.list_dir_end()
	return found


static func _is_rom_filename(filename: String) -> bool:
	var ext := filename.get_extension().to_lower()
	return ROM_EXTENSIONS.has(ext)


static func _get_file_size(file_path: String) -> int:
	return FileAccess.get_size(file_path)


static func compute_file_sha256(file_path: String) -> String:
	var f := FileAccess.open(file_path, FileAccess.READ)
	if f == null:
		return ""
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		f.close()
		return ""
	while not f.eof_reached():
		var chunk := f.get_buffer(HASH_CHUNK_SIZE)
		if not chunk.is_empty():
			ctx.update(chunk)
	f.close()
	return ctx.finish().hex_encode().to_lower()
