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
var _open_releases_btn: Button
var _update_status_label: Label
var _update_checker: UpdateChecker
var _latest_release_url: String = UpdateChecker.RELEASES_PAGE_URL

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


func _ready() -> void:
  set_anchors_preset(Control.PRESET_FULL_RECT)
  _update_checker = UpdateChecker.new()
  _update_checker.name = "UpdateChecker"
  _update_checker.check_completed.connect(_on_update_check_completed)
  add_child(_update_checker)
  _init_styles()
  _build_ui()
  AppState.fade_in_menu_bgm()
  _refresh_all()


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
      AppState.play_ui_sfx("confirm")
      AppState.storage.set_console_button_binding(_selected_console, _capturing_button_key, "key", kc)
      _finish_capture()
    return

  if event is InputEventJoypadButton and event.pressed:
    get_viewport().set_input_as_handled()
    var jb: int = int(event.button_index)
    if jb == JOY_BUTTON_GUIDE:
      _cancel_capture()
      return
    AppState.play_ui_sfx("confirm")
    AppState.storage.set_console_button_binding(_selected_console, _capturing_button_key, "joy", jb)
    _finish_capture()
    return


func _unhandled_input(event: InputEvent) -> void:
  if not _capturing_button_key.is_empty():
    return
  if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_b"):
    get_viewport().set_input_as_handled()
    _on_back_pressed()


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


func _apply_chip_style(btn: Button, selected: bool) -> void:
  if selected:
    btn.add_theme_stylebox_override("normal", _chip_sel_normal_style)
    btn.add_theme_stylebox_override("hover", _chip_sel_hover_style)
    btn.add_theme_stylebox_override("focus", _chip_sel_hover_style)
    btn.add_theme_stylebox_override("pressed", _chip_sel_hover_style)
    btn.add_theme_color_override("font_color", Color("#ffffff"))
  else:
    btn.add_theme_stylebox_override("normal", _chip_normal_style)
    btn.add_theme_stylebox_override("hover", _chip_hover_style)
    btn.add_theme_stylebox_override("focus", _chip_hover_style)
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
  _check_updates_btn.pressed.connect(_on_check_updates_pressed)
  upd_actions.add_child(_check_updates_btn)

  _open_releases_btn = Button.new()
  _open_releases_btn.name = "OpenReleasesButton"
  _open_releases_btn.custom_minimum_size = Vector2(170, 34)
  _open_releases_btn.pressed.connect(_on_open_releases_pressed)
  upd_actions.add_child(_open_releases_btn)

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
  _reset_console_btn.pressed.connect(_on_reset_console_pressed)
  header.add_child(_reset_console_btn)

  var scroll := ScrollContainer.new()
  scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  vbox.add_child(scroll)

  _bindings_list_box = VBoxContainer.new()
  _bindings_list_box.name = "BindingsListBox"
  _bindings_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _bindings_list_box.add_theme_constant_override("separation", 6)
  scroll.add_child(_bindings_list_box)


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
  _open_releases_btn.text = AppState.t("settings.open_releases_page")
  _controls_hint.text = AppState.t("settings.controls_hint")
  _reset_console_btn.text = AppState.t("settings.reset_defaults")

  ButtonIcon.populate_prompt_row(
    _footer_hint,
    ["@b", AppState.t("common.back")],
    17.0,
    12,
    Color(0.58, 0.64, 0.76)
  )

  _rebuild_language_buttons()
  _refresh_console_buttons()
  _rebuild_bindings_list()


func _rebuild_language_buttons() -> void:
  for child in _lang_buttons_box.get_children():
    _lang_buttons_box.remove_child(child)
    child.queue_free()

  var current := AppState.get_locale()
  var locales := AppState.locale_manager.get_available_locales()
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
    )
    _lang_buttons_box.add_child(btn)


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


func _rebuild_bindings_list() -> void:
  for child in _bindings_list_box.get_children():
    _bindings_list_box.remove_child(child)
    child.queue_free()

  var buttons := InputBindings.get_buttons_for_console(_selected_console)
  var overrides := AppState.storage.get_console_button_mappings(_selected_console)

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
    desc_lbl.text = InputBindings.describe_binding(bdef, ov_dict)
    desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    desc_lbl.add_theme_font_size_override("font_size", 13)
    desc_lbl.modulate = Color(0.65, 0.90, 0.85) if is_custom else Color(0.74, 0.80, 0.90)
    row.add_child(desc_lbl)

    var remap_btn := Button.new()
    remap_btn.name = "RemapBtn_" + bkey
    remap_btn.custom_minimum_size = Vector2(150, 32)
    remap_btn.text = AppState.t("settings.press_any_button") if _capturing_button_key == bkey else AppState.t("common.select")
    var captured_key := bkey
    remap_btn.pressed.connect(func() -> void: _start_capture(captured_key, remap_btn))
    row.add_child(remap_btn)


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
  _capturing_button_key = ""
  _capturing_remap_btn = null
  _rebuild_bindings_list()


func _finish_capture() -> void:
  _capturing_button_key = ""
  _capturing_remap_btn = null
  _rebuild_bindings_list()


func _on_reset_console_pressed() -> void:
  _cancel_capture()
  AppState.play_ui_sfx("back")
  AppState.storage.reset_console_button_mappings(_selected_console)
  _rebuild_bindings_list()


func _on_check_updates_pressed() -> void:
  if _update_checker == null or _update_checker.is_checking():
    return
  AppState.play_ui_sfx("confirm")
  _check_updates_btn.disabled = true
  _update_status_label.visible = true
  _update_status_label.modulate = Color(0.68, 0.86, 1.0)
  _update_status_label.text = AppState.t("settings.checking_updates")
  _update_checker.check_for_updates()


func _on_update_check_completed(result: Dictionary) -> void:
  _check_updates_btn.disabled = false
  _update_status_label.visible = true
  var rel_url := str(result.get("release_url", UpdateChecker.RELEASES_PAGE_URL))
  if not rel_url.is_empty():
    _latest_release_url = rel_url

  if not bool(result.get("ok", false)):
    _update_status_label.modulate = Color(1.0, 0.62, 0.55)
    _update_status_label.text = AppState.t("settings.update_error", [str(result.get("error", "Unknown error"))])
    return

  var latest := str(result.get("latest_version", UpdateChecker.get_current_version()))
  var current := str(result.get("current_version", UpdateChecker.get_current_version()))
  if bool(result.get("update_available", false)):
    _update_status_label.modulate = Color(0.45, 0.95, 0.68)
    _update_status_label.text = AppState.t("settings.update_available", [latest, current])
  else:
    _update_status_label.modulate = Color(0.75, 0.86, 0.96)
    _update_status_label.text = AppState.t("settings.up_to_date", [latest])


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
