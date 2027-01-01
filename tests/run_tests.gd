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

  # 4. Verify all main scenes compile & load cleanly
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


func _run_scene_load_tests() -> Dictionary:
  var state := { "passed": 0, "failures": [] }
  var scenes := [
    "res://scenes/main_menu.tscn",
    "res://scenes/challenge_browser.tscn",
    "res://scenes/library_manager.tscn",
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
