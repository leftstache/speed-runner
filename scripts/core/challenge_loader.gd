class_name ChallengeLoader
extends RefCounted


const MANIFEST_ENTRY := "manifest.yml"
const STATE_ENTRY := "starting-state.state"
const ICON_ENTRY := "icon.png"
const BANNER_ENTRY := "banner.png"


static func normalize_challenge_id(path_or_name: String) -> String:
  var clean := path_or_name.strip_edges()
  while clean.ends_with("/") or clean.ends_with("\\"):
    clean = clean.substr(0, clean.length() - 1)
  var fname := clean.get_file()
  var lower := fname.to_lower()
  if lower.ends_with(".challenge.zip"):
    return fname.substr(0, fname.length() - 14)
  if lower.ends_with(".challenge"):
    return fname.substr(0, fname.length() - 10)
  if lower.ends_with(".zip"):
    return fname.substr(0, fname.length() - 4)
  return fname.get_basename()


static func resolve_localized_field(dict: Dictionary, base_key: String, locale_code: String = "", default_fallback: String = "") -> String:
  if dict.is_empty():
    return default_fallback
  var clean_loc := locale_code.strip_edges().to_lower().replace("_", "-")
  var candidates: Array[String] = []
  if not clean_loc.is_empty():
    candidates.append(clean_loc)
    var dash_idx := clean_loc.find("-")
    if dash_idx > 0:
      var primary := clean_loc.substr(0, dash_idx)
      if not candidates.has(primary):
        candidates.append(primary)

  var lower_map: Dictionary = {}
  for k in dict.keys():
    lower_map[str(k).strip_edges().to_lower()] = dict[k]

  var base_low := base_key.strip_edges().to_lower()

  # 1. Active locale suffixed key (e.g. details.es, message.es)
  for cand in candidates:
    var loc_key := "%s.%s" % [base_low, cand]
    if lower_map.has(loc_key) and lower_map[loc_key] != null:
      var val := str(lower_map[loc_key]).strip_edges()
      if not val.is_empty():
        return val

  # 2. Default un-suffixed base key (e.g. details, message)
  if lower_map.has(base_low) and lower_map[base_low] != null:
    var base_val := str(lower_map[base_low]).strip_edges()
    if not base_val.is_empty():
      return base_val

  # 3. English suffixed fallback if author only provided .en keys
  var en_key := "%s.en" % base_low
  if lower_map.has(en_key) and lower_map[en_key] != null:
    var en_val := str(lower_map[en_key]).strip_edges()
    if not en_val.is_empty():
      return en_val

  return default_fallback


static func load_challenge(path: String, locale_code: String = "") -> ChallengeData:
  var clean_path := path.strip_edges()
  while clean_path.ends_with("/") or clean_path.ends_with("\\"):
    clean_path = clean_path.substr(0, clean_path.length() - 1)

  var challenge := ChallengeData.new()
  challenge.file_path = clean_path
  challenge.id = normalize_challenge_id(clean_path)

  if DirAccess.dir_exists_absolute(clean_path):
    return _load_challenge_from_directory(challenge, clean_path, locale_code)

  if not FileAccess.file_exists(clean_path):
    challenge.load_error = "Challenge path does not exist: %s" % clean_path
    return challenge

  var zip := ZIPReader.new()
  var err := zip.open(clean_path)
  if err != OK:
    challenge.load_error = "Could not open challenge archive (%d): %s" % [err, clean_path.get_file()]
    return challenge

  if not zip.file_exists(MANIFEST_ENTRY):
    zip.close()
    challenge.load_error = "Missing %s in %s" % [MANIFEST_ENTRY, clean_path.get_file()]
    return challenge

  var manifest_text := zip.read_file(MANIFEST_ENTRY).get_string_from_utf8()
  if not _populate_from_manifest(challenge, manifest_text, clean_path.get_file(), locale_code):
    zip.close()
    return challenge

  if zip.file_exists(STATE_ENTRY):
    challenge.starting_state = zip.read_file(STATE_ENTRY)

  if zip.file_exists(ICON_ENTRY):
    challenge.icon_texture = _png_bytes_to_texture(zip.read_file(ICON_ENTRY))

  if zip.file_exists(BANNER_ENTRY):
    challenge.banner_texture = _png_bytes_to_texture(zip.read_file(BANNER_ENTRY))

  zip.close()
  return challenge


