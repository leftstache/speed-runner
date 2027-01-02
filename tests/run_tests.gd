extends SceneTree


func _init() -> void:
  call_deferred("_run")


func _run() -> void:
  var total_passed := 0
  var total_failed := 0

  print("=== SpeedRunner Test Suite ===")

  # 1. RuleEvaluator + RuleEngine unit tests
  var r1 := TestRuleEvaluator.run_all()
  total_passed += int(r1["passed"])
  total_failed += int(r1["failed"])
  print("[TestRuleEvaluator] passed=%d failed=%d" % [int(r1["passed"]), int(r1["failed"])])
  for f in r1["failures"]:
    printerr("  FAIL [TestRuleEvaluator]: ", f)

  # 2. ChallengeExporter + ChallengeLoader round-trip tests
  var r2 := TestChallengeExporter.run_all()
  total_passed += int(r2["passed"])
  total_failed += int(r2["failed"])
  print("[TestChallengeExporter] passed=%d failed=%d" % [int(r2["passed"]), int(r2["failed"])])
  for f in r2["failures"]:
    printerr("  FAIL [TestChallengeExporter]: ", f)

  # 3. PlaylistData + ChallengeCollection + RomLibrary tag extraction tests
  var r3 := _run_playlist_and_tag_tests()
  total_passed += int(r3["passed"])
  total_failed += int(r3["failed"])
  print("[PlaylistAndTags] passed=%d failed=%d" % [int(r3["passed"]), int(r3["failed"])])
  for f in r3["failures"]:
    printerr("  FAIL [PlaylistAndTags]: ", f)

  # 4. Localization tests
  var r_loc := _run_localization_tests()
  total_passed += int(r_loc["passed"])
  total_failed += int(r_loc["failed"])
  print("[Localization] passed=%d failed=%d" % [int(r_loc["passed"]), int(r_loc["failed"])])
  for f in r_loc["failures"]:
    printerr("  FAIL [Localization]: ", f)

  # 5. Settings & per-console button remapping tests
  var r_set := _run_settings_and_bindings_tests()
  total_passed += int(r_set["passed"])
  total_failed += int(r_set["failed"])
  print("[SettingsAndBindings] passed=%d failed=%d" % [int(r_set["passed"]), int(r_set["failed"])])
  for f in r_set["failures"]:
    printerr("  FAIL [SettingsAndBindings]: ", f)

  # 6. ROM patcher (IPS/BPS/UPS + ordered multi-patch caching) tests
  var r_patch := _run_rom_patcher_tests()
  total_passed += int(r_patch["passed"])
  total_failed += int(r_patch["failed"])
  print("[RomPatcher] passed=%d failed=%d" % [int(r_patch["passed"]), int(r_patch["failed"])])
  for f in r_patch["failures"]:
    printerr("  FAIL [RomPatcher]: ", f)

  # 7. Verify all main scenes compile & load cleanly
  var r4 := _run_scene_load_tests()
  total_passed += int(r4["passed"])
  total_failed += int(r4["failed"])
  print("[SceneLoad] passed=%d failed=%d" % [int(r4["passed"]), int(r4["failed"])])
  for f in r4["failures"]:
    printerr("  FAIL [SceneLoad]: ", f)

  print("\n=== Summary: %d passed, %d failed ===" % [total_passed, total_failed])
  quit(0 if total_failed == 0 else 1)


