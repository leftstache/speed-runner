class_name ButtonIcon
extends TextureRect


const ICON_PATHS := {
  "a": "res://assets/icons/buttons/a.svg",
  "b": "res://assets/icons/buttons/b.svg",
  "x": "res://assets/icons/buttons/x.svg",
  "y": "res://assets/icons/buttons/y.svg",
  "l": "res://assets/icons/buttons/l.svg",
  "r": "res://assets/icons/buttons/r.svg",
  "start": "res://assets/icons/buttons/start.svg",
  "select": "res://assets/icons/buttons/select.svg",
  "home": "res://assets/icons/buttons/home.svg",
  "dpad": "res://assets/icons/buttons/dpad.svg",
  "dpad_lr": "res://assets/icons/buttons/dpad_lr.svg",
  "dpad_ud": "res://assets/icons/buttons/dpad_ud.svg",
}

static var _texture_cache: Dictionary = {}

var button_kind: String = "a" :
  set(value):
    var clean := value.strip_edges().to_lower()
    if button_kind == clean and texture != null:
      return
    button_kind = clean
    _apply_icon_texture()

var icon_height: float = 20.0 :
  set(value):
    var h := maxf(12.0, value)
    if is_equal_approx(icon_height, h):
      return
    icon_height = h
    _update_min_size()


func _init(kind: String = "a", height: float = 20.0) -> void:
  mouse_filter = Control.MOUSE_FILTER_IGNORE
  expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  size_flags_vertical = Control.SIZE_SHRINK_CENTER
  size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  icon_height = maxf(12.0, height)
  button_kind = kind.strip_edges().to_lower()
  _apply_icon_texture()


static func get_icon_texture(kind: String) -> Texture2D:
  var key := kind.strip_edges().to_lower()
  if _texture_cache.has(key):
    return _texture_cache[key] as Texture2D
  var path: String = str(ICON_PATHS.get(key, ""))
  if path.is_empty():
    return null
  var tex := load(path) as Texture2D
  if tex != null:
    _texture_cache[key] = tex
  return tex


func _apply_icon_texture() -> void:
  texture = get_icon_texture(button_kind)
  _update_min_size()


func _update_min_size() -> void:
  var h := icon_height
  var w := h
  if texture != null:
    var tsize := texture.get_size()
    if tsize.y > 0.0:
      w = roundf(h * (tsize.x / tsize.y))
  else:
    match button_kind:
      "l", "r":
        w = roundf(h * (104.0 / 64.0))
      "start", "select":
        w = roundf(h * (164.0 / 64.0))
      _:
        w = h
  custom_minimum_size = Vector2(w, h)


static func build_prompt_row(
  tokens: Array,
  p_icon_height: float = 18.0,
  font_size: int = 12,
  text_color: Color = Color(0.68, 0.74, 0.86),
  alignment: BoxContainer.AlignmentMode = BoxContainer.ALIGNMENT_CENTER
) -> HBoxContainer:
  var row := HBoxContainer.new()
  row.alignment = alignment
  row.mouse_filter = Control.MOUSE_FILTER_IGNORE
  row.add_theme_constant_override("separation", 5)
  populate_prompt_row(row, tokens, p_icon_height, font_size, text_color)
  return row


static func populate_prompt_row(
  row: HBoxContainer,
  tokens: Array,
  p_icon_height: float = 18.0,
  font_size: int = 12,
  text_color: Color = Color(0.68, 0.74, 0.86)
) -> void:
  for child in row.get_children():
    row.remove_child(child)
    child.queue_free()

  for tok in tokens:
    if tok is Dictionary and tok.has("btn"):
      row.add_child(ButtonIcon.new(str(tok["btn"]), p_icon_height))
      continue
    var s := str(tok)
    if s.begins_with("@"):
      row.add_child(ButtonIcon.new(s.substr(1), p_icon_height))
      continue
    if s == "·":
      var sep := Label.new()
      sep.text = "  ·  "
      sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
      sep.add_theme_font_size_override("font_size", font_size)
      sep.add_theme_color_override("font_color", Color(text_color.r, text_color.g, text_color.b, 0.45))
      row.add_child(sep)
      continue
    var lbl := Label.new()
    lbl.text = s
    lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
    lbl.add_theme_font_size_override("font_size", font_size)
    lbl.add_theme_color_override("font_color", text_color)
    row.add_child(lbl)