static func _load_challenge_from_directory(challenge: ChallengeData, dir_path: String, locale_code: String = "") -> ChallengeData:
  var manifest_path := dir_path.path_join(MANIFEST_ENTRY)
  if not FileAccess.file_exists(manifest_path):
    challenge.load_error = "Missing %s in %s" % [MANIFEST_ENTRY, dir_path.get_file()]
    return challenge

  var manifest_text := FileAccess.get_file_as_string(manifest_path)
  if not _populate_from_manifest(challenge, manifest_text, dir_path.get_file(), locale_code):
    return challenge

  var state_path := dir_path.path_join(STATE_ENTRY)
  if FileAccess.file_exists(state_path):
    challenge.starting_state = FileAccess.get_file_as_bytes(state_path)

  var icon_path := dir_path.path_join(ICON_ENTRY)
  if FileAccess.file_exists(icon_path):
    challenge.icon_texture = _png_bytes_to_texture(FileAccess.get_file_as_bytes(icon_path))

  var banner_path := dir_path.path_join(BANNER_ENTRY)
  if FileAccess.file_exists(banner_path):
    challenge.banner_texture = _png_bytes_to_texture(FileAccess.get_file_as_bytes(banner_path))

  return challenge


static func _populate_from_manifest(challenge: ChallengeData, manifest_text: String, source_label: String, locale_code: String = "") -> bool:
  var parsed: Variant = MiniYamlParser.parse(manifest_text)
  if not (parsed is Dictionary):
    challenge.load_error = "Invalid %s format in %s" % [MANIFEST_ENTRY, source_label]
    return false

  var root: Dictionary = parsed
  challenge.name = resolve_localized_field(root, "name", locale_code, challenge.id)
  challenge.details = resolve_localized_field(root, "details", locale_code, "")
  challenge.core = str(root.get("core", "")).strip_edges().to_lower()

  var rom_dict: Variant = root.get("rom", {})
  if rom_dict is Dictionary:
    challenge.rom_description = str(rom_dict.get("description", "")).strip_edges()
    challenge.rom_sha256 = str(rom_dict.get("sha256", "")).strip_edges().to_lower()
    if challenge.core.is_empty():
      challenge.core = str(rom_dict.get("core", "")).strip_edges().to_lower()

  if challenge.rom_sha256.is_empty():
    challenge.load_error = "manifest.yml missing rom.sha256"
    return false

  if challenge.core.is_empty():
    challenge.core = _infer_default_core(challenge.rom_description)

  # Optional `rom-patch` list (at root or under `rom:`), applied in declared order.
  var raw_patches: Variant = null
  if root.has("rom-patch"):
    raw_patches = root["rom-patch"]
  elif root.has("rom-patches"):
    raw_patches = root["rom-patches"]
  elif rom_dict is Dictionary and (rom_dict as Dictionary).has("patch"):
    raw_patches = (rom_dict as Dictionary)["patch"]
  elif rom_dict is Dictionary and (rom_dict as Dictionary).has("rom-patch"):
    raw_patches = (rom_dict as Dictionary)["rom-patch"]
  if raw_patches != null:
    challenge.rom_patches = _parse_rom_patches(raw_patches)

  # Optional `initial-ram` address/value writes applied after loading state and before countdown.
  var raw_init_ram: Variant = null
  if root.has("initial-ram"):
    raw_init_ram = root["initial-ram"]
  elif root.has("start-ram"):
    raw_init_ram = root["start-ram"]
  elif root.get("rules") is Dictionary and (root["rules"] as Dictionary).has("initial-ram"):
    raw_init_ram = (root["rules"] as Dictionary)["initial-ram"]
  if raw_init_ram != null:
    challenge.initial_ram_writes = _parse_initial_ram(raw_init_ram)

  # Optional `enabled-buttons` list (at root or under `rules`).
  # When omitted, Start and Select are disabled by default while gameplay buttons remain enabled.
  var raw_enabled: Variant = null
  var has_enabled := false
  if root.has("enabled-buttons"):
    raw_enabled = root["enabled-buttons"]
    has_enabled = true
  elif root.get("rules") is Dictionary and (root["rules"] as Dictionary).has("enabled-buttons"):
    raw_enabled = (root["rules"] as Dictionary)["enabled-buttons"]
    has_enabled = true
  if has_enabled:
    challenge.enabled_buttons_defined = true
    challenge.enabled_buttons = _parse_enabled_buttons(raw_enabled)

  var rules_dict: Variant = root.get("rules", {})
  if rules_dict is Dictionary:
    if rules_dict.has("time-limit") and rules_dict["time-limit"] != null:
      challenge.time_limit_seconds = parse_duration_seconds(str(rules_dict["time-limit"]))
    challenge.win_rules = _parse_rule_list(rules_dict.get("win-state", []), "win", locale_code)
    challenge.lose_rules = _parse_rule_list(rules_dict.get("lose-state", []), "lose", locale_code)
    challenge.cheer_rules = _parse_rule_list(rules_dict.get("cheer-state", []), "cheer", locale_code)
    challenge.latch_rules = _parse_rule_list(rules_dict.get("latch-state", []), "latch", locale_code)

  # Support medals either at root (`medals:`) or inside `rules:` (`rules.medals:`).
  var medals_dict: Variant = root.get("medals", null)
  if not (medals_dict is Dictionary) and rules_dict is Dictionary:
    medals_dict = rules_dict.get("medals", null)
  if medals_dict is Dictionary:
    if medals_dict.has("gold") and medals_dict["gold"] != null:
      challenge.gold_time_seconds = parse_duration_seconds(str(medals_dict["gold"]))
    if medals_dict.has("silver") and medals_dict["silver"] != null:
      challenge.silver_time_seconds = parse_duration_seconds(str(medals_dict["silver"]))
    if medals_dict.has("bronze") and medals_dict["bronze"] != null:
      challenge.bronze_time_seconds = parse_duration_seconds(str(medals_dict["bronze"]))

  return true