func _run_playlist_and_tag_tests() -> Dictionary:
  var state := { "passed": 0, "failures": [] }
  var check := func(label: String, cond: bool) -> void:
    if cond:
      state["passed"] = int(state["passed"]) + 1
    else:
      (state["failures"] as Array).append(label)

  # Dynamic ROM filename tag extraction
  var tags_good := RomLibrary.extract_filename_tags("Super Mario Bros. (W) (PRG0) [hM04][b1][!].nes")
  check.call("tags_goodtools", tags_good.has("(W)") and tags_good.has("(PRG)") and tags_good.has("[h]") and tags_good.has("[b]") and tags_good.has("[!]"))
  var tags_nointro := RomLibrary.extract_filename_tags("Game (USA, Europe) (Rev 1) (Beta 2) (1994) [T+Eng1.0][t1].sfc")
  check.call("tags_nointro", tags_nointro.has("(USA)") and tags_nointro.has("(Europe)") and tags_nointro.has("(Rev)") and tags_nointro.has("(Beta)") and not tags_nointro.has("(1994)") and tags_nointro.has("[T]") and tags_nointro.has("[t]"))

  # Playlist YAML parsing, medals, resolution, and 2x2 composite icon
  var tmp_dir := "/tmp/sr_ci_playlist_%d" % Time.get_ticks_msec()
  DirAccess.make_dir_recursive_absolute(tmp_dir)
  var col_yml := """name: CI Test Pack
playlist:
  - name: All Star Mushrooms
    medals:
      gold: 30s
      silver: 40s
      bronze: 50
    challenges:
      - stage-one
      - stage-two
"""
  var f := FileAccess.open(tmp_dir.path_join("challenge-collection.yml"), FileAccess.WRITE)
  f.store_string(col_yml)
  f.close()

  var col := ChallengeCollection.load_from_directory(tmp_dir)
  check.call("playlist_parsed_count", col.playlists.size() == 1)
  if col.playlists.size() == 1:
    var pl := col.playlists[0]
    check.call("playlist_name", pl.name == "All Star Mushrooms")
    check.call("playlist_medals", is_equal_approx(pl.gold_time_seconds, 30.0) and is_equal_approx(pl.silver_time_seconds, 40.0) and is_equal_approx(pl.bronze_time_seconds, 50.0))
    check.call("playlist_medal_tiers", pl.get_medal_for_time_ms(29999) == "gold" and pl.get_medal_for_time_ms(35000) == "silver" and pl.get_medal_for_time_ms(49000) == "bronze" and pl.get_medal_for_time_ms(51000) == "")
    check.call("playlist_score_key", pl.get_score_key().contains("::playlist::all-star-mushrooms"))

    var c1 := ChallengeData.new()
    c1.id = "stage-one"
    c1.name = "Stage One"
    var img1 := Image.create(16, 16, false, Image.FORMAT_RGBA8)
    img1.fill(Color(1, 0, 0, 1))
    c1.icon_texture = ImageTexture.create_from_image(img1)

    var c2 := ChallengeData.new()
    c2.id = "stage-two"
    c2.name = "Stage Two"
    var img2 := Image.create(16, 16, false, Image.FORMAT_RGBA8)
    img2.fill(Color(0, 1, 0, 1))
    c2.icon_texture = ImageTexture.create_from_image(img2)

    var res := pl.resolve_challenges([c1, c2])
    var rlist: Array[ChallengeData] = res["challenges"]
    check.call("playlist_resolve", rlist.size() == 2 and (res["missing_refs"] as Array).is_empty())
    var comp := PlaylistData.build_composite_icon(rlist, 16)
    check.call("playlist_composite_icon", comp != null and comp.get_width() == 34 and comp.get_height() == 34)

  RomLibrary._remove_dir_recursive(tmp_dir)
  return {
    "passed": int(state["passed"]),
    "failed": (state["failures"] as Array).size(),
    "failures": state["failures"],
  }


