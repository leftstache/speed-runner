class_name RuleEngine
extends RefCounted


const STATUS_PLAYING := "playing"
const STATUS_WIN := "win"
const STATUS_LOSE := "lose"
const STATUS_REWIND := "rewind"

const EFFECT_FAIL := "fail"
const EFFECT_REWIND := "rewind"
const EFFECT_PREVENT_WIN := "prevent-win"

var challenge: ChallengeData
var compile_errors: PackedStringArray = []

var _compiled_win_rules: Array[Dictionary] = []
var _compiled_lose_rules: Array[Dictionary] = []
var _compiled_cheer_rules: Array[Dictionary] = []
var _compiled_latch_rules: Array[Dictionary] = []

var _pending_outcome: Dictionary = {}
var _latches: Dictionary = {}
var _win_prevented: bool = false
var _win_prevented_rule_name: String = ""
var _win_prevented_message: String = ""


func _init(p_challenge: ChallengeData) -> void:
  challenge = p_challenge
  if challenge == null:
    return
  _compiled_latch_rules = _compile_rule_group(challenge.latch_rules, "latch-state")
  _compiled_cheer_rules = _compile_rule_group(challenge.cheer_rules, "cheer-state")
  _compiled_win_rules = _compile_rule_group(challenge.win_rules, "win-state")
  _compiled_lose_rules = _compile_rule_group(challenge.lose_rules, "lose-state")
  _init_latches()


func has_errors() -> bool:
  return not compile_errors.is_empty()


func reset() -> void:
  _pending_outcome.clear()
  _win_prevented = false
  _win_prevented_rule_name = ""
  _win_prevented_message = ""
  _init_latches()
  _reset_rule_tracking(true)


func reset_pending() -> void:
  _pending_outcome.clear()
  _reset_rule_tracking(false)


func _reset_rule_tracking(full: bool) -> void:
  for r in _compiled_latch_rules:
    r["pending_frames"] = -1
    r["streak"] = 0
  for r in _compiled_cheer_rules:
    r["was_matched"] = false
    r["pending_frames"] = -1
    r["streak"] = 0
  for r in _compiled_win_rules:
    r["streak"] = 0
  for r in _compiled_lose_rules:
    r["streak"] = 0
    if full:
      r["pending_frames"] = -1


func is_win_prevented() -> bool:
  return _win_prevented


func get_win_prevented_message() -> String:
  return _win_prevented_message


func get_win_prevented_rule_name() -> String:
  return _win_prevented_rule_name


func _init_latches() -> void:
  _latches.clear()
  for r in _compiled_latch_rules:
    var lname: String = str(r.get("name", ""))
    if not lname.is_empty() and not _latches.has(lname):
      _latches[lname] = int(r.get("start_value", 0))


func get_latch_value(latch_name: String) -> int:
  return int(_latches.get(latch_name, 0))


func get_latches() -> Dictionary:
  return _latches.duplicate()


func is_pending() -> bool:
  return not _pending_outcome.is_empty()


func get_pending_status() -> String:
  return str(_pending_outcome.get("status", ""))


func get_locked_elapsed_sec() -> float:
  return float(_pending_outcome.get("elapsed_sec", -1.0))


