extends Control


var _tabs: TabContainer
var _title_label: Label
var _back_btn: Button
var _footer_hint: HBoxContainer

# General tab
var _lang_heading: Label
var _lang_hint: Label
var _lang_buttons_box: HFlowContainer
var _updates_heading: Label
var _version_label: Label
var _check_updates_btn: Button
var _install_update_btn: Button
var _restart_app_btn: Button
var _open_releases_btn: Button
var _update_progress_bar: ProgressBar
var _update_status_label: Label
var _update_checker: UpdateChecker
var _latest_release_url: String = UpdateChecker.RELEASES_PAGE_URL
var _latest_version_found: String = ""
var _latest_appimage_url: String = ""
var _latest_appimage_name: String = ""
var _latest_checksums_url: String = ""
var _installed_appimage_path: String = ""

# Controls tab
var _controls_hint: Label
var _console_tabs_row: HBoxContainer
var _console_buttons: Dictionary = {}
var _reset_console_btn: Button
var _bindings_list_box: VBoxContainer
var _selected_console: String = InputBindings.CONSOLE_NES
var _capturing_button_key: String = ""
var _capturing_remap_btn: Button = null
var _capture_ignore_until_msec: int = 0

var _chip_normal_style: StyleBoxFlat
var _chip_hover_style: StyleBoxFlat
var _chip_sel_normal_style: StyleBoxFlat
var _chip_sel_hover_style: StyleBoxFlat
var _btn_normal_style: StyleBoxFlat
var _btn_hover_style: StyleBoxFlat
var _btn_focus_style: StyleBoxFlat
var _suppress_focus_sfx: bool = false
var _bindings_scroll: ScrollContainer = null
var _remap_buttons: Dictionary = {}
var _lang_buttons: Dictionary = {}


func _ready() -> void:
  set_anchors_preset(Control.PRESET_FULL_RECT)
  _update_checker = UpdateChecker.new()
  _update_checker.name = "UpdateChecker"
  _update_checker.check_completed.connect(_on_update_check_completed)
  _update_checker.update_download_progress.connect(_on_update_download_progress)
  _update_checker.update_install_finished.connect(_on_update_install_finished)
  add_child(_update_checker)
  _init_styles()
  _build_ui()
  AppState.fade_in_menu_bgm()
  _refresh_all()
  call_deferred("_focus_active_tab_default")


func _input(event: InputEvent) -> void:
  if _capturing_button_key.is_empty():
    return
  if Time.get_ticks_msec() < _capture_ignore_until_msec:
    return

  if event is InputEventKey and event.pressed and not event.echo:
    get_viewport().set_input_as_handled()
    if event.keycode == KEY_ESCAPE:
      _cancel_capture()
      return
    var kc: int = int(event.keycode)
    if kc > 0:
      var key_name := _capturing_button_key
      AppState.play_ui_sfx("confirm")
      AppState.storage.set_console_button_binding(_selected_console, key_name, "key", kc)
      _finish_capture(key_name)
    return

  if event is InputEventJoypadButton and event.pressed:
    get_viewport().set_input_as_handled()
    var jb: int = int(event.button_index)
    var key_name := _capturing_button_key
    AppState.play_ui_sfx("confirm")
    AppState.storage.set_console_button_binding(_selected_console, key_name, "joy", jb)
    _finish_capture(key_name)
    return


func _unhandled_input(event: InputEvent) -> void:
  if not _capturing_button_key.is_empty():
    return
  if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_b"):
    get_viewport().set_input_as_handled()
    _on_back_pressed()
    return
  if event.is_action_pressed("pad_l"):
    get_viewport().set_input_as_handled()
    var count := _tabs.get_tab_count()
    if count > 1:
      _tabs.current_tab = (_tabs.current_tab + count - 1) % count
    return
  if event.is_action_pressed("pad_r"):
    get_viewport().set_input_as_handled()
    var count := _tabs.get_tab_count()
    if count > 1:
      _tabs.current_tab = (_tabs.current_tab + 1) % count
    return
  if get_viewport().gui_get_focus_owner() == null:
    if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down") or event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"):
      get_viewport().set_input_as_handled()
      _focus_active_tab_default()


