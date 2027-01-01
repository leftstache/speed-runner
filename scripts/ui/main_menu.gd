extends Control


class CarouselIcon extends Control:
  var icon_kind: String = "play"
  var accent: Color = Color("#38d9a9")

  func _draw() -> void:
    var s := size
    var c := s * 0.5
    var r := minf(s.x, s.y) * 0.42

    # Soft glowing backing circle
    draw_circle(c, r * 1.06, Color(accent.r, accent.g, accent.b, 0.14))
    draw_arc(c, r * 1.02, 0.0, TAU, 48, Color(accent.r, accent.g, accent.b, 0.45), 2.5, true)

    match icon_kind:
      "play":
        # Bold play triangle with speed lines
        var pts := PackedVector2Array([
          c + Vector2(-r * 0.34, -r * 0.52),
          c + Vector2(r * 0.58, 0.0),
          c + Vector2(-r * 0.34, r * 0.52),
        ])
        draw_colored_polygon(pts, accent)
        draw_line(c + Vector2(-r * 0.72, -r * 0.24), c + Vector2(-r * 0.48, -r * 0.24), accent, 4.0, true)
        draw_line(c + Vector2(-r * 0.80, 0.0), c + Vector2(-r * 0.48, 0.0), accent, 4.0, true)
        draw_line(c + Vector2(-r * 0.72, r * 0.24), c + Vector2(-r * 0.48, r * 0.24), accent, 4.0, true)
      "create":
        # Studio film/wrench + sparkle emblem
        var rect := Rect2(c - Vector2(r * 0.56, r * 0.42), Vector2(r * 1.12, r * 0.84))
        draw_rect(rect, Color(accent.r, accent.g, accent.b, 0.22), true)
        draw_rect(rect, accent, false, 3.5)
        # Sliders inside studio box
        for i in range(3):
          var y := rect.position.y + rect.size.y * (0.25 + 0.25 * float(i))
          draw_line(Vector2(rect.position.x + 12.0, y), Vector2(rect.end.x - 12.0, y), Color(accent.r, accent.g, accent.b, 0.65), 3.0, true)
          var knob_x := rect.position.x + rect.size.x * (0.32 if i == 1 else (0.70 if i == 0 else 0.52))
          draw_circle(Vector2(knob_x, y), 6.5, accent)
      "library":
        # Cartridge / collection stack emblem
        var cart := Rect2(c - Vector2(r * 0.50, r * 0.48), Vector2(r * 1.0, r * 0.96))
        draw_rect(cart, Color(accent.r, accent.g, accent.b, 0.22), true)
        draw_rect(cart, accent, false, 3.5)
        # Grip ridges at top
        for i in range(3):
          var rx := cart.position.x + 12.0 + float(i) * 12.0
          draw_line(Vector2(rx, cart.position.y + 8.0), Vector2(rx, cart.position.y + 20.0), accent, 3.0, true)
        # Cartridge label box
        var lbl := Rect2(cart.position + Vector2(12.0, cart.size.y * 0.36), Vector2(cart.size.x - 24.0, cart.size.y * 0.46))
        draw_rect(lbl, Color(accent.r, accent.g, accent.b, 0.55), true)
      "settings":
        # Gear / settings cog emblem
        draw_arc(c, r * 0.34, 0.0, TAU, 32, accent, 4.5, true)
        draw_circle(c, r * 0.16, Color(accent.r, accent.g, accent.b, 0.35))
        for i in range(8):
          var ang := float(i) * (TAU / 8.0)
          var p0 := c + Vector2(cos(ang), sin(ang)) * (r * 0.38)
          var p1 := c + Vector2(cos(ang), sin(ang)) * (r * 0.58)
          draw_line(p0, p1, accent, 7.0, true)
      "quit":
        # Power icon
        draw_arc(c, r * 0.46, -PI * 0.25, PI * 1.25, 36, accent, 5.0, true)
        draw_line(c + Vector2(0.0, -r * 0.60), c + Vector2(0.0, -r * 0.08), accent, 5.0, true)


const CARD_WIDTH := 250.0
const CARD_HEIGHT := 285.0
const CARD_SPACING := 290.0
const NAV_COOLDOWN_SEC := 0.24
const STICK_ENGAGE_THRESHOLD := 0.65
const STICK_RELEASE_THRESHOLD := 0.35

