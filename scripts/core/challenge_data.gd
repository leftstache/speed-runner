class_name ChallengeData
extends RefCounted


var id: String = ""
var file_path: String = ""
var name: String = ""
var details: String = ""
var core: String = ""

var rom_description: String = ""
var rom_sha256: String = ""

var time_limit_seconds: float = -1.0
var gold_time_seconds: float = -1.0
var silver_time_seconds: float = -1.0
var bronze_time_seconds: float = -1.0
var win_rules: Array[Dictionary] = []
var lose_rules: Array[Dictionary] = []
var cheer_rules: Array[Dictionary] = []
var latch_rules: Array[Dictionary] = []

var icon_texture: ImageTexture = null
var banner_texture: ImageTexture = null
var starting_state: PackedByteArray = PackedByteArray()

var load_error: String = ""


func is_valid() -> bool:
  return load_error.is_empty()


func get_score_key() -> String:
  var clean := file_path.strip_edges().simplify_path()
  while clean.length() > 1 and (clean.ends_with("/") or clean.ends_with("\\")):
    clean = clean.substr(0, clean.length() - 1)
  if not clean.is_empty():
    return clean
  return id.strip_edges()


func has_time_limit() -> bool:
  return time_limit_seconds > 0.0


func has_medals() -> bool:
  return gold_time_seconds > 0.0 or silver_time_seconds > 0.0 or bronze_time_seconds > 0.0


func get_medal_for_time_ms(time_ms: int) -> String:
  if not has_medals() or time_ms < 0:
    return ""
  if gold_time_seconds > 0.0 and time_ms <= int(round(gold_time_seconds * 1000.0)):
    return "gold"
  if silver_time_seconds > 0.0 and time_ms <= int(round(silver_time_seconds * 1000.0)):
    return "silver"
  if bronze_time_seconds > 0.0 and time_ms <= int(round(bronze_time_seconds * 1000.0)):
    return "bronze"
  return ""


func has_earned_medal(tier: String, best_time_ms: int) -> bool:
  if best_time_ms < 0:
    return false
  match tier.strip_edges().to_lower():
    "gold":
      return gold_time_seconds > 0.0 and best_time_ms <= int(round(gold_time_seconds * 1000.0))
    "silver":
      return silver_time_seconds > 0.0 and best_time_ms <= int(round(silver_time_seconds * 1000.0))
    "bronze":
      return bronze_time_seconds > 0.0 and best_time_ms <= int(round(bronze_time_seconds * 1000.0))
    _:
      return false


func get_discovered_medal_for_time_ms(time_ms: int, best_time_ms: int) -> String:
  if not has_medals() or time_ms < 0 or best_time_ms < 0:
    return ""
  if has_earned_medal("gold", best_time_ms) and time_ms <= int(round(gold_time_seconds * 1000.0)):
    return "gold"
  if has_earned_medal("silver", best_time_ms) and time_ms <= int(round(silver_time_seconds * 1000.0)):
    return "silver"
  if has_earned_medal("bronze", best_time_ms) and time_ms <= int(round(bronze_time_seconds * 1000.0)):
    return "bronze"
  return ""


func get_max_rewind_seconds() -> float:
  var max_sec := 0.0
  for rule in lose_rules:
    if str(rule.get("effect", "fail")) == "rewind":
      max_sec = maxf(max_sec, float(rule.get("rewind_seconds", 0.0)))
  return max_sec
