class_name CreatorPanel
extends PanelContainer


signal state_jump_requested(state_bytes: PackedByteArray)
signal state_file_load_requested(state_path: String)
signal open_state_picker_requested
signal export_choice_requested
signal test_challenge_requested(challenge_path: String, rom_path: String)
signal pause_toggle_requested
signal step_frame_requested
signal speed_scale_selected(scale: float)
signal rewind_hold_changed(holding: bool)
signal rewind_burst_requested(seconds: float)

var _host: LibretroHost = null
var _core_name: String = ""
var _rom_path: String = ""
var _rom_sha256: String = ""

var _captured_state: PackedByteArray = PackedByteArray()
var _captured_icon: Image = null
var _captured_banner: Image = null
var _last_exported_path: String = ""

var _rom_info_label: Label
var _name_edit: LineEdit
var _filename_label: Label
var _details_edit: TextEdit
var _time_limit_edit: LineEdit

var _state_status_label: Label
var _jump_state_btn: Button
var _editor_state_name_edit: LineEdit
var _editor_state_status_label: Label
var _editor_states_box: VBoxContainer
var _icon_preview: TextureRect
var _banner_preview: TextureRect

var _watch_edit: LineEdit
var _watch_compiled: Dictionary = {}
var _watch_result_label: Label

var _win_rules_box: VBoxContainer
var _lose_rules_box: VBoxContainer
var _win_rule_rows: Array[Dictionary] = []
var _lose_rule_rows: Array[Dictionary] = []

var _export_status_label: Label
var _export_btn: Button
var _test_play_btn: Button

# Studio Playback / Slow-Mo / Rewind controls
const SPEED_PRESETS: Array[float] = [0.1, 0.25, 0.5, 1.0, 2.0, 5.0]
var _pause_btn: Button
var _step_btn: Button
var _speed_buttons: Dictionary = {}
var _hold_rewind_btn: Button
var _rewind_buf_label: Label

# Memory Explorer / RAM Finder state
const MAX_MEM_ROWS := 40
var _tabs: TabContainer
var _mem_info_label: Label
var _mem_peek_edit: LineEdit
var _mem_val_edit: LineEdit
var _mem_status_label: Label
var _mem_rows_box: VBoxContainer
var _mem_prev_snapshot: PackedByteArray = PackedByteArray()
# Each candidate: { "bus_addr": int, "offset": int, "prev": int }
var _mem_candidates: Array[Dictionary] = []
var _mem_display_rows: Array[Dictionary] = []
var _mem_in_peek_mode: bool = false
var _mem_initialized: bool = false


func _ready() -> void:
  custom_minimum_size = Vector2(390, 0)
  size_flags_vertical = Control.SIZE_EXPAND_FILL

  var style := StyleBoxFlat.new()
  style.bg_color = Color("#161822")
  style.border_color = Color("#30364c")
  style.border_width_left = 2
  style.set_content_margin_all(12)
  add_theme_stylebox_override("panel", style)

  _build_ui()
  _apply_click_only_focus(self)


func release_studio_focus() -> void:
  var vp := get_viewport()
  if vp == null:
    return
  var owner := vp.gui_get_focus_owner()
  if owner != null:
    owner.release_focus()


func _apply_click_only_focus(root: Node) -> void:
  if root is TabContainer:
    var tc := root as TabContainer
    tc.focus_mode = Control.FOCUS_NONE
    var tb := tc.get_tab_bar()
    if tb != null:
      tb.focus_mode = Control.FOCUS_NONE
  elif root is ScrollContainer:
    var sc := root as ScrollContainer
    sc.focus_mode = Control.FOCUS_NONE
    var vs := sc.get_v_scroll_bar()
    if vs != null:
      vs.focus_mode = Control.FOCUS_NONE
    var hs := sc.get_h_scroll_bar()
    if hs != null:
      hs.focus_mode = Control.FOCUS_NONE
  elif root is SpinBox:
    var sb := root as SpinBox
    sb.focus_mode = Control.FOCUS_CLICK
    var le := sb.get_line_edit()
    if le != null:
      le.focus_mode = Control.FOCUS_CLICK
      if not le.text_submitted.is_connected(_on_line_edit_submitted_release):
        le.text_submitted.connect(_on_line_edit_submitted_release)
  elif root is LineEdit:
    var le := root as LineEdit
    le.focus_mode = Control.FOCUS_CLICK
    if not le.text_submitted.is_connected(_on_line_edit_submitted_release):
      le.text_submitted.connect(_on_line_edit_submitted_release)
  elif root is TextEdit:
    (root as TextEdit).focus_mode = Control.FOCUS_CLICK
  elif root is BaseButton:
    var btn := root as BaseButton
    btn.focus_mode = Control.FOCUS_NONE
    if not btn.pressed.is_connected(release_studio_focus):
      btn.pressed.connect(release_studio_focus)
  elif root is Control:
    (root as Control).focus_mode = Control.FOCUS_NONE

  for child in root.get_children():
    _apply_click_only_focus(child)


func _on_line_edit_submitted_release(_new_text: String) -> void:
  release_studio_focus()


func bind_host(p_host: LibretroHost) -> void:
  _host = p_host


func set_loaded_rom(core_name: String, rom_path: String) -> void:
  _core_name = core_name.strip_edges().to_lower()
  _rom_path = rom_path
  _rom_sha256 = RomLibrary.compute_rom_sha256(rom_path)
  _captured_state = PackedByteArray()
  _captured_icon = null
  _captured_banner = null
  _last_exported_path = ""
  _test_play_btn.disabled = true

  if _rom_path.is_empty():
    _rom_info_label.text = "No ROM loaded yet."
  else:
    _rom_info_label.text = "ROM: %s [%s]\nSHA-256: %s" % [
      RomLibrary.get_rom_display_name(_rom_path),
      _core_name,
      _rom_sha256.left(16) + "..." if _rom_sha256.length() > 16 else _rom_sha256,
    ]
  _update_capture_labels()
  refresh_editor_states_list()
  _reset_memory_explorer_state()
  if _host != null and _host.is_running():
    _update_memory_header()


func is_text_input_focused() -> bool:
  var vp := get_viewport()
  if vp == null:
    return false
  var owner := vp.gui_get_focus_owner()
  return owner is LineEdit or owner is TextEdit