var _items: Array[Dictionary] = []
var _cards: Array[Button] = []
var _dots: Array[ColorRect] = []
var _selected_idx: int = 0
var _nav_cooldown: float = 0.0
var _stick_dir: int = 0
var _dpad_dir: int = 0

var _carousel_stage: Control
var _title_desc_label: Label
var _prev_arrow: Button
var _next_arrow: Button
var _layout_tween: Tween = null


func _ready() -> void:
  set_anchors_preset(Control.PRESET_FULL_RECT)
  _items = [
    {
      "name": "PlayButton",
      "title": AppState.t("menu.play.title"),
      "subtitle": AppState.t("menu.play.subtitle"),
      "desc": AppState.t("menu.play.desc"),
      "icon": "play",
      "accent": Color("#38d9a9"),
      "action": _on_play_pressed,
    },
    {
      "name": "LibraryButton",
      "title": AppState.t("menu.library.title"),
      "subtitle": AppState.t("menu.library.subtitle"),
      "desc": AppState.t("menu.library.desc"),
      "icon": "library",
      "accent": Color("#7c8cff"),
      "action": _on_library_pressed,
    },
    {
      "name": "SettingsButton",
      "title": AppState.t("menu.settings.title"),
      "subtitle": AppState.t("menu.settings.subtitle"),
      "desc": AppState.t("menu.settings.desc"),
      "icon": "settings",
      "accent": Color("#4cc9f0"),
      "action": _on_settings_pressed,
    },
    {
      "name": "QuitButton",
      "title": AppState.t("menu.quit.title"),
      "subtitle": AppState.t("menu.quit.subtitle"),
      "desc": AppState.t("menu.quit.desc"),
      "icon": "quit",
      "accent": Color("#ff6b6b"),
      "action": _on_quit_pressed,
    },
  ]

  _build_ui()
  AppState.fade_in_menu_bgm()
  resized.connect(func() -> void: _update_carousel_layout(false))
  call_deferred("_finish_initial_layout")


func _finish_initial_layout() -> void:
  _select_index(_selected_idx, false)


func _process(delta: float) -> void:
  if _nav_cooldown > 0.0:
    _nav_cooldown = maxf(0.0, _nav_cooldown - delta)

  # Poll left analog stick with wide deadzone & hysteresis so slight nudges never overscroll
  var max_axis := 0.0
  for dev in Input.get_connected_joypads():
    var ax := Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
    if absf(ax) > absf(max_axis):
      max_axis = ax

  if _stick_dir == 0:
    if max_axis <= -STICK_ENGAGE_THRESHOLD:
      _stick_dir = -1
      _try_step_carousel(-1)
    elif max_axis >= STICK_ENGAGE_THRESHOLD:
      _stick_dir = 1
      _try_step_carousel(1)
  else:
    if absf(max_axis) < STICK_RELEASE_THRESHOLD:
      _stick_dir = 0
    elif _nav_cooldown <= 0.0:
      var cur_dir := -1 if max_axis < 0.0 else 1
      if cur_dir != _stick_dir and absf(max_axis) >= STICK_ENGAGE_THRESHOLD:
        _stick_dir = cur_dir
        _try_step_carousel(_stick_dir)
      elif absf(max_axis) >= STICK_ENGAGE_THRESHOLD:
        _try_step_carousel(_stick_dir)

  # Smooth held repeat for D-Pad / Arrow keys
  var held_dir := _dpad_dir
  if held_dir == 0:
    if Input.is_key_pressed(KEY_LEFT):
      held_dir = -1
    elif Input.is_key_pressed(KEY_RIGHT):
      held_dir = 1
  if held_dir != 0 and _nav_cooldown <= 0.0:
    _try_step_carousel(held_dir)


func _try_step_carousel(delta_idx: int) -> void:
  if _nav_cooldown > 0.0 or delta_idx == 0:
    return
  _nav_cooldown = NAV_COOLDOWN_SEC
  _select_index(_selected_idx + delta_idx, true)