static func load_all_in_directory(dir_path: String, locale_code: String = "") -> Array[ChallengeData]:
  var results: Array[ChallengeData] = []
  if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
    return results

  var dir := DirAccess.open(dir_path)
  if dir == null:
    return results

  # Map normalized challenge ID (lowercase) -> { "path": String, "priority": int }
  # Priority: 3 = .challenge directory, 2 = .challenge archive, 1 = .zip / .challenge.zip archive.
  var selected: Dictionary = {}

  for dname in dir.get_directories():
    if dname.to_lower().ends_with(".challenge"):
      var key := normalize_challenge_id(dname).to_lower()
      selected[key] = { "path": dir_path.path_join(dname), "priority": 3 }

  for fname in dir.get_files():
    var lower := fname.to_lower()
    var prio := 0
    if lower.ends_with(".challenge"):
      prio = 2
    elif lower.ends_with(".zip"):
      prio = 1
    if prio == 0:
      continue
    var key := normalize_challenge_id(fname).to_lower()
    if not selected.has(key) or prio > int(selected[key]["priority"]):
      selected[key] = { "path": dir_path.path_join(fname), "priority": prio }

  var keys: Array = selected.keys()
  keys.sort()

  for key in keys:
    results.append(load_challenge(str(selected[key]["path"]), locale_code))

  results.sort_custom(func(a: ChallengeData, b: ChallengeData) -> bool:
    var a_name := a.name.strip_edges() if not a.name.strip_edges().is_empty() else a.id
    var b_name := b.name.strip_edges() if not b.name.strip_edges().is_empty() else b.id
    var cmp := a_name.naturalnocasecmp_to(b_name)
    if cmp != 0:
      return cmp < 0
    return a.id.naturalnocasecmp_to(b.id) < 0
  )
  return results


