class_name RomLibrary
extends RefCounted


const CACHE_PATH := "user://rom_sha_cache.json"
const EXTRACTED_ROMS_DIR := "user://extracted_roms"
const HASH_CHUNK_SIZE := 65536
const MAX_ROM_BYTES := 67108864 # 64 MB per ROM
const MAX_ARCHIVE_BYTES := 536870912 # 512 MB per archive
const PROGRESS_INTERVAL_MSEC := 60

const ROM_EXTENSIONS := [
  "nes", "fds", "unf",
  "sfc", "smc",
  "gb", "gbc", "gba",
  "bin", "rom",
]

const ARCHIVE_EXTENSIONS := [
  "zip",
  "7z",
]

# path ->
#   loose ROM: { "sha256": String, "size": int, "mtime": int }
#   archive:   { "is_archive": true, "size": int, "mtime": int, "entries": { entry_name: { "sha256": String, "size": int } } }
var _path_cache: Dictionary = {}
# sha256 (lowercase) -> absolute file path OR "archive_path#entry_name"
var _sha_to_path: Dictionary = {}
var _rom_count: int = 0
var cache_path: String = CACHE_PATH

# Lazily built & cached browse index (invalidated only when _path_cache changes)
var _browse_index_dirty: bool = true
var _browse_dir_names: Array[String] = []
var _browse_dir_counts: Dictionary = {}
var _browse_dir_letter_counts: Dictionary = {}
var _browse_total_letter_counts: Dictionary = {}
# dir_name -> { letter -> Array[Array] } where each item is [source_path, entry_name, filename, size, sha256]
var _browse_raw_buckets: Dictionary = {}
# "dir\tletter" -> sorted Array[Dictionary]
var _browse_materialized_buckets: Dictionary = {}
# dir_name (or "" for all) -> { "parens": Dictionary, "brackets": Dictionary }
var _browse_tag_counts_cache: Dictionary = {}


func load_cache() -> void:
  _path_cache = {}
  _sha_to_path = {}
  _rom_count = 0
  _invalidate_browse_index()
  if not FileAccess.file_exists(cache_path):
    return
  var text := FileAccess.get_file_as_string(cache_path)
  var parsed: Variant = JSON.parse_string(text)
  if parsed is Dictionary:
    _path_cache = parsed
    _rebuild_sha_index()


func _invalidate_browse_index() -> void:
  _browse_index_dirty = true
  _browse_dir_names.clear()
  _browse_dir_counts.clear()
  _browse_dir_letter_counts.clear()
  _browse_total_letter_counts.clear()
  _browse_raw_buckets.clear()
  _browse_materialized_buckets.clear()
  _browse_tag_counts_cache.clear()


static func get_initial_bucket(filename: String) -> String:
  if filename.is_empty():
    return "#"
  var idx := 0
  var n := filename.length()
  while idx < n and filename.unicode_at(idx) <= 32:
    idx += 1
  if idx >= n:
    return "#"
  var c := filename.unicode_at(idx)
  if c >= 65 and c <= 90:
    return filename.substr(idx, 1)
  if c >= 97 and c <= 122:
    return char(c - 32)
  return "#"