func update_live_ram_preview() -> void:
  if _host == null or not _host.is_running():
    return
  var reader := Callable(_host, "read_ram_u8")

  # Update expression watcher
  var watch_text := _watch_edit.text.strip_edges()
  if watch_text.is_empty():
    _watch_result_label.text = "Enter an expression to watch live RAM."
    _watch_result_label.modulate = Color(0.65, 0.7, 0.78)
  elif bool(_watch_compiled.get("ok", false)):
    var val: Variant = RuleEvaluator.evaluate(_watch_compiled["ast"], reader)
    if val is bool:
      _watch_result_label.text = "Live: %s" % ("TRUE" if val else "false")
      _watch_result_label.modulate = Color(0.45, 0.95, 0.55) if val else Color(0.75, 0.78, 0.85)
    else:
      var iv := int(val)
      _watch_result_label.text = "Live: %d (0x%X)" % [iv, iv]
      _watch_result_label.modulate = Color(0.6, 0.85, 1.0)
  else:
    _watch_result_label.text = "Syntax error: %s" % str(_watch_compiled.get("error", ""))
    _watch_result_label.modulate = Color(1.0, 0.55, 0.45)

  # Update win/lose rule live badges
  for row in _win_rule_rows:
    _refresh_rule_row_live(row, reader)
  for row in _lose_rule_rows:
    _refresh_rule_row_live(row, reader)

  # Update Memory Explorer live values when visible
  if _tabs != null and _tabs.current_tab == 1:
    if not _mem_initialized:
      mem_snapshot_reset()
    _refresh_memory_display_live()


func _build_ui() -> void:
  var outer := VBoxContainer.new()
  outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
  outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  outer.add_theme_constant_override("separation", 8)
  add_child(outer)

  var header := Label.new()
  header.text = "Challenge Creator Studio"
  header.add_theme_font_size_override("font_size", 18)
  outer.add_child(header)

  _rom_info_label = Label.new()
  _rom_info_label.text = "No ROM loaded yet."
  _rom_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _rom_info_label.add_theme_font_size_override("font_size", 11)
  _rom_info_label.modulate = Color(0.68, 0.78, 0.92)
  outer.add_child(_rom_info_label)

  _build_playback_bar(outer)

  _tabs = TabContainer.new()
  _tabs.name = "StudioTabs"
  _tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _tabs.tab_changed.connect(func(tab_idx: int) -> void:
    release_studio_focus()
    if tab_idx == 1 and _host != null and _host.is_running():
      _update_memory_header()
      if not _mem_initialized:
        mem_snapshot_reset()
      _refresh_memory_display_live()
  )
  outer.add_child(_tabs)

  var scroll := ScrollContainer.new()
  scroll.name = "Challenge"
  scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _tabs.add_child(scroll)

  var vbox := VBoxContainer.new()
  vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  vbox.add_theme_constant_override("separation", 10)
  scroll.add_child(vbox)

  # Metadata
  vbox.add_child(_make_section_label("1. Challenge Info"))

  _name_edit = LineEdit.new()
  _name_edit.name = "ChallengeNameEdit"
  _name_edit.placeholder_text = "Challenge Name (e.g. World 1-1: Fast Mushroom)"
  _name_edit.text_changed.connect(_on_name_changed)
  vbox.add_child(_name_edit)

  _filename_label = Label.new()
  _filename_label.text = "File: custom-challenge.challenge"
  _filename_label.add_theme_font_size_override("font_size", 11)
  _filename_label.modulate = Color(0.62, 0.67, 0.76)
  vbox.add_child(_filename_label)

  _details_edit = TextEdit.new()
  _details_edit.name = "ChallengeDetailsEdit"
  _details_edit.placeholder_text = "Details / instructions shown in the popup..."
  _details_edit.custom_minimum_size = Vector2(0, 68)
  _details_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
  vbox.add_child(_details_edit)

  var tl_row := HBoxContainer.new()
  tl_row.add_theme_constant_override("separation", 8)
  vbox.add_child(tl_row)

  var tl_lbl := Label.new()
  tl_lbl.text = "Time Limit (optional):"
  tl_row.add_child(tl_lbl)

  _time_limit_edit = LineEdit.new()
  _time_limit_edit.name = "TimeLimitEdit"
  _time_limit_edit.placeholder_text = "e.g. 15s (blank = none)"
  _time_limit_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  tl_row.add_child(_time_limit_edit)

  vbox.add_child(HSeparator.new())

  # Capture State & Art
  vbox.add_child(_make_section_label("2. Capture Starting State & Art"))

  var state_row := HBoxContainer.new()
  state_row.add_theme_constant_override("separation", 8)
  vbox.add_child(state_row)

  var cap_state_btn := Button.new()
  cap_state_btn.name = "CaptureStateButton"
  cap_state_btn.text = "Capture Start State"
  cap_state_btn.focus_mode = Control.FOCUS_NONE
  cap_state_btn.pressed.connect(capture_starting_state)
  state_row.add_child(cap_state_btn)

  _jump_state_btn = Button.new()
  _jump_state_btn.name = "JumpStateButton"
  _jump_state_btn.text = "Jump to State"
  _jump_state_btn.focus_mode = Control.FOCUS_NONE
  _jump_state_btn.disabled = true
  _jump_state_btn.pressed.connect(func() -> void:
    if not _captured_state.is_empty():
      state_jump_requested.emit(_captured_state)
  )
  state_row.add_child(_jump_state_btn)

  _state_status_label = Label.new()
  _state_status_label.add_theme_font_size_override("font_size", 12)
  vbox.add_child(_state_status_label)

  # Reusable Editor Save States
  var ed_hdr := HBoxContainer.new()
  ed_hdr.add_theme_constant_override("separation", 6)
  vbox.add_child(ed_hdr)

  var ed_lbl := Label.new()
  ed_lbl.text = "Reusable Editor States"
  ed_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  ed_lbl.add_theme_font_size_override("font_size", 12)
  ed_lbl.modulate = Color(0.72, 0.84, 0.96)
  ed_hdr.add_child(ed_lbl)

  var choose_state_btn := Button.new()
  choose_state_btn.name = "ChooseEditorStateButton"
  choose_state_btn.text = "Choose State..."
  choose_state_btn.focus_mode = Control.FOCUS_NONE
  choose_state_btn.pressed.connect(func() -> void: open_state_picker_requested.emit())
  ed_hdr.add_child(choose_state_btn)

  var ed_save_row := HBoxContainer.new()
  ed_save_row.add_theme_constant_override("separation", 6)
  vbox.add_child(ed_save_row)

  _editor_state_name_edit = LineEdit.new()
  _editor_state_name_edit.name = "EditorStateNameEdit"
  _editor_state_name_edit.placeholder_text = "State name (e.g. Level 1-2 Start)"
  _editor_state_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _editor_state_name_edit.text_submitted.connect(func(_t: String) -> void: save_reusable_editor_state())
  ed_save_row.add_child(_editor_state_name_edit)

  var save_ed_btn := Button.new()
  save_ed_btn.name = "SaveEditorStateButton"
  save_ed_btn.text = "Save State"
  save_ed_btn.focus_mode = Control.FOCUS_NONE
  save_ed_btn.pressed.connect(func() -> void: save_reusable_editor_state())
  ed_save_row.add_child(save_ed_btn)

  _editor_state_status_label = Label.new()
  _editor_state_status_label.name = "EditorStateStatusLabel"
  _editor_state_status_label.add_theme_font_size_override("font_size", 11)
  _editor_state_status_label.modulate = Color(0.65, 0.72, 0.82)
  _editor_state_status_label.visible = false
  vbox.add_child(_editor_state_status_label)

  _editor_states_box = VBoxContainer.new()
  _editor_states_box.name = "EditorStatesListBox"
  _editor_states_box.add_theme_constant_override("separation", 4)
  vbox.add_child(_editor_states_box)

  var art_row := HBoxContainer.new()
  art_row.add_theme_constant_override("separation", 8)
  vbox.add_child(art_row)

  var cap_icon_btn := Button.new()
  cap_icon_btn.name = "CaptureIconButton"
  cap_icon_btn.text = "Capture Icon"
  cap_icon_btn.focus_mode = Control.FOCUS_NONE
  cap_icon_btn.pressed.connect(capture_icon_from_screen)
  art_row.add_child(cap_icon_btn)

  var cap_banner_btn := Button.new()
  cap_banner_btn.name = "CaptureBannerButton"
  cap_banner_btn.text = "Capture Banner"
  cap_banner_btn.focus_mode = Control.FOCUS_NONE
  cap_banner_btn.pressed.connect(capture_banner_from_screen)
  art_row.add_child(cap_banner_btn)

  var preview_row := HBoxContainer.new()
  preview_row.add_theme_constant_override("separation", 10)
  vbox.add_child(preview_row)

  _icon_preview = TextureRect.new()
  _icon_preview.custom_minimum_size = Vector2(64, 64)
  _icon_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  _icon_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  _icon_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
  preview_row.add_child(_icon_preview)

  _banner_preview = TextureRect.new()
  _banner_preview.custom_minimum_size = Vector2(170, 64)
  _banner_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  _banner_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  _banner_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
  preview_row.add_child(_banner_preview)

  _update_capture_labels()

  vbox.add_child(HSeparator.new())

  # Live RAM expression watcher
  vbox.add_child(_make_section_label("3. Live RAM Expression Tester"))

  _watch_edit = LineEdit.new()
  _watch_edit.name = "RamWatchEdit"
  _watch_edit.placeholder_text = "e.g. $0756 == 0x01  or  ($006D << 8) | $0086"
  _watch_edit.text_changed.connect(_on_watch_expr_changed)
  vbox.add_child(_watch_edit)

  _watch_result_label = Label.new()
  _watch_result_label.name = "RamWatchResult"
  _watch_result_label.text = "Enter an expression to watch live RAM."
  _watch_result_label.add_theme_font_size_override("font_size", 12)
  _watch_result_label.modulate = Color(0.65, 0.7, 0.78)
  vbox.add_child(_watch_result_label)

  vbox.add_child(HSeparator.new())

  # Win rules
  var win_hdr := HBoxContainer.new()
  vbox.add_child(win_hdr)
  var win_lbl := _make_section_label("4. Win Rules (ALL must match)")
  win_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  win_hdr.add_child(win_lbl)
  var add_win_btn := Button.new()
  add_win_btn.name = "AddWinRuleButton"
  add_win_btn.text = "+ Win Rule"
  add_win_btn.focus_mode = Control.FOCUS_NONE
  add_win_btn.pressed.connect(func() -> void: add_rule_row(true))
  win_hdr.add_child(add_win_btn)

  _win_rules_box = VBoxContainer.new()
  _win_rules_box.add_theme_constant_override("separation", 6)
  vbox.add_child(_win_rules_box)

  # Lose rules
  var lose_hdr := HBoxContainer.new()
  vbox.add_child(lose_hdr)
  var lose_lbl := _make_section_label("5. Lose Rules (ANY fails run)")
  lose_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  lose_hdr.add_child(lose_lbl)
  var add_lose_btn := Button.new()
  add_lose_btn.name = "AddLoseRuleButton"
  add_lose_btn.text = "+ Lose Rule"
  add_lose_btn.focus_mode = Control.FOCUS_NONE
  add_lose_btn.pressed.connect(func() -> void: add_rule_row(false))
  lose_hdr.add_child(add_lose_btn)

  _lose_rules_box = VBoxContainer.new()
  _lose_rules_box.add_theme_constant_override("separation", 6)
  vbox.add_child(_lose_rules_box)

  # Start with one blank Win rule so the form is immediately clear
  add_rule_row(true)

  vbox.add_child(HSeparator.new())

  # Export actions
  var exp_row := HBoxContainer.new()
  exp_row.add_theme_constant_override("separation", 8)
  vbox.add_child(exp_row)

  _export_btn = Button.new()
  _export_btn.name = "ExportChallengeButton"
  _export_btn.text = "Export..."
  _export_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _export_btn.focus_mode = Control.FOCUS_NONE
  _export_btn.pressed.connect(func() -> void: export_choice_requested.emit())
  exp_row.add_child(_export_btn)

  _test_play_btn = Button.new()
  _test_play_btn.name = "TestPlayChallengeButton"
  _test_play_btn.text = "Play Exported"
  _test_play_btn.focus_mode = Control.FOCUS_NONE
  _test_play_btn.disabled = true
  _test_play_btn.pressed.connect(func() -> void:
    if not _last_exported_path.is_empty() and not _rom_path.is_empty():
      test_challenge_requested.emit(_last_exported_path, _rom_path)
  )
  exp_row.add_child(_test_play_btn)

  _export_status_label = Label.new()
  _export_status_label.name = "ExportStatusLabel"
  _export_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _export_status_label.add_theme_font_size_override("font_size", 12)
  vbox.add_child(_export_status_label)

  _build_memory_tab()