func _init_styles() -> void:
  _chip_normal_style = StyleBoxFlat.new()
  _chip_normal_style.bg_color = Color("#202536")
  _chip_normal_style.border_color = Color("#343c54")
  _chip_normal_style.set_border_width_all(1)
  _chip_normal_style.set_corner_radius_all(6)
  _chip_normal_style.content_margin_left = 12
  _chip_normal_style.content_margin_right = 12
  _chip_normal_style.content_margin_top = 6
  _chip_normal_style.content_margin_bottom = 6

  _chip_hover_style = _chip_normal_style.duplicate()
  _chip_hover_style.bg_color = Color("#2a3147")
  _chip_hover_style.border_color = Color("#5ce1e6")

  _chip_sel_normal_style = _chip_normal_style.duplicate()
  _chip_sel_normal_style.bg_color = Color("#1e4666")
  _chip_sel_normal_style.border_color = Color("#5ce1e6")
  _chip_sel_normal_style.set_border_width_all(2)

  _chip_sel_hover_style = _chip_sel_normal_style.duplicate()
  _chip_sel_hover_style.bg_color = Color("#295c85")

  _btn_normal_style = StyleBoxFlat.new()
  _btn_normal_style.bg_color = Color("#23293d")
  _btn_normal_style.border_color = Color("#3a4361")
  _btn_normal_style.set_border_width_all(1)
  _btn_normal_style.set_corner_radius_all(6)
  _btn_normal_style.content_margin_left = 12
  _btn_normal_style.content_margin_right = 12
  _btn_normal_style.content_margin_top = 6
  _btn_normal_style.content_margin_bottom = 6

  _btn_hover_style = _btn_normal_style.duplicate()
  _btn_hover_style.bg_color = Color("#2e3752")
  _btn_hover_style.border_color = Color("#5ce1e6")

  _btn_focus_style = _btn_normal_style.duplicate()
  _btn_focus_style.bg_color = Color("#29415c")
  _btn_focus_style.border_color = Color("#5ce1e6")
  _btn_focus_style.set_border_width_all(2)


func _apply_action_btn_style(btn: Button) -> void:
  btn.focus_mode = Control.FOCUS_ALL
  btn.add_theme_stylebox_override("normal", _btn_normal_style)
  btn.add_theme_stylebox_override("hover", _btn_hover_style)
  btn.add_theme_stylebox_override("focus", _btn_focus_style)
  btn.add_theme_stylebox_override("pressed", _btn_focus_style)
  if not btn.focus_entered.is_connected(_on_button_focused):
    btn.focus_entered.connect(_on_button_focused)


func _on_button_focused() -> void:
  if not _suppress_focus_sfx:
    AppState.play_ui_sfx("move")


func _grab_focus_quiet(ctrl: Control) -> void:
  if ctrl == null or not is_instance_valid(ctrl) or not ctrl.is_visible_in_tree():
    return
  _suppress_focus_sfx = true
  ctrl.grab_focus()
  call_deferred("_clear_focus_sfx_suppress")


func _clear_focus_sfx_suppress() -> void:
  _suppress_focus_sfx = false


func _apply_chip_style(btn: Button, selected: bool) -> void:
  btn.focus_mode = Control.FOCUS_ALL
  if not btn.focus_entered.is_connected(_on_button_focused):
    btn.focus_entered.connect(_on_button_focused)
  if selected:
    btn.add_theme_stylebox_override("normal", _chip_sel_normal_style)
    btn.add_theme_stylebox_override("hover", _chip_sel_hover_style)
    btn.add_theme_stylebox_override("focus", _btn_focus_style)
    btn.add_theme_stylebox_override("pressed", _chip_sel_hover_style)
    btn.add_theme_color_override("font_color", Color("#ffffff"))
  else:
    btn.add_theme_stylebox_override("normal", _chip_normal_style)
    btn.add_theme_stylebox_override("hover", _chip_hover_style)
    btn.add_theme_stylebox_override("focus", _btn_focus_style)
    btn.add_theme_stylebox_override("pressed", _chip_hover_style)
    btn.add_theme_color_override("font_color", Color("#cbd5e8"))