static func parse_duration_seconds(raw: String) -> float:
  var s := raw.strip_edges().to_lower()
  if s.is_empty():
    return -1.0
  if s.ends_with("ms"):
    return s.substr(0, s.length() - 2).to_float() / 1000.0
  if s.ends_with("s"):
    var body := s.substr(0, s.length() - 1)
    if body.contains("m"):
      var parts := body.split("m", false, 1)
      return parts[0].to_float() * 60.0 + parts[1].to_float()
    return body.to_float()
  if s.ends_with("m"):
    return s.substr(0, s.length() - 1).to_float() * 60.0
  return s.to_float()


const CHEER_EFFECTS := ["yay", "cheer", "fireworks", "confetti"]


static func _parse_ram_number(raw: Variant) -> int:
  if raw == null:
    return -1
  var s := str(raw).strip_edges().to_lower()
  if s.is_empty():
    return -1
  if s.begins_with("$"):
    s = "0x" + s.substr(1)
  if s.begins_with("0x"):
    var hex_str := s.substr(2)
    if hex_str.is_valid_hex_number(false):
      return hex_str.hex_to_int()
    return -1
  if s.is_valid_int():
    return s.to_int()
  return -1


static func _append_ram_write_values(out: Array[Dictionary], base_addr: int, raw_val: Variant) -> void:
  if base_addr < 0:
    return
  if raw_val is Array:
    var offset := 0
    for item in (raw_val as Array):
      var v := _parse_ram_number(item)
      if v >= 0:
        out.append({ "address": base_addr + offset, "value": v & 0xFF })
      offset += 1
  else:
    var v := _parse_ram_number(raw_val)
    if v >= 0:
      out.append({ "address": base_addr, "value": v & 0xFF })


static func _parse_initial_ram(raw: Variant) -> Array[Dictionary]:
  var out: Array[Dictionary] = []
  if raw is Dictionary:
    var map: Dictionary = raw
    for k in map.keys():
      var addr := _parse_ram_number(k)
      _append_ram_write_values(out, addr, map[k])
  elif raw is Array:
    for item in (raw as Array):
      if not (item is Dictionary):
        continue
      var d: Dictionary = item
      var addr_raw: Variant = d.get("address", d.get("addr", null))
      var addr := _parse_ram_number(addr_raw)
      if d.has("values"):
        _append_ram_write_values(out, addr, d["values"])
      elif d.has("value"):
        _append_ram_write_values(out, addr, d["value"])
  return out


static func _parse_rom_patches(raw: Variant) -> PackedStringArray:
  var result: PackedStringArray = PackedStringArray()
  var items: Array = []
  if raw is Array:
    items = raw
  elif raw is PackedStringArray:
    for s in raw:
      items.append(s)
  elif raw != null:
    var single := str(raw).strip_edges()
    if not single.is_empty():
      items.append(single)
  for item in items:
    var clean := str(item).strip_edges().replace("\\", "/")
    while clean.begins_with("./"):
      clean = clean.substr(2)
    while clean.begins_with("/"):
      clean = clean.substr(1)
    if clean.is_empty() or clean.contains(".."):
      continue
    result.append(clean)
  return result


static func read_challenge_entry(challenge_path: String, rel_path: String) -> PackedByteArray:
  var clean_challenge := challenge_path.strip_edges()
  while clean_challenge.ends_with("/") or clean_challenge.ends_with("\\"):
    clean_challenge = clean_challenge.substr(0, clean_challenge.length() - 1)
  var clean_rel := rel_path.strip_edges().replace("\\", "/")
  while clean_rel.begins_with("./"):
    clean_rel = clean_rel.substr(2)
  while clean_rel.begins_with("/"):
    clean_rel = clean_rel.substr(1)
  if clean_challenge.is_empty() or clean_rel.is_empty() or clean_rel.contains(".."):
    return PackedByteArray()

  if DirAccess.dir_exists_absolute(clean_challenge):
    var full_path := clean_challenge.path_join(clean_rel)
    if FileAccess.file_exists(full_path):
      return FileAccess.get_file_as_bytes(full_path)
    return PackedByteArray()

  if not FileAccess.file_exists(clean_challenge):
    return PackedByteArray()
  var zip := ZIPReader.new()
  if zip.open(clean_challenge) != OK:
    return PackedByteArray()
  var data := PackedByteArray()
  if zip.file_exists(clean_rel):
    data = zip.read_file(clean_rel)
  zip.close()
  return data