func _run_localization_tests() -> Dictionary:
  var state := { "passed": 0, "failures": [] }
  var check := func(label: String, cond: bool) -> void:
    if cond:
      state["passed"] = int(state["passed"]) + 1
    else:
      (state["failures"] as Array).append(label)

  var lm := LocaleManager.new()
  var locales := lm.get_available_locales()
  check.call("locales_discovered", locales.size() >= 2)
  check.call("locale_has_en", lm.has_locale("en"))
  check.call("locale_has_es", lm.has_locale("es"))

  lm.set_locale("en")
  check.call("translate_en_basic", lm.translate("menu.play.title") == "Play")
  check.call("translate_en_args", lm.translate("library.page_label", [2, 5]) == "Page 2 of 5")

  lm.set_locale("es")
  check.call("translate_es_basic", lm.translate("menu.play.title") == "Jugar")
  check.call("translate_es_args", lm.translate("library.page_label", [2, 5]) == "Página 2 de 5")
  check.call("translate_missing_fallback", lm.translate("nonexistent.key") == "nonexistent.key")

  # Verify key parity between en.json and es.json
  var en_dict: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/locales/en.json"))
  var es_dict: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/locales/es.json"))
  var parity_ok := (en_dict is Dictionary) and (es_dict is Dictionary)
  if parity_ok:
    for k in (en_dict as Dictionary).keys():
      if not (es_dict as Dictionary).has(k):
        parity_ok = false
        (state["failures"] as Array).append("es_missing_key:" + str(k))
  check.call("locale_en_es_parity", parity_ok)

  # Verify UserStorage persists locale
  var tmp_path := "/tmp/sr_ci_locale_settings_%d.json" % Time.get_ticks_msec()
  var st := UserStorage.new()
  st.settings_path = tmp_path
  st.load_all()
  check.call("storage_default_locale", st.get_locale() == "en")
  st.set_locale("es")
  var st2 := UserStorage.new()
  st2.settings_path = tmp_path
  st2.load_all()
  check.call("storage_persisted_locale", st2.get_locale() == "es")
  if FileAccess.file_exists(tmp_path):
    DirAccess.remove_absolute(tmp_path)

  # Challenge manifest localization (details.es / message.es / fallback to base & .en)
  var loc_dir := "/tmp/sr_ci_loc_challenge_%d.challenge" % Time.get_ticks_msec()
  DirAccess.make_dir_recursive_absolute(loc_dir)
  var loc_manifest := """name: Mushroom Run
name.es: Carrera del Champiñón
details: Default details
details.en: English details
details.es: Detalles en español
core: fceumm
rom:
  description: test.nes
  sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
rules:
  latch-state:
    - name: HasPowerup
      values:
        - "$0000 == 1"
  lose-state:
    - name: Died
      message: You died!
      message.es: ¡Moriste!
      values:
        - "$000E == 1"
"""
  var lf := FileAccess.open(loc_dir.path_join("manifest.yml"), FileAccess.WRITE)
  lf.store_string(loc_manifest)
  lf.close()

  var ch_en := ChallengeLoader.load_challenge(loc_dir, "en")
  check.call("manifest_loc_en_details", ch_en.details == "English details")
  check.call("manifest_loc_en_message_fallback", ch_en.lose_rules[0]["message"] == "You died!")
  check.call("manifest_loc_latch_preserved", ch_en.latch_rules[0]["name"] == "HasPowerup")

  var ch_es := ChallengeLoader.load_challenge(loc_dir, "es")
  check.call("manifest_loc_es_name", ch_es.name == "Carrera del Champiñón")
  check.call("manifest_loc_es_details", ch_es.details == "Detalles en español")
  check.call("manifest_loc_es_message", ch_es.lose_rules[0]["message"] == "¡Moriste!")

  var ch_fr := ChallengeLoader.load_challenge(loc_dir, "fr")
  check.call("manifest_loc_fr_fallback_base", ch_fr.details == "Default details" and ch_fr.lose_rules[0]["message"] == "You died!")

  RomLibrary._remove_dir_recursive(loc_dir)

  return {
    "passed": int(state["passed"]),
    "failed": (state["failures"] as Array).size(),
    "failures": state["failures"],
  }