func evaluate(read_ram_u8: Callable, elapsed_sec: float) -> Dictionary:
  if challenge == null:
    return { "status": STATUS_PLAYING, "cheers": [] }

  # 0. Update latches first so cheer / win / lose rules see newly latched values immediately.
  _update_latches(read_ram_u8)

  # 0b. Evaluate non-blocking cheer-state rules (rising edge + optional delay).
  var triggered_cheers := _evaluate_cheers(read_ram_u8)

  # If a delayed win/lose has already been locked in, count down frames and preserve trigger time.
  if not _pending_outcome.is_empty():
    var remaining := int(_pending_outcome["remaining_frames"]) - 1
    _pending_outcome["remaining_frames"] = remaining
    if remaining <= 0:
      var resolved := {
        "status": str(_pending_outcome["status"]),
        "rule_name": str(_pending_outcome["rule_name"]),
        "message": str(_pending_outcome["message"]),
        "elapsed_sec": float(_pending_outcome["elapsed_sec"]),
        "rewind_seconds": float(_pending_outcome.get("rewind_seconds", 0.0)),
        "win_prevented": _win_prevented,
        "win_prevented_message": _win_prevented_message,
        "cheers": triggered_cheers,
      }
      _pending_outcome.clear()
      return resolved
    return {
      "status": STATUS_PLAYING,
      "pending_status": str(_pending_outcome["status"]),
      "locked_elapsed_sec": float(_pending_outcome["elapsed_sec"]),
      "win_prevented": _win_prevented,
      "win_prevented_message": _win_prevented_message,
      "cheers": triggered_cheers,
    }

  # 1. Lose rules: top-level OR (any satisfied lose rule fails, rewinds, or prevents win).
  # Evaluate every lose rule's streak so forgiveness-frames counters stay accurate.
  var triggered_lose: Dictionary = {}
  for rule in _compiled_lose_rules:
    var eff := str(rule.get("effect", EFFECT_FAIL))
    if eff == EFFECT_PREVENT_WIN:
      _evaluate_prevent_win_rule(rule, read_ram_u8)
    elif _rule_triggered(rule, read_ram_u8, _latches) and triggered_lose.is_empty():
      triggered_lose = rule
  if not triggered_lose.is_empty():
    var msg: String = triggered_lose.get("message", "")
    if msg.is_empty():
      msg = str(triggered_lose.get("name", "Challenge failed!"))
    var delay_frames: int = maxi(0, int(triggered_lose.get("delay", 0)))
    var is_rewind := str(triggered_lose.get("effect", EFFECT_FAIL)) == EFFECT_REWIND
    var target_status := STATUS_REWIND if is_rewind else STATUS_LOSE
    var rewind_sec := float(triggered_lose.get("rewind_seconds", 0.0)) if is_rewind else 0.0
    var outcome := {
      "status": target_status,
      "rule_name": str(triggered_lose.get("name", "")),
      "message": msg,
      "elapsed_sec": elapsed_sec,
      "rewind_seconds": rewind_sec,
      "win_prevented": _win_prevented,
      "win_prevented_message": _win_prevented_message,
      "cheers": triggered_cheers,
    }
    if delay_frames > 0:
      _pending_outcome = outcome.duplicate()
      _pending_outcome["remaining_frames"] = delay_frames
      return {
        "status": STATUS_PLAYING,
        "pending_status": target_status,
        "locked_elapsed_sec": elapsed_sec,
        "win_prevented": _win_prevented,
        "win_prevented_message": _win_prevented_message,
        "cheers": triggered_cheers,
      }
    return outcome

  # 2. Win rules: top-level AND (all rules must be satisfied to win).
  # If a prevent-win lose rule was already tripped, reaching win-state fails with its lose message instead.
  if not _compiled_win_rules.is_empty():
    var all_met := true
    var max_delay := 0
    for rule in _compiled_win_rules:
      if not _rule_triggered(rule, read_ram_u8, _latches):
        all_met = false
      else:
        max_delay = maxi(max_delay, int(rule.get("delay", 0)))
    if all_met:
      var outcome := {
        "status": STATUS_LOSE if _win_prevented else STATUS_WIN,
        "rule_name": _win_prevented_rule_name if _win_prevented else "win-state",
        "message": _win_prevented_message if _win_prevented else "Challenge Complete!",
        "elapsed_sec": elapsed_sec,
        "win_prevented": _win_prevented,
        "win_prevented_message": _win_prevented_message,
        "cheers": triggered_cheers,
      }
      if max_delay > 0:
        _pending_outcome = outcome.duplicate()
        _pending_outcome["remaining_frames"] = max_delay
        return {
          "status": STATUS_PLAYING,
          "pending_status": str(outcome["status"]),
          "locked_elapsed_sec": elapsed_sec,
          "win_prevented": _win_prevented,
          "win_prevented_message": _win_prevented_message,
          "cheers": triggered_cheers,
        }
      return outcome

  # 3. Optional time limit
  if challenge.has_time_limit() and elapsed_sec >= challenge.time_limit_seconds:
    return {
      "status": STATUS_LOSE,
      "rule_name": "time-limit",
      "message": "Time's up!",
      "elapsed_sec": elapsed_sec,
      "win_prevented": _win_prevented,
      "win_prevented_message": _win_prevented_message,
      "cheers": triggered_cheers,
    }

  return {
    "status": STATUS_PLAYING,
    "win_prevented": _win_prevented,
    "win_prevented_message": _win_prevented_message,
    "cheers": triggered_cheers,
  }


func _evaluate_prevent_win_rule(rule: Dictionary, read_ram_u8: Callable) -> void:
  var pending: int = int(rule.get("pending_frames", -1))
  if pending > 0:
    pending -= 1
    if pending <= 0:
      rule["pending_frames"] = -1
      _latch_win_prevented(rule)
    else:
      rule["pending_frames"] = pending
    return
  var triggered := _rule_triggered(rule, read_ram_u8, _latches)
  if triggered and not _win_prevented:
    var delay_frames: int = maxi(0, int(rule.get("delay", 0)))
    if delay_frames > 0:
      rule["pending_frames"] = delay_frames
    else:
      _latch_win_prevented(rule)