func _build_playback_bar(parent: VBoxContainer) -> void:
  var bar := PanelContainer.new()
  bar.name = "StudioPlaybackBar"
  var bstyle := StyleBoxFlat.new()
  bstyle.bg_color = Color("#1c2130")
  bstyle.border_color = Color("#313a52")
  bstyle.set_border_width_all(1)
  bstyle.set_corner_radius_all(6)
  bstyle.set_content_margin_all(7)
  bar.add_theme_stylebox_override("panel", bstyle)
  parent.add_child(bar)

  var pvbox := VBoxContainer.new()
  pvbox.add_theme_constant_override("separation", 5)
  bar.add_child(pvbox)

  var speed_row := HBoxContainer.new()
  speed_row.add_theme_constant_override("separation", 3)
  pvbox.add_child(speed_row)

  _speed_buttons.clear()
  for scale_val in SPEED_PRESETS:
    var pct := int(round(scale_val * 100.0))
    var sbtn := Button.new()
    sbtn.name = "Speed%dButton" % pct
    sbtn.text = "%d%%" % pct
    sbtn.add_theme_font_size_override("font_size", 11)
    sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var captured_scale := scale_val
    sbtn.pressed.connect(func() -> void: speed_scale_selected.emit(captured_scale))
    speed_row.add_child(sbtn)
    _speed_buttons[captured_scale] = sbtn

  var row2 := HBoxContainer.new()
  row2.add_theme_constant_override("separation", 4)
  pvbox.add_child(row2)

  _pause_btn = Button.new()
  _pause_btn.name = "StudioPauseButton"
  _pause_btn.text = "Pause"
  _pause_btn.custom_minimum_size = Vector2(52, 0)
  _pause_btn.pressed.connect(func() -> void: pause_toggle_requested.emit())
  row2.add_child(_pause_btn)

  _step_btn = Button.new()
  _step_btn.name = "StudioStepFrameButton"
  _step_btn.text = "+1f"
  _step_btn.tooltip_text = "Step forward 1 frame (.)"
  _step_btn.pressed.connect(func() -> void: step_frame_requested.emit())
  row2.add_child(_step_btn)

  _hold_rewind_btn = Button.new()
  _hold_rewind_btn.name = "StudioHoldRewindButton"
  _hold_rewind_btn.text = "⏪ Rewind"
  _hold_rewind_btn.tooltip_text = "Hold to rewind (Backspace)"
  _hold_rewind_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _hold_rewind_btn.button_down.connect(func() -> void:
    release_studio_focus()
    rewind_hold_changed.emit(true)
  )
  _hold_rewind_btn.button_up.connect(func() -> void:
    rewind_hold_changed.emit(false)
  )
  row2.add_child(_hold_rewind_btn)

  var rw1_btn := Button.new()
  rw1_btn.name = "StudioRewind1sButton"
  rw1_btn.text = "-1s"
  rw1_btn.pressed.connect(func() -> void: rewind_burst_requested.emit(1.0))
  row2.add_child(rw1_btn)

  var rw3_btn := Button.new()
  rw3_btn.name = "StudioRewind3sButton"
  rw3_btn.text = "-3s"
  rw3_btn.pressed.connect(func() -> void: rewind_burst_requested.emit(3.0))
  row2.add_child(rw3_btn)

  _rewind_buf_label = Label.new()
  _rewind_buf_label.name = "StudioRewindBufLabel"
  _rewind_buf_label.text = "0.0s"
  _rewind_buf_label.custom_minimum_size = Vector2(36, 0)
  _rewind_buf_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
  _rewind_buf_label.add_theme_font_size_override("font_size", 11)
  _rewind_buf_label.modulate = Color(0.68, 0.82, 0.92)
  row2.add_child(_rewind_buf_label)

  var hint := Label.new()
  hint.text = "Keys: P Pause · . +1f · Backspace Rewind · [ / ] Speed"
  hint.add_theme_font_size_override("font_size", 10)
  hint.modulate = Color(0.58, 0.64, 0.74)
  pvbox.add_child(hint)

  set_playback_state(false, 1.0, false, 0.0)