func _build_ui() -> void:
  var bg := ColorRect.new()
  bg.color = Color("#12131a")
  bg.set_anchors_preset(Control.PRESET_FULL_RECT)
  add_child(bg)

  var margin := MarginContainer.new()
  margin.set_anchors_preset(Control.PRESET_FULL_RECT)
  margin.add_theme_constant_override("margin_left", 20)
  margin.add_theme_constant_override("margin_right", 20)
  margin.add_theme_constant_override("margin_top", 16)
  margin.add_theme_constant_override("margin_bottom", 16)
  add_child(margin)

  var root_vbox := VBoxContainer.new()
  root_vbox.add_theme_constant_override("separation", 12)
  margin.add_child(root_vbox)

  # Top bar
  var top_bar := HBoxContainer.new()
  top_bar.add_theme_constant_override("separation", 12)
  root_vbox.add_child(top_bar)

  _back_btn = Button.new()
  _back_btn.name = "BackButton"
  _apply_action_btn_style(_back_btn)
  _back_btn.pressed.connect(_on_back_pressed)
  top_bar.add_child(_back_btn)

  _title_label = Label.new()
  _title_label.name = "SettingsTitle"
  _title_label.add_theme_font_size_override("font_size", 22)
  top_bar.add_child(_title_label)

  _tabs = TabContainer.new()
  _tabs.name = "SettingsTabs"
  _tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _tabs.tab_focus_mode = Control.FOCUS_ALL
  _tabs.tab_changed.connect(_on_tab_changed)
  root_vbox.add_child(_tabs)

  _build_general_tab()
  _build_controls_tab()

  _footer_hint = HBoxContainer.new()
  _footer_hint.name = "SettingsFooterHint"
  _footer_hint.alignment = BoxContainer.ALIGNMENT_CENTER
  _footer_hint.add_theme_constant_override("separation", 5)
  root_vbox.add_child(_footer_hint)


func _build_general_tab() -> void:
  var tab_margin := MarginContainer.new()
  tab_margin.name = "General"
  tab_margin.add_theme_constant_override("margin_left", 16)
  tab_margin.add_theme_constant_override("margin_right", 16)
  tab_margin.add_theme_constant_override("margin_top", 14)
  tab_margin.add_theme_constant_override("margin_bottom", 14)
  _tabs.add_child(tab_margin)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 14)
  tab_margin.add_child(vbox)

  # Language card
  var lang_card := _make_card_panel("#181a24", "#2e3347")
  vbox.add_child(lang_card)

  var lang_vbox := VBoxContainer.new()
  lang_vbox.add_theme_constant_override("separation", 8)
  lang_card.add_child(lang_vbox)

  _lang_heading = Label.new()
  _lang_heading.add_theme_font_size_override("font_size", 17)
  lang_vbox.add_child(_lang_heading)

  _lang_hint = Label.new()
  _lang_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _lang_hint.add_theme_font_size_override("font_size", 13)
  _lang_hint.modulate = Color(0.72, 0.78, 0.88)
  lang_vbox.add_child(_lang_hint)

  _lang_buttons_box = HFlowContainer.new()
  _lang_buttons_box.name = "LanguageButtonsBox"
  _lang_buttons_box.add_theme_constant_override("h_separation", 8)
  _lang_buttons_box.add_theme_constant_override("v_separation", 8)
  lang_vbox.add_child(_lang_buttons_box)

  # Updates card
  var updates_card := _make_card_panel("#181a24", "#2e3347")
  vbox.add_child(updates_card)

  var upd_vbox := VBoxContainer.new()
  upd_vbox.add_theme_constant_override("separation", 8)
  updates_card.add_child(upd_vbox)

  _updates_heading = Label.new()
  _updates_heading.add_theme_font_size_override("font_size", 17)
  upd_vbox.add_child(_updates_heading)

  _version_label = Label.new()
  _version_label.name = "CurrentVersionLabel"
  _version_label.add_theme_font_size_override("font_size", 13)
  _version_label.modulate = Color(0.75, 0.82, 0.92)
  upd_vbox.add_child(_version_label)

  var upd_actions := HBoxContainer.new()
  upd_actions.add_theme_constant_override("separation", 10)
  upd_vbox.add_child(upd_actions)

  _check_updates_btn = Button.new()
  _check_updates_btn.name = "CheckUpdatesButton"
  _check_updates_btn.custom_minimum_size = Vector2(170, 34)
  _apply_action_btn_style(_check_updates_btn)
  _check_updates_btn.pressed.connect(_on_check_updates_pressed)
  upd_actions.add_child(_check_updates_btn)

  _install_update_btn = Button.new()
  _install_update_btn.name = "InstallUpdateButton"
  _install_update_btn.custom_minimum_size = Vector2(170, 34)
  _apply_action_btn_style(_install_update_btn)
  _install_update_btn.visible = false
  _install_update_btn.pressed.connect(_on_install_update_pressed)
  upd_actions.add_child(_install_update_btn)

  _restart_app_btn = Button.new()
  _restart_app_btn.name = "RestartAppButton"
  _restart_app_btn.custom_minimum_size = Vector2(170, 34)
  _apply_action_btn_style(_restart_app_btn)
  _restart_app_btn.visible = false
  _restart_app_btn.pressed.connect(_on_restart_app_pressed)
  upd_actions.add_child(_restart_app_btn)

  _open_releases_btn = Button.new()
  _open_releases_btn.name = "OpenReleasesButton"
  _open_releases_btn.custom_minimum_size = Vector2(170, 34)
  _apply_action_btn_style(_open_releases_btn)
  _open_releases_btn.pressed.connect(_on_open_releases_pressed)
  upd_actions.add_child(_open_releases_btn)

  _update_progress_bar = ProgressBar.new()
  _update_progress_bar.name = "UpdateProgressBar"
  _update_progress_bar.min_value = 0.0
  _update_progress_bar.max_value = 100.0
  _update_progress_bar.custom_minimum_size = Vector2(0, 12)
  _update_progress_bar.visible = false
  upd_vbox.add_child(_update_progress_bar)

  _update_status_label = Label.new()
  _update_status_label.name = "UpdateStatusLabel"
  _update_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _update_status_label.add_theme_font_size_override("font_size", 13)
  _update_status_label.visible = false
  upd_vbox.add_child(_update_status_label)