func _ensure_browse_index() -> void:
  if not _browse_index_dirty:
    return
  _browse_index_dirty = false
  _browse_dir_names.clear()
  _browse_dir_counts.clear()
  _browse_dir_letter_counts.clear()
  _browse_total_letter_counts.clear()
  _browse_raw_buckets.clear()
  _browse_materialized_buckets.clear()
  _browse_tag_counts_cache.clear()

  for path_key in _path_cache.keys():
    var file_path := str(path_key)
    var entry: Variant = _path_cache[path_key]
    if not (entry is Dictionary):
      continue
    var parent_dir := file_path.get_base_dir()
    var dir_name := parent_dir.get_file()
    if dir_name.is_empty():
      dir_name = parent_dir

    if not _browse_dir_counts.has(dir_name):
      _browse_dir_names.append(dir_name)
      _browse_dir_counts[dir_name] = 0
      _browse_dir_letter_counts[dir_name] = {}
      _browse_raw_buckets[dir_name] = {}

    var per_dir_counts: Dictionary = _browse_dir_letter_counts[dir_name]
    var per_dir_buckets: Dictionary = _browse_raw_buckets[dir_name]

    if bool(entry.get("is_archive", false)):
      var entries: Variant = entry.get("entries", null)
      if not (entries is Dictionary):
        continue
      var entries_dict: Dictionary = entries
      var added := 0
      for inner_key in entries_dict.keys():
        var entry_name := str(inner_key)
        var inner: Variant = entries_dict[inner_key]
        if not (inner is Dictionary):
          continue
        var fname := entry_name.get_file()
        var initial := get_initial_bucket(fname)
        per_dir_counts[initial] = int(per_dir_counts.get(initial, 0)) + 1
        _browse_total_letter_counts[initial] = int(_browse_total_letter_counts.get(initial, 0)) + 1
        var bucket: Array
        if per_dir_buckets.has(initial):
          bucket = per_dir_buckets[initial]
        else:
          bucket = []
          per_dir_buckets[initial] = bucket
        bucket.append([file_path, entry_name, fname, int(inner.get("size", 0)), str(inner.get("sha256", "")).to_lower()])
        added += 1
      _browse_dir_counts[dir_name] = int(_browse_dir_counts[dir_name]) + added
    else:
      var fname := file_path.get_file()
      var initial := get_initial_bucket(fname)
      _browse_dir_counts[dir_name] = int(_browse_dir_counts[dir_name]) + 1
      per_dir_counts[initial] = int(per_dir_counts.get(initial, 0)) + 1
      _browse_total_letter_counts[initial] = int(_browse_total_letter_counts.get(initial, 0)) + 1
      var bucket: Array
      if per_dir_buckets.has(initial):
        bucket = per_dir_buckets[initial]
      else:
        bucket = []
        per_dir_buckets[initial] = bucket
      bucket.append([file_path, "", fname, int(entry.get("size", 0)), str(entry.get("sha256", "")).to_lower()])

  # Remove directories that only had empty archives (0 ROMs)
  var non_empty_dirs: Array[String] = []
  for d in _browse_dir_names:
    if int(_browse_dir_counts.get(d, 0)) > 0:
      non_empty_dirs.append(d)
  non_empty_dirs.sort_custom(func(a: String, b: String) -> bool:
    return a.naturalnocasecmp_to(b) < 0
  )
  _browse_dir_names = non_empty_dirs


func get_browse_summary() -> Dictionary:
  _ensure_browse_index()
  return {
    "dir_names": _browse_dir_names,
    "dir_counts": _browse_dir_counts,
    "dir_letter_counts": _browse_dir_letter_counts,
    "total_letter_counts": _browse_total_letter_counts,
    "total_roms": _rom_count,
  }


static func _is_ascii_digit(ch: String) -> bool:
  if ch.is_empty():
    return false
  var c := ch.unicode_at(0)
  return c >= 48 and c <= 57


static func _is_ascii_alpha(ch: String) -> bool:
  if ch.is_empty():
    return false
  var c := ch.unicode_at(0)
  return (c >= 65 and c <= 90) or (c >= 97 and c <= 122)


static func _is_ascii_lower(ch: String) -> bool:
  if ch.is_empty():
    return false
  var c := ch.unicode_at(0)
  return c >= 97 and c <= 122


static func _is_ascii_upper(ch: String) -> bool:
  if ch.is_empty():
    return false
  var c := ch.unicode_at(0)
  return c >= 65 and c <= 90


static func _normalize_paren_part(part: String) -> String:
  var s := part.strip_edges()
  if s.is_empty() or s.length() > 16 or s.is_valid_int():
    return ""
  var sp := s.find(" ")
  if sp > 0:
    var head := s.substr(0, sp).strip_edges()
    var tail := s.substr(sp + 1).strip_edges()
    if head.length() >= 2 and not tail.is_empty():
      if tail.length() == 1 or _is_ascii_digit(tail[0]):
        s = head
  # Collapse alphanumeric version/revision suffixes like PRG0 -> PRG, Rev1 -> Rev, V1.1 -> V#
  var alpha_len := 0
  while alpha_len < s.length() and _is_ascii_alpha(s[alpha_len]):
    alpha_len += 1
  if alpha_len >= 1 and alpha_len <= 4 and alpha_len < s.length() and _is_ascii_digit(s[alpha_len]):
    var rest_ok := true
    for k in range(alpha_len, s.length()):
      var rc := s[k]
      if not (_is_ascii_digit(rc) or rc == "." or rc == "+" or rc == "-"):
        rest_ok = false
        break
    if rest_ok:
      var prefix := s.substr(0, alpha_len)
      s = (prefix + "#") if alpha_len == 1 else prefix
  return "(" + s + ")"