func set_playback_state(paused: bool, speed_scale: float, rewinding: bool, rewind_buf_sec: float) -> void:
  if _pause_btn != null:
    _pause_btn.text = "Play" if paused else "Pause"
    _pause_btn.modulate = Color(1.0, 0.82, 0.4) if paused else Color.WHITE
  for scale_key in _speed_buttons:
    var btn: Button = _speed_buttons[scale_key]
    var sk := float(scale_key)
    var is_active := absf(sk - speed_scale) < 0.01
    if is_active:
      if sk > 1.01:
        btn.modulate = Color(1.0, 0.78, 0.35)
      elif sk < 0.99:
        btn.modulate = Color(0.45, 0.9, 1.0)
      else:
        btn.modulate = Color(0.45, 0.95, 0.62)
    else:
      btn.modulate = Color(0.75, 0.78, 0.85)
  if _hold_rewind_btn != null:
    _hold_rewind_btn.modulate = Color(0.45, 0.95, 0.85) if rewinding else Color.WHITE
  if _rewind_buf_label != null:
    _rewind_buf_label.text = "%.1fs" % maxf(0.0, rewind_buf_sec)


func _build_memory_tab() -> void:
  var mem_root := VBoxContainer.new()
  mem_root.name = "Memory"
  mem_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
  mem_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  mem_root.add_theme_constant_override("separation", 8)
  _tabs.add_child(mem_root)

  _mem_info_label = Label.new()
  _mem_info_label.name = "MemoryInfoLabel"
  _mem_info_label.text = "Load a ROM to inspect live memory."
  _mem_info_label.add_theme_font_size_override("font_size", 12)
  _mem_info_label.modulate = Color(0.68, 0.82, 0.96)
  mem_root.add_child(_mem_info_label)

  # Quick Peek row
  var peek_row := HBoxContainer.new()
  peek_row.add_theme_constant_override("separation", 6)
  mem_root.add_child(peek_row)

  _mem_peek_edit = LineEdit.new()
  _mem_peek_edit.name = "MemoryPeekEdit"
  _mem_peek_edit.placeholder_text = "Peek hex addr (e.g. $0756, 7E187A, FF99)"
  _mem_peek_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _mem_peek_edit.text_submitted.connect(func(_t: String) -> void: mem_peek_from_edit())
  peek_row.add_child(_mem_peek_edit)

  var peek_btn := Button.new()
  peek_btn.name = "MemoryPeekButton"
  peek_btn.text = "Peek 16B"
  peek_btn.focus_mode = Control.FOCUS_NONE
  peek_btn.pressed.connect(mem_peek_from_edit)
  peek_row.add_child(peek_btn)

  # RAM Search filter row 1
  var f1 := HBoxContainer.new()
  f1.add_theme_constant_override("separation", 6)
  mem_root.add_child(f1)

  var snap_btn := Button.new()
  snap_btn.name = "MemorySnapshotButton"
  snap_btn.text = "Reset / Snap"
  snap_btn.focus_mode = Control.FOCUS_NONE
  snap_btn.pressed.connect(mem_snapshot_reset)
  f1.add_child(snap_btn)

  var chg_btn := Button.new()
  chg_btn.name = "MemoryChangedButton"
  chg_btn.text = "Changed"
  chg_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  chg_btn.focus_mode = Control.FOCUS_NONE
  chg_btn.pressed.connect(func() -> void: mem_filter("changed"))
  f1.add_child(chg_btn)

  var unchg_btn := Button.new()
  unchg_btn.name = "MemoryUnchangedButton"
  unchg_btn.text = "Unchanged"
  unchg_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  unchg_btn.focus_mode = Control.FOCUS_NONE
  unchg_btn.pressed.connect(func() -> void: mem_filter("unchanged"))
  f1.add_child(unchg_btn)

  # RAM Search filter row 2
  var f2 := HBoxContainer.new()
  f2.add_theme_constant_override("separation", 6)
  mem_root.add_child(f2)

  var inc_btn := Button.new()
  inc_btn.name = "MemoryIncreasedButton"
  inc_btn.text = "Inc (+)"
  inc_btn.focus_mode = Control.FOCUS_NONE
  inc_btn.pressed.connect(func() -> void: mem_filter("increased"))
  f2.add_child(inc_btn)

  var dec_btn := Button.new()
  dec_btn.name = "MemoryDecreasedButton"
  dec_btn.text = "Dec (-)"
  dec_btn.focus_mode = Control.FOCUS_NONE
  dec_btn.pressed.connect(func() -> void: mem_filter("decreased"))
  f2.add_child(dec_btn)

  _mem_val_edit = LineEdit.new()
  _mem_val_edit.name = "MemoryValueEdit"
  _mem_val_edit.placeholder_text = "val / 0x.."
  _mem_val_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _mem_val_edit.text_submitted.connect(func(_t: String) -> void: mem_filter_equals_from_edit())
  f2.add_child(_mem_val_edit)

  var eq_btn := Button.new()
  eq_btn.name = "MemoryEqualsButton"
  eq_btn.text = "= Val"
  eq_btn.focus_mode = Control.FOCUS_NONE
  eq_btn.pressed.connect(mem_filter_equals_from_edit)
  f2.add_child(eq_btn)

  _mem_status_label = Label.new()
  _mem_status_label.name = "MemoryStatusLabel"
  _mem_status_label.text = "Take a snapshot, act in-game, then filter."
  _mem_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _mem_status_label.add_theme_font_size_override("font_size", 11)
  _mem_status_label.modulate = Color(0.75, 0.8, 0.88)
  mem_root.add_child(_mem_status_label)

  var mem_scroll := ScrollContainer.new()
  mem_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  mem_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  mem_root.add_child(mem_scroll)

  _mem_rows_box = VBoxContainer.new()
  _mem_rows_box.name = "MemoryRowsBox"
  _mem_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _mem_rows_box.add_theme_constant_override("separation", 4)
  mem_scroll.add_child(_mem_rows_box)