func _build_controls_tab() -> void:
  var tab_margin := MarginContainer.new()
  tab_margin.name = "Controls"
  tab_margin.add_theme_constant_override("margin_left", 16)
  tab_margin.add_theme_constant_override("margin_right", 16)
  tab_margin.add_theme_constant_override("margin_top", 14)
  tab_margin.add_theme_constant_override("margin_bottom", 14)
  _tabs.add_child(tab_margin)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 10)
  tab_margin.add_child(vbox)

  _controls_hint = Label.new()
  _controls_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _controls_hint.add_theme_font_size_override("font_size", 13)
  _controls_hint.modulate = Color(0.72, 0.78, 0.88)
  vbox.add_child(_controls_hint)

  var header := HBoxContainer.new()
  header.add_theme_constant_override("separation", 8)
  vbox.add_child(header)

  _console_tabs_row = HBoxContainer.new()
  _console_tabs_row.name = "ConsoleSelectorRow"
  _console_tabs_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _console_tabs_row.add_theme_constant_override("separation", 8)
  header.add_child(_console_tabs_row)

  for console_id in InputBindings.CONSOLES:
    var cbtn := Button.new()
    cbtn.name = "ConsoleBtn_" + console_id
    var cid := str(console_id)
    cbtn.pressed.connect(func() -> void: _on_console_selected(cid))
    _console_tabs_row.add_child(cbtn)
    _console_buttons[cid] = cbtn

  _reset_console_btn = Button.new()
  _reset_console_btn.name = "ResetConsoleDefaultsButton"
  _apply_action_btn_style(_reset_console_btn)
  _reset_console_btn.pressed.connect(_on_reset_console_pressed)
  header.add_child(_reset_console_btn)

  _bindings_scroll = ScrollContainer.new()
  _bindings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _bindings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _bindings_scroll.follow_focus = true
  vbox.add_child(_bindings_scroll)

  _bindings_list_box = VBoxContainer.new()
  _bindings_list_box.name = "BindingsListBox"
  _bindings_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _bindings_list_box.add_theme_constant_override("separation", 6)
  _bindings_scroll.add_child(_bindings_list_box)