func _run_settings_and_bindings_tests() -> Dictionary:
  var state := { "passed": 0, "failures": [] }
  var check := func(label: String, cond: bool) -> void:
    if cond:
      state["passed"] = int(state["passed"]) + 1
    else:
      (state["failures"] as Array).append(label)

  check.call("nes_button_count", InputBindings.get_buttons_for_console("nes").size() == 8)
  check.call("snes_button_count", InputBindings.get_buttons_for_console("snes").size() == 12)
  check.call("gb_button_count", InputBindings.get_buttons_for_console("gb").size() == 8)
  check.call("start_select_unbound_by_default",
    not InputBindings.is_button_bound("nes", "start", {})
    and not InputBindings.is_button_bound("nes", "select", {})
    and not InputBindings.is_button_bound("snes", "start", {})
    and not InputBindings.is_button_bound("snes", "select", {})
    and not InputBindings.is_button_bound("gb", "start", {})
    and not InputBindings.is_button_bound("gb", "select", {})
    and InputBindings.is_button_bound("nes", "a", {})
  )
  check.call("start_bound_when_overridden", InputBindings.is_button_bound("nes", "start", { "start": { "joy": JOY_BUTTON_GUIDE } }))
  check.call("unbound_describe_text", "Unbound" in InputBindings.describe_binding(InputBindings.get_button_def("nes", "start"), {}))

  var tmp_path := "/tmp/sr_ci_bindings_%d.json" % Time.get_ticks_msec()
  var st := UserStorage.new()
  st.settings_path = tmp_path
  st.load_all()
  st.set_console_button_binding("nes", "a", "joy", JOY_BUTTON_Y)
  st.set_console_button_binding("nes", "a", "key", KEY_SPACE)
  st.set_console_button_binding("snes", "l", "joy", JOY_BUTTON_RIGHT_SHOULDER)

  var st2 := UserStorage.new()
  st2.settings_path = tmp_path
  st2.load_all()
  var nes_map := st2.get_console_button_mappings("nes")
  var snes_map := st2.get_console_button_mappings("snes")
  check.call("persist_nes_joy", int(nes_map["a"]["joy"]) == JOY_BUTTON_Y)
  check.call("persist_nes_key", int(nes_map["a"]["key"]) == KEY_SPACE)
  check.call("persist_snes_independent", int(snes_map["l"]["joy"]) == JOY_BUTTON_RIGHT_SHOULDER and st2.get_console_button_mappings("gb").is_empty())

  st2.reset_console_button_mappings("nes")
  check.call("reset_nes_only", st2.get_console_button_mappings("nes").is_empty() and not st2.get_console_button_mappings("snes").is_empty())

  # Recent ROMs tracking: ordering, dedupe, max 10 cap, persistence
  for idx in range(12):
    st2.record_recent_rom("/roms/game_%02d.nes" % idx)
  st2.record_recent_rom("/roms/game_05.nes")
  var st3 := UserStorage.new()
  st3.settings_path = tmp_path
  st3.load_all()
  var recents := st3.get_recent_roms()
  check.call("recent_roms_cap_dedupe_order",
    recents.size() == 10
    and recents[0] == "/roms/game_05.nes"
    and recents[1] == "/roms/game_11.nes"
    and recents[9] == "/roms/game_02.nes"
    and not recents.has("/roms/game_00.nes")
    and not recents.has("/roms/game_01.nes")
  )
  if FileAccess.file_exists(tmp_path):
    DirAccess.remove_absolute(tmp_path)

  # UpdateChecker semver comparisons & current version lookup
  check.call("current_version_non_empty", not UpdateChecker.get_current_version().is_empty())
  check.call("semver_newer_minor", UpdateChecker.is_newer_version("v1.3.0", "1.2.0"))
  check.call("semver_newer_double_digit", UpdateChecker.is_newer_version("1.10.0", "1.2.0"))
  check.call("semver_equal", UpdateChecker.compare_versions("v1.2.0", "1.2.0") == 0 and not UpdateChecker.is_newer_version("v1.2.0", "1.2.0"))
  check.call("semver_older", not UpdateChecker.is_newer_version("1.1.9", "1.2.0"))

  # UpdateChecker AppImage checksum parsing & atomic replacement
  var sample_sums := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  SpeedRunner-v1.3.0-linux-x86_64.tar.gz\nbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb *SpeedRunner-v1.3.0-x86_64.AppImage\n"
  check.call("sha256_parse_asset",
    UpdateChecker.parse_sha256_for_asset(sample_sums, "SpeedRunner-v1.3.0-x86_64.AppImage") == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    and UpdateChecker.parse_sha256_for_asset(sample_sums, "missing.AppImage") == ""
  )
  var upd_dir := "/tmp/sr_ci_selfupd_%d" % Time.get_ticks_msec()
  DirAccess.make_dir_recursive_absolute(upd_dir)
  var target_ai := upd_dir.path_join("SpeedRunner.AppImage")
  var tmp_ai := upd_dir.path_join("SpeedRunner.AppImage.update.tmp")
  var f_old := FileAccess.open(target_ai, FileAccess.WRITE)
  f_old.store_string("old")
  f_old.close()
  var fake_elf := PackedByteArray([0x7F, 0x45, 0x4C, 0x46])
  for _k in range(1024):
    fake_elf.append(0x42)
  var f_new := FileAccess.open(tmp_ai, FileAccess.WRITE)
  f_new.store_buffer(fake_elf)
  f_new.close()
  var expected_hash := UpdateChecker.compute_file_sha256(tmp_ai)
  check.call("appimage_writable_check", UpdateChecker.is_appimage_self_update_supported(target_ai))
  var rep_bad := UpdateChecker.replace_appimage_file(tmp_ai, target_ai, "0000000000000000000000000000000000000000000000000000000000000000")
  check.call("appimage_rejects_bad_sha", not bool(rep_bad["ok"]) and not FileAccess.file_exists(tmp_ai))
  var f_new2 := FileAccess.open(tmp_ai, FileAccess.WRITE)
  f_new2.store_buffer(fake_elf)
  f_new2.close()
  var rep_ok := UpdateChecker.replace_appimage_file(tmp_ai, target_ai, expected_hash)
  check.call("appimage_atomic_replace_ok",
    bool(rep_ok["ok"])
    and not FileAccess.file_exists(tmp_ai)
    and UpdateChecker.compute_file_sha256(target_ai) == expected_hash
  )
  RomLibrary._remove_dir_recursive(upd_dir)

  # CoreDownloader known/unknown core lookup
  check.call("core_normalize_plain", CoreDownloader.normalize_core_id("fceumm") == "fceumm")
  check.call("core_normalize_libretro_so", CoreDownloader.normalize_core_id("snes9x_libretro.so") == "snes9x")
  check.call("core_normalize_libretro_dll", CoreDownloader.normalize_core_id("gambatte_libretro.dll") == "gambatte")
  check.call("core_is_known_true", CoreDownloader.is_known_core("fceumm") and CoreDownloader.is_known_core("snes9x_libretro"))
  check.call("core_is_known_false", not CoreDownloader.is_known_core("totally_unknown_core"))
  check.call("core_info_system", str(CoreDownloader.get_core_info("gambatte").get("system", "")) == "GB / GBC")

  # MiniYamlParser inline lists & ChallengeData enabled-buttons
  var parsed_inline: Variant = MiniYamlParser.parse("enabled-buttons: [a, b, start, left, right, up, down]\nempty: []\n")
  check.call("yaml_inline_list", parsed_inline is Dictionary and (parsed_inline["enabled-buttons"] as Array).size() == 7 and (parsed_inline["empty"] as Array).is_empty())

  var ch_dir := "/tmp/sr_ci_enabled_btns_%d.challenge" % Time.get_ticks_msec()
  DirAccess.make_dir_recursive_absolute(ch_dir)
  var f_def := FileAccess.open(ch_dir.path_join("manifest.yml"), FileAccess.WRITE)
  f_def.store_string("name: Default Buttons\ncore: fceumm\nrom:\n  sha256: deadbeef\n")
  f_def.close()
  var ch_def := ChallengeLoader.load_challenge(ch_dir)
  var def_mask := ch_def.get_enabled_button_mask()
  check.call("enabled_btns_default_blocks_start_select",
    not ch_def.is_button_enabled("start")
    and not ch_def.is_button_enabled("select")
    and ch_def.is_button_enabled("a")
    and (def_mask & (1 << LibretroHost.BUTTON_START)) == 0
    and (def_mask & (1 << LibretroHost.BUTTON_SELECT)) == 0
    and (def_mask & (1 << LibretroHost.BUTTON_A)) != 0
  )

  var f_custom := FileAccess.open(ch_dir.path_join("manifest.yml"), FileAccess.WRITE)
  f_custom.store_string("name: Custom Buttons\ncore: fceumm\nenabled-buttons: [a, start, left, right]\nrom:\n  sha256: deadbeef\n")
  f_custom.close()
  var ch_custom := ChallengeLoader.load_challenge(ch_dir)
  var custom_mask := ch_custom.get_enabled_button_mask()
  check.call("enabled_btns_custom_allows_start_blocks_b",
    ch_custom.is_button_enabled("start")
    and ch_custom.is_button_enabled("a")
    and not ch_custom.is_button_enabled("b")
    and not ch_custom.is_button_enabled("select")
    and (custom_mask & (1 << LibretroHost.BUTTON_START)) != 0
    and (custom_mask & (1 << LibretroHost.BUTTON_B)) == 0
  )
  var unbound_def := InputBindings.get_unbound_buttons("nes", ch_def.get_effective_enabled_buttons(), {})
  var unbound_custom := InputBindings.get_unbound_buttons("nes", ch_custom.get_effective_enabled_buttons(), {})
  var unbound_after_bind := InputBindings.get_unbound_buttons("nes", ch_custom.get_effective_enabled_buttons(), { "start": { "joy": JOY_BUTTON_LEFT_SHOULDER } })
  check.call("unbound_buttons_detection",
    unbound_def.is_empty()
    and unbound_custom.size() == 1
    and str(unbound_custom[0]["key"]) == "start"
    and unbound_after_bind.is_empty()
  )
  DirAccess.remove_absolute(ch_dir.path_join("manifest.yml"))
  DirAccess.remove_absolute(ch_dir)

  return {
    "passed": int(state["passed"]),
    "failed": (state["failures"] as Array).size(),
    "failures": state["failures"],
  }