static func _normalize_bracket_token(tok: String) -> String:
  var s := tok.strip_edges()
  if s.is_empty() or s.length() > 24:
    return ""
  if s == "!":
    return "[!]"
  var first := s[0]
  if _is_ascii_alpha(first):
    if s.length() == 1:
      return "[" + first + "]"
    var second := s[1]
    if _is_ascii_digit(second) or second == "+" or second == "-":
      return "[" + first + "]"
    if _is_ascii_lower(first) and _is_ascii_upper(second):
      return "[" + first + "]"
  if s.length() <= 10:
    return "[" + s + "]"
  return ""


static func extract_filename_tags(filename: String) -> Dictionary:
  var tags: Dictionary = {}
  var n := filename.length()
  var i := 0
  while i < n:
    var ch := filename[i]
    if ch == "(":
      var close_idx := filename.find(")", i + 1)
      if close_idx > i + 1:
        var raw_tok := filename.substr(i + 1, close_idx - i - 1).strip_edges()
        if not raw_tok.is_empty() and raw_tok.length() <= 28:
          for raw_part in raw_tok.split(",", false):
            var norm := _normalize_paren_part(raw_part)
            if not norm.is_empty():
              tags[norm] = true
        i = close_idx + 1
        continue
    elif ch == "[":
      var close_idx := filename.find("]", i + 1)
      if close_idx > i + 1:
        var raw_tok := filename.substr(i + 1, close_idx - i - 1).strip_edges()
        var norm := _normalize_bracket_token(raw_tok)
        if not norm.is_empty():
          tags[norm] = true
        i = close_idx + 1
        continue
    i += 1
  return tags


func get_tag_counts(dir_name: String = "") -> Dictionary:
  _ensure_browse_index()
  if _browse_tag_counts_cache.has(dir_name):
    return _browse_tag_counts_cache[dir_name]

  var paren_counts: Dictionary = {}
  var bracket_counts: Dictionary = {}

  if dir_name.is_empty():
    for d in _browse_dir_names:
      var sub := get_tag_counts(d)
      var sp: Dictionary = sub["parens"]
      for k in sp.keys():
        paren_counts[k] = int(paren_counts.get(k, 0)) + int(sp[k])
      var sb: Dictionary = sub["brackets"]
      for k in sb.keys():
        bracket_counts[k] = int(bracket_counts.get(k, 0)) + int(sb[k])
  elif _browse_raw_buckets.has(dir_name):
    var per_dir: Dictionary = _browse_raw_buckets[dir_name]
    for letter_key in per_dir.keys():
      var bucket: Array = per_dir[letter_key]
      for raw in bucket:
        var fname := str(raw[2])
        var tags := extract_filename_tags(fname)
        for tag in tags.keys():
          var t := str(tag)
          if t.begins_with("("):
            paren_counts[t] = int(paren_counts.get(t, 0)) + 1
          elif t.begins_with("["):
            bracket_counts[t] = int(bracket_counts.get(t, 0)) + 1

  var res := {
    "parens": paren_counts,
    "brackets": bracket_counts,
  }
  _browse_tag_counts_cache[dir_name] = res
  return res