func _refresh_all() -> void:
  _back_btn.text = AppState.t("common.back_arrow")
  _title_label.text = AppState.t("settings.title")
  _tabs.set_tab_title(0, AppState.t("settings.tab_general"))
  _tabs.set_tab_title(1, AppState.t("settings.tab_controls"))

  _lang_heading.text = AppState.t("settings.language_heading")
  _lang_hint.text = AppState.t("settings.language_hint")
  _updates_heading.text = AppState.t("settings.updates_heading")
  _version_label.text = AppState.t("settings.current_version", [UpdateChecker.get_current_version()])
  _check_updates_btn.text = AppState.t("settings.check_updates")
  _install_update_btn.text = AppState.t("settings.install_update")
  _restart_app_btn.text = AppState.t("settings.restart_now")
  _open_releases_btn.text = AppState.t("settings.open_releases_page")
  _controls_hint.text = AppState.t("settings.controls_hint")
  _reset_console_btn.text = AppState.t("settings.reset_defaults")

  ButtonIcon.populate_prompt_row(
    _footer_hint,
    ["@l", "/", "@r", AppState.t("settings.switch_tabs"), "·", "@a", AppState.t("common.select"), "·", "@b", AppState.t("common.back")],
    17.0,
    12,
    Color(0.58, 0.64, 0.76)
  )

  _rebuild_language_buttons()
  _refresh_console_buttons()
  _rebuild_bindings_list()


func _on_tab_changed(_tab_idx: int) -> void:
  _cancel_capture()
  AppState.play_ui_sfx("move")
  call_deferred("_focus_active_tab_default")


func _focus_active_tab_default() -> void:
  if not is_inside_tree():
    return
  if _tabs.current_tab == 0:
    var cur := AppState.get_locale()
    if _lang_buttons.has(cur) and is_instance_valid(_lang_buttons[cur]):
      _grab_focus_quiet(_lang_buttons[cur])
      return
    for k in _lang_buttons.keys():
      if is_instance_valid(_lang_buttons[k]):
        _grab_focus_quiet(_lang_buttons[k])
        return
    _grab_focus_quiet(_check_updates_btn)
  else:
    if _console_buttons.has(_selected_console) and is_instance_valid(_console_buttons[_selected_console]):
      _grab_focus_quiet(_console_buttons[_selected_console])
      return
    _grab_focus_quiet(_back_btn)


func _rebuild_language_buttons() -> void:
  _lang_buttons.clear()
  for child in _lang_buttons_box.get_children():
    _lang_buttons_box.remove_child(child)
    child.queue_free()

  var current := AppState.get_locale()
  var locales := AppState.locale_manager.get_available_locales()
  var lang_list: Array[Button] = []
  for item in locales:
    var code := str(item["code"])
    var display := str(item["name"])
    var btn := Button.new()
    btn.name = "LangBtn_" + code
    btn.text = "%s (%s)" % [display, code]
    _apply_chip_style(btn, code == current)
    var captured_code := code
    btn.pressed.connect(func() -> void:
      AppState.play_ui_sfx("confirm")
      AppState.set_locale(captured_code)
      _refresh_all()
      if _lang_buttons.has(captured_code):
        call_deferred("_grab_focus_quiet", _lang_buttons[captured_code])
    )
    _lang_buttons_box.add_child(btn)
    _lang_buttons[code] = btn
    lang_list.append(btn)

  _wire_general_tab_focus(lang_list)