func _input(event: InputEvent) -> void:
  if event is InputEventJoypadButton:
    if event.button_index == JOY_BUTTON_DPAD_LEFT:
      if event.pressed:
        _dpad_dir = -1
        _try_step_carousel(-1)
      elif _dpad_dir == -1:
        _dpad_dir = 0
      get_viewport().set_input_as_handled()
      return
    elif event.button_index == JOY_BUTTON_DPAD_RIGHT:
      if event.pressed:
        _dpad_dir = 1
        _try_step_carousel(1)
      elif _dpad_dir == 1:
        _dpad_dir = 0
      get_viewport().set_input_as_handled()
      return

  if event is InputEventKey:
    if event.keycode == KEY_LEFT:
      if event.pressed and not event.echo:
        _try_step_carousel(-1)
      get_viewport().set_input_as_handled()
      return
    elif event.keycode == KEY_RIGHT:
      if event.pressed and not event.echo:
        _try_step_carousel(1)
      get_viewport().set_input_as_handled()
      return

  # Block default GUI directional focus navigation (and stick micro-events) from fighting the carousel
  if event.is_action("ui_left") or event.is_action("ui_right") or event.is_action("ui_up") or event.is_action("ui_down"):
    get_viewport().set_input_as_handled()


func _build_ui() -> void:
  var bg := ColorRect.new()
  bg.color = Color("#0e1119")
  bg.set_anchors_preset(Control.PRESET_FULL_RECT)
  add_child(bg)

  var margin := MarginContainer.new()
  margin.set_anchors_preset(Control.PRESET_FULL_RECT)
  margin.add_theme_constant_override("margin_left", 32)
  margin.add_theme_constant_override("margin_right", 32)
  margin.add_theme_constant_override("margin_top", 28)
  margin.add_theme_constant_override("margin_bottom", 24)
  add_child(margin)

  var root := VBoxContainer.new()
  root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  root.size_flags_vertical = Control.SIZE_EXPAND_FILL
  root.add_theme_constant_override("separation", 14)
  margin.add_child(root)

  # Header
  var header_box := VBoxContainer.new()
  header_box.add_theme_constant_override("separation", 4)
  root.add_child(header_box)

  var title := Label.new()
  title.name = "TitleLabel"
  title.text = AppState.t("menu.title")
  title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  title.add_theme_font_size_override("font_size", 40)
  title.add_theme_color_override("font_color", Color("#f2f5ff"))
  header_box.add_child(title)

  var subtitle := Label.new()
  subtitle.text = AppState.t("menu.subtitle")
  subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  subtitle.add_theme_font_size_override("font_size", 13)
  subtitle.modulate = Color(0.58, 0.68, 0.84)
  header_box.add_child(subtitle)

  # Carousel row with left/right mouse chevrons
  var stage_row := HBoxContainer.new()
  stage_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  stage_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
  stage_row.add_theme_constant_override("separation", 8)
  root.add_child(stage_row)

  _prev_arrow = _make_chevron_button("◀", -1)
  stage_row.add_child(_prev_arrow)

  _carousel_stage = Control.new()
  _carousel_stage.name = "CarouselStage"
  _carousel_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _carousel_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _carousel_stage.clip_contents = true
  stage_row.add_child(_carousel_stage)

  _next_arrow = _make_chevron_button("▶", 1)
  stage_row.add_child(_next_arrow)

  for i in range(_items.size()):
    var card := _create_carousel_card(i, _items[i])
    _carousel_stage.add_child(card)
    _cards.append(card)

  # Dots indicator
  var dots_row := HBoxContainer.new()
  dots_row.alignment = BoxContainer.ALIGNMENT_CENTER
  dots_row.add_theme_constant_override("separation", 10)
  root.add_child(dots_row)

  for i in range(_items.size()):
    var dot := ColorRect.new()
    dot.custom_minimum_size = Vector2(10, 10)
    dot.color = Color("#3a4258")
    dots_row.add_child(dot)
    _dots.append(dot)

  # Selected item description
  _title_desc_label = Label.new()
  _title_desc_label.name = "StatusLabel"
  _title_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _title_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _title_desc_label.custom_minimum_size = Vector2(0, 36)
  _title_desc_label.add_theme_font_size_override("font_size", 15)
  _title_desc_label.modulate = Color(0.76, 0.82, 0.92)
  root.add_child(_title_desc_label)

  # Controls hint with controller button icons
  var hint := ButtonIcon.build_prompt_row(
    ["@dpad_lr", AppState.t("common.browse"), "·", "@a", AppState.t("common.select")],
    19.0,
    13,
    Color(0.62, 0.68, 0.80),
    BoxContainer.ALIGNMENT_CENTER
  )
  hint.name = "ControlsHintRow"
  root.add_child(hint)

  var version_lbl := Label.new()
  version_lbl.name = "VersionLabel"
  version_lbl.text = "v%s" % UpdateChecker.get_current_version()
  version_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  version_lbl.add_theme_font_size_override("font_size", 12)
  version_lbl.modulate = Color(0.46, 0.52, 0.64)
  root.add_child(version_lbl)


