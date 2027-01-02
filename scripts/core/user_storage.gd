class_name UserStorage
extends RefCounted


const SETTINGS_PATH := "user://settings.json"
const LEADERBOARDS_PATH := "user://leaderboards.json"
const LEADERBOARDS_SCHEMA_VERSION := 2

var _settings: Dictionary = {}
var _leaderboards: Dictionary = {}
var settings_path: String = SETTINGS_PATH
var leaderboards_path: String = LEADERBOARDS_PATH


func load_all() -> void:
  _load_settings()
  _load_leaderboards()


func _load_settings() -> void:
  var default_dir := get_default_collection_directory()
  var legacy_default_dir := _normalize_dir_path(CoreResolver.get_app_data_dir())
  _settings = {
    "rom_directories": [],
    "challenge_directory": default_dir,
    "collection_directories": [],
    "rom_tag_filters": {},
    "locale": "en",
    "button_mappings": {},
    "recent_roms": [],
  }
  if not FileAccess.file_exists(settings_path):
    return
  var text := FileAccess.get_file_as_string(settings_path)
  var parsed: Variant = JSON.parse_string(text)
  if parsed is Dictionary:
    if parsed.has("rom_directories") and parsed["rom_directories"] is Array:
      _settings["rom_directories"] = parsed["rom_directories"]
    if parsed.has("collection_directories") and parsed["collection_directories"] is Array:
      _settings["collection_directories"] = parsed["collection_directories"]
    if parsed.has("locale") and not str(parsed["locale"]).strip_edges().is_empty():
      _settings["locale"] = str(parsed["locale"]).strip_edges().to_lower()
    if parsed.has("button_mappings") and parsed["button_mappings"] is Dictionary:
      _settings["button_mappings"] = parsed["button_mappings"]
    if parsed.has("recent_roms") and parsed["recent_roms"] is Array:
      var clean_recent: Array = []
      for item in (parsed["recent_roms"] as Array):
        var rp := str(item).strip_edges()
        if not rp.is_empty() and not clean_recent.has(rp):
          clean_recent.append(rp)
          if clean_recent.size() >= MAX_RECENT_ROMS:
            break
      _settings["recent_roms"] = clean_recent
    if parsed.has("rom_tag_filters") and parsed["rom_tag_filters"] is Dictionary:
      var clean_filters: Dictionary = {}
      var raw_filters: Dictionary = parsed["rom_tag_filters"]
      for k in raw_filters.keys():
        var v := int(raw_filters[k])
        if v == 1 or v == -1:
          clean_filters[str(k)] = v
      _settings["rom_tag_filters"] = clean_filters
    if parsed.has("challenge_directory") and not str(parsed["challenge_directory"]).strip_edges().is_empty():
      var loaded_dir := _normalize_dir_path(str(parsed["challenge_directory"]))
      if loaded_dir == legacy_default_dir:
        loaded_dir = default_dir
      _settings["challenge_directory"] = loaded_dir


func save_settings() -> Error:
  var file := FileAccess.open(settings_path, FileAccess.WRITE)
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


func get_rom_tag_filters() -> Dictionary:
  var out: Dictionary = {}
  var raw: Variant = _settings.get("rom_tag_filters", {})
  if raw is Dictionary:
    for k in raw.keys():
      var v := int(raw[k])
      if v == 1 or v == -1:
        out[str(k)] = v
  return out


func set_rom_tag_filters(filters: Dictionary) -> void:
  var clean: Dictionary = {}
  for k in filters.keys():
    var v := int(filters[k])
    if v == 1 or v == -1:
      clean[str(k)] = v
  _settings["rom_tag_filters"] = clean
  save_settings()


func get_locale() -> String:
  var loc := str(_settings.get("locale", "en")).strip_edges().to_lower()
  return loc if not loc.is_empty() else "en"


func set_locale(locale_code: String) -> void:
  var clean := locale_code.strip_edges().to_lower()
  if clean.is_empty():
    clean = "en"
  _settings["locale"] = clean
  save_settings()


func get_console_button_mappings(console_id: String) -> Dictionary:
  var cid := console_id.strip_edges().to_lower()
  var all_maps: Variant = _settings.get("button_mappings", {})
  if all_maps is Dictionary and all_maps.has(cid) and all_maps[cid] is Dictionary:
    return (all_maps[cid] as Dictionary).duplicate(true)
  return {}