func _wire_general_tab_focus(lang_list: Array[Button] = []) -> void:
  var langs := lang_list
  if langs.is_empty():
    for child in _lang_buttons_box.get_children():
      if child is Button:
        langs.append(child as Button)
  var upd_btns: Array[Button] = []
  for b in [_check_updates_btn, _install_update_btn, _restart_app_btn, _open_releases_btn]:
    if b != null and b.visible:
      upd_btns.append(b)
  for i in range(upd_btns.size()):
    var ub := upd_btns[i]
    ub.focus_neighbor_left = upd_btns[i - 1].get_path() if i > 0 else NodePath("")
    ub.focus_neighbor_right = upd_btns[i + 1].get_path() if i + 1 < upd_btns.size() else NodePath("")
    if not langs.is_empty():
      ub.focus_neighbor_top = langs[0].get_path()
  if not langs.is_empty():
    var down_target: NodePath = upd_btns[0].get_path() if not upd_btns.is_empty() else NodePath("")
    for i in range(langs.size()):
      var lb := langs[i]
      lb.focus_neighbor_bottom = down_target
      lb.focus_neighbor_left = langs[i - 1].get_path() if i > 0 else NodePath("")
      lb.focus_neighbor_right = langs[i + 1].get_path() if i + 1 < langs.size() else NodePath("")


func _refresh_console_buttons() -> void:
  var labels := {
    InputBindings.CONSOLE_NES: AppState.t("settings.console_nes"),
    InputBindings.CONSOLE_SNES: AppState.t("settings.console_snes"),
    InputBindings.CONSOLE_GB: AppState.t("settings.console_gb"),
  }
  for cid in _console_buttons.keys():
    var btn: Button = _console_buttons[cid]
    btn.text = str(labels.get(cid, str(cid).to_upper()))
    _apply_chip_style(btn, str(cid) == _selected_console)


func _on_console_selected(console_id: String) -> void:
  _cancel_capture()
  AppState.play_ui_sfx("move")
  _selected_console = console_id
  _refresh_console_buttons()
  _rebuild_bindings_list()


func _rebuild_bindings_list(focus_key: String = "") -> void:
  _remap_buttons.clear()
  for child in _bindings_list_box.get_children():
    _bindings_list_box.remove_child(child)
    child.queue_free()

  var buttons := InputBindings.get_buttons_for_console(_selected_console)
  var overrides := AppState.storage.get_console_button_mappings(_selected_console)
  var ordered_remap_btns: Array[Button] = []

  for bdef in buttons:
    var bkey := str(bdef["key"])
    var ov: Variant = overrides.get(bkey, {})
    var ov_dict: Dictionary = ov if ov is Dictionary else {}
    var is_custom := ov_dict.has("joy") or ov_dict.has("key")

    var card := _make_card_panel("#1b1f2e", "#4e7cc9" if is_custom else "#323952")
    _bindings_list_box.add_child(card)

    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    card.add_child(row)

    var name_lbl := Label.new()
    name_lbl.text = str(bdef["label"])
    name_lbl.custom_minimum_size = Vector2(120, 0)
    name_lbl.add_theme_font_size_override("font_size", 15)
    name_lbl.add_theme_color_override("font_color", Color("#f2f5ff"))
    row.add_child(name_lbl)

    var desc_lbl := Label.new()
    desc_lbl.name = "BindingDesc_" + bkey
    desc_lbl.text = InputBindings.describe_binding(bdef, ov_dict, AppState.t("settings.unbound"))
    desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    desc_lbl.add_theme_font_size_override("font_size", 13)
    desc_lbl.modulate = Color(0.65, 0.90, 0.85) if is_custom else Color(0.74, 0.80, 0.90)
    row.add_child(desc_lbl)

    var remap_btn := Button.new()
    remap_btn.name = "RemapBtn_" + bkey
    remap_btn.custom_minimum_size = Vector2(150, 32)
    _apply_action_btn_style(remap_btn)
    remap_btn.text = AppState.t("settings.press_any_button") if _capturing_button_key == bkey else AppState.t("common.select")
    var captured_key := bkey
    remap_btn.pressed.connect(func() -> void: _start_capture(captured_key, remap_btn))
    row.add_child(remap_btn)
    _remap_buttons[bkey] = remap_btn
    ordered_remap_btns.append(remap_btn)

  # Wire explicit focus chain for console buttons, reset button, and remap buttons
  var console_list: Array[Button] = []
  for cid in InputBindings.CONSOLES:
    if _console_buttons.has(cid):
      console_list.append(_console_buttons[cid])
  for i in range(console_list.size()):
    var cb := console_list[i]
    if i > 0:
      cb.focus_neighbor_left = console_list[i - 1].get_path()
    if i + 1 < console_list.size():
      cb.focus_neighbor_right = console_list[i + 1].get_path()
    else:
      cb.focus_neighbor_right = _reset_console_btn.get_path()
    if not ordered_remap_btns.is_empty():
      cb.focus_neighbor_bottom = ordered_remap_btns[0].get_path()
  if not console_list.is_empty():
    _reset_console_btn.focus_neighbor_left = console_list[console_list.size() - 1].get_path()
  if not ordered_remap_btns.is_empty():
    _reset_console_btn.focus_neighbor_bottom = ordered_remap_btns[0].get_path()
    var top_target: Button = _console_buttons.get(_selected_console, _reset_console_btn)
    for i in range(ordered_remap_btns.size()):
      var rb := ordered_remap_btns[i]
      if i == 0:
        rb.focus_neighbor_top = top_target.get_path()
      else:
        rb.focus_neighbor_top = ordered_remap_btns[i - 1].get_path()
      if i + 1 < ordered_remap_btns.size():
        rb.focus_neighbor_bottom = ordered_remap_btns[i + 1].get_path()

  if not focus_key.is_empty() and _remap_buttons.has(focus_key):
    call_deferred("_grab_focus_quiet", _remap_buttons[focus_key])