func _reset_memory_explorer_state() -> void:
  _mem_prev_snapshot = PackedByteArray()
  _mem_candidates.clear()
  _mem_display_rows.clear()
  _mem_in_peek_mode = false
  _mem_initialized = false
  if _mem_rows_box != null:
    for child in _mem_rows_box.get_children():
      child.queue_free()


func _get_wram_base_address() -> int:
  var c := _core_name.to_lower()
  if c.begins_with("snes9x") or c.begins_with("bsnes") or c.begins_with("mesen-s"):
    return 0x7E0000
  if c.begins_with("gambatte") or c.begins_with("sameboy") or c.begins_with("tgbdual"):
    return 0xC000
  return 0x0000


func _format_bus_address(bus_addr: int) -> String:
  if _get_wram_base_address() >= 0x10000 or bus_addr >= 0x10000:
    return "$%06X" % bus_addr
  return "$%04X" % bus_addr


func _update_memory_header() -> void:
  if _host == null or not _host.is_running():
    _mem_info_label.text = "Load a ROM to inspect live memory."
    return
  var ram_sz := _host.get_ram_size()
  var base := _get_wram_base_address()
  var end_addr := base + maxi(0, ram_sz - 1)
  _mem_info_label.text = "WRAM: %s (%s–%s)" % [
    RomLibrary.format_bytes(ram_sz),
    _format_bus_address(base),
    _format_bus_address(end_addr),
  ]


func mem_snapshot_reset() -> void:
  if _host == null or not _host.is_running():
    _mem_status_label.text = "Load a ROM first."
    return
  var ram_sz := _host.get_ram_size()
  if ram_sz <= 0:
    _mem_status_label.text = "Core reports 0 bytes of WRAM."
    return

  _mem_prev_snapshot = _host.read_ram_bytes(0, ram_sz)
  _mem_candidates.clear()
  _mem_in_peek_mode = false
  _mem_initialized = true
  _update_memory_header()

  # Display first MAX_MEM_ROWS non-zero addresses initially so the author immediately sees live data.
  var base := _get_wram_base_address()
  var preview: Array[Dictionary] = []
  for i in range(_mem_prev_snapshot.size()):
    if _mem_prev_snapshot[i] != 0:
      preview.append({ "bus_addr": base + i, "offset": i, "prev": int(_mem_prev_snapshot[i]) })
      if preview.size() >= MAX_MEM_ROWS:
        break
  _mem_status_label.text = "Baseline snapshot: %d addresses. Act in-game, then click Changed / Inc / = Val." % ram_sz
  _rebuild_memory_rows(preview)


func mem_filter(mode: String, target_val: int = -1) -> int:
  if _host == null or not _host.is_running():
    _mem_status_label.text = "Load a ROM first."
    return 0
  var ram_sz := _host.get_ram_size()
  if ram_sz <= 0:
    return 0

  var cur_ram := _host.read_ram_bytes(0, ram_sz)
  if _mem_prev_snapshot.size() != cur_ram.size():
    _mem_prev_snapshot = cur_ram.duplicate()
    _mem_candidates.clear()
    _mem_in_peek_mode = false
    _mem_initialized = true

  var base := _get_wram_base_address()
  var next_candidates: Array[Dictionary] = []

  if _mem_candidates.is_empty() and not _mem_in_peek_mode:
    for i in range(cur_ram.size()):
      var prev_v := int(_mem_prev_snapshot[i])
      var cur_v := int(cur_ram[i])
      if _matches_mem_filter(mode, prev_v, cur_v, target_val):
        next_candidates.append({ "bus_addr": base + i, "offset": i, "prev": cur_v })
  else:
    for cand in _mem_candidates:
      var idx: int = int(cand["offset"])
      var prev_v: int = int(cand["prev"])
      var cur_v: int = int(cur_ram[idx]) if (idx >= 0 and idx < cur_ram.size()) else _host.read_ram_u8(int(cand["bus_addr"]))
      if _matches_mem_filter(mode, prev_v, cur_v, target_val):
        next_candidates.append({ "bus_addr": int(cand["bus_addr"]), "offset": idx, "prev": cur_v })

  _mem_prev_snapshot = cur_ram
  _mem_candidates = next_candidates
  _mem_in_peek_mode = false
  _mem_initialized = true

  var showing := mini(next_candidates.size(), MAX_MEM_ROWS)
  _mem_status_label.text = "Filter '%s': %d match(es) (showing %d)" % [mode, next_candidates.size(), showing]
  _rebuild_memory_rows(next_candidates.slice(0, showing))
  return next_candidates.size()


func mem_filter_equals_from_edit() -> void:
  var raw := _mem_val_edit.text.strip_edges()
  var parsed := _parse_user_int(raw)
  if parsed < 0 or parsed > 255:
    _mem_status_label.text = "Enter a byte value 0..255 (or 0x00..0xFF)."
    return
  mem_filter("equals", parsed)


func mem_peek_from_edit() -> void:
  if _host == null or not _host.is_running():
    _mem_status_label.text = "Load a ROM first."
    return
  var raw := _mem_peek_edit.text.strip_edges()
  var start_addr := _parse_hex_address(raw)
  if start_addr < 0:
    _mem_status_label.text = "Enter a valid hex address (e.g. $0756 or 7E187A)."
    return
  var rows: Array[Dictionary] = []
  for i in range(16):
    var addr := start_addr + i
    var v := _host.read_ram_u8(addr)
    if v >= 0:
      rows.append({ "bus_addr": addr, "offset": -1, "prev": v })
  _mem_candidates = rows
  _mem_in_peek_mode = true
  _mem_initialized = true
  _mem_status_label.text = "Peeking %d bytes starting at %s" % [rows.size(), _format_bus_address(start_addr)]
  _rebuild_memory_rows(rows)


