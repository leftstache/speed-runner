class_name ChallengeExporter
extends RefCounted


const ICON_SIZE := 256
const BANNER_WIDTH := 640
const BANNER_HEIGHT := 240


static func slugify(text: String) -> String:
  var lower := text.strip_edges().to_lower()
  var out := ""
  var prev_dash := false
  for i in range(lower.length()):
    var ch := lower[i]
    var code := ch.unicode_at(0)
    var is_alnum := (code >= 97 and code <= 122) or (code >= 48 and code <= 57)
    if is_alnum:
      out += ch
      prev_dash = false
    elif not prev_dash and not out.is_empty():
      out += "-"
      prev_dash = true
  while out.ends_with("-"):
    out = out.substr(0, out.length() - 1)
  return out if not out.is_empty() else "custom-challenge"


static func build_manifest_yaml(challenge: ChallengeData) -> String:
  var lines: PackedStringArray = []
  lines.append("name: %s" % _yaml_quote(challenge.name))

  var details_clean := challenge.details.replace("\r\n", "\n").strip_edges()
  if details_clean.is_empty():
    lines.append("details: \"\"")
  elif details_clean.contains("\n"):
    lines.append("details: |")
    for dline in details_clean.split("\n"):
      lines.append("  " + dline)
  else:
    lines.append("details: %s" % _yaml_quote(details_clean))

  lines.append("core: %s" % challenge.core.strip_edges().to_lower())
  lines.append("rom:")
  lines.append("  description: %s" % _yaml_quote(challenge.rom_description))
  lines.append("  sha256: %s" % _yaml_quote(challenge.rom_sha256.strip_edges().to_lower()))

  if challenge.has_medals():
    lines.append("medals:")
    if challenge.gold_time_seconds > 0.0:
      lines.append("  gold: %s" % _format_yaml_duration(challenge.gold_time_seconds))
    if challenge.silver_time_seconds > 0.0:
      lines.append("  silver: %s" % _format_yaml_duration(challenge.silver_time_seconds))
    if challenge.bronze_time_seconds > 0.0:
      lines.append("  bronze: %s" % _format_yaml_duration(challenge.bronze_time_seconds))

  lines.append("rules:")

  if challenge.has_time_limit():
    var sec := challenge.time_limit_seconds
    if is_equal_approx(sec, round(sec)):
      lines.append("  time-limit: %ds" % int(round(sec)))
    else:
      lines.append("  time-limit: %.2fs" % sec)

  if not challenge.win_rules.is_empty():
    lines.append("  win-state:")
    for rule in challenge.win_rules:
      lines.append("    - name: %s" % _yaml_quote(str(rule.get("name", "Win"))))
      var delay_f := int(rule.get("delay", 0))
      if delay_f > 0:
        lines.append("      delay: %d" % delay_f)
      var forg_f := int(rule.get("forgiveness_frames", 0))
      if forg_f > 0:
        lines.append("      forgiveness-frames: %d" % forg_f)
      var lose_effect := str(rule.get("effect", "fail")).strip_edges().to_lower()
      if lose_effect == "rewind":
        lines.append("      effect: rewind")
        var rw := float(rule.get("rewind_seconds", 3.0))
        if is_equal_approx(rw, round(rw)):
          lines.append("      rewind: %ds" % int(round(rw)))
        else:
          lines.append("      rewind: %.2fs" % rw)
      elif lose_effect == "prevent-win" or lose_effect == "prevent_win":
        lines.append("      effect: prevent-win")
      lines.append("      values:")
      var values: Variant = rule.get("values", [])
      if values is Array:
        for v in values:
          lines.append("        - %s" % _yaml_quote(str(v)))

  if not challenge.lose_rules.is_empty():
    lines.append("  lose-state:")
    for rule in challenge.lose_rules:
      lines.append("    - name: %s" % _yaml_quote(str(rule.get("name", "Lose"))))
      var msg := str(rule.get("message", ""))
      if not msg.is_empty():
        lines.append("      message: %s" % _yaml_quote(msg))
      var delay_f := int(rule.get("delay", 0))
      if delay_f > 0:
        lines.append("      delay: %d" % delay_f)
      var forg_f := int(rule.get("forgiveness_frames", 0))
      if forg_f > 0:
        lines.append("      forgiveness-frames: %d" % forg_f)
      var lose_effect := str(rule.get("effect", "fail")).strip_edges().to_lower()
      if lose_effect == "rewind":
        lines.append("      effect: rewind")
        var rw := float(rule.get("rewind_seconds", 3.0))
        if is_equal_approx(rw, round(rw)):
          lines.append("      rewind: %ds" % int(round(rw)))
        else:
          lines.append("      rewind: %.2fs" % rw)
      elif lose_effect == "prevent-win" or lose_effect == "prevent_win":
        lines.append("      effect: prevent-win")
      lines.append("      values:")
      var values: Variant = rule.get("values", [])
      if values is Array:
        for v in values:
          lines.append("        - %s" % _yaml_quote(str(v)))

  return "\n".join(lines) + "\n"