func _make_chevron_button(symbol: String, delta: int) -> Button:
  var btn := Button.new()
  btn.text = symbol
  btn.custom_minimum_size = Vector2(44, 64)
  btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  btn.focus_mode = Control.FOCUS_NONE
  btn.add_theme_font_size_override("font_size", 22)
  var st := StyleBoxFlat.new()
  st.bg_color = Color("#181d2c")
  st.border_color = Color("#2e3750")
  st.set_border_width_all(1)
  st.set_corner_radius_all(8)
  var hov: StyleBoxFlat = st.duplicate()
  hov.bg_color = Color("#242c42")
  hov.border_color = Color("#5a6c99")
  btn.add_theme_stylebox_override("normal", st)
  btn.add_theme_stylebox_override("hover", hov)
  btn.add_theme_stylebox_override("pressed", hov)
  btn.pressed.connect(func() -> void: _select_index(_selected_idx + delta, true))
  return btn


func _create_carousel_card(idx: int, item: Dictionary) -> Button:
  var accent: Color = item["accent"]
  var btn := Button.new()
  btn.name = str(item["name"])
  btn.size = Vector2(CARD_WIDTH, CARD_HEIGHT)
  btn.pivot_offset = Vector2(CARD_WIDTH * 0.5, CARD_HEIGHT * 0.5)
  btn.clip_contents = true
  btn.focus_mode = Control.FOCUS_ALL
  # Handle left/right manually for smooth carousel scrolling
  btn.focus_neighbor_left = NodePath(".")
  btn.focus_neighbor_right = NodePath(".")
  btn.focus_neighbor_top = NodePath(".")
  btn.focus_neighbor_bottom = NodePath(".")

  var normal := StyleBoxFlat.new()
  normal.bg_color = Color("#161b29")
  normal.border_color = Color("#2c344d")
  normal.set_border_width_all(2)
  normal.set_corner_radius_all(16)
  normal.set_content_margin_all(18)

  var hover := normal.duplicate() as StyleBoxFlat
  hover.bg_color = Color("#1b2134")
  hover.border_color = Color(accent.r, accent.g, accent.b, 0.55)

  var active := StyleBoxFlat.new()
  active.bg_color = Color("#1d2438")
  active.border_color = accent
  active.set_border_width_all(3)
  active.set_corner_radius_all(16)
  active.set_content_margin_all(18)
  active.shadow_color = Color(accent.r, accent.g, accent.b, 0.28)
  active.shadow_size = 14

  btn.add_theme_stylebox_override("normal", normal)
  btn.add_theme_stylebox_override("hover", hover)
  btn.add_theme_stylebox_override("focus", active)
  btn.add_theme_stylebox_override("pressed", active)

  var vbox := VBoxContainer.new()
  vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
  vbox.offset_left = 14
  vbox.offset_right = -14
  vbox.offset_top = 18
  vbox.offset_bottom = -18
  vbox.alignment = BoxContainer.ALIGNMENT_CENTER
  vbox.add_theme_constant_override("separation", 10)
  vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
  btn.add_child(vbox)

  var icon := CarouselIcon.new()
  icon.icon_kind = str(item["icon"])
  icon.accent = accent
  icon.custom_minimum_size = Vector2(140, 140)
  icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
  vbox.add_child(icon)

  var name_lbl := Label.new()
  name_lbl.text = str(item["title"])
  name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  name_lbl.add_theme_font_size_override("font_size", 26)
  name_lbl.add_theme_color_override("font_color", Color("#f5f7ff"))
  name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
  vbox.add_child(name_lbl)

  var sub_lbl := Label.new()
  sub_lbl.text = str(item["subtitle"])
  sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  sub_lbl.add_theme_font_size_override("font_size", 13)
  sub_lbl.modulate = Color(accent.r, accent.g, accent.b, 0.9)
  sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
  vbox.add_child(sub_lbl)

  var action: Callable = item["action"]
  btn.pressed.connect(func() -> void:
    if _selected_idx != idx:
      _select_index(idx, true)
      return
    action.call()
  )
  return btn