func _encode_vlq(val: int) -> PackedByteArray:
  var out := PackedByteArray()
  var v := val
  while true:
    var x := v & 0x7F
    v >>= 7
    if v == 0:
      out.append(0x80 | x)
      break
    out.append(x)
    v -= 1
  return out


func _append_u32_le(buf: PackedByteArray, val: int) -> void:
  buf.append(val & 0xFF)
  buf.append((val >> 8) & 0xFF)
  buf.append((val >> 16) & 0xFF)
  buf.append((val >> 24) & 0xFF)


func _make_ips_patch(offset: int, payload: PackedByteArray, rle_offset: int = -1, rle_len: int = 0, rle_val: int = 0) -> PackedByteArray:
  var p := "PATCH".to_ascii_buffer()
  p.append((offset >> 16) & 0xFF)
  p.append((offset >> 8) & 0xFF)
  p.append(offset & 0xFF)
  p.append((payload.size() >> 8) & 0xFF)
  p.append(payload.size() & 0xFF)
  p.append_array(payload)
  if rle_offset >= 0 and rle_len > 0:
    p.append((rle_offset >> 16) & 0xFF)
    p.append((rle_offset >> 8) & 0xFF)
    p.append(rle_offset & 0xFF)
    p.append(0)
    p.append(0)
    p.append((rle_len >> 8) & 0xFF)
    p.append(rle_len & 0xFF)
    p.append(rle_val & 0xFF)
  p.append_array("EOF".to_ascii_buffer())
  return p