static func capture_icon_from_image(src: Image) -> Image:
  if src == null or src.is_empty():
    return null
  var w := src.get_width()
  var h := src.get_height()
  var side := mini(w, h)
  var crop_x := (w - side) / 2
  var crop_y := (h - side) / 2
  var cropped := src.get_region(Rect2i(crop_x, crop_y, side, side))
  cropped.resize(ICON_SIZE, ICON_SIZE, Image.INTERPOLATE_NEAREST)
  return cropped


static func capture_banner_from_image(src: Image) -> Image:
  if src == null or src.is_empty():
    return null
  var w := src.get_width()
  var h := src.get_height()
  var target_aspect := float(BANNER_WIDTH) / float(BANNER_HEIGHT)
  var src_aspect := float(w) / float(h)
  var crop_w := w
  var crop_h := h
  if src_aspect > target_aspect:
    crop_w = clampi(int(round(float(h) * target_aspect)), 1, w)
  else:
    crop_h = clampi(int(round(float(w) / target_aspect)), 1, h)
  var crop_x := (w - crop_w) / 2
  var crop_y := (h - crop_h) / 2
  var cropped := src.get_region(Rect2i(crop_x, crop_y, crop_w, crop_h))
  cropped.resize(BANNER_WIDTH, BANNER_HEIGHT, Image.INTERPOLATE_NEAREST)
  return cropped


static func _validate_for_export(challenge: ChallengeData) -> String:
  if challenge == null:
    return "Challenge is null."
  if challenge.name.strip_edges().is_empty():
    return "Challenge name is required."
  if challenge.core.strip_edges().is_empty():
    return "Core name is required."
  if challenge.rom_sha256.strip_edges().is_empty():
    return "ROM SHA-256 is required."
  if challenge.starting_state.is_empty():
    return "Capture a starting save state first."

  var engine := RuleEngine.new(challenge)
  if engine.has_errors():
    return "Rule syntax error: %s" % "; ".join(engine.compile_errors)
  return ""


static func export_challenge(
    challenge: ChallengeData,
    dest_path: String,
    icon_image: Image = null,
    banner_image: Image = null
) -> Dictionary:
  var val_err := _validate_for_export(challenge)
  if not val_err.is_empty():
    return { "ok": false, "path": dest_path, "error": val_err, "bytes": 0 }

  var dir_path := dest_path.get_base_dir()
  var mk_err := DirAccess.make_dir_recursive_absolute(dir_path)
  if mk_err != OK:
    return { "ok": false, "path": dest_path, "error": "Could not create directory (%d)." % mk_err, "bytes": 0 }

  var tmp_path := dest_path + ".tmp"
  var packer := ZIPPacker.new()
  var open_err := packer.open(tmp_path)
  if open_err != OK:
    return { "ok": false, "path": dest_path, "error": "Could not create archive (%d)." % open_err, "bytes": 0 }

  var manifest_bytes := build_manifest_yaml(challenge).to_utf8_buffer()
  _write_zip_entry(packer, ChallengeLoader.MANIFEST_ENTRY, manifest_bytes)
  _write_zip_entry(packer, ChallengeLoader.STATE_ENTRY, challenge.starting_state)

  var final_icon := icon_image
  if final_icon == null and challenge.icon_texture != null:
    final_icon = challenge.icon_texture.get_image()
  if final_icon != null and not final_icon.is_empty():
    _write_zip_entry(packer, ChallengeLoader.ICON_ENTRY, final_icon.save_png_to_buffer())

  var final_banner := banner_image
  if final_banner == null and challenge.banner_texture != null:
    final_banner = challenge.banner_texture.get_image()
  if final_banner != null and not final_banner.is_empty():
    _write_zip_entry(packer, ChallengeLoader.BANNER_ENTRY, final_banner.save_png_to_buffer())

  packer.close()

  var rename_err := DirAccess.rename_absolute(tmp_path, dest_path)
  if rename_err != OK:
    DirAccess.remove_absolute(tmp_path)
    return { "ok": false, "path": dest_path, "error": "Could not save final archive (%d)." % rename_err, "bytes": 0 }

  var f := FileAccess.open(dest_path, FileAccess.READ)
  var size := f.get_length() if f != null else 0
  if f != null:
    f.close()

  return { "ok": true, "path": dest_path, "error": "", "bytes": size }