func get_roms_in_bucket(dir_name: String, letter: String) -> Array[Dictionary]:
  _ensure_browse_index()
  var cache_key := "%s\t%s" % [dir_name, letter]
  if _browse_materialized_buckets.has(cache_key):
    return _browse_materialized_buckets[cache_key]

  var out: Array[Dictionary] = []
  if not _browse_raw_buckets.has(dir_name):
    return out
  var per_dir: Dictionary = _browse_raw_buckets[dir_name]
  if not per_dir.has(letter):
    return out

  var raw_list: Array = per_dir[letter]
  for item in raw_list:
    var source_path: String = item[0]
    var entry_name: String = item[1]
    var filename: String = item[2]
    var sz: int = item[3]
    var sha: String = item[4]
    var is_arch := not entry_name.is_empty()
    var sys := infer_system_label(filename)
    var archive_name := source_path.get_file() if is_arch else ""
    out.append({
      "path": ("%s#%s" % [source_path, entry_name]) if is_arch else source_path,
      "archive_path": source_path if is_arch else "",
      "archive_name": archive_name,
      "archive_name_lower": archive_name.to_lower(),
      "entry_name": entry_name,
      "is_archive": is_arch,
      "filename": filename,
      "filename_lower": filename.to_lower(),
      "system": sys,
      "system_lower": sys.to_lower(),
      "core": CoreResolver.infer_core_for_rom(filename),
      "size": sz,
      "sha256": sha,
      "dir_name": dir_name,
      "initial": letter,
    })

  out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
    return str(a["filename_lower"]) < str(b["filename_lower"])
  )
  _browse_materialized_buckets[cache_key] = out
  return out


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
    var files := _collect_scannable_files_recursive(clean)
    for f in files:
      all_files.append(f)

  var total_files := all_files.size()
  var hashed_now := 0
  var cached_hits := 0
  var cache_mutated := false
  var last_progress_msec := Time.get_ticks_msec()
  var seven_zip_checked := false
  var seven_zip_bin := ""

  if progress_cb.is_valid():
    progress_cb.call(0, total_files, 0)

  for i in range(total_files):
    var file_path := all_files[i]
    seen_paths[file_path] = true

    var size := _get_file_size(file_path)
    if size <= 0:
      continue
    var mtime := FileAccess.get_modified_time(file_path)
    var cached: Variant = working_cache.get(file_path, null)

    if is_archive_filename(file_path):
      if size > MAX_ARCHIVE_BYTES:
        continue
      if cached is Dictionary \
          and bool(cached.get("is_archive", false)) \
          and int(cached.get("size", -1)) == size \
          and int(cached.get("mtime", -1)) == mtime \
          and cached.get("entries", null) is Dictionary:
        cached_hits += (cached["entries"] as Dictionary).size()
      else:
        var ext := file_path.get_extension().to_lower()
        var entries: Dictionary = {}
        var scanned_ok := false
        if ext == "zip":
          entries = _scan_zip_archive(file_path)
          scanned_ok = true
        elif ext == "7z":
          if not seven_zip_checked:
            seven_zip_bin = find_7z_binary()
            seven_zip_checked = true
          if not seven_zip_bin.is_empty():
            entries = _scan_7z_archive(file_path, seven_zip_bin, i)
            scanned_ok = true
        if scanned_ok:
          working_cache[file_path] = {
            "is_archive": true,
            "size": size,
            "mtime": mtime,
            "entries": entries,
          }
          hashed_now += entries.size()
          cache_mutated = true
    else:
      if size > MAX_ROM_BYTES:
        continue
      if cached is Dictionary \
          and not bool(cached.get("is_archive", false)) \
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
          cache_mutated = true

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

  var total_roms := _count_roms_in_cache(working_cache)
  var changed := cache_mutated or (not stale_keys.is_empty())
  return {
    "path_cache": working_cache,
    "changed": changed,
    "summary": {
      "total_roms": total_roms,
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
  if not found.is_empty() and rom_exists(found):
    return found
  return ""


func get_rom_count() -> int:
  return _rom_count


func get_rom_entry_by_path(rom_path: String) -> Dictionary:
  var clean := rom_path.strip_edges()
  if clean.is_empty():
    return {}

  var source_path := clean
  var entry_name := ""
  var hash_idx := clean.find("#")
  if hash_idx > 0:
    source_path = clean.substr(0, hash_idx)
    entry_name = clean.substr(hash_idx + 1)

  if not rom_exists(clean):
    return {}

  var is_arch := not entry_name.is_empty()
  var filename := entry_name.get_file() if is_arch else source_path.get_file()
  var sz := 0
  var sha := ""

  var cached: Variant = _path_cache.get(source_path, null)
  if cached is Dictionary:
    var cdict: Dictionary = cached
    if is_arch and bool(cdict.get("is_archive", false)):
      var entries: Variant = cdict.get("entries", null)
      if entries is Dictionary and (entries as Dictionary).has(entry_name):
        var inner: Variant = (entries as Dictionary)[entry_name]
        if inner is Dictionary:
          sz = int((inner as Dictionary).get("size", 0))
          sha = str((inner as Dictionary).get("sha256", "")).to_lower()
    elif not is_arch and not bool(cdict.get("is_archive", false)):
      sz = int(cdict.get("size", 0))
      sha = str(cdict.get("sha256", "")).to_lower()

  if not is_arch and sz <= 0 and FileAccess.file_exists(source_path):
    var f := FileAccess.open(source_path, FileAccess.READ)
    if f != null:
      sz = f.get_length()
      f.close()

  var sys := infer_system_label(filename)
  var archive_name := source_path.get_file() if is_arch else ""
  return {
    "path": clean,
    "archive_path": source_path if is_arch else "",
    "archive_name": archive_name,
    "archive_name_lower": archive_name.to_lower(),
    "entry_name": entry_name,
    "is_archive": is_arch,
    "filename": filename,
    "filename_lower": filename.to_lower(),
    "system": sys,
    "system_lower": sys.to_lower(),
    "core": CoreResolver.infer_core_for_rom(filename),
    "size": sz,
    "sha256": sha,
  }


func get_all_roms() -> Array[Dictionary]:
  var out: Array[Dictionary] = []
  for path_key in _path_cache.keys():
    var file_path := str(path_key)
    var entry: Variant = _path_cache[path_key]
    if not (entry is Dictionary):
      continue
    if bool(entry.get("is_archive", false)):
      var entries: Variant = entry.get("entries", null)
      if not (entries is Dictionary):
        continue
      var archive_name := file_path.get_file()
      for inner_key in (entries as Dictionary).keys():
        var entry_name := str(inner_key)
        var inner: Variant = (entries as Dictionary)[inner_key]
        if not (inner is Dictionary):
          continue
        var filename := entry_name.get_file()
        out.append({
          "path": "%s#%s" % [file_path, entry_name],
          "archive_path": file_path,
          "archive_name": archive_name,
          "entry_name": entry_name,
          "is_archive": true,
          "filename": filename,
          "system": infer_system_label(filename),
          "core": CoreResolver.infer_core_for_rom(filename),
          "size": int(inner.get("size", 0)),
          "sha256": str(inner.get("sha256", "")).to_lower(),
        })
    else:
      var filename := file_path.get_file()
      out.append({
        "path": file_path,
        "archive_path": "",
        "archive_name": "",
        "entry_name": "",
        "is_archive": false,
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


static func parse_rom_path(rom_path: String) -> Dictionary:
  var low := rom_path.to_lower()
  for raw_ext in ARCHIVE_EXTENSIONS:
    var ext := str(raw_ext)
    var marker := ".%s#" % ext
    var idx := low.find(marker)
    if idx >= 0:
      var split_at := idx + ext.length() + 1
      var archive_path := rom_path.substr(0, split_at)
      var entry_name := rom_path.substr(split_at + 1)
      return {
        "is_archive": true,
        "archive_path": archive_path,
        "archive_ext": ext,
        "entry_name": entry_name,
        "display_filename": entry_name.get_file(),
      }
  return {
    "is_archive": false,
    "archive_path": "",
    "archive_ext": "",
    "entry_name": "",
    "display_filename": rom_path.get_file(),
  }


static func is_archive_rom_path(rom_path: String) -> bool:
  return bool(parse_rom_path(rom_path)["is_archive"])


static func get_rom_display_name(rom_path: String) -> String:
  return str(parse_rom_path(rom_path)["display_filename"])


static func rom_exists(rom_path: String) -> bool:
  var parsed := parse_rom_path(rom_path)
  if bool(parsed["is_archive"]):
    return FileAccess.file_exists(str(parsed["archive_path"]))
  return FileAccess.file_exists(rom_path)


static func materialize_rom(rom_path: String) -> String:
  var parsed := parse_rom_path(rom_path)
  if not bool(parsed["is_archive"]):
    return rom_path

  var archive_path: String = str(parsed["archive_path"])
  var archive_ext: String = str(parsed["archive_ext"])
  var entry_name: String = str(parsed["entry_name"])
  var display_name: String = str(parsed["display_filename"])

  if archive_path.is_empty() or entry_name.is_empty() or display_name.is_empty():
    return ""
  if not FileAccess.file_exists(archive_path) or not _is_safe_archive_entry(entry_name):
    return ""

  var key := compute_bytes_sha256(("%s#%s" % [archive_path, entry_name]).to_utf8_buffer()).left(16)
  var dest_dir := ProjectSettings.globalize_path(EXTRACTED_ROMS_DIR).path_join(key)
  var dest_path := dest_dir.path_join(display_name)
  var archive_mtime := FileAccess.get_modified_time(archive_path)

  if FileAccess.file_exists(dest_path) \
      and FileAccess.get_size(dest_path) > 0 \
      and FileAccess.get_modified_time(dest_path) >= archive_mtime:
    return dest_path

  if DirAccess.make_dir_recursive_absolute(dest_dir) != OK:
    return ""

  if archive_ext == "zip":
    var zr := ZIPReader.new()
    if zr.open(archive_path) != OK:
      return ""
    var data := zr.read_file(entry_name)
    zr.close()
    if data.is_empty():
      return ""
    var out_f := FileAccess.open(dest_path, FileAccess.WRITE)
    if out_f == null:
      return ""
    out_f.store_buffer(data)
    out_f.close()
    return dest_path if FileAccess.file_exists(dest_path) else ""

  if archive_ext == "7z":
    var bin := find_7z_binary()
    if bin.is_empty():
      return ""
    var args := PackedStringArray([
      "e", "-y", "-bd", "-p", "-spd",
      "-o" + dest_dir,
      archive_path,
      "--",
      entry_name,
    ])
    var output: Array = []
    var rc := OS.execute(bin, args, output, true)
    if rc == 0 and FileAccess.file_exists(dest_path) and FileAccess.get_size(dest_path) > 0:
      return dest_path
    return ""

  return ""


static func compute_rom_sha256(rom_path: String) -> String:
  var playable := materialize_rom(rom_path)
  if playable.is_empty() or not FileAccess.file_exists(playable):
    return ""
  return compute_file_sha256(playable)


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
  _rom_count = 0
  _invalidate_browse_index()

  # Pass 1: prefer loose uncompressed ROMs on disk over archived copies with identical SHA-256.
  for path_key in _path_cache.keys():
    var entry: Variant = _path_cache[path_key]
    if not (entry is Dictionary) or bool(entry.get("is_archive", false)):
      continue
    var sha := str(entry.get("sha256", "")).to_lower()
    if not sha.is_empty():
      _rom_count += 1
      if not _sha_to_path.has(sha):
        _sha_to_path[sha] = str(path_key)

  # Pass 2: index ROM entries inside .zip / .7z archives.
  for path_key in _path_cache.keys():
    var entry: Variant = _path_cache[path_key]
    if not (entry is Dictionary) or not bool(entry.get("is_archive", false)):
      continue
    var entries: Variant = entry.get("entries", null)
    if not (entries is Dictionary):
      continue
    var archive_path := str(path_key)
    for inner_key in (entries as Dictionary).keys():
      var inner: Variant = (entries as Dictionary)[inner_key]
      if not (inner is Dictionary):
        continue
      var sha := str(inner.get("sha256", "")).to_lower()
      if not sha.is_empty():
        _rom_count += 1
        if not _sha_to_path.has(sha):
          _sha_to_path[sha] = "%s#%s" % [archive_path, str(inner_key)]


static func _count_roms_in_cache(cache_dict: Dictionary) -> int:
  var count := 0
  for path_key in cache_dict.keys():
    var entry: Variant = cache_dict[path_key]
    if not (entry is Dictionary):
      continue
    if bool(entry.get("is_archive", false)):
      var entries: Variant = entry.get("entries", null)
      if entries is Dictionary:
        count += (entries as Dictionary).size()
    elif not str(entry.get("sha256", "")).is_empty():
      count += 1
  return count


static func _collect_scannable_files_recursive(root_dir: String) -> PackedStringArray:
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
      elif _is_rom_filename(entry) or is_archive_filename(entry):
        found.append(full_path)
    dir.list_dir_end()
  return found


static func _is_rom_filename(filename: String) -> bool:
  var ext := filename.get_extension().to_lower()
  return ROM_EXTENSIONS.has(ext)


static func is_archive_filename(filename: String) -> bool:
  var ext := filename.get_extension().to_lower()
  return ARCHIVE_EXTENSIONS.has(ext)


static func list_archive_rom_entries(archive_path: String) -> Array[Dictionary]:
  var out: Array[Dictionary] = []
  if archive_path.is_empty() or not FileAccess.file_exists(archive_path):
    return out
  var ext := archive_path.get_extension().to_lower()
  if ext == "zip":
    var zr := ZIPReader.new()
    if zr.open(archive_path) != OK:
      return out
    for entry_name in zr.get_files():
      if entry_name.ends_with("/") or entry_name.ends_with("\\"):
        continue
      if not _is_safe_archive_entry(entry_name):
        continue
      var fname := entry_name.get_file()
      if not _is_rom_filename(fname):
        continue
      out.append({
        "entry_name": entry_name,
        "filename": fname,
        "system": infer_system_label(fname),
        "core": CoreResolver.infer_core_for_rom(fname),
        "size": -1,
      })
    zr.close()
  elif ext == "7z":
    var bin := find_7z_binary()
    if bin.is_empty():
      return out
    for item in _list_7z_rom_entries(archive_path, bin):
      var entry_name := str(item["path"])
      var fname := entry_name.get_file()
      out.append({
        "entry_name": entry_name,
        "filename": fname,
        "system": infer_system_label(fname),
        "core": CoreResolver.infer_core_for_rom(fname),
        "size": int(item["size"]),
      })
  out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
    return str(a["filename"]).naturalnocasecmp_to(str(b["filename"])) < 0
  )
  return out


static func _is_safe_archive_entry(entry_name: String) -> bool:
  if entry_name.is_empty():
    return false
  if entry_name.begins_with("/") or entry_name.begins_with("\\"):
    return false
  if entry_name.length() >= 2 and entry_name[1] == ":":
    return false
  var normalized := entry_name.replace("\\", "/")
  for part in normalized.split("/"):
    if part == "..":
      return false
  return true


static func _scan_zip_archive(archive_path: String) -> Dictionary:
  var entries: Dictionary = {}
  var zr := ZIPReader.new()
  if zr.open(archive_path) != OK:
    return entries
  var files := zr.get_files()
  for entry_name in files:
    if entry_name.ends_with("/") or entry_name.ends_with("\\"):
      continue
    if not _is_safe_archive_entry(entry_name):
      continue
    var fname := entry_name.get_file()
    if not _is_rom_filename(fname):
      continue
    var data := zr.read_file(entry_name)
    if data.is_empty() or data.size() > MAX_ROM_BYTES:
      continue
    var sha := compute_bytes_sha256(data)
    if not sha.is_empty():
      entries[entry_name] = {
        "sha256": sha,
        "size": data.size(),
      }
  zr.close()
  return entries


static func find_7z_binary() -> String:
  var candidates: PackedStringArray = ["7z", "7zz", "7za"]
  if OS.get_name() == "Windows":
    candidates = PackedStringArray([
      "7z.exe",
      "C:/Program Files/7-Zip/7z.exe",
      "C:/Program Files (x86)/7-Zip/7z.exe",
    ])
  for bin in candidates:
    var out: Array = []
    var rc := OS.execute(bin, PackedStringArray(["i"]), out, true)
    if rc == 0:
      return bin
  return ""


static func _list_7z_rom_entries(archive_path: String, seven_zip_bin: String) -> Array[Dictionary]:
  var out: Array = []
  var rc := OS.execute(
    seven_zip_bin,
    PackedStringArray(["l", "-slt", "-ba", "-p", archive_path]),
    out,
    true
  )
  if rc != 0 or out.is_empty():
    return []

  var text := str(out[0]).replace("\r\n", "\n").replace("\r", "\n")
  var results: Array[Dictionary] = []
  var cur_path := ""
  var cur_size := -1
  var cur_folder := false
  var cur_encrypted := false

  var lines := text.split("\n")
  lines.append("")
  for raw_line in lines:
    var line := raw_line.strip_edges()
    if line.is_empty():
      if not cur_path.is_empty() and not cur_folder and not cur_encrypted:
        if _is_safe_archive_entry(cur_path) \
            and _is_rom_filename(cur_path.get_file()) \
            and cur_size > 0 \
            and cur_size <= MAX_ROM_BYTES:
          results.append({ "path": cur_path, "size": cur_size })
      cur_path = ""
      cur_size = -1
      cur_folder = false
      cur_encrypted = false
      continue
    if line.begins_with("Path = "):
      cur_path = line.substr(7)
    elif line.begins_with("Size = "):
      var sz_str := line.substr(7).strip_edges()
      if sz_str.is_valid_int():
        cur_size = int(sz_str)
    elif line.begins_with("Folder = "):
      cur_folder = (line.substr(9).strip_edges() == "+")
    elif line.begins_with("Attributes = "):
      var attrs := line.substr(13).strip_edges()
      if attrs.begins_with("D"):
        cur_folder = true
    elif line.begins_with("Encrypted = "):
      cur_encrypted = (line.substr(12).strip_edges() == "+")
  return results


static func _scan_7z_archive(archive_path: String, seven_zip_bin: String, seq: int = 0) -> Dictionary:
  var entries: Dictionary = {}
  var rom_items := _list_7z_rom_entries(archive_path, seven_zip_bin)
  if rom_items.is_empty():
    return entries

  # Extract all matching ROM entries in a single pass (critical for solid .7z archives).
  var temp_root := OS.get_cache_dir().path_join("speed_runner_7z_%d_%d_%d" % [
    OS.get_process_id(),
    Time.get_ticks_usec(),
    seq,
  ])
  if DirAccess.make_dir_recursive_absolute(temp_root) != OK:
    return entries

  var list_file := temp_root.path_join(".extract_list.txt")
  var lf := FileAccess.open(list_file, FileAccess.WRITE)
  if lf == null:
    _remove_dir_recursive(temp_root)
    return entries
  for item in rom_items:
    lf.store_line(str(item["path"]))
  lf.close()

  var extract_dir := temp_root.path_join("out")
  DirAccess.make_dir_recursive_absolute(extract_dir)
  var out: Array = []
  var rc := OS.execute(
    seven_zip_bin,
    PackedStringArray([
      "x", "-y", "-bd", "-p", "-spd", "-scsUTF-8",
      "-o" + extract_dir,
      archive_path,
      "@" + list_file,
    ]),
    out,
    true
  )

  if rc == 0:
    for item in rom_items:
      var rel_path := str(item["path"])
      var extracted := extract_dir.path_join(rel_path.replace("\\", "/"))
      if not FileAccess.file_exists(extracted):
        continue
      var sz := _get_file_size(extracted)
      if sz <= 0 or sz > MAX_ROM_BYTES:
        continue
      var sha := compute_file_sha256(extracted)
      if not sha.is_empty():
        entries[rel_path] = {
          "sha256": sha,
          "size": sz,
        }

  _remove_dir_recursive(temp_root)
  return entries


static func _remove_dir_recursive(dir_path: String) -> void:
  var d := DirAccess.open(dir_path)
  if d == null:
    return
  d.list_dir_begin()
  while true:
    var name := d.get_next()
    if name.is_empty():
      break
    if name == "." or name == "..":
      continue
    var full := dir_path.path_join(name)
    if d.current_is_dir():
      _remove_dir_recursive(full)
    else:
      DirAccess.remove_absolute(full)
  d.list_dir_end()
  DirAccess.remove_absolute(dir_path)


static func _get_file_size(file_path: String) -> int:
  return FileAccess.get_size(file_path)


static func compute_bytes_sha256(data: PackedByteArray) -> String:
  if data.is_empty():
    return ""
  var ctx := HashingContext.new()
  if ctx.start(HashingContext.HASH_SHA256) != OK:
    return ""
  ctx.update(data)
  return ctx.finish().hex_encode().to_lower()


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
