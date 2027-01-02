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

  # 6. Verify all main scenes compile & load cleanly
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
  if FileAccess.file_exists(tmp_path):
    DirAccess.remove_absolute(tmp_path)

  # UpdateChecker semver comparisons & current version lookup
  check.call("current_version_non_empty", not UpdateChecker.get_current_version().is_empty())
  check.call("semver_newer_minor", UpdateChecker.is_newer_version("v1.3.0", "1.2.0"))
  check.call("semver_newer_double_digit", UpdateChecker.is_newer_version("1.10.0", "1.2.0"))
  check.call("semver_equal", UpdateChecker.compare_versions("v1.2.0", "1.2.0") == 0 and not UpdateChecker.is_newer_version("v1.2.0", "1.2.0"))
  check.call("semver_older", not UpdateChecker.is_newer_version("1.1.9", "1.2.0"))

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