static func _matches_mem_filter(mode: String, prev_v: int, cur_v: int, target_val: int) -> bool:
  match mode:
    "changed":
      return cur_v != prev_v
    "unchanged":
      return cur_v == prev_v
    "increased":
      return cur_v > prev_v
    "decreased":
      return cur_v < prev_v
    "equals":
      return cur_v == target_val
  return false


static func _parse_hex_address(raw: String) -> int:
  var s := raw.strip_edges().to_lower()
  if s.begins_with("$"):
    s = s.substr(1)
  elif s.begins_with("0x"):
    s = s.substr(2)
  if s.is_empty() or not s.is_valid_hex_number(false):
    return -1
  return ("0x" + s).hex_to_int()


static func _parse_user_int(raw: String) -> int:
  var s := raw.strip_edges().to_lower()
  if s.is_empty():
    return -1
  if s.begins_with("0x") or s.begins_with("$"):
    return _parse_hex_address(s)
  if s.is_valid_int():
    return s.to_int()
  return -1


func _rebuild_memory_rows(entries: Array[Dictionary]) -> void:
  for child in _mem_rows_box.get_children():
    child.queue_free()
  _mem_display_rows.clear()

  if entries.is_empty():
    var empty := Label.new()
    empty.text = "No matching addresses. Click 'Reset / Snap' to start a new search."
    empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    empty.add_theme_font_size_override("font_size", 11)
    empty.modulate = Color(0.7, 0.72, 0.8)
    _mem_rows_box.add_child(empty)
    return

  for item in entries:
    var bus_addr: int = int(item["bus_addr"])
    var prev_val: int = int(item["prev"])
    var addr_str := _format_bus_address(bus_addr)

    var row_box := HBoxContainer.new()
    row_box.add_theme_constant_override("separation", 4)
    _mem_rows_box.add_child(row_box)

    var addr_lbl := Label.new()
    addr_lbl.text = addr_str
    addr_lbl.custom_minimum_size = Vector2(68, 0)
    addr_lbl.add_theme_font_size_override("font_size", 12)
    addr_lbl.modulate = Color(0.6, 0.85, 1.0)
    row_box.add_child(addr_lbl)

    var val_lbl := Label.new()
    val_lbl.text = "%d (0x%02X)" % [prev_val, prev_val]
    val_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    val_lbl.add_theme_font_size_override("font_size", 12)
    row_box.add_child(val_lbl)

    var watch_btn := Button.new()
    watch_btn.text = "Watch"
    watch_btn.focus_mode = Control.FOCUS_NONE
    watch_btn.pressed.connect(func() -> void: _send_addr_to_watch(addr_str))
    row_box.add_child(watch_btn)

    var win_btn := Button.new()
    win_btn.text = "+Win"
    win_btn.focus_mode = Control.FOCUS_NONE
    win_btn.pressed.connect(func() -> void: _send_addr_to_rule(true, bus_addr, addr_str))
    row_box.add_child(win_btn)

    var lose_btn := Button.new()
    lose_btn.text = "+Lose"
    lose_btn.focus_mode = Control.FOCUS_NONE
    lose_btn.pressed.connect(func() -> void: _send_addr_to_rule(false, bus_addr, addr_str))
    row_box.add_child(lose_btn)

    _mem_display_rows.append({
      "bus_addr": bus_addr,
      "prev": prev_val,
      "val_lbl": val_lbl,
    })
  _apply_click_only_focus(_mem_rows_box)


func _refresh_memory_display_live() -> void:
  if _host == null or not _host.is_running():
    return
  for row in _mem_display_rows:
    var addr: int = int(row["bus_addr"])
    var prev_v: int = int(row["prev"])
    var cur_v := _host.read_ram_u8(addr)
    var lbl: Label = row["val_lbl"]
    if cur_v < 0:
      lbl.text = "--"
      continue
    if cur_v != prev_v:
      lbl.text = "%d→%d (0x%02X)" % [prev_v, cur_v, cur_v]
      lbl.modulate = Color(0.45, 0.95, 0.55)
    else:
      lbl.text = "%d (0x%02X)" % [cur_v, cur_v]
      lbl.modulate = Color(0.85, 0.88, 0.94)


func _send_addr_to_watch(addr_str: String) -> void:
  _watch_edit.text = addr_str
  _on_watch_expr_changed(addr_str)
  _tabs.current_tab = 0


func _send_addr_to_rule(is_win: bool, bus_addr: int, addr_str: String) -> void:
  var cur_v := _host.read_ram_u8(bus_addr) if (_host != null and _host.is_running()) else 0
  var expr := "%s == 0x%02X" % [addr_str, maxi(0, cur_v)]
  if is_win and not _win_rule_rows.is_empty():
    var first_edit: TextEdit = _win_rule_rows[0]["expr_edit"]
    if first_edit.text.strip_edges().is_empty():
      first_edit.text = expr
      var first_name: LineEdit = _win_rule_rows[0]["name_edit"]
      if first_name.text.strip_edges().is_empty():
        first_name.text = "Check " + addr_str
      _compile_rule_row(_win_rule_rows[0])
      _mem_status_label.text = "Added '%s' to Win Rule #1" % expr
      return
  add_rule_row(is_win, "Check " + addr_str, expr, 0, "" if is_win else "Failed!")
  _mem_status_label.text = "Added '%s' to %s Rules" % [expr, "Win" if is_win else "Lose"]


func save_reusable_editor_state(custom_name: String = "") -> Dictionary:
  if _host == null or not _host.is_running() or _rom_path.is_empty():
    _editor_state_status_label.text = "Load a ROM first to save an editor state."
    _editor_state_status_label.modulate = Color(1.0, 0.6, 0.45)
    _editor_state_status_label.visible = true
    return { "ok": false, "error": "No ROM running" }
  var bytes := _host.save_state()
  if bytes.is_empty():
    _editor_state_status_label.text = "Core returned empty save state."
    _editor_state_status_label.modulate = Color(1.0, 0.6, 0.45)
    _editor_state_status_label.visible = true
    return { "ok": false, "error": "Empty save state" }
  var target_name := custom_name.strip_edges()
  if target_name.is_empty() and _editor_state_name_edit != null:
    target_name = _editor_state_name_edit.text.strip_edges()
  var res := StudioStateLibrary.save_editor_state(_rom_path, target_name, bytes)
  if bool(res["ok"]):
    if _editor_state_name_edit != null:
      _editor_state_name_edit.text = ""
    _editor_state_status_label.text = "Saved '%s' (%s)" % [str(res["name"]), RomLibrary.format_bytes(int(res["bytes"]))]
    _editor_state_status_label.modulate = Color(0.5, 0.95, 0.6)
    _editor_state_status_label.visible = true
    refresh_editor_states_list()
  else:
    _editor_state_status_label.text = str(res["error"])
    _editor_state_status_label.modulate = Color(1.0, 0.6, 0.45)
    _editor_state_status_label.visible = true
  return res


