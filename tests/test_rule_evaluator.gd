class_name TestRuleEvaluator
extends RefCounted


static func run_all() -> Dictionary:
  var state := { "passed": 0, "failures": [] }

  var check := func(label: String, condition: bool) -> void:
    if condition:
      state["passed"] = int(state["passed"]) + 1
    else:
      (state["failures"] as Array).append(label)

  var ram := {
    0x0756: 0,
    0x006D: 1,
    0x0086: 245, # (1 * 256) + 245 = 501
    0x000E: 0x08,
  }
  var reader := func(addr: int) -> int:
    return int(ram.get(addr, 0))

  # Arithmetic & precedence
  var c1 := RuleEvaluator.compile("2 + 3 * 4 == 14")
  check.call("mul_precedence", c1["ok"] and RuleEvaluator.evaluate_bool(c1["ast"], reader))

  var c2 := RuleEvaluator.compile("(2 + 3) * 4 == 20")
  check.call("parens_precedence", c2["ok"] and RuleEvaluator.evaluate_bool(c2["ast"], reader))

  var c3 := RuleEvaluator.compile("17 % 5 == 2")
  check.call("modulo_op", c3["ok"] and RuleEvaluator.evaluate_bool(c3["ast"], reader))

  var c4 := RuleEvaluator.compile("21 / 4 == 5")
  check.call("div_op", c4["ok"] and RuleEvaluator.evaluate_bool(c4["ast"], reader))

  var c5 := RuleEvaluator.compile("-5 + 10 == 5")
  check.call("unary_minus", c5["ok"] and RuleEvaluator.evaluate_bool(c5["ast"], reader))

  var c6 := RuleEvaluator.compile("10 / 0 == 0")
  check.call("div_by_zero_safe", c6["ok"] and RuleEvaluator.evaluate_bool(c6["ast"], reader))

  # Bitwise operations (&, |, ^, ~, <<, >>) and intuitive precedence vs comparisons
  ram[0x00F8] = 0x25 # binary 0010_0101
  var cb1 := RuleEvaluator.compile("$00F8 & 0x04 != 0")
  check.call("bitwise_and_bitflag_set", cb1["ok"] and RuleEvaluator.evaluate_bool(cb1["ast"], reader))

  var cb2 := RuleEvaluator.compile("$00F8 & 0x02 == 0")
  check.call("bitwise_and_bitflag_clear", cb2["ok"] and RuleEvaluator.evaluate_bool(cb2["ast"], reader))

  var cb3 := RuleEvaluator.compile("($006D << 8) | $0086 == 501")
  check.call("bitwise_shift_and_or_16bit", cb3["ok"] and RuleEvaluator.evaluate_bool(cb3["ast"], reader))

  var cb4 := RuleEvaluator.compile("($00F8 >> 2) & 0x01 == 1")
  check.call("bitwise_right_shift", cb4["ok"] and RuleEvaluator.evaluate_bool(cb4["ast"], reader))

  var cb5 := RuleEvaluator.compile("(0x0F ^ 0x05) == 0x0A")
  check.call("bitwise_xor", cb5["ok"] and RuleEvaluator.evaluate_bool(cb5["ast"], reader))

  var cb6 := RuleEvaluator.compile("(~0x0F & 0xFF) == 0xF0")
  check.call("bitwise_not_masked", cb6["ok"] and RuleEvaluator.evaluate_bool(cb6["ast"], reader))

  var cb7 := RuleEvaluator.compile("1 << -2 == 0")
  check.call("negative_shift_safe", cb7["ok"] and RuleEvaluator.evaluate_bool(cb7["ast"], reader))

  # Memory expressions from README / mario1-test.challenge
  var c_oob := RuleEvaluator.compile("($006D * 256) + $0086 > 500")
  check.call("mario_oob_501_true", c_oob["ok"] and RuleEvaluator.evaluate_bool(c_oob["ast"], reader))

  ram[0x0086] = 244 # (1 * 256) + 244 = 500
  check.call("mario_oob_500_false", not RuleEvaluator.evaluate_bool(c_oob["ast"], reader))

  # Invalid syntax caught cleanly
  var c_bad := RuleEvaluator.compile("$ + == 5")
  check.call("invalid_syntax_rejected", not c_bad["ok"])

  # Full RuleEngine semantics: win-state top-level AND, values OR; lose-state top-level OR
  var ch := ChallengeData.new()
  ch.time_limit_seconds = 15.0
  ch.win_rules = [
    { "name": "Has powerup", "values": ["$0756 == 0x01", "$0756 == 0x02"] },
    { "name": "Past X 100", "values": ["($006D * 256) + $0086 >= 100"] },
  ]
  ch.lose_rules = [
    { "name": "Died", "message": "You died!", "values": ["$000E == 0x0B", "$000E == 0x06"] },
    { "name": "Too far", "message": "Out of bounds!", "values": ["($006D * 256) + $0086 > 500"] },
  ]

  var engine := RuleEngine.new(ch)
  check.call("engine_compiles_cleanly", not engine.has_errors())

  # Small Mario at X=500 -> still playing
  check.call("playing_initially", engine.evaluate(reader, 2.0)["status"] == RuleEngine.STATUS_PLAYING)

  # Super Mario ($0756 == 0x01) at X=50 (only 1 of 2 AND'd win rules met) -> still playing
  ram[0x0756] = 0x01
  ram[0x006D] = 0
  ram[0x0086] = 50
  check.call("win_requires_all_top_level_rules_AND", engine.evaluate(reader, 3.0)["status"] == RuleEngine.STATUS_PLAYING)

  # Super Mario at X=120 -> both win rules met -> WIN
  ram[0x0086] = 120
  check.call("win_with_value_1", engine.evaluate(reader, 4.0)["status"] == RuleEngine.STATUS_WIN)

  # Fire Mario ($0756 == 0x02) satisfies OR'd second value -> WIN
  ram[0x0756] = 0x02
  check.call("win_with_value_2_OR", engine.evaluate(reader, 4.0)["status"] == RuleEngine.STATUS_WIN)

  # Reset to small Mario, trigger Died lose rule
  ram[0x0756] = 0x00
  ram[0x000E] = 0x0B
  var lose_died := engine.evaluate(reader, 5.0)
  check.call("lose_died_status", lose_died["status"] == RuleEngine.STATUS_LOSE)
  check.call("lose_died_message", lose_died["message"] == "You died!")

  # Trigger Out of bounds lose rule
  ram[0x000E] = 0x08
  ram[0x006D] = 2
  ram[0x0086] = 10
  var lose_oob := engine.evaluate(reader, 6.0)
  check.call("lose_oob_status", lose_oob["status"] == RuleEngine.STATUS_LOSE)
  check.call("lose_oob_message", lose_oob["message"] == "Out of bounds!")

  # Trigger time limit
  ram[0x006D] = 0
  ram[0x0086] = 80
  var lose_time := engine.evaluate(reader, 15.0)
  check.call("lose_time_status", lose_time["status"] == RuleEngine.STATUS_LOSE)
  check.call("lose_time_message", lose_time["message"] == "Time's up!")

  # Delayed win: locks trigger time and fires after N frames without time-limit stealing win
  var ch_delay := ChallengeData.new()
  ch_delay.time_limit_seconds = 10.0
  ch_delay.win_rules = [
    { "name": "Has powerup", "delay": 3, "values": ["$0756 == 0x01"] },
  ]
  ch_delay.lose_rules = [
    { "name": "Died", "message": "You died!", "delay": 2, "values": ["$000E == 0x0B"] },
  ]
  var eng_d := RuleEngine.new(ch_delay)
  ram[0x0756] = 0x01
  ram[0x000E] = 0x08
  var d0 := eng_d.evaluate(reader, 9.90)
  check.call("delay_win_pending_frame_0", d0["status"] == RuleEngine.STATUS_PLAYING and eng_d.is_pending())
  check.call("delay_win_locks_time", is_equal_approx(eng_d.get_locked_elapsed_sec(), 9.90))
  # Even if elapsed time crosses time-limit (10.1s) during the victory animation, win stays locked
  var d1 := eng_d.evaluate(reader, 9.95)
  var d2 := eng_d.evaluate(reader, 10.05)
  check.call("delay_win_still_pending_frame_2", d1["status"] == RuleEngine.STATUS_PLAYING and d2["status"] == RuleEngine.STATUS_PLAYING)
  var d3 := eng_d.evaluate(reader, 10.10)
  check.call("delay_win_fires_on_frame_3", d3["status"] == RuleEngine.STATUS_WIN)
  check.call("delay_win_preserves_trigger_time", is_equal_approx(float(d3["elapsed_sec"]), 9.90))
  check.call("delay_win_clears_pending", not eng_d.is_pending())

  # Delayed lose + reset() clears pending
  ram[0x0756] = 0x00
  ram[0x000E] = 0x0B
  var l0 := eng_d.evaluate(reader, 3.0)
  check.call("delay_lose_pending_frame_0", l0["status"] == RuleEngine.STATUS_PLAYING and eng_d.is_pending())
  eng_d.reset()
  check.call("delay_reset_clears_pending", not eng_d.is_pending())
  eng_d.evaluate(reader, 4.0)
  eng_d.evaluate(reader, 4.02)
  var l2 := eng_d.evaluate(reader, 4.04)
  check.call("delay_lose_fires_after_2_frames", l2["status"] == RuleEngine.STATUS_LOSE and l2["message"] == "You died!")
  check.call("delay_lose_preserves_trigger_time", is_equal_approx(float(l2["elapsed_sec"]), 4.0))

  # Rewind lose-rule effect (with optional delay)
  var ch_rw := ChallengeData.new()
  ch_rw.lose_rules = [
    { "name": "Hit", "message": "Rewinding!", "delay": 2, "effect": "rewind", "rewind_seconds": 3.5, "values": ["$000E == 0x0B"] },
  ]
  check.call("max_rewind_seconds", is_equal_approx(ch_rw.get_max_rewind_seconds(), 3.5))
  var eng_rw := RuleEngine.new(ch_rw)
  ram[0x000E] = 0x0B
  var rw0 := eng_rw.evaluate(reader, 6.0)
  check.call("rewind_delay_pending", rw0["status"] == RuleEngine.STATUS_PLAYING and eng_rw.get_pending_status() == RuleEngine.STATUS_REWIND)
  eng_rw.evaluate(reader, 6.02)
  var rw2 := eng_rw.evaluate(reader, 6.04)
  check.call("rewind_fires_status", rw2["status"] == RuleEngine.STATUS_REWIND)
  check.call("rewind_seconds_preserved", is_equal_approx(float(rw2["rewind_seconds"]), 3.5))
  check.call("rewind_message_preserved", rw2["message"] == "Rewinding!")

  # Latch references ($"name here") and chaining with latch-state + cheer-state
  var cl1 := RuleEvaluator.compile('$"Has powerup" & $"Got one-up" == 1')
  check.call("latch_expr_compiles", cl1["ok"])
  check.call("latch_expr_0_0_false", not RuleEvaluator.evaluate_bool(cl1["ast"], reader, { "Has powerup": 0, "Got one-up": 0 }))
  check.call("latch_expr_1_0_false", not RuleEvaluator.evaluate_bool(cl1["ast"], reader, { "Has powerup": 1, "Got one-up": 0 }))
  check.call("latch_expr_1_1_true", RuleEvaluator.evaluate_bool(cl1["ast"], reader, { "Has powerup": 1, "Got one-up": 1 }))

  var cl_bad := RuleEvaluator.compile('$"Unterminated')
  check.call("latch_unterminated_rejected", not cl_bad["ok"])

  # Full YAML parse + RuleEngine integration for latch-state & cheer-state
  var manifest_yml := """
name: "Chain Test"
core: fceumm
rom:
  description: "Test.nes"
  sha256: "abc123"
rules:
  latch-state:
    - name: Has powerup
      start-value: 0
      value: 1
      values:
        - "$0756 == 0x01"
    - name: Got one-up
      start-value: 0
      set-value: 1
      values:
        - "$075A >= 3"
  cheer-state:
    - name: Got One Up
      effect: "fireworks"
      values:
        - '$"Got one-up" == 1'
    - name: Coin Sparkle
      effect: "confetti"
      delay: 2
      values:
        - "$075E >= 5"
  win-state:
    - name: Both Events Chained
      values:
        - '$"Has powerup" & $"Got one-up" == 1'
"""
  var parsed: Dictionary = MiniYamlParser.parse(manifest_yml)
  var rules_d: Dictionary = parsed["rules"]
  var ch_chain := ChallengeData.new()
  ch_chain.latch_rules = ChallengeLoader._parse_rule_list(rules_d.get("latch-state", []), "latch")
  ch_chain.cheer_rules = ChallengeLoader._parse_rule_list(rules_d.get("cheer-state", []), "cheer")
  ch_chain.win_rules = ChallengeLoader._parse_rule_list(rules_d.get("win-state", []), "win")

  check.call("yaml_latch_parsed_count", ch_chain.latch_rules.size() == 2)
  check.call("yaml_cheer_parsed_effect", ch_chain.cheer_rules.size() == 2 and ch_chain.cheer_rules[0]["effect"] == "fireworks")

  var eng_c := RuleEngine.new(ch_chain)
  check.call("chain_engine_no_errors", not eng_c.has_errors())
  check.call("latch_start_values", eng_c.get_latch_value("Has powerup") == 0 and eng_c.get_latch_value("Got one-up") == 0)

  ram[0x0756] = 0
  ram[0x075A] = 2
  ram[0x075E] = 0
  var s0 := eng_c.evaluate(reader, 1.0)
  check.call("chain_initial_playing_no_cheer", s0["status"] == RuleEngine.STATUS_PLAYING and (s0["cheers"] as Array).is_empty())

  # Get powerup -> latches "Has powerup" to 1, then lose powerup -> latch stays 1!
  ram[0x0756] = 1
  var s1 := eng_c.evaluate(reader, 2.0)
  check.call("latch_powerup_set", eng_c.get_latch_value("Has powerup") == 1 and s1["status"] == RuleEngine.STATUS_PLAYING)
  ram[0x0756] = 0
  eng_c.evaluate(reader, 2.5)
  check.call("latch_powerup_persists", eng_c.get_latch_value("Has powerup") == 1)

  # Trigger delayed cheer ($075E >= 5, delay: 2)
  ram[0x075E] = 5
  var c_d0 := eng_c.evaluate(reader, 3.0)
  var c_d1 := eng_c.evaluate(reader, 3.02)
  var c_d2 := eng_c.evaluate(reader, 3.04)
  check.call("delayed_cheer_waits", (c_d0["cheers"] as Array).is_empty() and (c_d1["cheers"] as Array).is_empty())
  check.call("delayed_cheer_fires", (c_d2["cheers"] as Array).size() == 1 and c_d2["cheers"][0]["effect"] == "confetti")
  # Staying true does NOT re-trigger
  var c_d3 := eng_c.evaluate(reader, 3.06)
  check.call("cheer_no_spam_while_true", (c_d3["cheers"] as Array).is_empty())

  # Now get 1-up -> latches "Got one-up" = 1 -> triggers fireworks cheer AND wins!
  ram[0x075A] = 3
  var s_win := eng_c.evaluate(reader, 4.0)
  check.call("chain_wins_with_both_latches", s_win["status"] == RuleEngine.STATUS_WIN)
  check.call("chain_fires_fireworks_cheer", (s_win["cheers"] as Array).size() == 1 and s_win["cheers"][0]["effect"] == "fireworks")

  # Reset clears latches back to start-value
  eng_c.reset()
  check.call("reset_restores_latches", eng_c.get_latch_value("Has powerup") == 0 and eng_c.get_latch_value("Got one-up") == 0)

  # Medals thresholds (Gold / Silver / Bronze) + export/parse round-trip
  var ch_med := ChallengeData.new()
  ch_med.name = "Medal Test"
  ch_med.core = "snes9x"
  ch_med.rom_description = "SMW.smc"
  ch_med.rom_sha256 = "deadbeef"
  ch_med.gold_time_seconds = 8.5
  ch_med.silver_time_seconds = 12.0
  ch_med.bronze_time_seconds = 18.0
  check.call("medal_has_medals", ch_med.has_medals())
  check.call("medal_gold_exact", ch_med.get_medal_for_time_ms(8500) == "gold")
  check.call("medal_silver_range", ch_med.get_medal_for_time_ms(8501) == "silver" and ch_med.get_medal_for_time_ms(12000) == "silver")
  check.call("medal_bronze_range", ch_med.get_medal_for_time_ms(12001) == "bronze" and ch_med.get_medal_for_time_ms(18000) == "bronze")
  check.call("medal_none_over_bronze", ch_med.get_medal_for_time_ms(18001) == "")
  check.call("secret_medal_none_earned", not ch_med.has_earned_medal("bronze", -1) and not ch_med.has_earned_medal("bronze", 18001))
  check.call("secret_medal_bronze_only", ch_med.has_earned_medal("bronze", 15000) and not ch_med.has_earned_medal("silver", 15000) and not ch_med.has_earned_medal("gold", 15000))
  check.call("secret_medal_silver_unlocks_bronze", ch_med.has_earned_medal("bronze", 11000) and ch_med.has_earned_medal("silver", 11000) and not ch_med.has_earned_medal("gold", 11000))
  check.call("secret_medal_gold_unlocks_all", ch_med.has_earned_medal("bronze", 8000) and ch_med.has_earned_medal("silver", 8000) and ch_med.has_earned_medal("gold", 8000))
  check.call("discovered_live_medal_hidden_when_none", ch_med.get_discovered_medal_for_time_ms(1000, -1) == "" and ch_med.get_discovered_medal_for_time_ms(1000, 19000) == "")
  check.call("discovered_live_medal_bronze_caps_display", ch_med.get_discovered_medal_for_time_ms(1000, 15000) == "bronze" and ch_med.get_discovered_medal_for_time_ms(18001, 15000) == "")
  check.call("discovered_live_medal_silver_drops_to_bronze", ch_med.get_discovered_medal_for_time_ms(1000, 11000) == "silver" and ch_med.get_discovered_medal_for_time_ms(12500, 11000) == "bronze")
  check.call("discovered_live_medal_gold_full_progression", ch_med.get_discovered_medal_for_time_ms(8000, 8000) == "gold" and ch_med.get_discovered_medal_for_time_ms(10000, 8000) == "silver" and ch_med.get_discovered_medal_for_time_ms(15000, 8000) == "bronze")
  var yml_med := ChallengeExporter.build_manifest_yaml(ch_med)
  var parsed_med: Dictionary = MiniYamlParser.parse(yml_med)
  check.call("medal_yaml_roundtrip", parsed_med.has("medals") and is_equal_approx(ChallengeLoader.parse_duration_seconds(str(parsed_med["medals"]["gold"])), 8.5))

  # forgiveness-frames: forgives up to N consecutive matching frames; resets when false; triggers on N+1
  var forg_yml := """
name: "Forgiveness Test"
core: snes9x
rom:
  description: "SMW.smc"
  sha256: "abc"
rules:
  lose-state:
    - name: Stood up
      message: "Stood up!"
      forgiveness-frames: 3
      effect: fail
      values:
        - "$7E0073 == 0"
"""
  var parsed_fg: Dictionary = MiniYamlParser.parse(forg_yml)
  var ch_fg := ChallengeData.new()
  ch_fg.lose_rules = ChallengeLoader._parse_rule_list(parsed_fg["rules"]["lose-state"], "lose")
  check.call("forgiveness_yaml_parsed", ch_fg.lose_rules.size() == 1 and int(ch_fg.lose_rules[0]["forgiveness_frames"]) == 3)

  var eng_fg := RuleEngine.new(ch_fg)
  # 3 consecutive matching frames -> all forgiven!
  ram[0x7E0073] = 0
  var fg1 := eng_fg.evaluate(reader, 1.00)
  var fg2 := eng_fg.evaluate(reader, 1.02)
  var fg3 := eng_fg.evaluate(reader, 1.04)
  check.call("forgiveness_3_frames_forgiven", fg1["status"] == RuleEngine.STATUS_PLAYING and fg2["status"] == RuleEngine.STATUS_PLAYING and fg3["status"] == RuleEngine.STATUS_PLAYING)
  # Drop back to ducking on frame 4 -> streak resets!
  ram[0x7E0073] = 4
  var fg_recover := eng_fg.evaluate(reader, 1.06)
  check.call("forgiveness_recovers_on_false", fg_recover["status"] == RuleEngine.STATUS_PLAYING)
  # Now stand up for 4 consecutive frames -> forgiven on 1,2,3; triggers LOSE on frame 4!
  ram[0x7E0073] = 0
  var a1 := eng_fg.evaluate(reader, 2.00)
  var a2 := eng_fg.evaluate(reader, 2.02)
  var a3 := eng_fg.evaluate(reader, 2.04)
  var a4 := eng_fg.evaluate(reader, 2.06)
  check.call("forgiveness_streak_reset_verified", a1["status"] == RuleEngine.STATUS_PLAYING and a2["status"] == RuleEngine.STATUS_PLAYING and a3["status"] == RuleEngine.STATUS_PLAYING)
  check.call("forgiveness_triggers_on_n_plus_1", a4["status"] == RuleEngine.STATUS_LOSE and a4["message"] == "Stood up!")

  return {
    "passed": int(state["passed"]),
    "failed": (state["failures"] as Array).size(),
    "failures": state["failures"],
  }