func _run_rom_patcher_tests() -> Dictionary:
  var state := { "passed": 0, "failures": [] }
  var check := func(label: String, cond: bool) -> void:
    if cond:
      state["passed"] = int(state["passed"]) + 1
    else:
      (state["failures"] as Array).append(label)

  # 1. IPS patch + RLE record
  var src := "ABCDEFGH".to_ascii_buffer()
  var ips := _make_ips_patch(1, "XY".to_ascii_buffer(), 6, 4, 0x5A)
  var ips_res := RomPatcher.apply_patch_bytes(src, ips, "test.ips")
  check.call("ips_ok", bool(ips_res["ok"]) and (ips_res["data"] as PackedByteArray).get_string_from_ascii() == "AXYDEFZZZZ")

  # 2. BPS patch (SourceRead + TargetRead + CRC32 validation)
  var bps_src := "HELLO WORLD".to_ascii_buffer()
  var bps_tgt := "HELLO SPEED".to_ascii_buffer()
  var bps := "BPS1".to_ascii_buffer()
  bps.append_array(_encode_vlq(bps_src.size()))
  bps.append_array(_encode_vlq(bps_tgt.size()))
  bps.append_array(_encode_vlq(0)) # metadata size
  # Action 0 (SourceRead) length 6 -> ((6 - 1) << 2) | 0
  bps.append_array(_encode_vlq((5 << 2) | 0))
  # Action 1 (TargetRead) length 5 -> ((5 - 1) << 2) | 1 + "SPEED"
  bps.append_array(_encode_vlq((4 << 2) | 1))
  bps.append_array("SPEED".to_ascii_buffer())
  _append_u32_le(bps, RomPatcher.compute_crc32(bps_src))
  _append_u32_le(bps, RomPatcher.compute_crc32(bps_tgt))
  _append_u32_le(bps, RomPatcher.compute_crc32(bps))
  var bps_res := RomPatcher.apply_patch_bytes(bps_src, bps, "test.bps")
  check.call("bps_ok", bool(bps_res["ok"]) and (bps_res["data"] as PackedByteArray).get_string_from_ascii() == "HELLO SPEED")
  var bps_bad := RomPatcher.apply_patch_bytes("WRONG INPUT".to_ascii_buffer(), bps, "test.bps")
  check.call("bps_rejects_wrong_source", not bool(bps_bad["ok"]))

  # 3. UPS patch (XOR + CRC32 validation)
  var ups_src := "AAAA".to_ascii_buffer()
  var ups_tgt := "ABCA".to_ascii_buffer()
  var ups := "UPS1".to_ascii_buffer()
  ups.append_array(_encode_vlq(ups_src.size()))
  ups.append_array(_encode_vlq(ups_tgt.size()))
  ups.append_array(_encode_vlq(1)) # skip 1 byte ('A')
  ups.append(0x41 ^ 0x42)
  ups.append(0x41 ^ 0x43)
  ups.append(0x00) # terminator
  _append_u32_le(ups, RomPatcher.compute_crc32(ups_src))
  _append_u32_le(ups, RomPatcher.compute_crc32(ups_tgt))
  _append_u32_le(ups, RomPatcher.compute_crc32(ups))
  var ups_res := RomPatcher.apply_patch_bytes(ups_src, ups, "test.ups")
  check.call("ups_ok", bool(ups_res["ok"]) and (ups_res["data"] as PackedByteArray).get_string_from_ascii() == "ABCA")

  # 4. End-to-end challenge manifest rom-patch ordering + patch-cache hit & invalidation (dir + zip)
  var stamp := Time.get_ticks_msec()
  var root_tmp := "/tmp/sr_ci_patch_%d" % stamp
  var ch_dir := root_tmp.path_join("multi.challenge")
  var cache_dir := root_tmp.path_join("patch-cache")
  var rom_file := root_tmp.path_join("base.nes")
  DirAccess.make_dir_recursive_absolute(ch_dir.path_join("patches"))
  var rf := FileAccess.open(rom_file, FileAccess.WRITE)
  rf.store_buffer("01234567".to_ascii_buffer())
  rf.close()

  var p1 := _make_ips_patch(0, "AAAA".to_ascii_buffer())
  var p2 := _make_ips_patch(2, "BB".to_ascii_buffer())
  var fp1 := FileAccess.open(ch_dir.path_join("patches/p1.ips"), FileAccess.WRITE)
  fp1.store_buffer(p1)
  fp1.close()
  var fp2 := FileAccess.open(ch_dir.path_join("patches/p2.ips"), FileAccess.WRITE)
  fp2.store_buffer(p2)
  fp2.close()
  var mf := FileAccess.open(ch_dir.path_join("manifest.yml"), FileAccess.WRITE)
  mf.store_string("name: Patched\ncore: fceumm\nrom:\n  sha256: deadbeef\nrom-patch:\n  - patches/p1.ips\n  - patches/p2.ips\n")
  mf.close()

  var ch := ChallengeLoader.load_challenge(ch_dir)
  check.call("manifest_rom_patch_parsed", ch.rom_patches.size() == 2 and ch.rom_patches[0] == "patches/p1.ips" and ch.rom_patches[1] == "patches/p2.ips")

  var mat1 := RomPatcher.materialize_patched_rom(rom_file, ch, cache_dir)
  check.call("materialize_order_1_then_2",
    bool(mat1["ok"])
    and not bool(mat1["cached"])
    and str(mat1["path"]).ends_with(".nes")
    and FileAccess.get_file_as_bytes(str(mat1["path"])).get_string_from_ascii() == "AABB4567"
  )
  var mat1_hit := RomPatcher.materialize_patched_rom(rom_file, ch, cache_dir)
  check.call("materialize_cache_hit", bool(mat1_hit["ok"]) and bool(mat1_hit["cached"]) and str(mat1_hit["path"]) == str(mat1["path"]))

  # Reverse order -> p2 then p1 overwrites bytes 0..3 with AAAA, producing a different cache entry
  var mf_rev := FileAccess.open(ch_dir.path_join("manifest.yml"), FileAccess.WRITE)
  mf_rev.store_string("name: Patched\ncore: fceumm\nrom:\n  sha256: deadbeef\nrom-patch: [patches/p2.ips, patches/p1.ips]\n")
  mf_rev.close()
  var ch_rev := ChallengeLoader.load_challenge(ch_dir)
  var mat_rev := RomPatcher.materialize_patched_rom(rom_file, ch_rev, cache_dir)
  check.call("materialize_order_2_then_1",
    bool(mat_rev["ok"])
    and not bool(mat_rev["cached"])
    and str(mat_rev["path"]) != str(mat1["path"])
    and FileAccess.get_file_as_bytes(str(mat_rev["path"])).get_string_from_ascii() == "AAAA4567"
  )

  # Also test .challenge zip archive
  var ch_zip := root_tmp.path_join("zipped.challenge")
  var zp := ZIPPacker.new()
  zp.open(ch_zip)
  zp.start_file("manifest.yml")
  zp.write_file("name: Zipped\ncore: fceumm\nrom:\n  sha256: deadbeef\nrom-patch: [p1.ips, p2.ips]\n".to_utf8_buffer())
  zp.close_file()
  zp.start_file("p1.ips")
  zp.write_file(p1)
  zp.close_file()
  zp.start_file("p2.ips")
  zp.write_file(p2)
  zp.close_file()
  zp.close()

  var ch_z := ChallengeLoader.load_challenge(ch_zip)
  var mat_z := RomPatcher.materialize_patched_rom(rom_file, ch_z, cache_dir)
  check.call("materialize_from_zip_challenge",
    bool(mat_z["ok"])
    and FileAccess.get_file_as_bytes(str(mat_z["path"])).get_string_from_ascii() == "AABB4567"
  )

  # 5. initial-ram manifest parsing (map, list, multi-byte) & apply_initial_ram + LibretroHost.write_ram_u8
  var mf_ram := FileAccess.open(ch_dir.path_join("manifest.yml"), FileAccess.WRITE)
  mf_ram.store_string("name: RamMap\ncore: fceumm\nrom:\n  sha256: deadbeef\ninitial-ram:\n  $0756: 2\n  0x075A: $05\n  $0010: [0x11, 0x22]\n")
  mf_ram.close()
  var ch_ram_map := ChallengeLoader.load_challenge(ch_dir)
  var fake_ram: Dictionary = {}
  var writer := func(addr: int, val: int) -> bool:
    fake_ram[addr] = val
    return true
  var written_map := ch_ram_map.apply_initial_ram(writer)
  check.call("initial_ram_map_and_multibyte",
    written_map == 4
    and int(fake_ram.get(0x0756, -1)) == 2
    and int(fake_ram.get(0x075A, -1)) == 5
    and int(fake_ram.get(0x0010, -1)) == 0x11
    and int(fake_ram.get(0x0011, -1)) == 0x22
  )

  var mf_ram_list := FileAccess.open(ch_dir.path_join("manifest.yml"), FileAccess.WRITE)
  mf_ram_list.store_string("name: RamList\ncore: snes9x\nrom:\n  sha256: deadbeef\ninitial-ram:\n  - address: $7E0019\n    value: 3\n  - address: $7E0020\n    values: [1, 2]\n")
  mf_ram_list.close()
  var ch_ram_list := ChallengeLoader.load_challenge(ch_dir)
  fake_ram.clear()
  var written_list := ch_ram_list.apply_initial_ram(writer)
  check.call("initial_ram_list_syntax",
    written_list == 3
    and int(fake_ram.get(0x7E0019, -1)) == 3
    and int(fake_ram.get(0x7E0020, -1)) == 1
    and int(fake_ram.get(0x7E0021, -1)) == 2
  )

  var probe_host := LibretroHost.new()
  check.call("libretro_host_has_write_ram_u8", probe_host.has_method("write_ram_u8") and not probe_host.write_ram_u8(0, 1))
  probe_host.free()

  RomLibrary._remove_dir_recursive(root_tmp)
  return {
    "passed": int(state["passed"]),
    "failed": (state["failures"] as Array).size(),
    "failures": state["failures"],
  }


func _run_scene_load_tests() -> Dictionary:
  var state := { "passed": 0, "failures": [] }
  var scenes := [
    "res://scenes/main_menu.tscn",
    "res://scenes/challenge_browser.tscn",
    "res://scenes/library_manager.tscn",
    "res://scenes/settings_screen.tscn",
    "res://scenes/emulator_player.tscn",
  ]
  for path in scenes:
    var res := load(path)
    if res is PackedScene:
      state["passed"] = int(state["passed"]) + 1
    else:
      (state["failures"] as Array).append("load:" + path)
  return {
    "passed": int(state["passed"]),
    "failed": (state["failures"] as Array).size(),
    "failures": state["failures"],
  }
