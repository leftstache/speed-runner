class_name MedalBadge
extends TextureRect


const ICON_PATHS := {
  "gold": "res://assets/icons/medals/gold.svg",
  "silver": "res://assets/icons/medals/silver.svg",
  "bronze": "res://assets/icons/medals/bronze.svg",
}
const CHECKMARK_PATH := "res://assets/icons/medals/checkmark.svg"

static var _texture_cache: Dictionary = {}

var medal_tier: String = "" :
  set(value):
    var clean := value.strip_edges().to_lower()
    var should_show := ICON_PATHS.has(clean)
    if medal_tier == clean and visible == should_show and (not should_show or texture != null):
      return
    medal_tier = clean
    texture = get_medal_texture(clean) if should_show else null
    visible = should_show


func _init(tier: String = "", badge_size: float = 22.0) -> void:
  mouse_filter = Control.MOUSE_FILTER_IGNORE
  expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  custom_minimum_size = Vector2(badge_size, badge_size)
  size_flags_vertical = Control.SIZE_SHRINK_CENTER
  size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  visible = false
  set_medal(tier)


static func get_medal_texture(tier: String) -> Texture2D:
  var key := tier.strip_edges().to_lower()
  if _texture_cache.has(key):
    return _texture_cache[key] as Texture2D
  var path: String = str(ICON_PATHS.get(key, ""))
  if path.is_empty():
    return null
  var tex := load(path) as Texture2D
  if tex != null:
    _texture_cache[key] = tex
  return tex


static func get_checkmark_texture() -> Texture2D:
  if _texture_cache.has("checkmark"):
    return _texture_cache["checkmark"] as Texture2D
  var tex := load(CHECKMARK_PATH) as Texture2D
  if tex != null:
    _texture_cache["checkmark"] = tex
  return tex


func set_medal(tier: String) -> void:
  medal_tier = tier