func _select_index(new_idx: int, animate: bool) -> void:
  if _items.is_empty():
    return
  var wrapped := wrapi(new_idx, 0, _items.size())
  var changed := (wrapped != _selected_idx)
  _selected_idx = wrapped
  for i in range(_cards.size()):
    _cards[i].focus_mode = Control.FOCUS_ALL if i == _selected_idx else Control.FOCUS_NONE
  if _cards[_selected_idx] != null and not _cards[_selected_idx].has_focus():
    _cards[_selected_idx].grab_focus()
  if animate and changed:
    AppState.play_ui_sfx("carousel")
  _update_carousel_layout(animate)


func _update_carousel_layout(animate: bool) -> void:
  if _carousel_stage == null or _cards.is_empty():
    return
  var stage_size := _carousel_stage.size
  if stage_size.x <= 1.0 or stage_size.y <= 1.0:
    return

  var center_x := stage_size.x * 0.5
  var center_y := stage_size.y * 0.5
  # Adapt card spacing slightly on narrow windows so side cards stay nicely framed
  var spacing := clampf(stage_size.x * 0.30, CARD_WIDTH * 0.96, CARD_SPACING)

  if _layout_tween != null and _layout_tween.is_running():
    _layout_tween.kill()
  if animate:
    _layout_tween = create_tween()
    _layout_tween.set_parallel(true)
    _layout_tween.set_trans(Tween.TRANS_CUBIC)
    _layout_tween.set_ease(Tween.EASE_OUT)

  var n := _cards.size()
  for i in range(n):
    var card := _cards[i]
    var diff := i - _selected_idx
    if diff > n / 2:
      diff -= n
    elif diff < -n / 2:
      diff += n
    var offset := float(diff)
    var is_sel := (i == _selected_idx)
    var target_pos := Vector2(
      center_x + offset * spacing - CARD_WIDTH * 0.5,
      center_y - CARD_HEIGHT * 0.5 + (0.0 if is_sel else 12.0)
    )
    var target_scale := Vector2(1.06, 1.06) if is_sel else Vector2(0.86, 0.86)
    var target_mod := Color.WHITE if is_sel else Color(0.74, 0.78, 0.88, 0.78 if absf(offset) <= 1.0 else 0.0)
    card.z_index = 10 if is_sel else (5 - mini(4, absi(diff)))

    if animate and _layout_tween != null:
      _layout_tween.tween_property(card, "position", target_pos, 0.22)
      _layout_tween.tween_property(card, "scale", target_scale, 0.22)
      _layout_tween.tween_property(card, "modulate", target_mod, 0.22)
    else:
      card.position = target_pos
      card.scale = target_scale
      card.modulate = target_mod

  for i in range(_dots.size()):
    var accent: Color = _items[i]["accent"]
    if i == _selected_idx:
      _dots[i].color = accent
      _dots[i].custom_minimum_size = Vector2(24, 10)
    else:
      _dots[i].color = Color("#343c52")
      _dots[i].custom_minimum_size = Vector2(10, 10)

  _title_desc_label.text = str(_items[_selected_idx]["desc"])


func _on_play_pressed() -> void:
  AppState.play_ui_sfx("confirm")
  AppState.clear_active_challenge()
  AppState.last_browser_game_key = ""
  AppState.last_browser_challenge_id = ""
  get_tree().change_scene_to_file("res://scenes/challenge_browser.tscn")


func _on_library_pressed() -> void:
  AppState.play_ui_sfx("confirm")
  AppState.clear_active_challenge()
  AppState.library_return_scene = "res://scenes/main_menu.tscn"
  AppState.library_initial_tab = 0
  get_tree().change_scene_to_file("res://scenes/library_manager.tscn")


func _on_settings_pressed() -> void:
  AppState.play_ui_sfx("confirm")
  AppState.clear_active_challenge()
  get_tree().change_scene_to_file("res://scenes/settings_screen.tscn")


func _on_quit_pressed() -> void:
  AppState.play_ui_sfx("back")
  get_tree().quit()