func _start_capture(button_key: String, btn: Button) -> void:
  AppState.play_ui_sfx("move")
  _capturing_button_key = button_key
  _capturing_remap_btn = btn
  _capture_ignore_until_msec = Time.get_ticks_msec() + 140
  if is_instance_valid(btn):
    btn.text = AppState.t("settings.press_any_button")


func _cancel_capture() -> void:
  if _capturing_button_key.is_empty():
    return
  var prev_key := _capturing_button_key
  _capturing_button_key = ""
  _capturing_remap_btn = null
  _rebuild_bindings_list(prev_key)


func _finish_capture(focused_key: String = "") -> void:
  _capturing_button_key = ""
  _capturing_remap_btn = null
  _rebuild_bindings_list(focused_key)


func _on_reset_console_pressed() -> void:
  _cancel_capture()
  AppState.play_ui_sfx("back")
  AppState.storage.reset_console_button_mappings(_selected_console)
  _rebuild_bindings_list()
  call_deferred("_grab_focus_quiet", _reset_console_btn)


func _on_check_updates_pressed() -> void:
  if _update_checker == null or _update_checker.is_checking() or _update_checker.is_installing():
    return
  AppState.play_ui_sfx("confirm")
  _check_updates_btn.disabled = true
  _install_update_btn.visible = false
  _restart_app_btn.visible = false
  _update_progress_bar.visible = false
  _update_status_label.visible = true
  _update_status_label.modulate = Color(0.68, 0.86, 1.0)
  _update_status_label.text = AppState.t("settings.checking_updates")
  _wire_general_tab_focus()
  _update_checker.check_for_updates()


func _on_update_check_completed(result: Dictionary) -> void:
  _check_updates_btn.disabled = false
  _update_status_label.visible = true
  var rel_url := str(result.get("release_url", UpdateChecker.RELEASES_PAGE_URL))
  if not rel_url.is_empty():
    _latest_release_url = rel_url
  _latest_appimage_url = str(result.get("appimage_url", ""))
  _latest_appimage_name = str(result.get("appimage_name", ""))
  _latest_checksums_url = str(result.get("checksums_url", ""))

  if not bool(result.get("ok", false)):
    _install_update_btn.visible = false
    _restart_app_btn.visible = false
    _update_status_label.modulate = Color(1.0, 0.62, 0.55)
    _update_status_label.text = AppState.t("settings.update_error", [str(result.get("error", "Unknown error"))])
    _wire_general_tab_focus()
    return

  var latest := str(result.get("latest_version", UpdateChecker.get_current_version()))
  var current := str(result.get("current_version", UpdateChecker.get_current_version()))
  _latest_version_found = latest
  if bool(result.get("update_available", false)):
    _update_status_label.modulate = Color(0.45, 0.95, 0.68)
    _update_status_label.text = AppState.t("settings.update_available", [latest, current])
    var can_self_update := not _latest_appimage_url.is_empty() and UpdateChecker.is_appimage_self_update_supported()
    _install_update_btn.visible = can_self_update
    _install_update_btn.disabled = false
    _wire_general_tab_focus()
    if can_self_update:
      call_deferred("_grab_focus_quiet", _install_update_btn)
  else:
    _install_update_btn.visible = false
    _restart_app_btn.visible = false
    _update_status_label.modulate = Color(0.75, 0.86, 0.96)
    _update_status_label.text = AppState.t("settings.up_to_date", [latest])
    _wire_general_tab_focus()