func refresh_editor_states_list() -> void:
  if _editor_states_box == null:
    return
  for child in _editor_states_box.get_children():
    child.queue_free()
  if _rom_path.is_empty():
    return
  var saved := StudioStateLibrary.list_editor_states(_rom_path)
  for item in saved:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 4)
    _editor_states_box.add_child(row)

    var name_lbl := Label.new()
    name_lbl.text = "%s (%s)" % [str(item["name"]), RomLibrary.format_bytes(int(item["bytes"]))]
    name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    name_lbl.clip_text = true
    name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    name_lbl.add_theme_font_size_override("font_size", 11)
    name_lbl.modulate = Color(0.82, 0.88, 0.96)
    row.add_child(name_lbl)

    var load_btn := Button.new()
    load_btn.text = "Load"
    var spath := str(item["path"])
    load_btn.pressed.connect(func() -> void: state_file_load_requested.emit(spath))
    row.add_child(load_btn)

    var del_btn := Button.new()
    del_btn.text = "×"
    del_btn.pressed.connect(func() -> void:
      StudioStateLibrary.delete_editor_state(_rom_path, spath)
      refresh_editor_states_list()
    )
    row.add_child(del_btn)
  _apply_click_only_focus(_editor_states_box)


func capture_starting_state() -> bool:
  if _host == null or not _host.is_running():
    _export_status_label.text = "Load a ROM first before capturing a state."
    return false
  var bytes := _host.save_state()
  if bytes.is_empty():
    _export_status_label.text = "Core returned empty save state."
    return false
  _captured_state = bytes
  # Auto-capture icon & banner if the author hasn't captured them yet.
  if _captured_icon == null:
    capture_icon_from_screen()
  if _captured_banner == null:
    capture_banner_from_screen()
  _update_capture_labels()
  return true


func capture_icon_from_screen() -> bool:
  if _host == null or not _host.is_running():
    return false
  var tex := _host.get_texture()
  if tex == null:
    return false
  _captured_icon = ChallengeExporter.capture_icon_from_image(tex.get_image())
  if _captured_icon != null:
    _icon_preview.texture = ImageTexture.create_from_image(_captured_icon)
    return true
  return false


func capture_banner_from_screen() -> bool:
  if _host == null or not _host.is_running():
    return false
  var tex := _host.get_texture()
  if tex == null:
    return false
  _captured_banner = ChallengeExporter.capture_banner_from_image(tex.get_image())
  if _captured_banner != null:
    _banner_preview.texture = ImageTexture.create_from_image(_captured_banner)
    return true
  return false


func add_rule_row(is_win: bool, initial_name: String = "", initial_exprs: String = "", initial_delay: int = 0, initial_msg: String = "") -> Dictionary:
  var card := PanelContainer.new()
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#1e2230")
  style.border_color = Color("#345947") if is_win else Color("#6b3838")
  style.set_border_width_all(1)
  style.set_corner_radius_all(5)
  style.set_content_margin_all(8)
  card.add_theme_stylebox_override("panel", style)

  var rvbox := VBoxContainer.new()
  rvbox.add_theme_constant_override("separation", 4)
  card.add_child(rvbox)

  var top := HBoxContainer.new()
  top.add_theme_constant_override("separation", 6)
  rvbox.add_child(top)

  var name_edit := LineEdit.new()
  name_edit.placeholder_text = "Win rule name" if is_win else "Lose rule name"
  name_edit.text = initial_name
  name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  top.add_child(name_edit)

  var delay_spin := SpinBox.new()
  delay_spin.min_value = 0
  delay_spin.max_value = 600
  delay_spin.value = initial_delay
  delay_spin.prefix = "delay:"
  delay_spin.suffix = "f"
  delay_spin.custom_minimum_size = Vector2(96, 0)
  top.add_child(delay_spin)

  var rm_btn := Button.new()
  rm_btn.text = "×"
  rm_btn.focus_mode = Control.FOCUS_NONE
  top.add_child(rm_btn)

  var msg_edit: LineEdit = null
  var effect_opt: OptionButton = null
  var rewind_edit: LineEdit = null
  if not is_win:
    msg_edit = LineEdit.new()
    msg_edit.placeholder_text = "Lose message (e.g. You died!)"
    msg_edit.text = initial_msg
    rvbox.add_child(msg_edit)

    var eff_row := HBoxContainer.new()
    eff_row.add_theme_constant_override("separation", 6)
    rvbox.add_child(eff_row)

    var eff_lbl := Label.new()
    eff_lbl.text = "Effect:"
    eff_lbl.add_theme_font_size_override("font_size", 12)
    eff_row.add_child(eff_lbl)

    effect_opt = OptionButton.new()
    effect_opt.add_item("Fail", 0)
    effect_opt.add_item("Rewind", 1)
    effect_opt.add_item("Prevent Win", 2)
    effect_opt.focus_mode = Control.FOCUS_NONE
    eff_row.add_child(effect_opt)

    rewind_edit = LineEdit.new()
    rewind_edit.placeholder_text = "3s"
    rewind_edit.text = "3s"
    rewind_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    rewind_edit.visible = false
    eff_row.add_child(rewind_edit)

    effect_opt.item_selected.connect(func(idx: int) -> void:
      rewind_edit.visible = (idx == 1)
    )

  var expr_edit := TextEdit.new()
  expr_edit.placeholder_text = "Expressions (1 per line, OR'd), e.g.\n$0756 == 0x01"
  expr_edit.text = initial_exprs
  expr_edit.custom_minimum_size = Vector2(0, 48)
  rvbox.add_child(expr_edit)

  var status_lbl := Label.new()
  status_lbl.add_theme_font_size_override("font_size", 11)
  status_lbl.text = "Enter at least one expression"
  status_lbl.modulate = Color(0.65, 0.7, 0.78)
  rvbox.add_child(status_lbl)

  var row := {
    "card": card,
    "is_win": is_win,
    "name_edit": name_edit,
    "msg_edit": msg_edit,
    "effect_opt": effect_opt,
    "rewind_edit": rewind_edit,
    "delay_spin": delay_spin,
    "expr_edit": expr_edit,
    "status_lbl": status_lbl,
    "compiled": [],
    "error": "",
  }

  expr_edit.text_changed.connect(func() -> void: _compile_rule_row(row))
  rm_btn.pressed.connect(func() -> void:
    card.queue_free()
    if is_win:
      _win_rule_rows.erase(row)
    else:
      _lose_rule_rows.erase(row)
  )

  if is_win:
    _win_rules_box.add_child(card)
    _win_rule_rows.append(row)
  else:
    _lose_rules_box.add_child(card)
    _lose_rule_rows.append(row)

  _compile_rule_row(row)
  _apply_click_only_focus(card)
  return row


func build_challenge_data() -> ChallengeData:
  var ch := ChallengeData.new()
  ch.name = _name_edit.text.strip_edges()
  ch.id = ChallengeExporter.slugify(ch.name)
  ch.details = _details_edit.text.strip_edges()
  ch.core = _core_name
  ch.rom_description = RomLibrary.get_rom_display_name(_rom_path)
  ch.rom_sha256 = _rom_sha256
  ch.starting_state = _captured_state

  var tl_text := _time_limit_edit.text.strip_edges()
  if not tl_text.is_empty():
    ch.time_limit_seconds = ChallengeLoader.parse_duration_seconds(tl_text)

  ch.win_rules = _collect_rules(_win_rule_rows, false)
  ch.lose_rules = _collect_rules(_lose_rule_rows, true)
  return ch