func _latch_win_prevented(rule: Dictionary) -> void:
  if _win_prevented:
    return
  _win_prevented = true
  _win_prevented_rule_name = str(rule.get("name", ""))
  var msg := str(rule.get("message", "")).strip_edges()
  _win_prevented_message = msg if not msg.is_empty() else (_win_prevented_rule_name if not _win_prevented_rule_name.is_empty() else "Challenge failed!")


func _update_latches(read_ram_u8: Callable) -> void:
  for rule in _compiled_latch_rules:
    var lname: String = str(rule.get("name", ""))
    if lname.is_empty():
      continue
    var target_val: int = int(rule.get("set_value", 1))
    var pending: int = int(rule.get("pending_frames", -1))
    if pending > 0:
      pending -= 1
      if pending <= 0:
        rule["pending_frames"] = -1
        _latches[lname] = target_val
      else:
        rule["pending_frames"] = pending
      continue
    if int(_latches.get(lname, 0)) == target_val:
      continue
    if _rule_triggered(rule, read_ram_u8, _latches):
      var delay_frames: int = maxi(0, int(rule.get("delay", 0)))
      if delay_frames > 0:
        rule["pending_frames"] = delay_frames
      else:
        _latches[lname] = target_val


func _evaluate_cheers(read_ram_u8: Callable) -> Array[Dictionary]:
  var out: Array[Dictionary] = []
  for rule in _compiled_cheer_rules:
    var pending: int = int(rule.get("pending_frames", -1))
    if pending > 0:
      pending -= 1
      if pending <= 0:
        rule["pending_frames"] = -1
        out.append({
          "name": str(rule.get("name", "")),
          "effect": str(rule.get("effect", "yay")),
        })
      else:
        rule["pending_frames"] = pending
      continue

    var matched := _rule_triggered(rule, read_ram_u8, _latches)
    var was_matched: bool = bool(rule.get("was_matched", false))
    rule["was_matched"] = matched
    if matched and not was_matched:
      var delay_frames: int = maxi(0, int(rule.get("delay", 0)))
      if delay_frames > 0:
        rule["pending_frames"] = delay_frames
      else:
        out.append({
          "name": str(rule.get("name", "")),
          "effect": str(rule.get("effect", "yay")),
        })
  return out


func _compile_rule_group(raw_rules: Array[Dictionary], group_label: String) -> Array[Dictionary]:
  var compiled: Array[Dictionary] = []
  for raw in raw_rules:
    var rule_name := str(raw.get("name", ""))
    var message := str(raw.get("message", rule_name))
    var delay_frames := maxi(0, int(raw.get("delay", 0)))
    var asts: Array[Dictionary] = []
    var raw_values: Variant = raw.get("values", [])
    if raw_values is Array:
      for expr_v in raw_values:
        var expr := str(expr_v).strip_edges()
        var res := RuleEvaluator.compile(expr)
        if res["ok"]:
          asts.append(res["ast"])
        else:
          compile_errors.append("[%s / %s] '%s': %s" % [group_label, rule_name, expr, res["error"]])
    compiled.append({
      "name": rule_name,
      "message": message,
      "delay": delay_frames,
      "forgiveness_frames": maxi(0, int(raw.get("forgiveness_frames", 0))),
      "streak": 0,
      "effect": str(raw.get("effect", "fail")).to_lower(),
      "rewind_seconds": maxf(0.0, float(raw.get("rewind_seconds", 0.0))),
      "start_value": int(raw.get("start_value", 0)),
      "set_value": int(raw.get("set_value", 1)),
      "was_matched": false,
      "pending_frames": -1,
      "asts": asts,
    })
  return compiled


static func _rule_triggered(rule: Dictionary, read_ram_u8: Callable, latches: Dictionary) -> bool:
  var matched := _rule_matches(rule, read_ram_u8, latches)
  var forgive: int = maxi(0, int(rule.get("forgiveness_frames", 0)))
  if forgive <= 0:
    rule["streak"] = 1 if matched else 0
    return matched
  if matched:
    var streak: int = int(rule.get("streak", 0)) + 1
    rule["streak"] = streak
    return streak > forgive
  rule["streak"] = 0
  return false


static func _rule_matches(rule: Dictionary, read_ram_u8: Callable, latches: Dictionary) -> bool:
  var asts: Array = rule.get("asts", [])
  if asts.is_empty():
    return false
  for ast in asts:
    if RuleEvaluator.evaluate_bool(ast, read_ram_u8, latches):
      return true
  return false