func _on_install_update_pressed() -> void:
  if _update_checker == null or _update_checker.is_installing() or _latest_appimage_url.is_empty():
    return
  AppState.play_ui_sfx("confirm")
  _check_updates_btn.disabled = true
  _install_update_btn.disabled = true
  _update_progress_bar.visible = true
  _update_progress_bar.value = 0.0
  _update_status_label.visible = true
  _update_status_label.modulate = Color(0.68, 0.86, 1.0)
  _update_status_label.text = AppState.t("settings.installing_update", [_latest_version_found])
  var err := _update_checker.download_and_install_appimage(
    _latest_appimage_url,
    _latest_appimage_name,
    _latest_checksums_url
  )
  if err != OK:
    _on_update_install_finished(false, "Could not start update (error %d)." % err, "")


func _on_update_download_progress(downloaded_bytes: int, total_bytes: int) -> void:
  if not _update_progress_bar.visible:
    return
  if total_bytes > 0:
    var pct := clampf(float(downloaded_bytes) * 100.0 / float(total_bytes), 0.0, 100.0)
    _update_progress_bar.value = pct
    _update_status_label.text = AppState.t("settings.installing_progress", [
      _latest_version_found,
      "%.1f MB" % (float(downloaded_bytes) / 1048576.0),
      "%.1f MB" % (float(total_bytes) / 1048576.0),
      pct,
    ])
  elif downloaded_bytes > 0:
    _update_status_label.text = AppState.t("settings.installing_bytes", [
      _latest_version_found,
      "%.1f MB" % (float(downloaded_bytes) / 1048576.0),
    ])


func _on_update_install_finished(ok: bool, message: String, target_path: String) -> void:
  _check_updates_btn.disabled = false
  if ok:
    _installed_appimage_path = target_path
    _update_progress_bar.value = 100.0
    _install_update_btn.visible = false
    _restart_app_btn.visible = true
    _update_status_label.modulate = Color(0.45, 0.95, 0.68)
    _update_status_label.text = AppState.t("settings.update_installed", [_latest_version_found])
    _wire_general_tab_focus()
    call_deferred("_grab_focus_quiet", _restart_app_btn)
  else:
    _update_progress_bar.visible = false
    _install_update_btn.disabled = false
    _update_status_label.modulate = Color(1.0, 0.62, 0.55)
    _update_status_label.text = AppState.t("settings.update_install_failed", [message])
    _wire_general_tab_focus()


func _on_restart_app_pressed() -> void:
  AppState.play_ui_sfx("confirm")
  var target := _installed_appimage_path if not _installed_appimage_path.is_empty() else UpdateChecker.get_running_appimage_path()
  if UpdateChecker.relaunch_appimage(target):
    get_tree().quit()
  else:
    _update_status_label.modulate = Color(1.0, 0.62, 0.55)
    _update_status_label.text = AppState.t("settings.update_install_failed", ["Could not relaunch AppImage; please restart manually."])


func _on_open_releases_pressed() -> void:
  AppState.play_ui_sfx("confirm")
  OS.shell_open(_latest_release_url)


func _on_back_pressed() -> void:
  AppState.play_ui_sfx("back")
  get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


static func _make_card_panel(bg_hex: String, border_hex: String) -> PanelContainer:
  var panel := PanelContainer.new()
  var style := StyleBoxFlat.new()
  style.bg_color = Color(bg_hex)
  style.border_color = Color(border_hex)
  style.set_border_width_all(1)
  style.set_corner_radius_all(6)
  style.set_content_margin_all(12)
  panel.add_theme_stylebox_override("panel", style)
  return panel
