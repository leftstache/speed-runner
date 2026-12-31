class_name StudioStateLibrary
extends RefCounted


const EDITOR_STATES_SUBDIR := "editor_states"
const INDEX_FILENAME := "index.json"


static func get_rom_states_dir(rom_path: String) -> String:
  var slug := ChallengeExporter.slugify(RomLibrary.get_rom_display_name(rom_path).get_basename())
  return CoreResolver.get_save_dir().path_join(EDITOR_STATES_SUBDIR).path_join(slug)


static func save_editor_state(rom_path: String, display_name: String, state_bytes: PackedByteArray) -> Dictionary:
  if rom_path.is_empty():
    return { "ok": false, "error": "No ROM loaded." }
  if state_bytes.is_empty():
    return { "ok": false, "error": "State data is empty." }

  var clean_name := display_name.strip_edges()
  if clean_name.is_empty():
    var dt := Time.get_datetime_dict_from_system()
    clean_name = "State %02d:%02d:%02d" % [int(dt["hour"]), int(dt["minute"]), int(dt["second"])]

  var dir_path := get_rom_states_dir(rom_path)
  var mk_err := DirAccess.make_dir_recursive_absolute(dir_path)
  if mk_err != OK:
    return { "ok": false, "error": "Could not create states directory (%d)." % mk_err }

  var fname := ChallengeExporter.slugify(clean_name) + ".state"
  var file_path := dir_path.path_join(fname)
  var f := FileAccess.open(file_path, FileAccess.WRITE)
  if f == null:
    return { "ok": false, "error": "Could not write state file." }
  f.store_buffer(state_bytes)
  f.close()

  var index := _load_index(dir_path)
  index[fname] = {
    "name": clean_name,
    "saved_at": int(Time.get_unix_time_from_system()),
  }
  _save_index(dir_path, index)

  return {
    "ok": true,
    "name": clean_name,
    "path": file_path,
    "bytes": state_bytes.size(),
    "error": "",
  }


static func delete_editor_state(rom_path: String, state_path: String) -> bool:
  if state_path.is_empty() or not FileAccess.file_exists(state_path):
    return false
  var err := DirAccess.remove_absolute(state_path)
  if err != OK:
    return false
  var dir_path := get_rom_states_dir(rom_path)
  var index := _load_index(dir_path)
  var fname := state_path.get_file()
  if index.has(fname):
    index.erase(fname)
    _save_index(dir_path, index)
  return true


static func list_editor_states(rom_path: String) -> Array[Dictionary]:
  var out: Array[Dictionary] = []
  if rom_path.is_empty():
    return out
  var dir_path := get_rom_states_dir(rom_path)
  if not DirAccess.dir_exists_absolute(dir_path):
    return out
  var dir := DirAccess.open(dir_path)
  if dir == null:
    return out

  var index := _load_index(dir_path)
  var files: PackedStringArray = []
  for fname in dir.get_files():
    if fname.to_lower().ends_with(".state"):
      files.append(fname)
  files.sort()

  for fname in files:
    var full_path := dir_path.path_join(fname)
    var meta: Variant = index.get(fname, {})
    var label := fname.get_basename().replace("-", " ").capitalize()
    var saved_at := 0
    if meta is Dictionary:
      var mname := str(meta.get("name", "")).strip_edges()
      if not mname.is_empty():
        label = mname
      saved_at = int(meta.get("saved_at", 0))
    var f := FileAccess.open(full_path, FileAccess.READ)
    var sz := f.get_length() if f != null else 0
    if f != null:
      f.close()
    out.append({
      "name": label,
      "kind": "editor",
      "path": full_path,
      "bytes": sz,
      "saved_at": saved_at,
    })

  out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
    var ta := int(a.get("saved_at", 0))
    var tb := int(b.get("saved_at", 0))
    if ta != tb:
      return ta > tb
    return str(a["name"]).nocasecmp_to(str(b["name"])) < 0
  )
  return out


static func list_available_states(rom_path: String, rom_sha256: String) -> Array[Dictionary]:
  var out: Array[Dictionary] = []
  if rom_path.is_empty():
    return out

  # 1. Reusable Editor States for this ROM
  for item in list_editor_states(rom_path):
    out.append(item)

  # 2. Quick / legacy .state files matching this ROM's filename stem in saves/
  var save_dir := CoreResolver.get_save_dir()
  var rom_stem := RomLibrary.get_rom_display_name(rom_path).get_basename().to_lower()
  if DirAccess.dir_exists_absolute(save_dir):
    var d := DirAccess.open(save_dir)
    if d != null:
      var files: PackedStringArray = []
      for fname in d.get_files():
        var low := fname.to_lower()
        if low.ends_with(".state") and (low.begins_with(rom_stem) or rom_stem.begins_with(low.get_basename())):
          files.append(fname)
      files.sort()
      for fname in files:
        var fp := save_dir.path_join(fname)
        var f := FileAccess.open(fp, FileAccess.READ)
        var sz := f.get_length() if f != null else 0
        if f != null:
          f.close()
        out.append({
          "name": fname.get_basename(),
          "kind": "quick",
          "path": fp,
          "bytes": sz,
        })

  # 3. Existing challenges matching this ROM's SHA-256 that include a starting state
  var clean_sha := rom_sha256.strip_edges().to_lower()
  if not clean_sha.is_empty() and AppState != null:
    for ch in AppState.load_challenges():
      if ch.is_valid() and ch.rom_sha256 == clean_sha and not ch.starting_state.is_empty():
        out.append({
          "name": ch.name if not ch.name.is_empty() else ch.id,
          "kind": "challenge",
          "path": ch.file_path,
          "bytes": ch.starting_state.size(),
          "state_bytes": ch.starting_state,
        })

  return out


static func _load_index(dir_path: String) -> Dictionary:
  var idx_path := dir_path.path_join(INDEX_FILENAME)
  if not FileAccess.file_exists(idx_path):
    return {}
  var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(idx_path))
  return parsed if parsed is Dictionary else {}


static func _save_index(dir_path: String, index: Dictionary) -> void:
  var idx_path := dir_path.path_join(INDEX_FILENAME)
  var f := FileAccess.open(idx_path, FileAccess.WRITE)
  if f != null:
    f.store_string(JSON.stringify(index, "\t"))
    f.close()