func set_console_button_binding(console_id: String, button_key: String, kind: String, code: int) -> void:
  var cid := console_id.strip_edges().to_lower()
  var bkey := button_key.strip_edges().to_lower()
  var k := kind.strip_edges().to_lower()
  if cid.is_empty() or bkey.is_empty() or (k != "joy" and k != "key"):
    return
  if not (_settings.get("button_mappings", null) is Dictionary):
    _settings["button_mappings"] = {}
  var all_maps: Dictionary = _settings["button_mappings"]
  if not (all_maps.get(cid, null) is Dictionary):
    all_maps[cid] = {}
  var cmap: Dictionary = all_maps[cid]
  if not (cmap.get(bkey, null) is Dictionary):
    cmap[bkey] = {}
  var entry: Dictionary = cmap[bkey]
  entry[k] = code
  cmap[bkey] = entry
  all_maps[cid] = cmap
  _settings["button_mappings"] = all_maps
  save_settings()


func reset_console_button_mappings(console_id: String) -> void:
  var cid := console_id.strip_edges().to_lower()
  var all_maps: Variant = _settings.get("button_mappings", {})
  if all_maps is Dictionary and all_maps.has(cid):
    (all_maps as Dictionary).erase(cid)
    save_settings()


static func _normalize_dir_path(dir_path: String) -> String:
  var clean := dir_path.strip_edges().simplify_path()
  while clean.length() > 1 and (clean.ends_with("/") or clean.ends_with("\\")):
    clean = clean.substr(0, clean.length() - 1)
  return clean


func get_default_collection_directory() -> String:
  return _normalize_dir_path(CoreResolver.get_app_data_dir().path_join("default_challenges"))


func get_cloned_collections_root() -> String:
  var root_dir := _normalize_dir_path(CoreResolver.get_app_data_dir().path_join("challenges"))
  DirAccess.make_dir_recursive_absolute(root_dir)
  return root_dir


func get_challenge_directory() -> String:
  var path := _normalize_dir_path(str(_settings.get("challenge_directory", get_default_collection_directory())))
  if path.is_empty():
    path = get_default_collection_directory()
  DirAccess.make_dir_recursive_absolute(path)
  return path


func set_challenge_directory(dir_path: String) -> void:
  set_active_collection_directory(dir_path)


func get_collection_directories() -> PackedStringArray:
  var default_dir := get_default_collection_directory()
  DirAccess.make_dir_recursive_absolute(default_dir)
  var out: PackedStringArray = [default_dir]
  var raw: Variant = _settings.get("collection_directories", [])
  if raw is Array:
    for item in raw:
      var clean := _normalize_dir_path(str(item))
      if not clean.is_empty() and not out.has(clean):
        out.append(clean)
  var active := _normalize_dir_path(str(_settings.get("challenge_directory", default_dir)))
  if not active.is_empty() and not out.has(active):
    out.append(active)
  return out


func add_collection_directory(dir_path: String) -> bool:
  var clean := _normalize_dir_path(dir_path)
  if clean.is_empty():
    return false
  var default_dir := get_default_collection_directory()
  if clean == default_dir:
    return false
  var saved: Array = []
  var raw: Variant = _settings.get("collection_directories", [])
  if raw is Array:
    for item in raw:
      var p := _normalize_dir_path(str(item))
      if not p.is_empty() and p != default_dir and not saved.has(p):
        saved.append(p)
  if saved.has(clean):
    return false
  saved.append(clean)
  _settings["collection_directories"] = saved
  save_settings()
  return true


func remove_collection_directory(dir_path: String) -> bool:
  var clean := _normalize_dir_path(dir_path)
  var default_dir := get_default_collection_directory()
  if clean.is_empty() or clean == default_dir:
    return false
  var saved: Array = []
  var raw: Variant = _settings.get("collection_directories", [])
  var removed := false
  if raw is Array:
    for item in raw:
      var p := _normalize_dir_path(str(item))
      if p == clean:
        removed = true
      elif not p.is_empty() and p != default_dir and not saved.has(p):
        saved.append(p)
  var active := _normalize_dir_path(str(_settings.get("challenge_directory", default_dir)))
  if active == clean:
    _settings["challenge_directory"] = default_dir
    removed = true
  if not removed:
    return false
  _settings["collection_directories"] = saved
  save_settings()
  return true


