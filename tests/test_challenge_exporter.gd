class_name TestChallengeExporter
extends RefCounted


static func run_all() -> Dictionary:
  var state := { "passed": 0, "failures": [] }
  var check := func(label: String, condition: bool) -> void:
    if condition:
      state["passed"] = int(state["passed"]) + 1
    else:
      (state["failures"] as Array).append(label)

  check.call("slugify_basic", ChallengeExporter.slugify("World 1-1: Grab the Mushroom!") == "world-1-1-grab-the-mushroom")
  check.call("slugify_empty_fallback", ChallengeExporter.slugify("   !!!") == "custom-challenge")

  var ch := ChallengeData.new()
  ch.name = "Super Mario Land: First Superball"
  ch.details = "Line one of details.\nLine two with: colon!"
  ch.core = "gambatte"
  ch.rom_description = "Super Mario Land (World) (Rev 1).gb"
  ch.rom_sha256 = "49fbd2f61f953d5ef28cab73e357e524c3009ad19fcf30f6a9ee0ae273be41dc"
  ch.time_limit_seconds = 12.5
  ch.win_rules = [
    { "name": "Got powerup", "delay": 40, "values": ["$FF99 == 0x01", "$FF99 == 0x02"] },
  ]
  ch.lose_rules = [
    { "name": "Died", "message": "Ouch!", "delay": 60, "effect": "rewind", "rewind_seconds": 3.0, "values": ["$C0A4 == 0x01"] },
  ]
  ch.starting_state = PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])

  var sample_img := Image.create(160, 144, false, Image.FORMAT_RGBA8)
  sample_img.fill(Color(0.2, 0.7, 0.4, 1.0))
  var icon := ChallengeExporter.capture_icon_from_image(sample_img)
  var banner := ChallengeExporter.capture_banner_from_image(sample_img)
  check.call("icon_dimensions", icon != null and icon.get_width() == 256 and icon.get_height() == 256)
  check.call("banner_dimensions", banner != null and banner.get_width() == 640 and banner.get_height() == 240)

  var out_path := "/tmp/test_roundtrip_export.challenge"
  var res := ChallengeExporter.export_challenge(ch, out_path, icon, banner)
  check.call("export_ok", bool(res["ok"]) and int(res["bytes"]) > 0)

  var reloaded := ChallengeLoader.load_challenge(out_path)
  check.call("reload_valid", reloaded.is_valid())
  check.call("reload_name", reloaded.name == ch.name)
  check.call("reload_details", reloaded.details == ch.details)
  check.call("reload_core", reloaded.core == ch.core)
  check.call("reload_rom_desc", reloaded.rom_description == ch.rom_description)
  check.call("reload_rom_sha", reloaded.rom_sha256 == ch.rom_sha256)
  check.call("reload_time_limit", is_equal_approx(reloaded.time_limit_seconds, 12.5))
  check.call("reload_state_exact", reloaded.starting_state == ch.starting_state)
  check.call("reload_has_icon", reloaded.icon_texture != null)
  check.call("reload_has_banner", reloaded.banner_texture != null)
  check.call("reload_win_rules", reloaded.win_rules.size() == 1 and int(reloaded.win_rules[0].get("delay", 0)) == 40)
  check.call("reload_lose_rules", reloaded.lose_rules.size() == 1 and reloaded.lose_rules[0].get("message", "") == "Ouch!" and int(reloaded.lose_rules[0].get("delay", 0)) == 60)
  check.call("reload_lose_rewind_effect", str(reloaded.lose_rules[0].get("effect", "")) == "rewind" and is_equal_approx(float(reloaded.lose_rules[0].get("rewind_seconds", 0.0)), 3.0))

  # Invalid rule blocks export cleanly
  var bad := ChallengeData.new()
  bad.name = "Bad"
  bad.core = "fceumm"
  bad.rom_sha256 = "abc"
  bad.starting_state = PackedByteArray([1])
  bad.win_rules = [{ "name": "Broken", "delay": 0, "values": ["$ + == 1"] }]
  var bad_res := ChallengeExporter.export_challenge(bad, out_path)
  check.call("invalid_rule_blocks_export", not bool(bad_res["ok"]))

  if FileAccess.file_exists(out_path):
    DirAccess.remove_absolute(out_path)

  # Unpacked .challenge directory loading & precedence over same-name zip archives
  var test_root := "/tmp/test_dir_challenge_precedence"
  var ch_dir := test_root.path_join("demo-run.challenge")
  DirAccess.make_dir_recursive_absolute(ch_dir)

  var dir_ch := ChallengeData.new()
  dir_ch.name = "Demo From Directory"
  dir_ch.core = "fceumm"
  dir_ch.rom_description = "Test.nes"
  dir_ch.rom_sha256 = "0011223344"
  dir_ch.gold_time_seconds = 5.0
  dir_ch.win_rules = [{ "name": "Win", "delay": 0, "values": ["$0756 == 0x01"] }]
  var dir_manifest := FileAccess.open(ch_dir.path_join("manifest.yml"), FileAccess.WRITE)
  dir_manifest.store_string(ChallengeExporter.build_manifest_yaml(dir_ch))
  dir_manifest.close()
  var dir_state := FileAccess.open(ch_dir.path_join("starting-state.state"), FileAccess.WRITE)
  dir_state.store_buffer(PackedByteArray([9, 8, 7, 6]))
  dir_state.close()
  icon.save_png(ch_dir.path_join("icon.png"))
  banner.save_png(ch_dir.path_join("banner.png"))

  # Also put competing zip files with the same challenge name ("demo-run.zip" and "demo-run.challenge.zip")
  var zip_ch := ChallengeData.new()
  zip_ch.name = "Demo From Zip"
  zip_ch.core = "fceumm"
  zip_ch.rom_description = "Test.nes"
  zip_ch.rom_sha256 = "0011223344"
  zip_ch.starting_state = PackedByteArray([1, 1, 1, 1])
  zip_ch.win_rules = [{ "name": "Win", "delay": 0, "values": ["$0756 == 0x01"] }]
  ChallengeExporter.export_challenge(zip_ch, test_root.path_join("demo-run.zip"), icon, banner)
  ChallengeExporter.export_challenge(zip_ch, test_root.path_join("demo-run.challenge.zip"), icon, banner)

  # Direct load of .challenge directory
  var loaded_dir := ChallengeLoader.load_challenge(ch_dir)
  check.call("dir_challenge_valid", loaded_dir.is_valid())
  check.call("dir_challenge_id", loaded_dir.id == "demo-run")
  check.call("dir_challenge_name", loaded_dir.name == "Demo From Directory")
  check.call("dir_challenge_state", loaded_dir.starting_state == PackedByteArray([9, 8, 7, 6]))
  check.call("dir_challenge_art", loaded_dir.icon_texture != null and loaded_dir.banner_texture != null)
  check.call("dir_challenge_medals", is_equal_approx(loaded_dir.gold_time_seconds, 5.0))

  # load_all_in_directory deduplicates and prefers directory over zip files with same name
  var all_loaded := ChallengeLoader.load_all_in_directory(test_root)
  check.call("dir_precedence_dedup_count", all_loaded.size() == 1)
  check.call("dir_precedence_picks_directory", all_loaded.size() == 1 and all_loaded[0].name == "Demo From Directory" and all_loaded[0].file_path == ch_dir)

  # Cleanup temp directory
  for fn in ["manifest.yml", "starting-state.state", "icon.png", "banner.png"]:
    var fp := ch_dir.path_join(fn)
    if FileAccess.file_exists(fp):
      DirAccess.remove_absolute(fp)
  DirAccess.remove_absolute(ch_dir)
  for zf in ["demo-run.zip", "demo-run.challenge.zip"]:
    var zp := test_root.path_join(zf)
    if FileAccess.file_exists(zp):
      DirAccess.remove_absolute(zp)
  DirAccess.remove_absolute(test_root)

  # Direct export_challenge_directory ("Save" folder mode) round-trip
  var save_dir := "/tmp/test_save_folder_export.challenge"
  var dir_exp_res := ChallengeExporter.export_challenge_directory(ch, save_dir, icon, banner)
  check.call("save_folder_export_ok", bool(dir_exp_res["ok"]) and DirAccess.dir_exists_absolute(save_dir))
  var reloaded_folder := ChallengeLoader.load_challenge(save_dir)
  check.call("save_folder_reload_valid", reloaded_folder.is_valid() and reloaded_folder.name == ch.name)
  check.call("save_folder_reload_state", reloaded_folder.starting_state == ch.starting_state)
  check.call("save_folder_reload_art", reloaded_folder.icon_texture != null and reloaded_folder.banner_texture != null)
  for fn in ["manifest.yml", "starting-state.state", "icon.png", "banner.png"]:
    var fp := save_dir.path_join(fn)
    if FileAccess.file_exists(fp):
      DirAccess.remove_absolute(fp)
  if DirAccess.dir_exists_absolute(save_dir):
    DirAccess.remove_absolute(save_dir)

  return {
    "passed": int(state["passed"]),
    "failed": (state["failures"] as Array).size(),
    "failures": state["failures"],
  }