static func export_challenge_directory(
    challenge: ChallengeData,
    dest_dir: String,
    icon_image: Image = null,
    banner_image: Image = null
) -> Dictionary:
  var clean_dir := dest_dir.strip_edges()
  while clean_dir.ends_with("/") or clean_dir.ends_with("\\"):
    clean_dir = clean_dir.substr(0, clean_dir.length() - 1)

  var val_err := _validate_for_export(challenge)
  if not val_err.is_empty():
    return { "ok": false, "path": clean_dir, "error": val_err, "bytes": 0 }

  # If a zip file already exists at the exact directory path, move it aside to .zip first.
  if FileAccess.file_exists(clean_dir) and not DirAccess.dir_exists_absolute(clean_dir):
    var backup_zip := clean_dir + ".zip"
    var mv_err := DirAccess.rename_absolute(clean_dir, backup_zip)
    if mv_err != OK:
      return { "ok": false, "path": clean_dir, "error": "A file already exists at %s and could not be moved (%d)." % [clean_dir.get_file(), mv_err], "bytes": 0 }

  var mk_err := DirAccess.make_dir_recursive_absolute(clean_dir)
  if mk_err != OK:
    return { "ok": false, "path": clean_dir, "error": "Could not create challenge folder (%d)." % mk_err, "bytes": 0 }

  var total_bytes := 0
  var manifest_bytes := build_manifest_yaml(challenge).to_utf8_buffer()
  if not _write_raw_file(clean_dir.path_join(ChallengeLoader.MANIFEST_ENTRY), manifest_bytes):
    return { "ok": false, "path": clean_dir, "error": "Could not write manifest.yml.", "bytes": 0 }
  total_bytes += manifest_bytes.size()

  if not _write_raw_file(clean_dir.path_join(ChallengeLoader.STATE_ENTRY), challenge.starting_state):
    return { "ok": false, "path": clean_dir, "error": "Could not write starting-state.state.", "bytes": 0 }
  total_bytes += challenge.starting_state.size()

  var final_icon := icon_image
  if final_icon == null and challenge.icon_texture != null:
    final_icon = challenge.icon_texture.get_image()
  if final_icon != null and not final_icon.is_empty():
    var icon_bytes := final_icon.save_png_to_buffer()
    if _write_raw_file(clean_dir.path_join(ChallengeLoader.ICON_ENTRY), icon_bytes):
      total_bytes += icon_bytes.size()

  var final_banner := banner_image
  if final_banner == null and challenge.banner_texture != null:
    final_banner = challenge.banner_texture.get_image()
  if final_banner != null and not final_banner.is_empty():
    var banner_bytes := final_banner.save_png_to_buffer()
    if _write_raw_file(clean_dir.path_join(ChallengeLoader.BANNER_ENTRY), banner_bytes):
      total_bytes += banner_bytes.size()

  return { "ok": true, "path": clean_dir, "error": "", "bytes": total_bytes }


static func _write_raw_file(path: String, bytes: PackedByteArray) -> bool:
  var f := FileAccess.open(path, FileAccess.WRITE)
  if f == null:
    return false
  f.store_buffer(bytes)
  f.close()
  return true


static func _write_zip_entry(packer: ZIPPacker, entry_name: String, bytes: PackedByteArray) -> void:
  packer.start_file(entry_name)
  packer.write_file(bytes)
  packer.close_file()


static func _format_yaml_duration(sec: float) -> String:
  if is_equal_approx(sec, round(sec)):
    return "%ds" % int(round(sec))
  return "%.3fs" % sec


static func _yaml_quote(s: String) -> String:
  var escaped := s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n")
  return "\"%s\"" % escaped