static func _parse_enabled_buttons(raw: Variant) -> PackedStringArray:
  var result: PackedStringArray = PackedStringArray()
  var items: Array = []
  if raw is Array:
    items = raw
  elif raw is PackedStringArray:
    for s in raw:
      items.append(s)
  elif raw != null:
    var txt := str(raw).strip_edges()
    if txt.begins_with("[") and txt.ends_with("]"):
      txt = txt.substr(1, txt.length() - 2)
    for part in txt.split(",", false):
      items.append(part)
  for item in items:
    var norm := ChallengeData.normalize_button_key(str(item))
    if not norm.is_empty() and not result.has(norm):
      result.append(norm)
  return result


static func _parse_int_value(raw: Variant, default_val: int) -> int:
  if raw == null:
    return default_val
  var s := str(raw).strip_edges().to_lower()
  if s.is_empty():
    return default_val
  if s.begins_with("0x"):
    return s.hex_to_int()
  if s.begins_with("$"):
    return ("0x" + s.substr(1)).hex_to_int()
  if s.is_valid_int():
    return s.to_int()
  return default_val


static func _parse_rule_list(raw_list: Variant, kind: String, locale_code: String = "") -> Array[Dictionary]:
  var out: Array[Dictionary] = []
  if not (raw_list is Array):
    return out
  for item in raw_list:
    if not (item is Dictionary):
      continue
    var values: Array[String] = []
    var raw_values: Variant = item.get("values", [])
    if raw_values is Array:
      for v in raw_values:
        var expr := str(v).strip_edges()
        if not expr.is_empty():
          values.append(expr)
    var delay_frames := maxi(0, str(item.get("delay", "0")).strip_edges().to_int())
    var forgiveness_frames := maxi(0, str(item.get("forgiveness-frames", item.get("forgiveness_frames", "0"))).strip_edges().to_int())
    var rule_name := str(item.get("name", "")).strip_edges() if kind == "latch" else resolve_localized_field(item, "name", locale_code, "")
    var entry := {
      "name": rule_name,
      "delay": delay_frames,
      "forgiveness_frames": forgiveness_frames,
      "values": values,
    }
    if kind == "lose":
      entry["message"] = resolve_localized_field(item, "message", locale_code, entry["name"])
      var effect := str(item.get("effect", "")).strip_edges().to_lower()
      if effect == "prevent_win":
        effect = "prevent-win"
      var rewind_sec := -1.0
      if item.has("rewind") and item["rewind"] != null:
        rewind_sec = parse_duration_seconds(str(item["rewind"]))
      if effect.is_empty():
        effect = "rewind" if rewind_sec > 0.0 else "fail"
      elif effect != "fail" and effect != "rewind" and effect != "prevent-win":
        effect = "fail"
      if effect == "rewind" and rewind_sec <= 0.0:
        rewind_sec = 3.0
      entry["effect"] = effect
      entry["rewind_seconds"] = maxf(0.0, rewind_sec) if effect == "rewind" else 0.0
    elif kind == "cheer":
      var ce := str(item.get("effect", "yay")).strip_edges().to_lower()
      if not (ce in CHEER_EFFECTS):
        ce = "yay"
      entry["effect"] = ce
    elif kind == "latch":
      entry["start_value"] = _parse_int_value(item.get("start-value", item.get("start_value", 0)), 0)
      var target_raw: Variant = null
      if item.has("set-value"):
        target_raw = item["set-value"]
      elif item.has("set_value"):
        target_raw = item["set_value"]
      elif item.has("value"):
        target_raw = item["value"]
      elif item.has("set"):
        target_raw = item["set"]
      entry["set_value"] = _parse_int_value(target_raw, 1)
    out.append(entry)
  return out


static func _infer_default_core(rom_description: String) -> String:
  return CoreResolver.infer_core_for_rom(rom_description)


static func _png_bytes_to_texture(bytes: PackedByteArray) -> ImageTexture:
  if bytes.is_empty():
    return null
  var img := Image.new()
  if img.load_png_from_buffer(bytes) != OK:
    return null
  return ImageTexture.create_from_image(img)