func set_active_collection_directory(dir_path: String) -> void:
  var clean := _normalize_dir_path(dir_path)
  if clean.is_empty():
    return
  var default_dir := get_default_collection_directory()
  if clean != default_dir:
    add_collection_directory(clean)
  _settings["challenge_directory"] = clean
  DirAccess.make_dir_recursive_absolute(clean)
  save_settings()


func get_active_collection() -> ChallengeCollection:
  return ChallengeCollection.load_from_directory(get_challenge_directory(), get_default_collection_directory(), get_locale())


func get_all_collections() -> Array[ChallengeCollection]:
  var out: Array[ChallengeCollection] = []
  var default_dir := get_default_collection_directory()
  var loc := get_locale()
  for dir_path in get_collection_directories():
    out.append(ChallengeCollection.load_from_directory(dir_path, default_dir, loc))
  return out


func open_challenge_directory() -> Error:
  var dir_path := get_challenge_directory()
  return OS.shell_open(dir_path)


func _load_leaderboards() -> void:
  _leaderboards = {}
  if not FileAccess.file_exists(leaderboards_path):
    return
  var text := FileAccess.get_file_as_string(leaderboards_path)
  var parsed: Variant = JSON.parse_string(text)
  if parsed is Dictionary \
      and int(parsed.get("version", 0)) == LEADERBOARDS_SCHEMA_VERSION \
      and parsed.get("challenges", null) is Dictionary:
    _leaderboards = parsed["challenges"]


func save_leaderboards() -> Error:
  var file := FileAccess.open(leaderboards_path, FileAccess.WRITE)
  if file == null:
    return FileAccess.get_open_error()
  var payload := {
    "version": LEADERBOARDS_SCHEMA_VERSION,
    "challenges": _leaderboards,
  }
  file.store_string(JSON.stringify(payload, "\t"))
  file.close()
  return OK


func clear_leaderboard(challenge_key: String) -> void:
  if _leaderboards.has(challenge_key):
    _leaderboards.erase(challenge_key)
    save_leaderboards()


func get_top_times(challenge_key: String, limit: int = 5) -> Array[Dictionary]:
  var out: Array[Dictionary] = []
  var entries: Variant = _leaderboards.get(challenge_key, [])
  if not (entries is Array):
    return out
  var count := mini(limit, entries.size())
  for i in range(count):
    if entries[i] is Dictionary:
      out.append(entries[i])
  return out


func record_time(challenge_key: String, time_ms: int) -> Dictionary:
  var entries: Array = []
  var raw: Variant = _leaderboards.get(challenge_key, [])
  if raw is Array:
    entries = raw.duplicate(true)

  var new_entry := {
    "time_ms": time_ms,
    "achieved_at": format_utc_timestamp_now(),
  }

  var insert_idx := entries.size()
  for i in range(entries.size()):
    if int(entries[i].get("time_ms", 0)) > time_ms:
      insert_idx = i
      break
  entries.insert(insert_idx, new_entry)
  _leaderboards[challenge_key] = entries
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


const MAX_RECENT_ROMS := 10


func get_recent_roms() -> PackedStringArray:
  var out: PackedStringArray = PackedStringArray()
  var raw: Variant = _settings.get("recent_roms", [])
  if raw is Array:
    for item in (raw as Array):
      var p := str(item).strip_edges()
      if not p.is_empty() and not out.has(p):
        out.append(p)
        if out.size() >= MAX_RECENT_ROMS:
          break
  return out


func record_recent_rom(rom_path: String) -> void:
  var clean := rom_path.strip_edges()
  if clean.is_empty():
    return
  var updated: Array = [clean]
  var existing := get_recent_roms()
  for p in existing:
    if p != clean:
      updated.append(p)
      if updated.size() >= MAX_RECENT_ROMS:
        break
  _settings["recent_roms"] = updated
  save_settings()


static func format_utc_timestamp_now() -> String:
  return Time.get_datetime_string_from_system(true) + "Z"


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