func export_current_challenge(custom_dest_path: String = "") -> Dictionary:
  return export_current_challenge_as_zip(custom_dest_path)


func export_current_challenge_as_zip(custom_dest_path: String = "") -> Dictionary:
  var ch := build_challenge_data()
  var dest := custom_dest_path
  if dest.is_empty():
    var slug := ChallengeExporter.slugify(ch.name)
    var base_dir := AppState.storage.get_challenge_directory()
    dest = base_dir.path_join(slug + ".challenge")
    # If an unpacked folder already exists at <slug>.challenge/, write <slug>.challenge.zip instead.
    if DirAccess.dir_exists_absolute(dest):
      dest = base_dir.path_join(slug + ".challenge.zip")

  var res := ChallengeExporter.export_challenge(ch, dest, _captured_icon, _captured_banner)
  if bool(res["ok"]):
    _last_exported_path = dest
    _test_play_btn.disabled = false
    _export_status_label.text = "Shared zip: %s (%s)" % [dest.get_file(), RomLibrary.format_bytes(int(res["bytes"]))]
    _export_status_label.modulate = Color(0.5, 0.95, 0.6)
  else:
    _export_status_label.text = str(res["error"])
    _export_status_label.modulate = Color(1.0, 0.55, 0.45)
  return res


func export_current_challenge_as_directory(custom_dest_dir: String = "") -> Dictionary:
  var ch := build_challenge_data()
  var dest := custom_dest_dir
  if dest.is_empty():
    var slug := ChallengeExporter.slugify(ch.name)
    dest = AppState.storage.get_challenge_directory().path_join(slug + ".challenge")

  var res := ChallengeExporter.export_challenge_directory(ch, dest, _captured_icon, _captured_banner)
  if bool(res["ok"]):
    _last_exported_path = dest
    _test_play_btn.disabled = false
    _export_status_label.text = "Saved folder: %s/ (%s)" % [dest.get_file(), RomLibrary.format_bytes(int(res["bytes"]))]
    _export_status_label.modulate = Color(0.5, 0.95, 0.6)
  else:
    _export_status_label.text = str(res["error"])
    _export_status_label.modulate = Color(1.0, 0.55, 0.45)
  return res


func _collect_rules(rows: Array[Dictionary], include_message: bool) -> Array[Dictionary]:
  var out: Array[Dictionary] = []
  for row in rows:
    var expr_text: String = (row["expr_edit"] as TextEdit).text
    var values: Array[String] = []
    for line in expr_text.replace("\r\n", "\n").split("\n"):
      var clean := line.strip_edges()
      if not clean.is_empty():
        values.append(clean)
    if values.is_empty():
      continue
    var rname := (row["name_edit"] as LineEdit).text.strip_edges()
    if rname.is_empty():
      rname = "Rule"
    var entry := {
      "name": rname,
      "delay": int((row["delay_spin"] as SpinBox).value),
      "values": values,
    }
    if include_message:
      var msg_edit: LineEdit = row["msg_edit"]
      var msg := msg_edit.text.strip_edges() if msg_edit != null else ""
      entry["message"] = msg if not msg.is_empty() else rname
      var eff_opt: OptionButton = row.get("effect_opt", null)
      var eff_idx := eff_opt.selected if eff_opt != null else 0
      if eff_idx == 1:
        entry["effect"] = "rewind"
        var rw_edit: LineEdit = row.get("rewind_edit", null)
        var rw_sec := ChallengeLoader.parse_duration_seconds(rw_edit.text) if rw_edit != null else 3.0
        entry["rewind_seconds"] = rw_sec if rw_sec > 0.0 else 3.0
      elif eff_idx == 2:
        entry["effect"] = "prevent-win"
        entry["rewind_seconds"] = 0.0
      else:
        entry["effect"] = "fail"
        entry["rewind_seconds"] = 0.0
    out.append(entry)
  return out


func _compile_rule_row(row: Dictionary) -> void:
  var expr_text: String = (row["expr_edit"] as TextEdit).text
  var compiled: Array[Dictionary] = []
  var err := ""
  for line in expr_text.replace("\r\n", "\n").split("\n"):
    var clean := line.strip_edges()
    if clean.is_empty():
      continue
    var res := RuleEvaluator.compile(clean)
    if res["ok"]:
      compiled.append(res["ast"])
    else:
      err = "%s (%s)" % [str(res["error"]), clean]
      break
  row["compiled"] = compiled
  row["error"] = err
  var lbl: Label = row["status_lbl"]
  if not err.is_empty():
    lbl.text = "✗ %s" % err
    lbl.modulate = Color(1.0, 0.55, 0.45)
  elif compiled.is_empty():
    lbl.text = "Enter at least one expression"
    lbl.modulate = Color(0.65, 0.7, 0.78)
  else:
    lbl.text = "✓ %d expression(s) valid" % compiled.size()
    lbl.modulate = Color(0.55, 0.85, 0.65)


func _refresh_rule_row_live(row: Dictionary, reader: Callable) -> void:
  if not str(row["error"]).is_empty():
    return
  var compiled: Array = row["compiled"]
  if compiled.is_empty():
    return
  var matched := false
  for ast in compiled:
    if RuleEvaluator.evaluate_bool(ast, reader):
      matched = true
      break
  var lbl: Label = row["status_lbl"]
  if matched:
    lbl.text = "● MATCHING NOW (TRUE)"
    lbl.modulate = Color(0.45, 0.95, 0.55) if bool(row["is_win"]) else Color(1.0, 0.55, 0.45)
  else:
    lbl.text = "○ Not matched (false)"
    lbl.modulate = Color(0.65, 0.7, 0.78)


func _on_name_changed(new_text: String) -> void:
  _filename_label.text = "File: %s.challenge" % ChallengeExporter.slugify(new_text)


func _on_watch_expr_changed(new_text: String) -> void:
  var clean := new_text.strip_edges()
  if clean.is_empty():
    _watch_compiled = {}
  else:
    _watch_compiled = RuleEvaluator.compile(clean)


func _update_capture_labels() -> void:
  if _captured_state.is_empty():
    _state_status_label.text = "Start State: Not captured yet"
    _state_status_label.modulate = Color(0.95, 0.75, 0.45)
    _jump_state_btn.disabled = true
  else:
    _state_status_label.text = "Start State: Captured (%s)" % RomLibrary.format_bytes(_captured_state.size())
    _state_status_label.modulate = Color(0.55, 0.92, 0.65)
    _jump_state_btn.disabled = false


static func _make_section_label(text: String) -> Label:
  var lbl := Label.new()
  lbl.text = text
  lbl.add_theme_font_size_override("font_size", 14)
  lbl.modulate = Color(0.85, 0.88, 0.96)
  return lbl
