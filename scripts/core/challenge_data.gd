class_name ChallengeData
extends RefCounted


const DEFAULT_ENABLED_BUTTONS: PackedStringArray = [
  "up", "down", "left", "right", "a", "b", "x", "y", "l", "r",
]

var id: String = ""
var file_path: String = ""
var name: String = ""
var details: String = ""
var core: String = ""

var rom_description: String = ""
var rom_sha256: String = ""
var rom_patches: PackedStringArray = PackedStringArray()
var initial_ram_writes: Array[Dictionary] = []
var enabled_buttons_defined: bool = false
var enabled_buttons: PackedStringArray = PackedStringArray()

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


static func normalize_button_key(raw: String) -> String:
  var clean := raw.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
  match clean:
    "up", "dpad_up", "u":
      return "up"
    "down", "dpad_down", "d":
      return "down"
    "left", "dpad_left":
      return "left"
    "right", "dpad_right":
      return "right"
    "a", "b", "x", "y", "start", "select":
      return clean
    "l", "lb", "l1":
      return "l"
    "r", "rb", "r1":
      return "r"
    _:
      return ""


static func button_key_to_libretro(button_key: String) -> int:
  match normalize_button_key(button_key):
    "up":
      return LibretroHost.BUTTON_UP
    "down":
      return LibretroHost.BUTTON_DOWN
    "left":
      return LibretroHost.BUTTON_LEFT
    "right":
      return LibretroHost.BUTTON_RIGHT
    "a":
      return LibretroHost.BUTTON_A
    "b":
      return LibretroHost.BUTTON_B
    "x":
      return LibretroHost.BUTTON_X
    "y":
      return LibretroHost.BUTTON_Y
    "l":
      return LibretroHost.BUTTON_L
    "r":
      return LibretroHost.BUTTON_R
    "start":
      return LibretroHost.BUTTON_START
    "select":
      return LibretroHost.BUTTON_SELECT
    _:
      return -1


func get_effective_enabled_buttons() -> PackedStringArray:
  if enabled_buttons_defined:
    return enabled_buttons
  return DEFAULT_ENABLED_BUTTONS


func is_button_enabled(button_key: String) -> bool:
  var norm := normalize_button_key(button_key)
  if norm.is_empty():
    return false
  return get_effective_enabled_buttons().has(norm)


func get_enabled_button_mask() -> int:
  var mask := 0
  for key in get_effective_enabled_buttons():
    var btn_id := button_key_to_libretro(key)
    if btn_id >= 0:
      mask |= (1 << btn_id)
  return mask


func apply_initial_ram(write_ram_u8: Callable) -> int:
  if initial_ram_writes.is_empty() or not write_ram_u8.is_valid():
    return 0
  var applied := 0
  for entry in initial_ram_writes:
    var addr := int(entry.get("address", -1))
    var val := int(entry.get("value", 0)) & 0xFF
    if addr >= 0 and bool(write_ram_u8.call(addr, val)):
      applied += 1
  return applied
