extends Control


class RewindIconOverlay extends Control:
  var _phase: float = 0.0

  func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_preset(Control.PRESET_FULL_RECT)

  func _process(delta: float) -> void:
    if not visible:
      return
    _phase += delta * 6.5
    queue_redraw()

  func _draw() -> void:
    var c := size * 0.5
    var pulse := 1.0 + 0.05 * sin(_phase)
    var r := minf(size.x, size.y) * 0.17 * pulse

    # Dark frosted circle backdrop for crisp legibility over any game background
    draw_circle(c, r * 1.18, Color(0.04, 0.07, 0.13, 0.68))
    draw_arc(c, r * 1.16, 0.0, TAU, 56, Color(0.45, 0.94, 0.87, 0.85), 4.0, true)

    # Two bold left-pointing rewind triangles (<<)
    var accent := Color("#72efdd")
    var tri_w := r * 0.66
    var tri_h := r * 0.56
    var left_tip := c + Vector2(-r * 0.72, 0.0)
    var tri1 := PackedVector2Array([
      left_tip,
      left_tip + Vector2(tri_w, -tri_h),
      left_tip + Vector2(tri_w, tri_h),
    ])
    var right_tip := c + Vector2(-r * 0.06, 0.0)
    var tri2 := PackedVector2Array([
      right_tip,
      right_tip + Vector2(tri_w, -tri_h),
      right_tip + Vector2(tri_w, tri_h),
    ])
    draw_colored_polygon(tri1, accent)
    draw_colored_polygon(tri2, accent)


const DEFAULT_CORE := "fceumm"
const DEFAULT_NES_ROM_REL := "roms/nes/Super Mario Bros. (World).nes"
const REWIND_SHADER_PATH := "res://shaders/rewind_vhs.gdshader"
const MISSION_FAILED_SHADER_PATH := "res://shaders/mission_failed_washout.gdshader"
const COUNTDOWN_STEP_SECONDS := 0.75
const GO_FADE_SECONDS := 0.45
const RESULT_INPUT_GRACE_MSEC := 350
const HOLD_RESET_SECONDS := 1.5
const CANVAS_FRAME_BORDER := 2
const CHALLENGE_MIN_SIDEBAR_W := 200.0
const CHALLENGE_STAGE_H_PAD := 16.0
const FREE_STAGE_PAD := 8.0

const NES_CORES := ["fceumm", "nestopia", "mesen", "quicknes"]
const SNES_CORES := ["snes9x", "bsnes", "mesen-s"]
const GB_CORES := ["gambatte", "sameboy", "tgbdual"]

const STANDARD_ACTION_TO_BUTTON := {
  "pad_b": LibretroHost.BUTTON_B,
  "pad_y": LibretroHost.BUTTON_Y,
  "pad_select": LibretroHost.BUTTON_SELECT,
  "pad_start": LibretroHost.BUTTON_START,
  "pad_up": LibretroHost.BUTTON_UP,
  "pad_down": LibretroHost.BUTTON_DOWN,
  "pad_left": LibretroHost.BUTTON_LEFT,
  "pad_right": LibretroHost.BUTTON_RIGHT,
  "pad_a": LibretroHost.BUTTON_A,
  "pad_x": LibretroHost.BUTTON_X,
  "pad_l": LibretroHost.BUTTON_L,
  "pad_r": LibretroHost.BUTTON_R,
}

# For SNES, map modern Xbox-style face buttons by physical diamond position:
# South (A) -> SNES B, East (B) -> SNES A, West (X) -> SNES Y, North (Y) -> SNES X.
const SNES_ACTION_TO_BUTTON := {
  "pad_a": LibretroHost.BUTTON_B,
  "pad_b": LibretroHost.BUTTON_A,
  "pad_x": LibretroHost.BUTTON_Y,
  "pad_y": LibretroHost.BUTTON_X,
  "pad_select": LibretroHost.BUTTON_SELECT,
  "pad_start": LibretroHost.BUTTON_START,
  "pad_up": LibretroHost.BUTTON_UP,
  "pad_down": LibretroHost.BUTTON_DOWN,
  "pad_left": LibretroHost.BUTTON_LEFT,
  "pad_right": LibretroHost.BUTTON_RIGHT,
  "pad_l": LibretroHost.BUTTON_L,
  "pad_r": LibretroHost.BUTTON_R,
}

# For NES, both A and B face buttons map to NES A (jump), and X and Y map to NES B (run/fire).
const NES_ACTION_TO_BUTTON := {
  "pad_a": LibretroHost.BUTTON_A,
  "pad_b": LibretroHost.BUTTON_A,
  "pad_x": LibretroHost.BUTTON_B,
  "pad_y": LibretroHost.BUTTON_B,
  "pad_select": LibretroHost.BUTTON_SELECT,
  "pad_start": LibretroHost.BUTTON_START,
  "pad_up": LibretroHost.BUTTON_UP,
  "pad_down": LibretroHost.BUTTON_DOWN,
  "pad_left": LibretroHost.BUTTON_LEFT,
  "pad_right": LibretroHost.BUTTON_RIGHT,
}

@onready var main_content: MarginContainer = $MarginContainer
@onready var audio_player: AudioStreamPlayer = %AudioPlayer
@onready var screen_rect: TextureRect = %ScreenRect
@onready var title_label: Label = %TitleLabel
@onready var status_label: Label = %StatusLabel
@onready var controls_hint_label: Label = %ControlsHintLabel
@onready var back_button: Button = %BackButton
@onready var reset_button: Button = %ResetButton
@onready var open_rom_button: Button = %OpenRomButton
@onready var mute_button: Button = %MuteButton
@onready var save_state_button: Button = %SaveStateButton
@onready var load_state_button: Button = %LoadStateButton
@onready var rom_dialog: FileDialog = %RomFileDialog
@onready var state_dialog: FileDialog = %StateFileDialog

var host: LibretroHost
var _active_challenge: ChallengeData = null
var _active_playlist: PlaylistData = null
var _playlist_challenges: Array[ChallengeData] = []
var _playlist_roms: Array[String] = []
var _playlist_index: int = 0
var _playlist_accumulated_sec: float = 0.0
var _playlist_transitioning: bool = false
var _rule_engine: RuleEngine = null
var _current_core_name: String = DEFAULT_CORE
var _current_rom_path: String = ""
var _active_input_map: Dictionary = NES_ACTION_TO_BUTTON
var _active_console_id: String = InputBindings.CONSOLE_NES
var _active_button_overrides: Dictionary = {}
var _frame_count: int = 0
var _quick_state: PackedByteArray = PackedByteArray()
var _state_dialog_saving: bool = false
var _status_notice: String = ""
var _status_notice_until_msec: int = 0

var _countdown_token: int = 0
var _in_countdown: bool = false
var _rewinding: bool = false
var _rewind_token: int = 0
var _run_active: bool = false
var _run_elapsed_sec: float = 0.0
var _result_showing: bool = false
var _result_is_win: bool = false
var _result_input_ready_msec: int = 0
var _pause_showing: bool = false
var _pause_input_ready_msec: int = 0
var _suppress_overlay_focus_sfx: bool = false
var _score_reset_hold_sec: float = 0.0
var _score_reset_consumed: bool = false

var _timer_label: Label
var _timer_caption_label: Label
var _live_medal_badge: MedalBadge = null
var _game_stage: Control = null
var _game_frame: PanelContainer = null
var _game_frame_style: StyleBoxFlat = null
var _mission_failed_banner: PanelContainer = null
var _mission_failed_label: Label = null
var _mission_failed_active: bool = false
var _last_canvas_tex_size: Vector2i = Vector2i.ZERO
var _challenge_play_split: HBoxContainer = null
var _challenge_left_sidebar: PanelContainer = null
var _challenge_right_sidebar: PanelContainer = null
var _sidebar_icon_frame: PanelContainer = null
var _sidebar_icon_rect: TextureRect = null
var _sidebar_name_label: Label = null
var _sidebar_desc_label: Label = null
var _sidebar_medals_row: HFlowContainer = null
var _sidebar_best_label: Label = null
var _sidebar_top_scores_box: VBoxContainer = null
var _controller_indicator: ControllerIndicator = null
var _cached_best_time_ms: int = -1
var _countdown_overlay: Control
var _countdown_dim: ColorRect
var _countdown_label: Label
const SFX_COUNTDOWN_BEEP_PATH := "res://assets/sfx/countdown_beep.wav"
const SFX_COUNTDOWN_GO_PATH := "res://assets/sfx/countdown_go.wav"
const SFX_WIN_FANFARE_PATH := "res://assets/sfx/win_fanfare.wav"
const SFX_LOSE_TONE_PATH := "res://assets/sfx/lose_tone.wav"
const SFX_MISSION_FAILED_WAH_PATH := "res://assets/sfx/mission_failed_wah.wav"

var _beep_player: AudioStreamPlayer
var _beep_low_wav: AudioStream
var _beep_high_wav: AudioStream
var _win_fanfare_wav: AudioStream
var _lose_tone_wav: AudioStream
var _mission_failed_wah_wav: AudioStream

var _rewind_overlay: RewindIconOverlay = null
var _cheer_overlay: CheerOverlay = null
var _rewind_material: ShaderMaterial = null
var _mission_failed_material: ShaderMaterial = null
var _mission_failed_tween: Tween = null
var _rewind_visual_active: bool = false

var _result_backdrop: ColorRect
var _result_panel: PanelContainer
var _result_title: Label
var _result_medal_row: HBoxContainer
var _result_medal_badge: MedalBadge
var _result_medal_label: Label
var _result_message: Label
var _result_leaderboard_heading: Label
var _result_leaderboard_box: VBoxContainer
var _result_reset_hint: HBoxContainer
var _result_reset_hint_mode: int = 0
var _result_reset_bar: ProgressBar
var _result_retry_btn: Button
var _result_back_btn: Button

var _pause_backdrop: ColorRect
var _pause_panel: PanelContainer
var _pause_subtitle: Label
var _pause_resume_btn: Button
var _pause_retry_btn: Button
var _pause_quit_btn: Button

var _creator_panel: CreatorPanel = null
var _studio_toggle_btn: Button = null

var _state_picker_backdrop: ColorRect = null
var _state_picker_title: Label = null
var _state_picker_list: VBoxContainer = null
var _state_picker_fresh_btn: Button = null
var _state_picker_on_load: bool = false

var _archive_picker_backdrop: ColorRect = null
var _archive_picker_subtitle: Label = null
var _archive_picker_search: LineEdit = null
var _archive_picker_list: VBoxContainer = null
var _archive_picker_cancel_btn: Button = null
var _archive_picker_path: String = ""
var _archive_picker_entries: Array[Dictionary] = []

var _export_choice_backdrop: ColorRect = null
var _export_choice_save_btn: Button = null
var _export_choice_share_btn: Button = null

var _core_downloader: CoreDownloader = null
var _core_modal_backdrop: ColorRect = null
var _core_modal_panel: PanelContainer = null
var _core_modal_title: Label = null
var _core_modal_message: Label = null
var _core_modal_progress_bar: ProgressBar = null
var _core_modal_status: Label = null
var _core_modal_download_btn: Button = null
var _core_modal_back_btn: Button = null
var _pending_core_name: String = ""
var _pending_rom_path: String = ""
var _pending_initial_state: PackedByteArray = PackedByteArray()
var _pending_launch_mode: String = ""
var _pending_core_info: Dictionary = {}

var _unbound_modal_backdrop: ColorRect = null
var _unbound_modal_panel: PanelContainer = null
var _unbound_modal_title: Label = null
var _unbound_modal_message: Label = null
var _unbound_modal_list: VBoxContainer = null
var _unbound_modal_settings_btn: Button = null
var _unbound_modal_play_btn: Button = null
var _unbound_modal_back_btn: Button = null
var _unbound_modal_hint: HBoxContainer = null
var _unbound_button_defs: Array[Dictionary] = []
var _unbound_in_bind_view: bool = false
var _unbound_capturing_key: String = ""
var _unbound_capture_ready_msec: int = 0
var _unbound_launch_mode: String = ""

const STUDIO_SPEED_PRESETS: Array[float] = [0.1, 0.25, 0.5, 1.0, 2.0, 5.0]
const STUDIO_REWIND_MAX_SECONDS := 15.0
const STUDIO_REWIND_INTERVAL_FRAMES := 3
const STUDIO_REWIND_STEP_SEC := 0.032
var _studio_paused: bool = false
var _studio_speed_scale: float = 1.0
var _studio_hold_rewinding: bool = false
var _studio_hold_rewinding_mouse: bool = false
var _studio_hold_rewinding_key: bool = false
var _studio_rewind_accum: float = 0.0
var _studio_was_paused_before_rewind: bool = false


func _ready() -> void:
  # Run input polling before LibretroHost._process steps the core.
  process_priority = -1

  host = LibretroHost.new()
  host.name = "LibretroHost"
  add_child(host)

  screen_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
  screen_rect.texture = host.get_texture()
  screen_rect.gui_input.connect(_on_screen_rect_gui_input)
  _build_game_stage()

  back_button.focus_mode = Control.FOCUS_NONE
  reset_button.focus_mode = Control.FOCUS_NONE
  open_rom_button.focus_mode = Control.FOCUS_NONE
  mute_button.focus_mode = Control.FOCUS_NONE
  save_state_button.focus_mode = Control.FOCUS_NONE
  load_state_button.focus_mode = Control.FOCUS_NONE

  back_button.pressed.connect(_on_back_pressed)
  reset_button.pressed.connect(_on_reset_pressed)
  open_rom_button.pressed.connect(_on_open_rom_pressed)
  mute_button.toggled.connect(_on_mute_toggled)
  save_state_button.pressed.connect(_on_save_state_pressed)
  load_state_button.pressed.connect(_on_load_state_pressed)
  rom_dialog.file_selected.connect(_on_rom_file_selected)
  rom_dialog.canceled.connect(_on_dialog_canceled)
  state_dialog.file_selected.connect(_on_state_file_selected)
  state_dialog.canceled.connect(_on_dialog_canceled)
  host.frame_completed.connect(_on_frame_completed)
  if host.has_signal("av_info_changed"):
    host.connect("av_info_changed", _on_av_info_changed)

  _build_challenge_hud()
  _build_countdown_audio()
  _build_result_overlay()
  _build_pause_overlay()
  _build_studio_state_picker()
  _build_archive_rom_picker()
  _build_studio_export_modal()
  _build_core_missing_modal()
  _build_unbound_buttons_modal()
  _build_rewind_shader()

  if AppState.active_playlist != null and not AppState.active_playlist_challenges.is_empty():
    _active_playlist = AppState.active_playlist
    _playlist_challenges = AppState.active_playlist_challenges.duplicate()
    _playlist_roms = AppState.active_playlist_roms.duplicate()
    _playlist_index = 0
    _playlist_accumulated_sec = 0.0
    _playlist_transitioning = false
    _active_challenge = _playlist_challenges[0]
    _rule_engine = RuleEngine.new(_active_challenge)
    if _rule_engine.has_errors():
      push_warning("SpeedRunner | Rule compile errors: %s" % "; ".join(_rule_engine.compile_errors))
    _set_creator_tools_visible(false)
    _setup_challenge_play_layout()
    _update_timer_label()
    _launch_with_core_check(_active_challenge.core, _playlist_roms[0], PackedByteArray(), "playlist_start")
  elif AppState.active_challenge != null and not AppState.active_rom_path.is_empty():
    _active_challenge = AppState.active_challenge
    _rule_engine = RuleEngine.new(_active_challenge)
    if _rule_engine.has_errors():
      push_warning("SpeedRunner | Rule compile errors: %s" % "; ".join(_rule_engine.compile_errors))
    _set_creator_tools_visible(false)
    _setup_challenge_play_layout()
    _update_timer_label()
    _launch_with_core_check(_active_challenge.core, AppState.active_rom_path, PackedByteArray(), "challenge")
  elif AppState.create_mode:
    _set_creator_tools_visible(true)
    _attach_creator_panel()
    if not AppState.active_rom_path.is_empty():
      _load_selected_rom(AppState.active_rom_path)
    else:
      title_label.text = "Create — Load a ROM to build a challenge"
      status_label.text = "Choose a ROM, play to your start point, then capture state, art, and rules."
      call_deferred("_on_open_rom_pressed")
  elif not AppState.active_rom_path.is_empty():
    _set_creator_tools_visible(true)
    var rom_path := AppState.active_rom_path
    _launch_with_core_check(CoreResolver.infer_core_for_rom(rom_path), rom_path, PackedByteArray(), "direct")
  else:
    _set_creator_tools_visible(true)
    var default_rom := _find_default_rom()
    if not default_rom.is_empty():
      _launch_with_core_check(DEFAULT_CORE, default_rom, PackedByteArray(), "direct")
    else:
      status_label.text = "No default ROM found. Click 'Open ROM...' to load a ROM."
  call_deferred("_update_emulator_canvas_size")


func _exit_tree() -> void:
  var win := get_window()
  if win != null and win.size_changed.is_connected(_update_emulator_canvas_size):
    win.size_changed.disconnect(_update_emulator_canvas_size)


func _process(delta: float) -> void:
  if (_core_modal_backdrop != null and _core_modal_backdrop.visible) or (_unbound_modal_backdrop != null and _unbound_modal_backdrop.visible):
    _set_controller_indicator_mask(0)
    return
  if _pause_showing:
    _set_controller_indicator_mask(0)
    return
  if _result_showing:
    _set_controller_indicator_mask(0)
    _update_score_reset_hold(delta)
    return
  if _rewinding:
    _set_controller_indicator_mask(0)
    if _active_challenge != null and _run_active:
      _run_elapsed_sec += delta
      _update_timer_label()
      if _active_challenge.has_time_limit() and _run_elapsed_sec >= _active_challenge.time_limit_seconds:
        _cancel_rewind()
        _handle_challenge_lose("Time's up!")
    return
  if _studio_hold_rewinding:
    if _studio_hold_rewinding_key and not Input.is_key_pressed(KEY_BACKSPACE):
      _set_studio_hold_rewind_key(false)
      return
    _process_studio_hold_rewind(delta)
    return
  if not host.is_running():
    _set_controller_indicator_mask(0)
    return
  if _in_countdown:
    _set_controller_indicator_mask(_read_current_input_mask())
    return
  if host.is_paused():
    _set_controller_indicator_mask(0)
    return

  if _active_challenge != null and _run_active and not _playlist_transitioning:
    var freeze_timer := (_rule_engine != null and _rule_engine.is_pending() and _rule_engine.get_pending_status() != RuleEngine.STATUS_REWIND)
    if not freeze_timer:
      _run_elapsed_sec += delta
      _update_timer_label()
      if _active_challenge.has_time_limit() and _run_elapsed_sec >= _active_challenge.time_limit_seconds:
        _handle_challenge_lose("Time's up!")
        return

  if _creator_panel != null and _creator_panel.is_text_input_focused():
    host.clear_inputs()
    _set_controller_indicator_mask(0)
    return

  var mask := _read_current_input_mask()
  host.set_input_mask(0, mask)
  _set_controller_indicator_mask(mask)


func _read_current_input_mask() -> int:
  var mask := InputBindings.read_console_mask(_active_console_id, _active_button_overrides)
  if _active_challenge != null:
    mask &= _active_challenge.get_enabled_button_mask()
  else:
    # In Create Challenge Studio, allow physical Start/Select to pass title screens even when unbound for gameplay.
    if not InputBindings.is_button_bound(_active_console_id, "start", _active_button_overrides) and Input.is_action_pressed("pad_start"):
      mask |= (1 << LibretroHost.BUTTON_START)
    if not InputBindings.is_button_bound(_active_console_id, "select", _active_button_overrides) and Input.is_action_pressed("pad_select"):
      mask |= (1 << LibretroHost.BUTTON_SELECT)
  return mask


func _set_controller_indicator_mask(mask: int) -> void:
  if _controller_indicator != null:
    _controller_indicator.set_button_mask(mask)


func _sync_controller_indicator_console(core_name: String) -> void:
  if _controller_indicator == null:
    return
  if _is_snes_core(core_name):
    _controller_indicator.set_console_type(ControllerIndicator.CONSOLE_SNES)
  elif _is_gb_core(core_name):
    _controller_indicator.set_console_type(ControllerIndicator.CONSOLE_GB)
  else:
    _controller_indicator.set_console_type(ControllerIndicator.CONSOLE_NES)


const GAMEPLAY_BLOCKED_UI_ACTIONS := [
  "ui_up",
  "ui_down",
  "ui_left",
  "ui_right",
  "ui_accept",
  "ui_select",
  "ui_focus_next",
  "ui_focus_prev",
  "ui_page_up",
  "ui_page_down",
  "ui_home",
  "ui_end",
]


func _on_screen_rect_gui_input(event: InputEvent) -> void:
  if event is InputEventMouseButton and event.pressed:
    _release_gui_focus()


func _release_gui_focus() -> void:
  var vp := get_viewport()
  if vp == null:
    return
  var owner := vp.gui_get_focus_owner()
  if owner != null:
    owner.release_focus()


func _input(event: InputEvent) -> void:
  if _studio_hold_rewinding_key and event is InputEventKey and not event.pressed and event.keycode == KEY_BACKSPACE:
    _set_studio_hold_rewind_key(false)
  if _core_modal_backdrop != null and _core_modal_backdrop.visible:
    if event.is_action_pressed("pad_b") or event.is_action_pressed("ui_cancel"):
      get_viewport().set_input_as_handled()
      _on_core_modal_back_pressed()
    return
  if _unbound_modal_backdrop != null and _unbound_modal_backdrop.visible:
    _handle_unbound_modal_input(event)
    return
  if _pause_showing:
    if Time.get_ticks_msec() >= _pause_input_ready_msec:
      if _is_menu_button_event(event):
        get_viewport().set_input_as_handled()
        if _is_physical_select_held(event):
          _trigger_fast_restart()
        else:
          _on_pause_resume_pressed()
      elif event.is_action_pressed("pad_b") or event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        _on_pause_resume_pressed()
    return
  if _state_picker_backdrop != null and _state_picker_backdrop.visible:
    if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_b"):
      get_viewport().set_input_as_handled()
      _close_studio_state_picker(true)
    return
  if _archive_picker_backdrop != null and _archive_picker_backdrop.visible:
    if event.is_action_pressed("ui_cancel") or (event.is_action_pressed("pad_b") and (_archive_picker_search == null or not _archive_picker_search.has_focus())):
      get_viewport().set_input_as_handled()
      _close_archive_rom_picker(true)
    return
  if _export_choice_backdrop != null and _export_choice_backdrop.visible:
    if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_b"):
      get_viewport().set_input_as_handled()
      _close_studio_export_modal()
    return
  if _result_showing or rom_dialog.visible or state_dialog.visible:
    return
  if event is InputEventMouseButton or event is InputEventMouseMotion:
    return

  var text_focused := _creator_panel != null and _creator_panel.is_text_input_focused()
  if text_focused:
    if event.is_action_pressed("ui_cancel"):
      _release_gui_focus()
      get_viewport().set_input_as_handled()
      return
    # Picking up the gamepad while a text box has focus returns control to the game
    # instead of letting D-Pad/A navigate or edit studio UI fields.
    if event is InputEventJoypadButton and event.pressed:
      _release_gui_focus()
      get_viewport().set_input_as_handled()
    elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.5:
      _release_gui_focus()
      get_viewport().set_input_as_handled()
    return

  # While playing the emulator (with no text field or modal dialog focused),
  # prevent keyboard arrows / gamepad D-Pad / A from moving GUI focus or switching tabs.
  for ui_action in GAMEPLAY_BLOCKED_UI_ACTIONS:
    if event.is_action(ui_action):
      get_viewport().set_input_as_handled()
      return


func _unhandled_input(event: InputEvent) -> void:
  if _creator_panel != null and _creator_panel.is_text_input_focused():
    if event.is_action_pressed("ui_cancel"):
      var owner := get_viewport().gui_get_focus_owner()
      if owner != null:
        owner.release_focus()
      get_viewport().set_input_as_handled()
    return

  if _result_showing:
    if Time.get_ticks_msec() < _result_input_ready_msec:
      return
    if event.is_action_pressed("pad_b") or event.is_action_pressed("ui_cancel"):
      get_viewport().set_input_as_handled()
      _on_back_pressed()
      return
    return

  if _active_challenge != null and not _result_showing and not _pause_showing:
    if _is_menu_button_event(event):
      get_viewport().set_input_as_handled()
      if not _playlist_transitioning and host.is_running():
        if _is_physical_select_held(event):
          _trigger_fast_restart()
        elif not _in_countdown:
          _open_pause_overlay()
      return
    if event.is_action_pressed("ui_cancel"):
      get_viewport().set_input_as_handled()
      if not _in_countdown and not _playlist_transitioning and host.is_running():
        _open_pause_overlay()
      return

  if event.is_action_pressed("ui_cancel"):
    get_viewport().set_input_as_handled()
    _on_back_pressed()
    return
  if event is InputEventKey and event.pressed and not event.echo:
    if event.keycode == KEY_F5:
      quick_save_state()
    elif event.keycode == KEY_F9:
      quick_load_state()
  if _creator_panel != null and _active_challenge == null and not rom_dialog.visible and not state_dialog.visible:
    if event is InputEventKey:
      if event.keycode == KEY_BACKSPACE:
        if event.pressed and not event.echo:
          _set_studio_hold_rewind_key(true)
          get_viewport().set_input_as_handled()
        elif not event.pressed:
          _set_studio_hold_rewind_key(false)
          get_viewport().set_input_as_handled()
        return
      if event.pressed:
        if event.keycode == KEY_PERIOD:
          step_studio_frame()
          get_viewport().set_input_as_handled()
          return
        if not event.echo:
          if event.keycode == KEY_P:
            toggle_studio_pause()
            get_viewport().set_input_as_handled()
            return
          elif event.keycode == KEY_BRACKETLEFT:
            step_studio_speed(-1)
            get_viewport().set_input_as_handled()
            return
          elif event.keycode == KEY_BRACKETRIGHT:
            step_studio_speed(1)
            get_viewport().set_input_as_handled()
            return


func start_rom(core_name: String, rom_path: String, initial_state: PackedByteArray = PackedByteArray()) -> bool:
  _current_core_name = core_name
  _current_rom_path = rom_path
  _frame_count = 0
  _quick_state = PackedByteArray()
  _select_input_map_for_core(core_name)

  var core_path := CoreResolver.resolve_core_path(core_name)
  if core_path.is_empty():
    status_label.text = "Core '%s' not found in %s" % [core_name, CoreResolver.get_cores_dir()]
    push_error(status_label.text)
    return false

  host.set_directories(CoreResolver.get_system_dir(), CoreResolver.get_save_dir())

  var core_err := host.load_core(core_path)
  if core_err != OK:
    status_label.text = "Failed to load core: %s" % host.get_last_error()
    push_error(status_label.text)
    return false

  var playable_rom_path := RomLibrary.materialize_rom(rom_path)
  if playable_rom_path.is_empty():
    status_label.text = "Failed to extract ROM: %s" % RomLibrary.get_rom_display_name(rom_path)
    push_error(status_label.text)
    return false

  if _active_challenge != null and not _active_challenge.rom_patches.is_empty():
    var patch_res := RomPatcher.materialize_patched_rom(playable_rom_path, _active_challenge)
    if not bool(patch_res.get("ok", false)):
      status_label.text = str(patch_res.get("error", "Failed to apply ROM patch."))
      push_error(status_label.text)
      return false
    playable_rom_path = str(patch_res["path"])

  var rom_err := host.load_rom(playable_rom_path)
  if rom_err != OK:
    status_label.text = "Failed to load ROM: %s" % host.get_last_error()
    push_error(status_label.text)
    return false

  if AppState != null and AppState.storage != null and not rom_path.is_empty():
    AppState.storage.record_recent_rom(rom_path)

  screen_rect.texture = host.get_texture()
  _last_canvas_tex_size = Vector2i.ZERO
  call_deferred("_update_emulator_canvas_size")
  _setup_audio()
  AppState.fade_out_menu_bgm()
  _stop_studio_hold_rewind()
  if _active_challenge == null:
    _studio_paused = false
    host.set_speed_scale(_studio_speed_scale)
    host.set_paused(false)
    host.set_rewind_enabled(true, STUDIO_REWIND_MAX_SECONDS, STUDIO_REWIND_INTERVAL_FRAMES)
  else:
    _studio_paused = false
    host.set_speed_scale(1.0)
  if _creator_panel != null:
    _creator_panel.set_loaded_rom(core_name, rom_path)
  if not initial_state.is_empty():
    load_state_bytes(initial_state)
  elif _active_challenge == null and host.is_rewind_enabled():
    host.step_frame()
    host.clear_audio_buffer()
    host.clear_rewind_buffer()
    host.push_rewind_snapshot()
  _sync_studio_playback_ui()
  var rom_display := RomLibrary.get_rom_display_name(rom_path)
  var display_title := _active_challenge.name if _active_challenge != null else rom_display
  title_label.text = "%s  [%s %s]" % [
    display_title,
    host.get_core_name(),
    host.get_core_version(),
  ]
  status_label.text = "Running %.2f FPS | %.0f Hz | RAM: %d B" % [
    host.get_fps(),
    host.get_sample_rate(),
    host.get_ram_size(),
  ]
  print("SpeedRunner | Loaded ROM '%s' with %s %s (%.2f FPS, %.0f Hz, RAM %d B)" % [
    rom_display,
    host.get_core_name(),
    host.get_core_version(),
    host.get_fps(),
    host.get_sample_rate(),
    host.get_ram_size(),
  ])
  return true


func _setup_audio() -> void:
  var rate := host.get_sample_rate()
  if rate <= 1.0:
    rate = 44100.0

  var generator := AudioStreamGenerator.new()
  generator.mix_rate = rate
  generator.buffer_length = 0.08
  audio_player.stream = generator
  audio_player.stream_paused = false
  audio_player.play()

  var playback := audio_player.get_stream_playback() as AudioStreamGeneratorPlayback
  if playback != null:
    # Pre-fill ~25ms of silence to prevent an initial underrun click on startup.
    var prefill_frames := mini(int(rate * 0.025), playback.get_frames_available())
    if prefill_frames > 0:
      var silence := PackedVector2Array()
      silence.resize(prefill_frames)
      playback.push_buffer(silence)
  host.set_audio_playback(playback)
  host.set_audio_muted(mute_button.button_pressed)


func _on_av_info_changed() -> void:
  if host.is_running():
    _setup_audio()
    call_deferred("_update_emulator_canvas_size")


func _on_mute_toggled(toggled_on: bool) -> void:
  host.set_audio_muted(toggled_on)
  audio_player.stream_paused = toggled_on or (host.is_paused() and not _rewinding) or _in_countdown or _result_showing or _pause_showing
  mute_button.text = "Unmute" if toggled_on else "Mute"


func _on_dialog_canceled() -> void:
  var picker_open := (_state_picker_backdrop != null and _state_picker_backdrop.visible) or (_archive_picker_backdrop != null and _archive_picker_backdrop.visible)
  if not _in_countdown and not _result_showing and not _rewinding and not _pause_showing and not picker_open:
    host.set_paused(_studio_paused)
    audio_player.stream_paused = mute_button.button_pressed or _studio_paused


func _build_challenge_hud() -> void:
  var top_bar := reset_button.get_parent()
  _timer_label = Label.new()
  _timer_label.name = "TimerLabel"
  _timer_label.text = "0.000s"
  _timer_label.visible = false
  _timer_label.add_theme_font_size_override("font_size", 18)
  _timer_label.add_theme_color_override("font_color", Color("#ffd166"))
  top_bar.add_child(_timer_label)
  top_bar.move_child(_timer_label, reset_button.get_index())

  _countdown_overlay = Control.new()
  _countdown_overlay.name = "CountdownOverlay"
  _countdown_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
  _countdown_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _countdown_overlay.visible = false
  screen_rect.add_child(_countdown_overlay)

  _countdown_dim = ColorRect.new()
  _countdown_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
  _countdown_dim.color = Color(0.0, 0.0, 0.0, 0.38)
  _countdown_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _countdown_overlay.add_child(_countdown_dim)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  center.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _countdown_overlay.add_child(center)

  _countdown_label = Label.new()
  _countdown_label.name = "CountdownLabel"
  _countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
  _countdown_label.add_theme_font_size_override("font_size", 96)
  _countdown_label.add_theme_constant_override("outline_size", 12)
  _countdown_label.add_theme_color_override("font_outline_color", Color.BLACK)
  _countdown_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
  center.add_child(_countdown_label)

  _rewind_overlay = RewindIconOverlay.new()
  _rewind_overlay.name = "RewindIconOverlay"
  _rewind_overlay.visible = false
  screen_rect.add_child(_rewind_overlay)

  _cheer_overlay = CheerOverlay.new()
  _cheer_overlay.name = "CheerOverlay"
  screen_rect.add_child(_cheer_overlay)


func _build_game_stage() -> void:
  var parent := screen_rect.get_parent()
  var idx := screen_rect.get_index()

  _game_stage = Control.new()
  _game_stage.name = "GameStage"
  _game_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _game_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _game_stage.clip_contents = true
  _game_stage.mouse_filter = Control.MOUSE_FILTER_PASS
  parent.add_child(_game_stage)
  parent.move_child(_game_stage, idx)

  _game_frame = PanelContainer.new()
  _game_frame.name = "GameCanvasFrame"
  _game_frame.mouse_filter = Control.MOUSE_FILTER_PASS
  _game_frame_style = StyleBoxFlat.new()
  _game_frame_style.bg_color = Color.BLACK
  _game_frame_style.border_color = Color("#3a4b70")
  _game_frame_style.set_border_width_all(CANVAS_FRAME_BORDER)
  _game_frame_style.set_content_margin_all(CANVAS_FRAME_BORDER)
  _game_frame.add_theme_stylebox_override("panel", _game_frame_style)
  _game_stage.add_child(_game_frame)

  # Top-center Mission Failed indicator pill (shown when a prevent-win lose rule triggers)
  var banner_anchor := CenterContainer.new()
  banner_anchor.name = "MissionFailedAnchor"
  banner_anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
  banner_anchor.offset_top = 10
  banner_anchor.offset_bottom = 44
  banner_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
  banner_anchor.z_index = 10
  _game_stage.add_child(banner_anchor)

  _mission_failed_banner = PanelContainer.new()
  _mission_failed_banner.name = "MissionFailedBanner"
  _mission_failed_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _mission_failed_banner.visible = false
  var mf_style := StyleBoxFlat.new()
  mf_style.bg_color = Color(0.36, 0.08, 0.12, 0.92)
  mf_style.border_color = Color("#ff5964")
  mf_style.set_border_width_all(2)
  mf_style.set_corner_radius_all(8)
  mf_style.content_margin_left = 14
  mf_style.content_margin_right = 14
  mf_style.content_margin_top = 4
  mf_style.content_margin_bottom = 4
  _mission_failed_banner.add_theme_stylebox_override("panel", mf_style)
  banner_anchor.add_child(_mission_failed_banner)

  _mission_failed_label = Label.new()
  _mission_failed_label.name = "MissionFailedLabel"
  _mission_failed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _mission_failed_label.add_theme_font_size_override("font_size", 14)
  _mission_failed_label.add_theme_color_override("font_color", Color("#ffd6da"))
  _mission_failed_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _mission_failed_banner.add_child(_mission_failed_label)

  screen_rect.reparent(_game_frame)
  screen_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
  screen_rect.offset_left = 0
  screen_rect.offset_top = 0
  screen_rect.offset_right = 0
  screen_rect.offset_bottom = 0
  screen_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  screen_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
  screen_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  screen_rect.stretch_mode = TextureRect.STRETCH_SCALE
  screen_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

  _game_stage.resized.connect(_update_emulator_canvas_size)
  if not resized.is_connected(_update_emulator_canvas_size):
    resized.connect(_update_emulator_canvas_size)
  var win := get_window()
  if win != null and not win.size_changed.is_connected(_update_emulator_canvas_size):
    win.size_changed.connect(_update_emulator_canvas_size)


func _setup_challenge_play_layout() -> void:
  # Remove TopBar (Back, Title, etc.) and StatusBar (instructions/status) in Play Challenge mode.
  var top_bar := reset_button.get_parent() as Control
  if top_bar != null:
    top_bar.visible = false
  var status_bar := status_label.get_parent() as Control
  if status_bar != null:
    status_bar.visible = false

  var vbox := _game_stage.get_parent()
  var stage_idx := _game_stage.get_index()
  _challenge_play_split = HBoxContainer.new()
  _challenge_play_split.name = "ChallengePlaySplit"
  _challenge_play_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _challenge_play_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _challenge_play_split.add_theme_constant_override("separation", 0)
  vbox.add_child(_challenge_play_split)
  vbox.move_child(_challenge_play_split, stage_idx)

  # --- Left Sidebar: Challenge Icon, Title, Description, Pause Hint ---
  _challenge_left_sidebar = PanelContainer.new()
  _challenge_left_sidebar.name = "ChallengeLeftSidebar"
  _challenge_left_sidebar.custom_minimum_size = Vector2(CHALLENGE_MIN_SIDEBAR_W, 0.0)
  _challenge_left_sidebar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _challenge_left_sidebar.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _challenge_left_sidebar.size_flags_stretch_ratio = 1.0
  _challenge_left_sidebar.clip_contents = true
  var left_style := StyleBoxFlat.new()
  left_style.bg_color = Color("#121521")
  left_style.border_color = Color("#262e45")
  left_style.border_width_right = 2
  left_style.set_content_margin_all(16)
  _challenge_left_sidebar.add_theme_stylebox_override("panel", left_style)
  _challenge_play_split.add_child(_challenge_left_sidebar)

  var left_vbox := VBoxContainer.new()
  left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  left_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
  left_vbox.add_theme_constant_override("separation", 14)
  _challenge_left_sidebar.add_child(left_vbox)

  # Prominent centered challenge icon frame (NWC-style left crest)
  var icon_center := CenterContainer.new()
  icon_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  left_vbox.add_child(icon_center)

  _sidebar_icon_frame = PanelContainer.new()
  _sidebar_icon_frame.name = "SidebarChallengeIconFrame"
  var icon_style := StyleBoxFlat.new()
  icon_style.bg_color = Color("#0b0d16")
  icon_style.border_color = Color("#344060")
  icon_style.set_border_width_all(2)
  icon_style.set_corner_radius_all(10)
  icon_style.set_content_margin_all(8)
  _sidebar_icon_frame.add_theme_stylebox_override("panel", icon_style)
  icon_center.add_child(_sidebar_icon_frame)

  _sidebar_icon_rect = TextureRect.new()
  _sidebar_icon_rect.name = "SidebarChallengeIcon"
  _sidebar_icon_rect.custom_minimum_size = Vector2(112, 112)
  _sidebar_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  _sidebar_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  _sidebar_icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
  _sidebar_icon_frame.add_child(_sidebar_icon_rect)

  _sidebar_name_label = Label.new()
  _sidebar_name_label.name = "SidebarChallengeName"
  _sidebar_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _sidebar_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _sidebar_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _sidebar_name_label.add_theme_font_size_override("font_size", 20)
  _sidebar_name_label.add_theme_color_override("font_color", Color("#f2f5ff"))
  left_vbox.add_child(_sidebar_name_label)

  left_vbox.add_child(HSeparator.new())

  var desc_scroll := ScrollContainer.new()
  desc_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  desc_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  desc_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
  desc_scroll.clip_contents = true
  left_vbox.add_child(desc_scroll)

  _sidebar_desc_label = Label.new()
  _sidebar_desc_label.name = "SidebarChallengeDescription"
  _sidebar_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _sidebar_desc_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _sidebar_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _sidebar_desc_label.add_theme_font_size_override("font_size", 14)
  _sidebar_desc_label.modulate = Color(0.82, 0.86, 0.94)
  desc_scroll.add_child(_sidebar_desc_label)

  var menu_btn := Button.new()
  menu_btn.name = "SidebarMenuButton"
  menu_btn.custom_minimum_size = Vector2(0, 36)
  menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  menu_btn.focus_mode = Control.FOCUS_NONE
  menu_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
  var menu_btn_normal := StyleBoxFlat.new()
  menu_btn_normal.bg_color = Color("#1c2235")
  menu_btn_normal.border_color = Color("#343e5c")
  menu_btn_normal.set_border_width_all(1)
  menu_btn_normal.set_corner_radius_all(6)
  var menu_btn_hover := menu_btn_normal.duplicate()
  menu_btn_hover.bg_color = Color("#26304b")
  menu_btn_hover.border_color = Color("#4cc9f0")
  var menu_btn_pressed := menu_btn_normal.duplicate()
  menu_btn_pressed.bg_color = Color("#172033")
  menu_btn_pressed.border_color = Color("#4cc9f0")
  menu_btn.add_theme_stylebox_override("normal", menu_btn_normal)
  menu_btn.add_theme_stylebox_override("hover", menu_btn_hover)
  menu_btn.add_theme_stylebox_override("pressed", menu_btn_pressed)
  menu_btn.pressed.connect(_on_sidebar_menu_pressed)
  left_vbox.add_child(menu_btn)

  var menu_btn_center := CenterContainer.new()
  menu_btn_center.set_anchors_preset(Control.PRESET_FULL_RECT)
  menu_btn_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
  menu_btn.add_child(menu_btn_center)

  var sidebar_hint := ButtonIcon.build_prompt_row(
    ["@start", AppState.t("common.menu")],
    17.0,
    13,
    Color(0.84, 0.89, 0.98),
    BoxContainer.ALIGNMENT_CENTER
  )
  sidebar_hint.name = "SidebarMenuHint"
  menu_btn_center.add_child(sidebar_hint)

  # --- Center Column: Strictly Centered Integer-Scaled Game Stage ---
  _game_stage.reparent(_challenge_play_split)
  _game_stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  _game_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL

  # --- Right Sidebar: Timer, Medals, and Top Records ---
  _challenge_right_sidebar = PanelContainer.new()
  _challenge_right_sidebar.name = "ChallengeRightSidebar"
  _challenge_right_sidebar.custom_minimum_size = Vector2(CHALLENGE_MIN_SIDEBAR_W, 0.0)
  _challenge_right_sidebar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _challenge_right_sidebar.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _challenge_right_sidebar.size_flags_stretch_ratio = 1.0
  _challenge_right_sidebar.clip_contents = true
  var right_style := StyleBoxFlat.new()
  right_style.bg_color = Color("#121521")
  right_style.border_color = Color("#262e45")
  right_style.border_width_left = 2
  right_style.set_content_margin_all(16)
  _challenge_right_sidebar.add_theme_stylebox_override("panel", right_style)
  _challenge_play_split.add_child(_challenge_right_sidebar)

  var right_vbox := VBoxContainer.new()
  right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  right_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
  right_vbox.add_theme_constant_override("separation", 14)
  _challenge_right_sidebar.add_child(right_vbox)

  # Prominent timer card
  var timer_card := PanelContainer.new()
  timer_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  var tc_style := StyleBoxFlat.new()
  tc_style.bg_color = Color("#0b0d16")
  tc_style.border_color = Color("#2c3550")
  tc_style.set_border_width_all(2)
  tc_style.set_corner_radius_all(10)
  tc_style.set_content_margin_all(12)
  timer_card.add_theme_stylebox_override("panel", tc_style)
  right_vbox.add_child(timer_card)

  var timer_vbox := VBoxContainer.new()
  timer_vbox.add_theme_constant_override("separation", 4)
  timer_card.add_child(timer_vbox)

  _timer_caption_label = Label.new()
  _timer_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _timer_caption_label.text = AppState.t("player.time_remaining") if (_active_challenge != null and _active_challenge.has_time_limit()) else AppState.t("player.time")
  _timer_caption_label.add_theme_font_size_override("font_size", 11)
  _timer_caption_label.modulate = Color(0.58, 0.66, 0.80)
  timer_vbox.add_child(_timer_caption_label)

  var timer_row := HBoxContainer.new()
  timer_row.name = "TimerRow"
  timer_row.alignment = BoxContainer.ALIGNMENT_CENTER
  timer_row.add_theme_constant_override("separation", 8)
  timer_vbox.add_child(timer_row)

  _live_medal_badge = MedalBadge.new("", 30.0)
  _live_medal_badge.name = "LiveMedalBadge"
  timer_row.add_child(_live_medal_badge)

  _timer_label.reparent(timer_row)
  _timer_label.visible = true
  _timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _timer_label.add_theme_font_size_override("font_size", 32)
  _timer_label.add_theme_color_override("font_color", Color("#ffd166"))

  _sidebar_best_label = Label.new()
  _sidebar_best_label.name = "SidebarBestLabel"
  _sidebar_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _sidebar_best_label.add_theme_font_size_override("font_size", 13)
  _sidebar_best_label.add_theme_color_override("font_color", Color("#4ce07a"))
  timer_vbox.add_child(_sidebar_best_label)
  _refresh_sidebar_best_time()

  _sidebar_medals_row = HFlowContainer.new()
  _sidebar_medals_row.name = "SidebarMedalTargets"
  _sidebar_medals_row.alignment = FlowContainer.ALIGNMENT_CENTER
  _sidebar_medals_row.add_theme_constant_override("h_separation", 10)
  _sidebar_medals_row.add_theme_constant_override("v_separation", 6)
  right_vbox.add_child(_sidebar_medals_row)

  # Top Records card
  var scores_card := PanelContainer.new()
  scores_card.name = "SidebarTopScoresCard"
  scores_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  var scores_style := StyleBoxFlat.new()
  scores_style.bg_color = Color("#0d1018")
  scores_style.border_color = Color("#252c40")
  scores_style.set_border_width_all(1)
  scores_style.set_corner_radius_all(10)
  scores_style.content_margin_left = 12
  scores_style.content_margin_right = 12
  scores_style.content_margin_top = 12
  scores_style.content_margin_bottom = 12
  scores_card.add_theme_stylebox_override("panel", scores_style)
  right_vbox.add_child(scores_card)

  var scores_vbox := VBoxContainer.new()
  scores_vbox.add_theme_constant_override("separation", 8)
  scores_card.add_child(scores_vbox)

  var scores_caption := Label.new()
  scores_caption.text = AppState.t("player.records")
  scores_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  scores_caption.add_theme_font_size_override("font_size", 11)
  scores_caption.modulate = Color(0.58, 0.66, 0.80)
  scores_vbox.add_child(scores_caption)

  _sidebar_top_scores_box = VBoxContainer.new()
  _sidebar_top_scores_box.name = "SidebarTopScoresBox"
  _sidebar_top_scores_box.add_theme_constant_override("separation", 6)
  scores_vbox.add_child(_sidebar_top_scores_box)

  var bottom_spacer := Control.new()
  bottom_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
  bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
  right_vbox.add_child(bottom_spacer)

  _controller_indicator = ControllerIndicator.new()
  _controller_indicator.name = "ControllerIndicator"
  _controller_indicator.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
  _controller_indicator.size_flags_vertical = Control.SIZE_SHRINK_END
  right_vbox.add_child(_controller_indicator)
  _sync_controller_indicator_console(_active_challenge.core if _active_challenge != null else _current_core_name)

  _refresh_sidebar_metadata()

  _challenge_play_split.resized.connect(_update_emulator_canvas_size)
  call_deferred("_update_emulator_canvas_size")


func _is_playlist_mode() -> bool:
  return _active_playlist != null and not _playlist_challenges.is_empty()


func _get_active_score_key() -> String:
  if _is_playlist_mode():
    return _active_playlist.get_score_key()
  if _active_challenge != null:
    return _active_challenge.get_score_key()
  return ""


func _get_active_medal_target() -> Variant:
  if _is_playlist_mode():
    return _active_playlist
  return _active_challenge


func _get_active_total_elapsed_sec() -> float:
  if _is_playlist_mode():
    return _playlist_accumulated_sec + _run_elapsed_sec
  return _run_elapsed_sec


func _refresh_sidebar_metadata() -> void:
  if _active_challenge == null:
    return
  if _sidebar_icon_rect != null and _sidebar_icon_frame != null:
    var icon_tex := _active_challenge.icon_texture if _active_challenge.icon_texture != null else _active_challenge.banner_texture
    _sidebar_icon_rect.texture = icon_tex
    _sidebar_icon_frame.visible = (icon_tex != null)
  if _sidebar_name_label != null:
    if _is_playlist_mode():
      _sidebar_name_label.text = AppState.t("player.stage_header", [
        _active_playlist.name,
        _playlist_index + 1,
        _playlist_challenges.size(),
        _active_challenge.name,
      ])
    else:
      _sidebar_name_label.text = _active_challenge.name
  if _sidebar_desc_label != null:
    _sidebar_desc_label.text = _active_challenge.details if not _active_challenge.details.is_empty() else ""
  if _timer_caption_label != null:
    if _is_playlist_mode():
      _timer_caption_label.text = AppState.t("player.total_time")
    else:
      _timer_caption_label.text = AppState.t("player.time_remaining") if _active_challenge.has_time_limit() else AppState.t("player.time")
  var medal_target: Variant = _get_active_medal_target()
  if _sidebar_medals_row != null:
    for child in _sidebar_medals_row.get_children():
      _sidebar_medals_row.remove_child(child)
      child.queue_free()
    if medal_target != null and medal_target.has_medals():
      var best := AppState.storage.get_top_times(_get_active_score_key(), 1)
      var best_ms := int(best[0].get("time_ms", -1)) if not best.is_empty() else -1
      for pair in [
        ["gold", medal_target.gold_time_seconds],
        ["silver", medal_target.silver_time_seconds],
        ["bronze", medal_target.bronze_time_seconds],
      ]:
        var tier: String = str(pair[0])
        var sec_v: float = float(pair[1])
        if sec_v <= 0.0 or not medal_target.has_earned_medal(tier, best_ms):
          continue
        var item := HBoxContainer.new()
        item.add_theme_constant_override("separation", 4)
        item.add_child(MedalBadge.new(tier, 18.0))
        var t_lbl := Label.new()
        t_lbl.text = UserStorage.format_time_ms(int(round(sec_v * 1000.0)))
        t_lbl.add_theme_font_size_override("font_size", 12)
        t_lbl.modulate = Color(0.78, 0.84, 0.94)
        item.add_child(t_lbl)
        _sidebar_medals_row.add_child(item)
      _sidebar_medals_row.visible = (_sidebar_medals_row.get_child_count() > 0)
    else:
      _sidebar_medals_row.visible = false
  _refresh_sidebar_best_time()
  _update_timer_label()


func _reload_active_challenge_from_disk() -> void:
  if _is_playlist_mode():
    for i in range(_playlist_challenges.size()):
      var ch := _playlist_challenges[i]
      if ch != null and not ch.file_path.is_empty():
        var reloaded := ChallengeLoader.load_challenge(ch.file_path, AppState.get_locale())
        if reloaded != null and reloaded.is_valid():
          _playlist_challenges[i] = reloaded
    _active_challenge = _playlist_challenges[_playlist_index]
    _rule_engine = RuleEngine.new(_active_challenge)
    if _rule_engine.has_errors():
      push_warning("SpeedRunner | Rule compile errors on playlist reload: %s" % "; ".join(_rule_engine.compile_errors))
    _refresh_sidebar_metadata()
    return
  if _active_challenge == null or _active_challenge.file_path.is_empty():
    return
  var fresh := ChallengeLoader.load_challenge(_active_challenge.file_path, AppState.get_locale())
  if fresh == null or not fresh.is_valid():
    if fresh != null:
      push_warning("SpeedRunner | Failed to reload manifest on retry: %s" % fresh.load_error)
    return
  _active_challenge = fresh
  AppState.active_challenge = fresh
  _rule_engine = RuleEngine.new(_active_challenge)
  if _rule_engine.has_errors():
    push_warning("SpeedRunner | Rule compile errors on reload: %s" % "; ".join(_rule_engine.compile_errors))
  _refresh_sidebar_metadata()
  print("SpeedRunner | Reloaded challenge '%s' from disk" % _active_challenge.file_path.get_file())


func _restart_playlist_from_stage_zero() -> void:
  if not _is_playlist_mode():
    return
  _cancel_countdown()
  _cancel_rewind()
  _playlist_transitioning = false
  var need_reload_rom := (_playlist_index != 0)
  _playlist_index = 0
  _playlist_accumulated_sec = 0.0
  _run_elapsed_sec = 0.0
  _reload_active_challenge_from_disk()
  if need_reload_rom or not host.is_running():
    if not start_rom(_active_challenge.core, _playlist_roms[0], PackedByteArray()):
      _handle_challenge_lose("Failed to load stage 1.")
      return
    _update_emulator_canvas_size()
  _refresh_sidebar_metadata()
  _begin_challenge_countdown()


func _refresh_sidebar_best_time() -> void:
  var score_key := _get_active_score_key()
  if score_key.is_empty():
    _cached_best_time_ms = -1
    return
  var top_times := AppState.storage.get_top_times(score_key, 3)
  if top_times.is_empty():
    _cached_best_time_ms = -1
    if _sidebar_best_label != null:
      _sidebar_best_label.visible = false
  else:
    _cached_best_time_ms = int(top_times[0].get("time_ms", -1))
    if _sidebar_best_label != null:
      _sidebar_best_label.visible = true
      _sidebar_best_label.text = AppState.t("player.best_time", [UserStorage.format_time_ms(_cached_best_time_ms)])
  _refresh_sidebar_top_scores(top_times)


func _refresh_sidebar_top_scores(top_times: Array) -> void:
  if _sidebar_top_scores_box == null:
    return
  for child in _sidebar_top_scores_box.get_children():
    _sidebar_top_scores_box.remove_child(child)
    child.queue_free()

  if top_times.is_empty():
    var empty_lbl := Label.new()
    empty_lbl.text = AppState.t("player.no_times_recorded")
    empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    empty_lbl.add_theme_font_size_override("font_size", 13)
    empty_lbl.modulate = Color(0.52, 0.58, 0.70)
    _sidebar_top_scores_box.add_child(empty_lbl)
    return

  const RANK_FONT_SIZES := [22, 18, 15]
  const RANK_MEDAL_SIZES := [24.0, 20.0, 16.0]
  const RANK_COLORS := [Color("#ffd166"), Color("#e2e8f5"), Color("#a6b2c8")]

  var medal_target: Variant = _get_active_medal_target()
  var count := mini(3, top_times.size())
  for i in range(count):
    var t_ms := int(top_times[i].get("time_ms", 0))
    var fs: int = RANK_FONT_SIZES[i]
    var msize: float = RANK_MEDAL_SIZES[i]
    var col: Color = RANK_COLORS[i]

    var row := HBoxContainer.new()
    row.name = "SidebarTopScoreRow_%d" % (i + 1)
    row.alignment = BoxContainer.ALIGNMENT_CENTER
    row.add_theme_constant_override("separation", 8)

    var rank_lbl := Label.new()
    rank_lbl.text = "#%d" % (i + 1)
    rank_lbl.add_theme_font_size_override("font_size", maxi(12, fs - 3))
    rank_lbl.add_theme_color_override("font_color", Color(col.r, col.g, col.b, 0.72))
    row.add_child(rank_lbl)

    var time_lbl := Label.new()
    time_lbl.text = UserStorage.format_time_ms(t_ms)
    time_lbl.add_theme_font_size_override("font_size", fs)
    time_lbl.add_theme_color_override("font_color", col)
    row.add_child(time_lbl)

    if medal_target != null:
      var tier: String = medal_target.get_medal_for_time_ms(t_ms)
      if not tier.is_empty():
        row.add_child(MedalBadge.new(tier, msize))

    _sidebar_top_scores_box.add_child(row)


static func compute_integer_canvas_size(
  avail_logical: Vector2,
  native_size: Vector2i,
  pixel_scale: Vector2,
  host_aspect: float = 0.0
) -> Dictionary:
  var sx := pixel_scale.x if pixel_scale.x > 0.01 else 1.0
  var sy := pixel_scale.y if pixel_scale.y > 0.01 else 1.0
  var nw := maxi(1, native_size.x)
  var nh := maxi(1, native_size.y)
  var avail_px_w := maxf(1.0, avail_logical.x * sx)
  var avail_px_h := maxf(1.0, avail_logical.y * sy)

  # Preserve aspect ratio in SNES hi-res modes (e.g. 512x224) where horizontal pixels
  # are half-width relative to standard 256x224 output.
  var y_mult := 1
  if nw >= 480 and nh <= 256 and (float(nw) / float(nh)) > 1.8 and (host_aspect <= 0.0 or host_aspect < 1.6):
    y_mult = 2

  var unit_w := nw
  var unit_h := nh * y_mult
  var scale_int := mini(int(floor(avail_px_w / float(unit_w))), int(floor(avail_px_h / float(unit_h))))

  var target_px: Vector2
  if scale_int >= 1:
    target_px = Vector2(float(unit_w * scale_int), float(unit_h * scale_int))
  else:
    var fit := minf(avail_px_w / float(unit_w), avail_px_h / float(unit_h))
    target_px = Vector2(maxf(1.0, float(unit_w) * fit), maxf(1.0, float(unit_h) * fit))

  return {
    "logical_size": Vector2(target_px.x / sx, target_px.y / sy),
    "physical_size": target_px,
    "scale_int": scale_int,
    "y_mult": y_mult,
  }


func _get_native_canvas_size() -> Vector2i:
  var tex := screen_rect.texture
  if tex != null and tex.get_width() > 1 and tex.get_height() > 1:
    return Vector2i(tex.get_width(), tex.get_height())
  if _is_gb_core(_current_core_name):
    return Vector2i(160, 144)
  if _is_snes_core(_current_core_name):
    return Vector2i(256, 224)
  return Vector2i(256, 240)


func _get_viewport_pixel_scale() -> Vector2:
  if DisplayServer.get_name() == "headless":
    return Vector2.ONE
  var win := get_window()
  if win != null and (win.size.x < 100 or win.size.y < 100):
    return Vector2.ONE
  var vp := get_viewport()
  if vp != null:
    var s := vp.get_stretch_transform().get_scale()
    if s.x > 0.2 and s.y > 0.2:
      return s
  return Vector2.ONE


func _update_emulator_canvas_size() -> void:
  if _game_stage == null or _game_frame == null:
    return
  var pixel_scale := _get_viewport_pixel_scale()
  var native_size := _get_native_canvas_size()
  var host_aspect := host.get_aspect_ratio() if (host != null and host.is_running()) else 0.0
  var border_total := float(CANVAS_FRAME_BORDER * 2)

  if _challenge_play_split != null:
    var vp_size := get_viewport_rect().size
    var split_w := _challenge_play_split.size.x if _challenge_play_split.size.x > 100.0 else vp_size.x
    var split_h := _challenge_play_split.size.y if _challenge_play_split.size.y > 100.0 else vp_size.y
    var avail := Vector2(
      maxf(64.0, split_w - 2.0 * CHALLENGE_MIN_SIDEBAR_W - 2.0 * CHALLENGE_STAGE_H_PAD - border_total),
      maxf(64.0, split_h - border_total)
    )
    var res := compute_integer_canvas_size(avail, native_size, pixel_scale, host_aspect)
    var logical_canvas: Vector2 = res["logical_size"]
    var frame_size := logical_canvas + Vector2(border_total, border_total)
    var target_stage_w := frame_size.x + 2.0 * CHALLENGE_STAGE_H_PAD
    if absf(_game_stage.custom_minimum_size.x - target_stage_w) > 0.5:
      _game_stage.custom_minimum_size = Vector2(target_stage_w, 0.0)

    var actual_stage_w := _game_stage.size.x if _game_stage.size.x >= frame_size.x else target_stage_w
    var actual_stage_h := _game_stage.size.y if _game_stage.size.y > 10.0 else split_h
    var fx := roundf(((actual_stage_w - frame_size.x) * 0.5) * pixel_scale.x) / pixel_scale.x
    var fy := roundf(((actual_stage_h - frame_size.y) * 0.5) * pixel_scale.y) / pixel_scale.y
    _game_frame.position = Vector2(fx, fy)
    _game_frame.size = frame_size
  else:
    var stage_size := _game_stage.size
    if stage_size.x <= 10.0 or stage_size.y <= 10.0:
      stage_size = get_viewport_rect().size
    var avail := Vector2(
      maxf(64.0, stage_size.x - 2.0 * FREE_STAGE_PAD - border_total),
      maxf(64.0, stage_size.y - 2.0 * FREE_STAGE_PAD - border_total)
    )
    var res := compute_integer_canvas_size(avail, native_size, pixel_scale, host_aspect)
    var logical_canvas: Vector2 = res["logical_size"]
    var frame_size := logical_canvas + Vector2(border_total, border_total)
    var fx := roundf(((stage_size.x - frame_size.x) * 0.5) * pixel_scale.x) / pixel_scale.x
    var fy := roundf(((stage_size.y - frame_size.y) * 0.5) * pixel_scale.y) / pixel_scale.y
    _game_frame.position = Vector2(fx, fy)
    _game_frame.size = frame_size


func _build_countdown_audio() -> void:
  _beep_player = AudioStreamPlayer.new()
  _beep_player.name = "CountdownBeepPlayer"
  _beep_player.volume_db = -12.0
  add_child(_beep_player)
  _beep_low_wav = load(SFX_COUNTDOWN_BEEP_PATH) as AudioStream
  _beep_high_wav = load(SFX_COUNTDOWN_GO_PATH) as AudioStream
  _win_fanfare_wav = load(SFX_WIN_FANFARE_PATH) as AudioStream
  _lose_tone_wav = load(SFX_LOSE_TONE_PATH) as AudioStream
  _mission_failed_wah_wav = load(SFX_MISSION_FAILED_WAH_PATH) as AudioStream


func _build_result_overlay() -> void:
  _result_backdrop = ColorRect.new()
  _result_backdrop.name = "ResultOverlayBackdrop"
  _result_backdrop.color = Color(0.0, 0.0, 0.0, 0.72)
  _result_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
  _result_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
  _result_backdrop.visible = false
  add_child(_result_backdrop)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  _result_backdrop.add_child(center)

  _result_panel = PanelContainer.new()
  _result_panel.custom_minimum_size = Vector2(460, 0)
  center.add_child(_result_panel)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 12)
  _result_panel.add_child(vbox)

  _result_title = Label.new()
  _result_title.name = "ResultTitle"
  _result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _result_title.add_theme_font_size_override("font_size", 32)
  vbox.add_child(_result_title)

  _result_medal_row = HBoxContainer.new()
  _result_medal_row.name = "ResultMedalRow"
  _result_medal_row.alignment = BoxContainer.ALIGNMENT_CENTER
  _result_medal_row.add_theme_constant_override("separation", 8)
  _result_medal_row.visible = false
  vbox.add_child(_result_medal_row)

  _result_medal_badge = MedalBadge.new("", 28.0)
  _result_medal_row.add_child(_result_medal_badge)

  _result_medal_label = Label.new()
  _result_medal_label.add_theme_font_size_override("font_size", 18)
  _result_medal_row.add_child(_result_medal_label)

  _result_message = Label.new()
  _result_message.name = "ResultMessage"
  _result_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _result_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _result_message.add_theme_font_size_override("font_size", 18)
  vbox.add_child(_result_message)

  _result_leaderboard_heading = Label.new()
  _result_leaderboard_heading.text = AppState.t("player.leaderboard_heading")
  _result_leaderboard_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _result_leaderboard_heading.add_theme_font_size_override("font_size", 15)
  _result_leaderboard_heading.modulate = Color(0.78, 0.82, 0.92)
  vbox.add_child(_result_leaderboard_heading)

  _result_leaderboard_box = VBoxContainer.new()
  _result_leaderboard_box.name = "ResultLeaderboardBox"
  _result_leaderboard_box.add_theme_constant_override("separation", 4)
  vbox.add_child(_result_leaderboard_box)

  _result_reset_hint = HBoxContainer.new()
  _result_reset_hint.name = "ResultResetHint"
  _result_reset_hint.alignment = BoxContainer.ALIGNMENT_CENTER
  _result_reset_hint.add_theme_constant_override("separation", 5)
  _result_reset_hint.visible = false
  vbox.add_child(_result_reset_hint)

  _result_reset_bar = ProgressBar.new()
  _result_reset_bar.name = "ResultResetBar"
  _result_reset_bar.min_value = 0.0
  _result_reset_bar.max_value = 100.0
  _result_reset_bar.show_percentage = false
  _result_reset_bar.custom_minimum_size = Vector2(0, 8)
  _result_reset_bar.visible = false
  vbox.add_child(_result_reset_bar)

  var actions := HBoxContainer.new()
  actions.alignment = BoxContainer.ALIGNMENT_CENTER
  actions.add_theme_constant_override("separation", 14)
  vbox.add_child(actions)

  _result_retry_btn = Button.new()
  _result_retry_btn.name = "ResultRetryButton"
  _result_retry_btn.text = AppState.t("common.retry")
  _result_retry_btn.custom_minimum_size = Vector2(140, 38)
  _result_retry_btn.focus_mode = Control.FOCUS_ALL
  _result_retry_btn.focus_entered.connect(_on_overlay_button_focused)
  _result_retry_btn.pressed.connect(_on_result_retry_pressed)
  actions.add_child(_result_retry_btn)

  _result_back_btn = Button.new()
  _result_back_btn.name = "ResultBackButton"
  _result_back_btn.text = AppState.t("common.back")
  _result_back_btn.custom_minimum_size = Vector2(140, 38)
  _result_back_btn.focus_mode = Control.FOCUS_ALL
  _result_back_btn.focus_entered.connect(_on_overlay_button_focused)
  _result_back_btn.pressed.connect(_on_back_pressed)
  actions.add_child(_result_back_btn)

  var result_hint := ButtonIcon.build_prompt_row(
    ["@a", AppState.t("common.select"), "·", "@b", AppState.t("common.back"), "·", AppState.t("browser.hold"), "@select", AppState.t("browser.fast")],
    17.0,
    12,
    Color(0.60, 0.66, 0.78),
    BoxContainer.ALIGNMENT_CENTER
  )
  result_hint.name = "ResultControlsHint"
  vbox.add_child(result_hint)


func _build_pause_overlay() -> void:
  _pause_backdrop = ColorRect.new()
  _pause_backdrop.name = "PauseOverlayBackdrop"
  _pause_backdrop.color = Color(0.0, 0.0, 0.0, 0.72)
  _pause_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
  _pause_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
  _pause_backdrop.visible = false
  add_child(_pause_backdrop)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  _pause_backdrop.add_child(center)

  _pause_panel = PanelContainer.new()
  _pause_panel.name = "PausePanel"
  _pause_panel.custom_minimum_size = Vector2(460, 0)
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#181b26")
  style.border_color = Color("#4cc9f0")
  style.set_border_width_all(3)
  style.set_corner_radius_all(10)
  style.set_content_margin_all(24)
  _pause_panel.add_theme_stylebox_override("panel", style)
  center.add_child(_pause_panel)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 14)
  _pause_panel.add_child(vbox)

  var title := Label.new()
  title.name = "PauseTitle"
  title.text = AppState.t("player.paused")
  title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  title.add_theme_font_size_override("font_size", 32)
  title.add_theme_color_override("font_color", Color("#4cc9f0"))
  vbox.add_child(title)

  _pause_subtitle = Label.new()
  _pause_subtitle.name = "PauseSubtitle"
  _pause_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _pause_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _pause_subtitle.add_theme_font_size_override("font_size", 16)
  _pause_subtitle.modulate = Color(0.82, 0.86, 0.94)
  vbox.add_child(_pause_subtitle)

  var actions := HBoxContainer.new()
  actions.alignment = BoxContainer.ALIGNMENT_CENTER
  actions.add_theme_constant_override("separation", 12)
  vbox.add_child(actions)

  _pause_resume_btn = Button.new()
  _pause_resume_btn.name = "PauseResumeButton"
  _pause_resume_btn.text = AppState.t("common.resume")
  _pause_resume_btn.custom_minimum_size = Vector2(124, 40)
  _pause_resume_btn.focus_mode = Control.FOCUS_ALL
  _pause_resume_btn.focus_entered.connect(_on_overlay_button_focused)
  _pause_resume_btn.pressed.connect(_on_pause_resume_pressed)
  actions.add_child(_pause_resume_btn)

  _pause_retry_btn = Button.new()
  _pause_retry_btn.name = "PauseRetryButton"
  _pause_retry_btn.text = AppState.t("common.retry")
  _pause_retry_btn.custom_minimum_size = Vector2(124, 40)
  _pause_retry_btn.focus_mode = Control.FOCUS_ALL
  _pause_retry_btn.focus_entered.connect(_on_overlay_button_focused)
  _pause_retry_btn.pressed.connect(_on_pause_retry_pressed)
  actions.add_child(_pause_retry_btn)

  _pause_quit_btn = Button.new()
  _pause_quit_btn.name = "PauseQuitButton"
  _pause_quit_btn.text = AppState.t("common.quit")
  _pause_quit_btn.custom_minimum_size = Vector2(124, 40)
  _pause_quit_btn.focus_mode = Control.FOCUS_ALL
  _pause_quit_btn.focus_entered.connect(_on_overlay_button_focused)
  _pause_quit_btn.pressed.connect(_on_pause_quit_pressed)
  actions.add_child(_pause_quit_btn)

  var hint := ButtonIcon.build_prompt_row(
    ["@start", "/", "@b", AppState.t("player.pause_hint_resume"), "·", "@select", "+", "@start", AppState.t("player.fast_restart")],
    18.0,
    12,
    Color(0.60, 0.66, 0.78),
    BoxContainer.ALIGNMENT_CENTER
  )
  hint.name = "PauseControlsHint"
  vbox.add_child(hint)


func _build_core_missing_modal() -> void:
  _core_downloader = CoreDownloader.new()
  _core_downloader.name = "CoreDownloader"
  _core_downloader.download_started.connect(_on_core_download_started)
  _core_downloader.download_progress.connect(_on_core_download_progress)
  _core_downloader.download_finished.connect(_on_core_download_finished)
  add_child(_core_downloader)

  _core_modal_backdrop = ColorRect.new()
  _core_modal_backdrop.name = "CoreMissingModalBackdrop"
  _core_modal_backdrop.color = Color(0.0, 0.0, 0.0, 0.76)
  _core_modal_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
  _core_modal_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
  _core_modal_backdrop.visible = false
  add_child(_core_modal_backdrop)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  _core_modal_backdrop.add_child(center)

  _core_modal_panel = PanelContainer.new()
  _core_modal_panel.name = "CoreMissingPanel"
  _core_modal_panel.custom_minimum_size = Vector2(540, 0)
  center.add_child(_core_modal_panel)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 14)
  _core_modal_panel.add_child(vbox)

  _core_modal_title = Label.new()
  _core_modal_title.name = "CoreMissingTitle"
  _core_modal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _core_modal_title.add_theme_font_size_override("font_size", 28)
  vbox.add_child(_core_modal_title)

  _core_modal_message = Label.new()
  _core_modal_message.name = "CoreMissingMessage"
  _core_modal_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _core_modal_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _core_modal_message.add_theme_font_size_override("font_size", 16)
  _core_modal_message.modulate = Color(0.86, 0.90, 0.96)
  vbox.add_child(_core_modal_message)

  _core_modal_progress_bar = ProgressBar.new()
  _core_modal_progress_bar.name = "CoreMissingProgressBar"
  _core_modal_progress_bar.min_value = 0.0
  _core_modal_progress_bar.max_value = 100.0
  _core_modal_progress_bar.custom_minimum_size = Vector2(0, 14)
  _core_modal_progress_bar.visible = false
  vbox.add_child(_core_modal_progress_bar)

  _core_modal_status = Label.new()
  _core_modal_status.name = "CoreMissingStatus"
  _core_modal_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _core_modal_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _core_modal_status.add_theme_font_size_override("font_size", 14)
  _core_modal_status.visible = false
  vbox.add_child(_core_modal_status)

  var actions := HBoxContainer.new()
  actions.alignment = BoxContainer.ALIGNMENT_CENTER
  actions.add_theme_constant_override("separation", 14)
  vbox.add_child(actions)

  _core_modal_download_btn = Button.new()
  _core_modal_download_btn.name = "CoreMissingDownloadButton"
  _core_modal_download_btn.text = AppState.t("player.download_core")
  _core_modal_download_btn.custom_minimum_size = Vector2(180, 42)
  _core_modal_download_btn.focus_mode = Control.FOCUS_ALL
  _core_modal_download_btn.focus_entered.connect(_on_overlay_button_focused)
  _core_modal_download_btn.pressed.connect(_on_core_modal_download_pressed)
  actions.add_child(_core_modal_download_btn)

  _core_modal_back_btn = Button.new()
  _core_modal_back_btn.name = "CoreMissingBackButton"
  _core_modal_back_btn.text = AppState.t("common.back")
  _core_modal_back_btn.custom_minimum_size = Vector2(140, 42)
  _core_modal_back_btn.focus_mode = Control.FOCUS_ALL
  _core_modal_back_btn.focus_entered.connect(_on_overlay_button_focused)
  _core_modal_back_btn.pressed.connect(_on_core_modal_back_pressed)
  actions.add_child(_core_modal_back_btn)

  var hint := ButtonIcon.build_prompt_row(
    ["@a", AppState.t("common.select"), "·", "@b", AppState.t("common.back")],
    17.0,
    12,
    Color(0.60, 0.66, 0.78),
    BoxContainer.ALIGNMENT_CENTER
  )
  hint.name = "CoreMissingControlsHint"
  vbox.add_child(hint)


func _apply_core_modal_style(border_hex: String) -> void:
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#181b26")
  style.border_color = Color(border_hex)
  style.set_border_width_all(3)
  style.set_corner_radius_all(10)
  style.set_content_margin_all(26)
  _core_modal_panel.add_theme_stylebox_override("panel", style)


func _launch_with_core_check(
    core_name: String,
    rom_path: String,
    initial_state: PackedByteArray,
    launch_mode: String
) -> void:
  _pending_core_name = core_name
  _pending_rom_path = rom_path
  _pending_initial_state = initial_state
  _pending_launch_mode = launch_mode

  var core_path := CoreResolver.resolve_core_path(core_name)
  if core_path.is_empty():
    _show_core_missing_modal(core_name)
    return

  _execute_pending_launch()


func _execute_pending_launch() -> void:
  var core_name := _pending_core_name
  var rom_path := _pending_rom_path
  var initial_state := _pending_initial_state
  var launch_mode := _pending_launch_mode

  var ok := start_rom(core_name, rom_path, initial_state)
  if not ok:
    _show_core_error_modal(
      AppState.t("player.core_load_failed_title"),
      status_label.text if not status_label.text.is_empty() else AppState.t("player.core_load_failed_body", [core_name])
    )
    return

  match launch_mode:
    "playlist_start", "challenge":
      _update_emulator_canvas_size()
      if not _check_and_prompt_unbound_buttons(launch_mode):
        _begin_challenge_countdown()
    "playlist_advance":
      _update_emulator_canvas_size()
      _refresh_sidebar_metadata()
      if not _check_and_prompt_unbound_buttons(launch_mode):
        _playlist_transitioning = false
        _begin_challenge_countdown()
    "studio":
      if _creator_panel != null:
        open_studio_state_picker(true)
    _:
      pass


func _show_core_missing_modal(core_name: String) -> void:
  if _countdown_overlay != null:
    _countdown_overlay.visible = false
  host.set_paused(true)
  audio_player.stream_paused = true

  _pending_core_info = CoreDownloader.get_core_info(core_name)
  _core_modal_progress_bar.visible = false
  _core_modal_progress_bar.value = 0.0
  _core_modal_status.visible = false
  _core_modal_status.text = ""
  _core_modal_back_btn.text = AppState.t("common.back")
  _core_modal_back_btn.disabled = false

  if not _pending_core_info.is_empty():
    _apply_core_modal_style("#4cc9f0")
    _core_modal_title.text = AppState.t("player.missing_core_title")
    _core_modal_title.add_theme_color_override("font_color", Color("#4cc9f0"))
    var core_display := "%s (%s)" % [str(_pending_core_info.get("name", core_name)), str(_pending_core_info.get("system", ""))]
    _core_modal_message.text = AppState.t("player.missing_core_body", [core_display])
    _core_modal_download_btn.text = AppState.t("player.download_core")
    _core_modal_download_btn.visible = true
    _core_modal_download_btn.disabled = false
  else:
    _apply_core_modal_style("#e05252")
    _core_modal_title.text = AppState.t("player.unknown_core_title")
    _core_modal_title.add_theme_color_override("font_color", Color("#ff6b6b"))
    _core_modal_message.text = AppState.t("player.unknown_core_body", [core_name, CoreResolver.get_cores_dir()])
    _core_modal_download_btn.visible = false
    _core_modal_download_btn.disabled = true

  _core_modal_backdrop.visible = true
  _suppress_overlay_focus_sfx = true
  if _core_modal_download_btn.visible:
    _core_modal_download_btn.call_deferred("grab_focus")
  else:
    _core_modal_back_btn.call_deferred("grab_focus")
  call_deferred("_clear_overlay_focus_sfx_suppress")


func _show_core_error_modal(title_text: String, body_text: String) -> void:
  if _countdown_overlay != null:
    _countdown_overlay.visible = false
  host.set_paused(true)
  audio_player.stream_paused = true
  _pending_core_info = {}
  _apply_core_modal_style("#e05252")
  _core_modal_title.text = title_text
  _core_modal_title.add_theme_color_override("font_color", Color("#ff6b6b"))
  _core_modal_message.text = body_text
  _core_modal_progress_bar.visible = false
  _core_modal_status.visible = false
  _core_modal_download_btn.visible = false
  _core_modal_download_btn.disabled = true
  _core_modal_back_btn.text = AppState.t("common.back")
  _core_modal_back_btn.disabled = false
  _core_modal_backdrop.visible = true
  _suppress_overlay_focus_sfx = true
  _core_modal_back_btn.call_deferred("grab_focus")
  call_deferred("_clear_overlay_focus_sfx_suppress")


func _on_core_modal_download_pressed() -> void:
  if _core_downloader == null or _core_downloader.is_downloading() or _pending_core_info.is_empty():
    return
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("confirm")
  var core_id := str(_pending_core_info.get("id", ""))
  _core_modal_download_btn.disabled = true
  _core_modal_back_btn.text = AppState.t("common.cancel")
  _core_modal_progress_bar.visible = true
  _core_modal_progress_bar.value = 0.0
  _core_modal_status.visible = true
  _core_modal_status.add_theme_color_override("font_color", Color("#9cc4ff"))
  _core_modal_status.text = AppState.t("library.downloading_core", [str(_pending_core_info.get("name", core_id))])
  var err := _core_downloader.download_core(core_id)
  if err != OK:
    _on_core_download_finished(core_id, false, "Could not start download (error %d)." % err)


func _on_core_modal_back_pressed() -> void:
  if _core_downloader != null and _core_downloader.is_downloading():
    _core_downloader.cancel()
    return
  _core_modal_backdrop.visible = false
  _playlist_transitioning = false
  _on_back_pressed()


func _on_core_download_started(_core_id: String, _url: String) -> void:
  if _core_modal_status != null:
    _core_modal_status.visible = true
    _core_modal_status.text = AppState.t("library.downloading_core", [str(_pending_core_info.get("name", _core_id))])


func _on_core_download_progress(_core_id: String, downloaded_bytes: int, total_bytes: int) -> void:
  if _core_modal_backdrop == null or not _core_modal_backdrop.visible:
    return
  var core_name := str(_pending_core_info.get("name", _core_id))
  if total_bytes > 0:
    var pct := clampf(float(downloaded_bytes) * 100.0 / float(total_bytes), 0.0, 100.0)
    _core_modal_progress_bar.value = pct
    _core_modal_status.text = AppState.t("library.downloading_progress", [
      core_name,
      _format_download_bytes(downloaded_bytes),
      _format_download_bytes(total_bytes),
      pct,
    ])
  elif downloaded_bytes > 0:
    _core_modal_status.text = AppState.t("library.downloading_bytes", [
      core_name,
      _format_download_bytes(downloaded_bytes),
    ])


func _on_core_download_finished(core_id: String, ok: bool, message: String) -> void:
  if _core_modal_backdrop == null or not _core_modal_backdrop.visible:
    return
  _core_modal_back_btn.text = AppState.t("common.back")
  if ok:
    _core_modal_progress_bar.value = 100.0
    _core_modal_backdrop.visible = false
    _release_gui_focus()
    _execute_pending_launch()
  else:
    _core_modal_progress_bar.visible = false
    _core_modal_status.visible = true
    _core_modal_status.add_theme_color_override("font_color", Color("#ff8a8a"))
    _core_modal_status.text = AppState.t("library.download_failed", [core_id, message])
    _core_modal_download_btn.text = AppState.t("player.retry_download")
    _core_modal_download_btn.disabled = false
    _core_modal_download_btn.grab_focus()


static func _format_download_bytes(byte_count: int) -> String:
  if byte_count >= 1048576:
    return "%.1f MB" % (float(byte_count) / 1048576.0)
  if byte_count >= 1024:
    return "%.0f KB" % (float(byte_count) / 1024.0)
  return "%d B" % byte_count


func _build_unbound_buttons_modal() -> void:
  _unbound_modal_backdrop = ColorRect.new()
  _unbound_modal_backdrop.name = "UnboundButtonsModalBackdrop"
  _unbound_modal_backdrop.color = Color(0.0, 0.0, 0.0, 0.78)
  _unbound_modal_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
  _unbound_modal_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
  _unbound_modal_backdrop.visible = false
  add_child(_unbound_modal_backdrop)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  _unbound_modal_backdrop.add_child(center)

  _unbound_modal_panel = PanelContainer.new()
  _unbound_modal_panel.name = "UnboundButtonsPanel"
  _unbound_modal_panel.custom_minimum_size = Vector2(580, 0)
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#181b26")
  style.border_color = Color("#f6c945")
  style.set_border_width_all(3)
  style.set_corner_radius_all(10)
  style.set_content_margin_all(24)
  _unbound_modal_panel.add_theme_stylebox_override("panel", style)
  center.add_child(_unbound_modal_panel)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 14)
  _unbound_modal_panel.add_child(vbox)

  _unbound_modal_title = Label.new()
  _unbound_modal_title.name = "UnboundButtonsTitle"
  _unbound_modal_title.text = AppState.t("player.unbound_buttons_title")
  _unbound_modal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _unbound_modal_title.add_theme_font_size_override("font_size", 26)
  _unbound_modal_title.add_theme_color_override("font_color", Color("#ffd166"))
  vbox.add_child(_unbound_modal_title)

  _unbound_modal_message = Label.new()
  _unbound_modal_message.name = "UnboundButtonsMessage"
  _unbound_modal_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _unbound_modal_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _unbound_modal_message.add_theme_font_size_override("font_size", 15)
  _unbound_modal_message.modulate = Color(0.86, 0.90, 0.96)
  vbox.add_child(_unbound_modal_message)

  _unbound_modal_list = VBoxContainer.new()
  _unbound_modal_list.name = "UnboundButtonsList"
  _unbound_modal_list.add_theme_constant_override("separation", 8)
  _unbound_modal_list.visible = false
  vbox.add_child(_unbound_modal_list)

  var actions := HBoxContainer.new()
  actions.alignment = BoxContainer.ALIGNMENT_CENTER
  actions.add_theme_constant_override("separation", 12)
  vbox.add_child(actions)

  _unbound_modal_settings_btn = Button.new()
  _unbound_modal_settings_btn.name = "UnboundControllerSettingsButton"
  _unbound_modal_settings_btn.text = AppState.t("player.controller_settings")
  _unbound_modal_settings_btn.custom_minimum_size = Vector2(190, 40)
  _unbound_modal_settings_btn.focus_mode = Control.FOCUS_ALL
  _unbound_modal_settings_btn.focus_entered.connect(_on_overlay_button_focused)
  _unbound_modal_settings_btn.pressed.connect(_on_unbound_open_bind_view_pressed)
  actions.add_child(_unbound_modal_settings_btn)

  _unbound_modal_play_btn = Button.new()
  _unbound_modal_play_btn.name = "UnboundContinueButton"
  _unbound_modal_play_btn.text = AppState.t("player.continue_anyway")
  _unbound_modal_play_btn.custom_minimum_size = Vector2(160, 40)
  _unbound_modal_play_btn.focus_mode = Control.FOCUS_ALL
  _unbound_modal_play_btn.focus_entered.connect(_on_overlay_button_focused)
  _unbound_modal_play_btn.pressed.connect(_on_unbound_continue_pressed)
  actions.add_child(_unbound_modal_play_btn)

  _unbound_modal_back_btn = Button.new()
  _unbound_modal_back_btn.name = "UnboundBackButton"
  _unbound_modal_back_btn.text = AppState.t("common.back")
  _unbound_modal_back_btn.custom_minimum_size = Vector2(110, 40)
  _unbound_modal_back_btn.focus_mode = Control.FOCUS_ALL
  _unbound_modal_back_btn.focus_entered.connect(_on_overlay_button_focused)
  _unbound_modal_back_btn.pressed.connect(_on_unbound_back_pressed)
  actions.add_child(_unbound_modal_back_btn)

  _unbound_modal_hint = ButtonIcon.build_prompt_row(
    ["@a", AppState.t("common.select"), "·", "@b", AppState.t("common.back")],
    17.0,
    12,
    Color(0.60, 0.66, 0.78),
    BoxContainer.ALIGNMENT_CENTER
  )
  _unbound_modal_hint.name = "UnboundControlsHint"
  vbox.add_child(_unbound_modal_hint)


func _check_and_prompt_unbound_buttons(launch_mode: String) -> bool:
  if _active_challenge == null:
    return false
  _active_button_overrides = AppState.storage.get_console_button_mappings(_active_console_id)
  var unbound := InputBindings.get_unbound_buttons(
    _active_console_id,
    _active_challenge.get_effective_enabled_buttons(),
    _active_button_overrides
  )
  if unbound.is_empty():
    return false

  _unbound_launch_mode = launch_mode
  _unbound_button_defs = unbound
  _unbound_in_bind_view = false
  _unbound_capturing_key = ""

  if _countdown_overlay != null:
    _countdown_overlay.visible = false
  host.clear_inputs()
  host.set_paused(true)
  audio_player.stream_paused = true

  _refresh_unbound_modal_view()
  _unbound_modal_backdrop.visible = true
  _suppress_overlay_focus_sfx = true
  _unbound_modal_settings_btn.call_deferred("grab_focus")
  call_deferred("_clear_overlay_focus_sfx_suppress")
  return true


func _get_console_display_name(console_id: String) -> String:
  match console_id:
    InputBindings.CONSOLE_SNES:
      return AppState.t("settings.console_snes")
    InputBindings.CONSOLE_GB:
      return AppState.t("settings.console_gb")
    _:
      return AppState.t("settings.console_nes")


func _refresh_unbound_modal_view(focus_target_key: String = "") -> void:
  _active_button_overrides = AppState.storage.get_console_button_mappings(_active_console_id)
  var console_label := _get_console_display_name(_active_console_id)

  if not _unbound_in_bind_view:
    var names: PackedStringArray = []
    for bdef in _unbound_button_defs:
      names.append(str(bdef["label"]))
    _unbound_modal_title.text = AppState.t("player.unbound_buttons_title")
    _unbound_modal_message.text = AppState.t("player.unbound_buttons_body", [console_label, ", ".join(names)])
    _unbound_modal_list.visible = false
    _unbound_modal_settings_btn.visible = true
    _unbound_modal_play_btn.text = AppState.t("player.continue_anyway")
    return

  _unbound_modal_title.text = AppState.t("player.controller_settings")
  _unbound_modal_message.text = AppState.t("player.unbound_bind_hint", [console_label])
  _unbound_modal_settings_btn.visible = false
  _unbound_modal_list.visible = true

  for child in _unbound_modal_list.get_children():
    _unbound_modal_list.remove_child(child)
    child.queue_free()

  var remaining_unbound := 0
  var first_unbound_btn: Button = null
  var matched_focus_btn: Button = null

  for bdef in _unbound_button_defs:
    var bkey := str(bdef["key"])
    var ov: Variant = _active_button_overrides.get(bkey, {})
    var ov_dict: Dictionary = ov if ov is Dictionary else {}
    var is_bound := InputBindings.is_button_bound(_active_console_id, bkey, _active_button_overrides)
    if not is_bound:
      remaining_unbound += 1

    var card := PanelContainer.new()
    var cstyle := StyleBoxFlat.new()
    cstyle.bg_color = Color("#1e2334")
    cstyle.border_color = Color("#4ce07a") if is_bound else Color("#f6c945")
    cstyle.set_border_width_all(1)
    cstyle.set_corner_radius_all(6)
    cstyle.content_margin_left = 12
    cstyle.content_margin_right = 12
    cstyle.content_margin_top = 8
    cstyle.content_margin_bottom = 8
    card.add_theme_stylebox_override("panel", cstyle)
    _unbound_modal_list.add_child(card)

    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    card.add_child(row)

    var name_lbl := Label.new()
    name_lbl.text = str(bdef["label"])
    name_lbl.custom_minimum_size = Vector2(90, 0)
    name_lbl.add_theme_font_size_override("font_size", 15)
    name_lbl.add_theme_color_override("font_color", Color("#f2f5ff"))
    row.add_child(name_lbl)

    var desc_lbl := Label.new()
    desc_lbl.text = InputBindings.describe_binding(bdef, ov_dict, AppState.t("settings.unbound"))
    desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    desc_lbl.add_theme_font_size_override("font_size", 13)
    desc_lbl.modulate = Color(0.65, 0.94, 0.78) if is_bound else Color(1.0, 0.85, 0.45)
    row.add_child(desc_lbl)

    var bind_btn := Button.new()
    bind_btn.name = "QuickBindBtn_" + bkey
    bind_btn.custom_minimum_size = Vector2(150, 34)
    bind_btn.focus_mode = Control.FOCUS_ALL
    bind_btn.focus_entered.connect(_on_overlay_button_focused)
    bind_btn.text = AppState.t("settings.press_any_button") if _unbound_capturing_key == bkey else AppState.t("player.bind_button")
    var captured_key := bkey
    bind_btn.pressed.connect(func() -> void: _start_unbound_capture(captured_key, bind_btn))
    row.add_child(bind_btn)

    if not is_bound and first_unbound_btn == null:
      first_unbound_btn = bind_btn
    if not focus_target_key.is_empty() and focus_target_key == bkey:
      matched_focus_btn = bind_btn

  _unbound_modal_play_btn.text = AppState.t("common.play") if remaining_unbound == 0 else AppState.t("player.continue_anyway")

  _suppress_overlay_focus_sfx = true
  if matched_focus_btn != null:
    matched_focus_btn.call_deferred("grab_focus")
  elif first_unbound_btn != null:
    first_unbound_btn.call_deferred("grab_focus")
  else:
    _unbound_modal_play_btn.call_deferred("grab_focus")
  call_deferred("_clear_overlay_focus_sfx_suppress")


func _on_unbound_open_bind_view_pressed() -> void:
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("confirm")
  _unbound_in_bind_view = true
  _unbound_capturing_key = ""
  _refresh_unbound_modal_view()


func _start_unbound_capture(button_key: String, btn: Button) -> void:
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("move")
  _unbound_capturing_key = button_key
  _unbound_capture_ready_msec = Time.get_ticks_msec() + 140
  if is_instance_valid(btn):
    btn.text = AppState.t("settings.press_any_button")


func _handle_unbound_modal_input(event: InputEvent) -> void:
  if not _unbound_capturing_key.is_empty():
    if Time.get_ticks_msec() < _unbound_capture_ready_msec:
      return
    if event is InputEventKey and event.pressed and not event.echo:
      get_viewport().set_input_as_handled()
      var prev_key := _unbound_capturing_key
      _unbound_capturing_key = ""
      if event.keycode != KEY_ESCAPE and int(event.keycode) > 0:
        if not mute_button.button_pressed:
          AppState.play_ui_sfx("confirm")
        AppState.storage.set_console_button_binding(_active_console_id, prev_key, "key", int(event.keycode))
      _refresh_unbound_modal_view()
      return
    if event is InputEventJoypadButton and event.pressed:
      get_viewport().set_input_as_handled()
      var prev_key := _unbound_capturing_key
      _unbound_capturing_key = ""
      if not mute_button.button_pressed:
        AppState.play_ui_sfx("confirm")
      AppState.storage.set_console_button_binding(_active_console_id, prev_key, "joy", int(event.button_index))
      _refresh_unbound_modal_view()
      return
    return

  if event.is_action_pressed("pad_b") or event.is_action_pressed("ui_cancel"):
    get_viewport().set_input_as_handled()
    _on_unbound_back_pressed()


func _on_unbound_continue_pressed() -> void:
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("confirm")
  _unbound_capturing_key = ""
  _unbound_modal_backdrop.visible = false
  _release_gui_focus()
  _active_button_overrides = AppState.storage.get_console_button_mappings(_active_console_id)
  if _unbound_launch_mode == "playlist_advance":
    _playlist_transitioning = false
  _begin_challenge_countdown()


func _on_unbound_back_pressed() -> void:
  _unbound_capturing_key = ""
  _unbound_modal_backdrop.visible = false
  _playlist_transitioning = false
  _on_back_pressed()


static func _is_menu_button_event(event: InputEvent) -> bool:
  return event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START


static func _is_physical_select_held(event: InputEvent = null) -> bool:
  if Input.is_action_pressed("pad_select"):
    return true
  if event is InputEventJoypadButton:
    if Input.is_joy_button_pressed(event.device, JOY_BUTTON_BACK):
      return true
  for dev in Input.get_connected_joypads():
    if Input.is_joy_button_pressed(dev, JOY_BUTTON_BACK):
      return true
  return false


func _trigger_fast_restart() -> void:
  if not host.is_running() or _playlist_transitioning:
    return
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("confirm")
  AppState.fast_start_requested = true
  _cancel_countdown()
  _cancel_rewind()
  _hide_pause_overlay()
  if _is_playlist_mode():
    _restart_playlist_from_stage_zero()
  else:
    _reload_active_challenge_from_disk()
    _begin_challenge_countdown()


func _on_sidebar_menu_pressed() -> void:
  if _active_challenge == null or _result_showing or _pause_showing:
    return
  if _core_modal_backdrop != null and _core_modal_backdrop.visible:
    return
  if not _in_countdown and not _playlist_transitioning and host.is_running():
    _open_pause_overlay()


func _on_overlay_button_focused() -> void:
  if not _suppress_overlay_focus_sfx and not mute_button.button_pressed:
    AppState.play_ui_sfx("move")


func _open_pause_overlay() -> void:
  if _pause_showing or _result_showing or not host.is_running():
    return
  _pause_showing = true
  _pause_input_ready_msec = Time.get_ticks_msec() + 180
  host.clear_inputs()
  host.set_paused(true)
  audio_player.stream_paused = true
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("pause")
  _pause_subtitle.text = _active_challenge.name if _active_challenge != null else ""
  _pause_backdrop.visible = true
  _set_background_modal_blocked(true)
  _suppress_overlay_focus_sfx = true
  _pause_retry_btn.grab_focus()
  _suppress_overlay_focus_sfx = false


func _hide_pause_overlay() -> void:
  _pause_showing = false
  if _pause_backdrop != null:
    _pause_backdrop.visible = false
  if not _result_showing:
    _set_background_modal_blocked(false)


func _on_pause_resume_pressed() -> void:
  if not _pause_showing:
    return
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("back")
  _hide_pause_overlay()
  if host.is_running():
    if not _rewinding:
      host.set_paused(false)
    audio_player.stream_paused = mute_button.button_pressed


func _on_pause_retry_pressed() -> void:
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("confirm")
  _hide_pause_overlay()
  if _is_playlist_mode():
    _restart_playlist_from_stage_zero()
  else:
    _reload_active_challenge_from_disk()
    _begin_challenge_countdown()


func _on_pause_quit_pressed() -> void:
  _hide_pause_overlay()
  _on_back_pressed()


func _build_studio_state_picker() -> void:
  _state_picker_backdrop = ColorRect.new()
  _state_picker_backdrop.name = "StudioStatePickerBackdrop"
  _state_picker_backdrop.color = Color(0.0, 0.0, 0.0, 0.72)
  _state_picker_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
  _state_picker_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
  _state_picker_backdrop.visible = false
  add_child(_state_picker_backdrop)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  _state_picker_backdrop.add_child(center)

  var panel := PanelContainer.new()
  panel.name = "StudioStatePickerPanel"
  panel.custom_minimum_size = Vector2(560, 0)
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#181b26")
  style.border_color = Color("#4cc9f0")
  style.set_border_width_all(2)
  style.set_corner_radius_all(10)
  style.set_content_margin_all(20)
  panel.add_theme_stylebox_override("panel", style)
  center.add_child(panel)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 12)
  panel.add_child(vbox)

  _state_picker_title = Label.new()
  _state_picker_title.text = "Choose Starting State"
  _state_picker_title.add_theme_font_size_override("font_size", 22)
  _state_picker_title.add_theme_color_override("font_color", Color("#f2f5ff"))
  vbox.add_child(_state_picker_title)

  var sub := Label.new()
  sub.text = "Boot fresh, load a reusable editor state, jump to an existing challenge's start state, or browse for a .state file."
  sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  sub.add_theme_font_size_override("font_size", 12)
  sub.modulate = Color(0.72, 0.78, 0.88)
  vbox.add_child(sub)

  var scroll := ScrollContainer.new()
  scroll.custom_minimum_size = Vector2(0, 220)
  scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
  scroll.clip_contents = true
  vbox.add_child(scroll)

  _state_picker_list = VBoxContainer.new()
  _state_picker_list.name = "StudioStatePickerList"
  _state_picker_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _state_picker_list.add_theme_constant_override("separation", 6)
  scroll.add_child(_state_picker_list)

  var actions := HBoxContainer.new()
  actions.alignment = BoxContainer.ALIGNMENT_END
  actions.add_theme_constant_override("separation", 10)
  vbox.add_child(actions)

  var browse_btn := Button.new()
  browse_btn.name = "StatePickerBrowseButton"
  browse_btn.text = "Browse File..."
  browse_btn.pressed.connect(func() -> void:
    _close_studio_state_picker(false)
    _on_load_state_pressed()
  )
  actions.add_child(browse_btn)

  _state_picker_fresh_btn = Button.new()
  _state_picker_fresh_btn.name = "StatePickerFreshButton"
  _state_picker_fresh_btn.text = "▶ Start Fresh"
  _state_picker_fresh_btn.custom_minimum_size = Vector2(140, 36)
  _state_picker_fresh_btn.pressed.connect(func() -> void: _close_studio_state_picker(true))
  actions.add_child(_state_picker_fresh_btn)


func _build_archive_rom_picker() -> void:
  _archive_picker_backdrop = ColorRect.new()
  _archive_picker_backdrop.name = "ArchiveRomPickerBackdrop"
  _archive_picker_backdrop.color = Color(0.0, 0.0, 0.0, 0.74)
  _archive_picker_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
  _archive_picker_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
  _archive_picker_backdrop.visible = false
  add_child(_archive_picker_backdrop)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  _archive_picker_backdrop.add_child(center)

  var panel := PanelContainer.new()
  panel.name = "ArchiveRomPickerPanel"
  panel.custom_minimum_size = Vector2(580, 0)
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#181b26")
  style.border_color = Color("#5ce1e6")
  style.set_border_width_all(2)
  style.set_corner_radius_all(10)
  style.set_content_margin_all(20)
  panel.add_theme_stylebox_override("panel", style)
  center.add_child(panel)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 10)
  panel.add_child(vbox)

  var title := Label.new()
  title.text = "Select ROM from Archive"
  title.add_theme_font_size_override("font_size", 22)
  title.add_theme_color_override("font_color", Color("#f2f5ff"))
  vbox.add_child(title)

  _archive_picker_subtitle = Label.new()
  _archive_picker_subtitle.name = "ArchiveRomPickerSubtitle"
  _archive_picker_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _archive_picker_subtitle.add_theme_font_size_override("font_size", 12)
  _archive_picker_subtitle.modulate = Color(0.72, 0.78, 0.88)
  vbox.add_child(_archive_picker_subtitle)

  _archive_picker_search = LineEdit.new()
  _archive_picker_search.name = "ArchiveRomPickerSearch"
  _archive_picker_search.placeholder_text = "Filter ROMs by name or region (e.g. USA, Rev 1)..."
  _archive_picker_search.clear_button_enabled = true
  _archive_picker_search.text_changed.connect(func(_t: String) -> void: _rebuild_archive_rom_picker_list())
  vbox.add_child(_archive_picker_search)

  var scroll := ScrollContainer.new()
  scroll.custom_minimum_size = Vector2(0, 260)
  scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
  scroll.follow_focus = true
  scroll.clip_contents = true
  vbox.add_child(scroll)

  _archive_picker_list = VBoxContainer.new()
  _archive_picker_list.name = "ArchiveRomPickerList"
  _archive_picker_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _archive_picker_list.add_theme_constant_override("separation", 6)
  scroll.add_child(_archive_picker_list)

  var actions := HBoxContainer.new()
  actions.alignment = BoxContainer.ALIGNMENT_END
  actions.add_theme_constant_override("separation", 10)
  vbox.add_child(actions)

  _archive_picker_cancel_btn = Button.new()
  _archive_picker_cancel_btn.name = "ArchivePickerCancelButton"
  _archive_picker_cancel_btn.text = "Cancel"
  _archive_picker_cancel_btn.custom_minimum_size = Vector2(100, 34)
  _archive_picker_cancel_btn.pressed.connect(func() -> void: _close_archive_rom_picker(true))
  actions.add_child(_archive_picker_cancel_btn)


func _open_archive_rom_picker(archive_path: String, entries: Array[Dictionary]) -> void:
  if _archive_picker_backdrop == null:
    return
  _archive_picker_path = archive_path
  _archive_picker_entries = entries
  _stop_studio_hold_rewind()
  if host.is_running():
    host.clear_inputs()
    host.set_paused(true)
    audio_player.stream_paused = true

  _archive_picker_subtitle.text = "%s · %d ROM(s) found" % [archive_path.get_file(), entries.size()]
  _archive_picker_search.text = ""
  _rebuild_archive_rom_picker_list()

  _archive_picker_backdrop.visible = true
  _set_background_modal_blocked(true)
  if _archive_picker_list.get_child_count() > 0:
    var first_btn := _archive_picker_list.get_child(0) as Control
    if first_btn != null:
      first_btn.call_deferred("grab_focus")
  else:
    _archive_picker_cancel_btn.grab_focus()


func _rebuild_archive_rom_picker_list() -> void:
  if _archive_picker_list == null:
    return
  for child in _archive_picker_list.get_children():
    _archive_picker_list.remove_child(child)
    child.queue_free()

  var query := _archive_picker_search.text.strip_edges().to_lower() if _archive_picker_search != null else ""
  var shown := 0
  for item in _archive_picker_entries:
    var fname := str(item["filename"])
    var sys := str(item["system"])
    var entry_name := str(item["entry_name"])
    if not query.is_empty():
      if not (fname.to_lower().contains(query) or sys.to_lower().contains(query) or entry_name.to_lower().contains(query)):
        continue

    shown += 1
    var btn := Button.new()
    btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
    btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    btn.custom_minimum_size = Vector2(0, 34)
    var sz := int(item.get("size", -1))
    if sz > 0:
      btn.text = "[%s]  %s   (%s)" % [sys, fname, RomLibrary.format_bytes(sz)]
    else:
      btn.text = "[%s]  %s" % [sys, fname]
    var full_virtual := "%s#%s" % [_archive_picker_path, entry_name]
    btn.pressed.connect(func() -> void:
      _close_archive_rom_picker(false)
      _load_selected_rom(full_virtual)
    )
    _archive_picker_list.add_child(btn)

  if shown == 0:
    var empty := Label.new()
    empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    empty.text = "No matching ROMs in this archive."
    empty.modulate = Color(0.68, 0.74, 0.84)
    _archive_picker_list.add_child(empty)


func _close_archive_rom_picker(resume_previous: bool) -> void:
  if _archive_picker_backdrop != null:
    _archive_picker_backdrop.visible = false
  _set_background_modal_blocked(false)
  if resume_previous and host.is_running():
    host.set_paused(_studio_paused)
    audio_player.stream_paused = mute_button.button_pressed or _studio_paused


func open_studio_state_picker(is_on_rom_load: bool) -> void:
  if _state_picker_backdrop == null or not host.is_running() or _current_rom_path.is_empty():
    return
  _state_picker_on_load = is_on_rom_load
  _stop_studio_hold_rewind()
  host.clear_inputs()
  host.set_paused(true)
  audio_player.stream_paused = true

  _state_picker_title.text = "Choose Starting State — %s" % RomLibrary.get_rom_display_name(_current_rom_path)
  _state_picker_fresh_btn.text = "▶ Start Fresh" if is_on_rom_load else "Cancel"
  _rebuild_studio_state_picker_list()

  _state_picker_backdrop.visible = true
  _set_background_modal_blocked(true)
  _state_picker_fresh_btn.grab_focus()


func _rebuild_studio_state_picker_list() -> void:
  for child in _state_picker_list.get_children():
    child.queue_free()

  var rom_sha := RomLibrary.compute_rom_sha256(_current_rom_path)
  var items := StudioStateLibrary.list_available_states(_current_rom_path, rom_sha)
  if items.is_empty():
    var empty := Label.new()
    empty.text = "No saved states found for this ROM yet.\nPlay to a spot and use 'Save State' in the Studio to save reusable editor states."
    empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    empty.add_theme_font_size_override("font_size", 13)
    empty.modulate = Color(0.68, 0.74, 0.84)
    _state_picker_list.add_child(empty)
    return

  for item in items:
    var card := PanelContainer.new()
    var st := StyleBoxFlat.new()
    st.bg_color = Color("#1e2334")
    st.border_color = Color("#313a54")
    st.set_border_width_all(1)
    st.set_corner_radius_all(6)
    st.set_content_margin_all(8)
    card.add_theme_stylebox_override("panel", st)
    _state_picker_list.add_child(card)

    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 8)
    card.add_child(row)

    var kind: String = str(item.get("kind", "editor"))
    var tag := Label.new()
    tag.custom_minimum_size = Vector2(72, 0)
    tag.add_theme_font_size_override("font_size", 11)
    if kind == "editor":
      tag.text = "[EDITOR]"
      tag.modulate = Color("#5ce1e6")
    elif kind == "challenge":
      tag.text = "[CHALLENGE]"
      tag.modulate = Color("#4ce07a")
    else:
      tag.text = "[QUICK]"
      tag.modulate = Color("#ffd166")
    row.add_child(tag)

    var name_lbl := Label.new()
    name_lbl.text = "%s  (%s)" % [str(item["name"]), RomLibrary.format_bytes(int(item["bytes"]))]
    name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    name_lbl.clip_text = true
    name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    name_lbl.add_theme_font_size_override("font_size", 13)
    row.add_child(name_lbl)

    var load_btn := Button.new()
    load_btn.text = "Load"
    var captured_item := item
    load_btn.pressed.connect(func() -> void:
      _close_studio_state_picker(true)
      if captured_item.has("state_bytes"):
        load_state_bytes(captured_item["state_bytes"])
      else:
        load_state_file(str(captured_item["path"]))
    )
    row.add_child(load_btn)

    if kind == "editor":
      var del_btn := Button.new()
      del_btn.text = "×"
      var spath := str(item["path"])
      del_btn.pressed.connect(func() -> void:
        StudioStateLibrary.delete_editor_state(_current_rom_path, spath)
        _rebuild_studio_state_picker_list()
        if _creator_panel != null:
          _creator_panel.refresh_editor_states_list()
      )
      row.add_child(del_btn)


func _close_studio_state_picker(resume_emulation: bool) -> void:
  if _state_picker_backdrop != null:
    _state_picker_backdrop.visible = false
  var export_open := _export_choice_backdrop != null and _export_choice_backdrop.visible
  if not _result_showing and not _pause_showing and not export_open:
    _set_background_modal_blocked(false)
  if resume_emulation and host.is_running():
    if _state_picker_on_load:
      _studio_paused = false
    host.set_paused(_studio_paused)
    audio_player.stream_paused = mute_button.button_pressed or _studio_paused
    _sync_studio_playback_ui()


func _build_studio_export_modal() -> void:
  _export_choice_backdrop = ColorRect.new()
  _export_choice_backdrop.name = "StudioExportChoiceBackdrop"
  _export_choice_backdrop.color = Color(0.0, 0.0, 0.0, 0.72)
  _export_choice_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
  _export_choice_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
  _export_choice_backdrop.visible = false
  add_child(_export_choice_backdrop)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  _export_choice_backdrop.add_child(center)

  var panel := PanelContainer.new()
  panel.name = "StudioExportChoicePanel"
  panel.custom_minimum_size = Vector2(460, 0)
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#181b26")
  style.border_color = Color("#4cc9f0")
  style.set_border_width_all(2)
  style.set_corner_radius_all(10)
  style.set_content_margin_all(22)
  panel.add_theme_stylebox_override("panel", style)
  center.add_child(panel)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 14)
  panel.add_child(vbox)

  var title := Label.new()
  title.text = "Export Challenge"
  title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  title.add_theme_font_size_override("font_size", 24)
  title.add_theme_color_override("font_color", Color("#f2f5ff"))
  vbox.add_child(title)

  var sub := Label.new()
  sub.text = "Choose how to export your challenge:\n• Save creates an editable .challenge/ folder.\n• Share packages a single .challenge zip archive."
  sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  sub.add_theme_font_size_override("font_size", 13)
  sub.modulate = Color(0.76, 0.82, 0.92)
  vbox.add_child(sub)

  var actions := HBoxContainer.new()
  actions.alignment = BoxContainer.ALIGNMENT_CENTER
  actions.add_theme_constant_override("separation", 12)
  vbox.add_child(actions)

  _export_choice_save_btn = Button.new()
  _export_choice_save_btn.name = "ExportSaveFolderButton"
  _export_choice_save_btn.text = "Save (Folder)"
  _export_choice_save_btn.custom_minimum_size = Vector2(140, 42)
  _export_choice_save_btn.pressed.connect(func() -> void:
    _close_studio_export_modal()
    if _creator_panel != null:
      _creator_panel.export_current_challenge_as_directory()
  )
  actions.add_child(_export_choice_save_btn)

  _export_choice_share_btn = Button.new()
  _export_choice_share_btn.name = "ExportShareZipButton"
  _export_choice_share_btn.text = "Share (Zip)"
  _export_choice_share_btn.custom_minimum_size = Vector2(140, 42)
  _export_choice_share_btn.pressed.connect(func() -> void:
    _close_studio_export_modal()
    if _creator_panel != null:
      _creator_panel.export_current_challenge_as_zip()
  )
  actions.add_child(_export_choice_share_btn)

  var cancel_btn := Button.new()
  cancel_btn.name = "ExportCancelButton"
  cancel_btn.text = "Cancel"
  cancel_btn.custom_minimum_size = Vector2(96, 42)
  cancel_btn.pressed.connect(_close_studio_export_modal)
  actions.add_child(cancel_btn)


func open_studio_export_modal() -> void:
  if _export_choice_backdrop == null or _creator_panel == null:
    return
  _stop_studio_hold_rewind()
  host.clear_inputs()
  if host.is_running():
    host.set_paused(true)
    audio_player.stream_paused = true
  _export_choice_backdrop.visible = true
  _set_background_modal_blocked(true)
  _export_choice_save_btn.grab_focus()


func _close_studio_export_modal() -> void:
  if _export_choice_backdrop != null:
    _export_choice_backdrop.visible = false
  var picker_open := _state_picker_backdrop != null and _state_picker_backdrop.visible
  if not _result_showing and not _pause_showing and not picker_open:
    _set_background_modal_blocked(false)
  if host.is_running():
    host.set_paused(_studio_paused)
    audio_player.stream_paused = mute_button.button_pressed or _studio_paused
    _sync_studio_playback_ui()


func _set_background_modal_blocked(blocked: bool) -> void:
  if main_content == null:
    return
  main_content.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if blocked else Control.FOCUS_BEHAVIOR_INHERITED
  main_content.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if blocked else Control.MOUSE_BEHAVIOR_INHERITED


func _hide_result_overlay() -> void:
  _result_showing = false
  _result_is_win = false
  _score_reset_hold_sec = 0.0
  _score_reset_consumed = false
  if _result_reset_bar != null:
    _result_reset_bar.visible = false
    _result_reset_bar.value = 0.0
  if _result_backdrop != null:
    _result_backdrop.visible = false
  _set_background_modal_blocked(false)


func _set_result_reset_hint_mode(mode: int) -> void:
  if _result_reset_hint == null:
    return
  if _result_reset_hint_mode == mode and _result_reset_hint.visible == (mode != 0):
    return
  _result_reset_hint_mode = mode
  if mode == 0:
    _result_reset_hint.visible = false
    return
  _result_reset_hint.visible = true
  if mode == 1:
    ButtonIcon.populate_prompt_row(
      _result_reset_hint,
      ["Hold", "@l", "+", "@r", "to reset all scores"],
      17.0,
      12,
      Color(0.68, 0.72, 0.8)
    )
  else:
    ButtonIcon.populate_prompt_row(
      _result_reset_hint,
      ["Keep holding", "@l", "+", "@r", "to clear scores..."],
      17.0,
      12,
      Color(1.0, 0.65, 0.45)
    )


func _update_score_reset_hold(delta: float) -> void:
  var score_key := _get_active_score_key()
  if not _result_is_win or score_key.is_empty():
    return
  var has_scores := not AppState.storage.get_top_times(score_key, 1).is_empty()
  var holding := Input.is_action_pressed("pad_l") and Input.is_action_pressed("pad_r")
  if not holding:
    _score_reset_hold_sec = 0.0
    _score_reset_consumed = false
    _result_reset_bar.visible = false
    _result_reset_bar.value = 0.0
    _set_result_reset_hint_mode(1 if has_scores else 0)
    return

  if not has_scores or _score_reset_consumed:
    return

  _score_reset_hold_sec += delta
  _set_result_reset_hint_mode(2)
  _result_reset_bar.visible = true
  _result_reset_bar.value = clampf((_score_reset_hold_sec / HOLD_RESET_SECONDS) * 100.0, 0.0, 100.0)

  if _score_reset_hold_sec >= HOLD_RESET_SECONDS:
    _score_reset_consumed = true
    _score_reset_hold_sec = 0.0
    _result_reset_bar.visible = false
    _result_reset_bar.value = 0.0
    AppState.storage.clear_leaderboard(score_key)
    _refresh_sidebar_metadata()
    for child in _result_leaderboard_box.get_children():
      child.queue_free()
    var cleared_lbl := Label.new()
    cleared_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    cleared_lbl.text = "All scores cleared!"
    cleared_lbl.modulate = Color(1.0, 0.75, 0.5)
    _result_leaderboard_box.add_child(cleared_lbl)
    _set_result_reset_hint_mode(0)
    print("SpeedRunner | Cleared leaderboard for '%s'" % score_key)


func _apply_result_panel_style(border_hex: String) -> void:
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#181b26")
  style.border_color = Color(border_hex)
  style.set_border_width_all(3)
  style.set_corner_radius_all(10)
  style.set_content_margin_all(24)
  _result_panel.add_theme_stylebox_override("panel", style)


func _handle_challenge_win() -> void:
  if not _run_active or _result_showing or _playlist_transitioning:
    return
  if _is_playlist_mode() and _playlist_index + 1 < _playlist_challenges.size():
    _advance_playlist_stage()
    return
  _run_active = false
  _result_showing = true
  _result_is_win = true
  _score_reset_hold_sec = 0.0
  _score_reset_consumed = false
  _result_input_ready_msec = Time.get_ticks_msec() + RESULT_INPUT_GRACE_MSEC

  host.clear_inputs()
  host.set_speed_scale(1.0)
  _studio_paused = false
  host.set_paused(true)
  audio_player.stream_paused = true
  if not mute_button.button_pressed and _beep_player != null:
    _beep_player.stream = _win_fanfare_wav
    _beep_player.play()

  var total_elapsed_sec := _get_active_total_elapsed_sec()
  var time_ms := int(round(total_elapsed_sec * 1000.0))
  var score_key := _get_active_score_key()
  var medal_target: Variant = _get_active_medal_target()
  var standing := AppState.storage.record_time(score_key, time_ms)
  _refresh_sidebar_metadata()
  var rank: int = int(standing.get("rank", 1))
  var total: int = int(standing.get("total", 1))

  _apply_result_panel_style("#4ce07a")
  _result_title.text = AppState.t("player.super_challenge_complete") if _is_playlist_mode() else AppState.t("player.challenge_complete")
  _result_title.add_theme_color_override("font_color", Color("#4ce07a"))

  var earned_medal: String = medal_target.get_medal_for_time_ms(time_ms) if medal_target != null else ""
  if not earned_medal.is_empty():
    _result_medal_badge.set_medal(earned_medal)
    _result_medal_label.text = AppState.t("player.medal_earned", [earned_medal.to_upper()])
    var mcol := Color("#ffd166") if earned_medal == "gold" else (Color("#dce4f0") if earned_medal == "silver" else Color("#e09158"))
    _result_medal_label.add_theme_color_override("font_color", mcol)
    _result_medal_row.visible = true
  else:
    _result_medal_row.visible = false

  var badge := AppState.t("player.new_best") if rank == 1 else ""
  _result_message.text = AppState.t("player.result_summary", [
    UserStorage.format_time_ms(time_ms),
    rank,
    total,
    badge,
  ])

  _result_leaderboard_heading.visible = true
  _result_leaderboard_box.visible = true
  for child in _result_leaderboard_box.get_children():
    child.queue_free()

  var window: Variant = standing.get("window", [])
  if window is Array:
    for row_v in window:
      if not (row_v is Dictionary):
        continue
      var row: Dictionary = row_v
      var is_cur := bool(row.get("is_current", false))
      var row_time_ms := int(row.get("time_ms", 0))
      var row_medal: String = medal_target.get_medal_for_time_ms(row_time_ms) if medal_target != null else ""
      var row_hbox := HBoxContainer.new()
      row_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
      row_hbox.add_theme_constant_override("separation", 6)
      if not row_medal.is_empty():
        row_hbox.add_child(MedalBadge.new(row_medal, 20.0))
      var lbl := Label.new()
      var prefix := "▶ " if is_cur else "   "
      var suffix := "  (THIS RUN)" if is_cur else ""
      lbl.text = "%s#%d   %s%s" % [
        prefix,
        int(row.get("rank", 0)),
        UserStorage.format_time_ms(row_time_ms),
        suffix,
      ]
      if is_cur:
        lbl.add_theme_color_override("font_color", Color("#ffd166"))
      row_hbox.add_child(lbl)
      _result_leaderboard_box.add_child(row_hbox)

  _set_result_reset_hint_mode(1)
  _result_reset_bar.visible = false
  _result_reset_bar.value = 0.0
  _result_backdrop.visible = true
  _set_background_modal_blocked(true)
  _focus_result_retry_after_grace()
  var win_label := _active_playlist.name if _is_playlist_mode() else _active_challenge.name
  print("SpeedRunner | WIN '%s' in %s (Rank #%d/%d)" % [
    win_label,
    UserStorage.format_time_ms(time_ms),
    rank,
    total,
  ])


func _advance_playlist_stage() -> void:
  # Freeze timer cleanly at the exact stage completion timestamp
  _playlist_accumulated_sec += _run_elapsed_sec
  _run_elapsed_sec = 0.0
  _run_active = false
  _playlist_transitioning = true
  _update_timer_label()

  _cancel_rewind()
  _set_mission_failed_indicator(false)
  if _cheer_overlay != null:
    _cheer_overlay.clear_effects()

  host.clear_inputs()
  host.set_speed_scale(1.0)
  _studio_paused = false
  host.set_paused(true)
  audio_player.stream_paused = true

  if not mute_button.button_pressed and _beep_player != null:
    _beep_player.stream = _beep_high_wav
    _beep_player.play()

  var cleared_num := _playlist_index + 1
  var total_stages := _playlist_challenges.size()
  var next_ch := _playlist_challenges[_playlist_index + 1]
  var next_rom := _playlist_roms[_playlist_index + 1]

  _countdown_token += 1
  var token := _countdown_token
  _countdown_overlay.visible = true
  _countdown_dim.visible = true
  _countdown_label.add_theme_font_size_override("font_size", 42)
  _show_countdown_text(AppState.t("player.stage_clear", [cleared_num, total_stages]), Color("#4ce07a"))

  await get_tree().create_timer(0.95).timeout
  if token != _countdown_token or not is_inside_tree():
    return

  _playlist_index += 1
  _active_challenge = next_ch
  _rule_engine = RuleEngine.new(_active_challenge)
  if _rule_engine.has_errors():
    push_warning("SpeedRunner | Rule compile errors on playlist stage %d: %s" % [_playlist_index + 1, "; ".join(_rule_engine.compile_errors)])

  _launch_with_core_check(_active_challenge.core, next_rom, PackedByteArray(), "playlist_advance")


func _handle_challenge_lose(message: String) -> void:
  if not _run_active or _result_showing:
    return
  _run_active = false
  _result_showing = true
  _result_is_win = false
  _result_input_ready_msec = Time.get_ticks_msec() + RESULT_INPUT_GRACE_MSEC

  host.clear_inputs()
  host.set_speed_scale(1.0)
  _studio_paused = false
  host.set_paused(true)
  audio_player.stream_paused = true
  if not mute_button.button_pressed and _beep_player != null:
    _beep_player.stream = _lose_tone_wav
    _beep_player.play()

  _apply_result_panel_style("#e05252")
  _result_title.text = AppState.t("player.super_challenge_failed") if _is_playlist_mode() else AppState.t("player.challenge_failed")
  _result_title.add_theme_color_override("font_color", Color("#ff6b6b"))
  _result_medal_row.visible = false
  var time_ms := int(round(_get_active_total_elapsed_sec() * 1000.0))
  if _is_playlist_mode():
    _result_message.text = AppState.t("player.super_fail_summary", [
      _playlist_index + 1,
      _playlist_challenges.size(),
      message,
      UserStorage.format_time_ms(time_ms),
    ])
  else:
    _result_message.text = AppState.t("player.fail_summary", [message, UserStorage.format_time_ms(time_ms)])

  _result_leaderboard_heading.visible = false
  _result_leaderboard_box.visible = false
  _set_result_reset_hint_mode(0)
  _result_reset_bar.visible = false
  _result_backdrop.visible = true
  _set_background_modal_blocked(true)
  _focus_result_retry_after_grace()
  print("SpeedRunner | LOSE '%s': %s (at %s)" % [
    _active_challenge.name,
    message,
    UserStorage.format_time_ms(time_ms),
  ])


func _handle_challenge_rewind(message: String, rewind_seconds: float) -> void:
  if not _run_active or _result_showing or _rewinding:
    return

  _rewind_token += 1
  var token := _rewind_token
  _rewinding = true

  host.clear_inputs()
  host.set_paused(true)
  # Keep AudioStreamPlayer active so reversed game PCM streams cleanly during rewind.
  audio_player.stream_paused = mute_button.button_pressed

  _set_rewind_visual_active(true)
  print("SpeedRunner | REWIND %.2fs '%s': %s" % [rewind_seconds, _active_challenge.name, message])

  const TICK_SEC := 0.032
  var interval := maxf(0.01, host.get_rewind_interval_seconds())
  var total_pops := maxi(1, int(round(rewind_seconds / interval)))
  var visual_ticks := clampi(total_pops, 1, 24)
  var remaining_pops := total_pops
  var hit_start := false

  for tick in range(visual_ticks):
    while _pause_showing:
      if token != _rewind_token or not is_inside_tree():
        return
      await get_tree().process_frame
    if token != _rewind_token or not is_inside_tree():
      return
    var ticks_left := visual_ticks - tick
    var pops_this_tick := maxi(1, int(ceil(float(remaining_pops) / float(ticks_left))))
    var popped := host.pop_rewind_step(pops_this_tick, TICK_SEC * 1.05, true)
    remaining_pops -= popped
    if popped < pops_this_tick:
      hit_start = true
      if _active_challenge != null and not _active_challenge.starting_state.is_empty():
        load_state_bytes(_active_challenge.starting_state)
      break
    await get_tree().create_timer(TICK_SEC).timeout

  while _pause_showing:
    if token != _rewind_token or not is_inside_tree():
      return
    await get_tree().process_frame
  if token != _rewind_token or not is_inside_tree():
    return

  if _rule_engine != null:
    if hit_start:
      _rule_engine.reset()
    else:
      _rule_engine.reset_pending()
  if host.is_rewind_enabled() and host.get_rewind_snapshot_count() == 0:
    host.push_rewind_snapshot()

  _rewinding = false
  _set_rewind_visual_active(false)
  host.clear_inputs()
  host.set_paused(false)
  audio_player.stream_paused = mute_button.button_pressed


func _focus_result_retry_after_grace() -> void:
  _result_retry_btn.disabled = true
  _result_back_btn.disabled = true
  var owner := get_viewport().gui_get_focus_owner() if get_viewport() != null else null
  if owner != null:
    owner.release_focus()
  await get_tree().create_timer(float(RESULT_INPUT_GRACE_MSEC) / 1000.0).timeout
  if not is_inside_tree() or not _result_showing:
    return
  _result_retry_btn.disabled = false
  _result_back_btn.disabled = false
  _suppress_overlay_focus_sfx = true
  _result_retry_btn.grab_focus()
  _suppress_overlay_focus_sfx = false


func _on_result_retry_pressed() -> void:
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("confirm")
  _hide_result_overlay()
  if _is_playlist_mode():
    _restart_playlist_from_stage_zero()
  else:
    _reload_active_challenge_from_disk()
    _begin_challenge_countdown()


func _play_countdown_beep(high: bool) -> void:
  if mute_button.button_pressed or _beep_player == null:
    return
  _beep_player.stream = _beep_high_wav if high else _beep_low_wav
  _beep_player.play()


func _update_timer_label() -> void:
  if _timer_label == null or _active_challenge == null:
    return
  var total_elapsed := _get_active_total_elapsed_sec()
  var elapsed_ms := int(round(total_elapsed * 1000.0))
  var medal_target: Variant = _get_active_medal_target()
  if _live_medal_badge != null and medal_target != null:
    _live_medal_badge.set_medal(medal_target.get_discovered_medal_for_time_ms(elapsed_ms, _cached_best_time_ms))
  if not _is_playlist_mode() and _active_challenge.has_time_limit():
    var remaining := maxf(0.0, _active_challenge.time_limit_seconds - _run_elapsed_sec)
    _timer_label.text = UserStorage.format_time_ms(int(round(remaining * 1000.0)))
    if remaining <= 3.0:
      _timer_label.add_theme_color_override("font_color", Color("#ff5964"))
    elif remaining <= 5.0:
      _timer_label.add_theme_color_override("font_color", Color("#ff9f43"))
    else:
      _timer_label.add_theme_color_override("font_color", Color("#ffd166"))
  else:
    _timer_label.text = UserStorage.format_time_ms(elapsed_ms)
    _timer_label.add_theme_color_override("font_color", Color("#ffd166"))


func _cancel_countdown() -> void:
  _countdown_token += 1
  _in_countdown = false
  _playlist_transitioning = false
  if _countdown_overlay != null:
    _countdown_overlay.visible = false


func _build_rewind_shader() -> void:
  var shader := load(REWIND_SHADER_PATH) as Shader
  if shader != null:
    _rewind_material = ShaderMaterial.new()
    _rewind_material.shader = shader
    _rewind_material.set_shader_parameter("intensity", 1.0)
  var mf_shader := load(MISSION_FAILED_SHADER_PATH) as Shader
  if mf_shader != null:
    _mission_failed_material = ShaderMaterial.new()
    _mission_failed_material.shader = mf_shader
    _mission_failed_material.set_shader_parameter("amount", 0.0)


func _sync_screen_shader_material() -> void:
  if screen_rect == null:
    return
  if _rewind_visual_active and _rewind_material != null:
    screen_rect.material = _rewind_material
  elif _mission_failed_active and _mission_failed_material != null:
    screen_rect.material = _mission_failed_material
  else:
    screen_rect.material = null


func _set_rewind_visual_active(active: bool) -> void:
  _rewind_visual_active = active
  _sync_screen_shader_material()
  if _rewind_overlay != null:
    _rewind_overlay.visible = active


func _cancel_rewind() -> void:
  _rewind_token += 1
  _rewinding = false
  _studio_hold_rewinding = false
  _studio_hold_rewinding_mouse = false
  _studio_hold_rewinding_key = false
  _studio_rewind_accum = 0.0
  _set_rewind_visual_active(false)
  _sync_studio_playback_ui()


func _get_rewind_buffer_seconds() -> float:
  if host == null or not host.is_running() or not host.is_rewind_enabled():
    return 0.0
  return float(host.get_rewind_snapshot_count()) * host.get_rewind_interval_seconds()


func _sync_studio_playback_ui() -> void:
  if _creator_panel == null:
    return
  _creator_panel.set_playback_state(
    _studio_paused,
    _studio_speed_scale,
    _studio_hold_rewinding or _rewinding,
    _get_rewind_buffer_seconds()
  )


func set_studio_paused(paused: bool) -> void:
  if not host.is_running() or _active_challenge != null:
    return
  if _studio_hold_rewinding or _rewinding:
    _studio_was_paused_before_rewind = paused
    _studio_paused = paused
    _sync_studio_playback_ui()
    return
  _studio_paused = paused
  host.set_paused(paused)
  audio_player.stream_paused = mute_button.button_pressed or paused
  if _creator_panel != null:
    _creator_panel.update_live_ram_preview()
  _sync_studio_playback_ui()


func toggle_studio_pause() -> void:
  set_studio_paused(not _studio_paused)


func set_studio_speed_scale(scale: float) -> void:
  if _active_challenge != null:
    return
  _studio_speed_scale = clampf(scale, 0.05, 8.0)
  if host != null:
    host.set_speed_scale(_studio_speed_scale)
  _show_notice("Speed: %d%%" % int(round(_studio_speed_scale * 100.0)), 1400)
  _sync_studio_playback_ui()


func step_studio_speed(direction: int) -> void:
  var best_idx := STUDIO_SPEED_PRESETS.size() - 1
  var best_dist := 999.0
  for i in range(STUDIO_SPEED_PRESETS.size()):
    var d := absf(STUDIO_SPEED_PRESETS[i] - _studio_speed_scale)
    if d < best_dist:
      best_dist = d
      best_idx = i
  var next_idx := clampi(best_idx + direction, 0, STUDIO_SPEED_PRESETS.size() - 1)
  set_studio_speed_scale(STUDIO_SPEED_PRESETS[next_idx])


func step_studio_frame() -> void:
  if not host.is_running() or _active_challenge != null or _rewinding or _studio_hold_rewinding:
    return
  if not _studio_paused:
    set_studio_paused(true)
  if _creator_panel == null or not _creator_panel.is_text_input_focused():
    host.set_input_mask(0, _read_current_input_mask())
  else:
    host.clear_inputs()
  host.step_frame()
  if _creator_panel != null:
    _creator_panel.update_live_ram_preview()
  _sync_studio_playback_ui()


func _set_studio_hold_rewind_mouse(holding: bool) -> void:
  _studio_hold_rewinding_mouse = holding
  _update_studio_hold_rewind_state()


func _set_studio_hold_rewind_key(holding: bool) -> void:
  _studio_hold_rewinding_key = holding
  _update_studio_hold_rewind_state()


func _stop_studio_hold_rewind() -> void:
  _studio_hold_rewinding_mouse = false
  _studio_hold_rewinding_key = false
  _update_studio_hold_rewind_state()


func _update_studio_hold_rewind_state() -> void:
  var want_hold := (_studio_hold_rewinding_mouse or _studio_hold_rewinding_key) and _creator_panel != null and _active_challenge == null and host != null and host.is_running()
  if want_hold == _studio_hold_rewinding:
    return
  if want_hold:
    if _rewinding:
      _cancel_rewind()
    _studio_was_paused_before_rewind = _studio_paused
    _studio_hold_rewinding = true
    _studio_rewind_accum = STUDIO_REWIND_STEP_SEC
    host.clear_inputs()
    host.set_paused(true)
    audio_player.stream_paused = mute_button.button_pressed
    _set_rewind_visual_active(true)
    _sync_studio_playback_ui()
  else:
    _studio_hold_rewinding = false
    _studio_rewind_accum = 0.0
    _set_rewind_visual_active(false)
    if host != null and host.is_running():
      _studio_paused = _studio_was_paused_before_rewind
      host.set_paused(_studio_paused)
      audio_player.stream_paused = mute_button.button_pressed or _studio_paused
    if _creator_panel != null:
      _creator_panel.update_live_ram_preview()
    _sync_studio_playback_ui()


func _process_studio_hold_rewind(delta: float) -> void:
  if not host.is_running():
    _stop_studio_hold_rewind()
    return
  _studio_rewind_accum += delta
  var steps := 0
  while _studio_rewind_accum >= STUDIO_REWIND_STEP_SEC and steps < 3:
    _studio_rewind_accum -= STUDIO_REWIND_STEP_SEC
    steps += 1
    var popped := host.pop_rewind_step(1, STUDIO_REWIND_STEP_SEC + 0.004, true)
    if popped > 0:
      if _creator_panel != null:
        _creator_panel.update_live_ram_preview()
      _sync_studio_playback_ui()
    else:
      _sync_studio_playback_ui()
      break


func trigger_studio_rewind(rewind_seconds: float) -> void:
  if not host.is_running() or _active_challenge != null or _rewinding or _studio_hold_rewinding:
    return
  if host.get_rewind_snapshot_count() <= 0:
    _show_notice("Rewind buffer is empty")
    return

  _rewind_token += 1
  var token := _rewind_token
  _rewinding = true
  var was_paused := _studio_paused

  host.clear_inputs()
  host.set_paused(true)
  audio_player.stream_paused = mute_button.button_pressed

  _set_rewind_visual_active(true)
  _sync_studio_playback_ui()

  var interval := maxf(0.01, host.get_rewind_interval_seconds())
  var total_pops := maxi(1, int(round(rewind_seconds / interval)))
  var visual_ticks := clampi(total_pops, 1, 24)
  var remaining_pops := total_pops

  for tick in range(visual_ticks):
    if token != _rewind_token or not is_inside_tree():
      return
    var ticks_left := visual_ticks - tick
    var pops_this_tick := maxi(1, int(ceil(float(remaining_pops) / float(ticks_left))))
    var popped := host.pop_rewind_step(pops_this_tick, STUDIO_REWIND_STEP_SEC + 0.004, true)
    remaining_pops -= popped
    if _creator_panel != null:
      _creator_panel.update_live_ram_preview()
    _sync_studio_playback_ui()
    if popped == 0:
      break
    await get_tree().create_timer(STUDIO_REWIND_STEP_SEC).timeout

  if token != _rewind_token or not is_inside_tree():
    return

  _rewinding = false
  _set_rewind_visual_active(false)
  _studio_paused = was_paused
  host.set_paused(_studio_paused)
  audio_player.stream_paused = mute_button.button_pressed or _studio_paused
  if _creator_panel != null:
    _creator_panel.update_live_ram_preview()
  _sync_studio_playback_ui()


static func get_countdown_steps(fast_mode: bool) -> Array[Dictionary]:
  if fast_mode:
    return [
      { "text": "1", "color": Color("#ff9f43") },
    ]
  return [
    { "text": "3", "color": Color("#ffd166") },
    { "text": "2", "color": Color("#ffd166") },
    { "text": "1", "color": Color("#ff9f43") },
  ]


func _begin_challenge_countdown() -> void:
  if not host.is_running():
    return

  _cancel_rewind()
  _hide_pause_overlay()
  _hide_result_overlay()
  _set_mission_failed_indicator(false)
  if _cheer_overlay != null:
    _cheer_overlay.clear_effects()
  if _rule_engine != null:
    _rule_engine.reset()
  _countdown_token += 1
  var token := _countdown_token
  _in_countdown = true
  _run_active = false
  _run_elapsed_sec = 0.0
  _frame_count = 0
  _update_timer_label()

  host.clear_inputs()
  host.set_speed_scale(1.0)
  _studio_paused = false
  host.set_paused(true)
  audio_player.stream_paused = true

  var max_rw := _active_challenge.get_max_rewind_seconds() if _active_challenge != null else 0.0
  if max_rw > 0.0:
    host.set_rewind_enabled(true, max_rw + 2.0, 3)
  else:
    host.set_rewind_enabled(false, 0.0, 3)

  if _active_challenge != null and not _active_challenge.starting_state.is_empty():
    load_state_bytes(_active_challenge.starting_state, false)
  else:
    host.reset()
    host.step_frame()
    host.clear_audio_buffer()
  _apply_challenge_initial_ram()
  if _active_challenge != null and not _active_challenge.starting_state.is_empty():
    host.step_frame()
    host.clear_audio_buffer()
  host.clear_rewind_buffer()

  _countdown_overlay.visible = true
  _countdown_dim.visible = true
  _countdown_label.modulate = Color.WHITE
  _countdown_label.add_theme_font_size_override("font_size", 96)

  var fast_mode := Input.is_action_pressed("pad_select") or AppState.consume_fast_start()
  var steps := get_countdown_steps(fast_mode)

  for step in steps:
    if token != _countdown_token or not is_inside_tree():
      return
    _show_countdown_text(step["text"], step["color"])
    _play_countdown_beep(false)
    await get_tree().create_timer(COUNTDOWN_STEP_SECONDS).timeout

  if token != _countdown_token or not is_inside_tree():
    return

  # GO! Immediately start gameplay, timer, and audio while fading "GO!" out.
  _countdown_dim.visible = false
  _show_countdown_text(AppState.t("player.go"), Color("#4ce07a"))
  _play_countdown_beep(true)

  _in_countdown = false
  _run_active = true
  if host.is_rewind_enabled():
    host.clear_rewind_buffer()
    host.push_rewind_snapshot()
  host.set_paused(false)
  audio_player.stream_paused = mute_button.button_pressed

  var fade := create_tween()
  fade.set_parallel(true)
  fade.tween_property(_countdown_label, "modulate:a", 0.0, GO_FADE_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
  fade.tween_property(_countdown_label, "scale", Vector2(1.25, 1.25), GO_FADE_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
  await fade.finished

  if token != _countdown_token or not is_inside_tree():
    return
  _countdown_overlay.visible = false
  _countdown_label.modulate = Color.WHITE
  _countdown_label.scale = Vector2.ONE


func _show_countdown_text(text: String, color: Color) -> void:
  _countdown_label.text = text
  _countdown_label.add_theme_color_override("font_color", color)
  _countdown_label.modulate = Color.WHITE
  _countdown_label.pivot_offset = _countdown_label.get_combined_minimum_size() * 0.5
  _countdown_label.scale = Vector2(1.35, 1.35)
  var pop := create_tween()
  pop.tween_property(_countdown_label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func save_state_bytes() -> PackedByteArray:
  if not host.is_running():
    _show_notice("No ROM running to save state")
    return PackedByteArray()
  var data := host.save_state()
  if data.is_empty():
    _show_notice("Core failed to capture save state")
  return data


func _apply_challenge_initial_ram() -> void:
  if _active_challenge == null or _active_challenge.initial_ram_writes.is_empty():
    return
  if not host.is_running() or not host.has_method("write_ram_u8"):
    return
  var count := _active_challenge.apply_initial_ram(Callable(host, "write_ram_u8"))
  print("SpeedRunner | Applied %d initial RAM write(s) for '%s'" % [count, _active_challenge.name])


func load_state_bytes(data: PackedByteArray, render_preview: bool = true) -> bool:
  if not host.is_running():
    _show_notice("Load a ROM before loading a save state")
    return false
  if data.is_empty():
    _show_notice("Save state is empty")
    return false
  # Ensure core has executed at least one frame so lazy PPU/APU buffers are initialized.
  if _frame_count == 0:
    host.step_frame()
  var err := host.load_state(data)
  if err != OK:
    _show_notice("Failed to load state: %s" % host.get_last_error())
    push_error("SpeedRunner | load_state failed (%d): %s" % [err, host.get_last_error()])
    return false
  # Render one frame if paused so the restored screen is immediately visible.
  if render_preview and host.is_paused():
    host.step_frame()
    host.clear_audio_buffer()
  if _active_challenge == null and host.is_rewind_enabled():
    host.clear_rewind_buffer()
    host.push_rewind_snapshot()
  if _creator_panel != null:
    _creator_panel.update_live_ram_preview()
  _sync_studio_playback_ui()
  _show_notice("Loaded state (%d bytes)" % data.size())
  print("SpeedRunner | Loaded save state (%d bytes)" % data.size())
  return true


func save_state_file(path: String) -> bool:
  var data := save_state_bytes()
  if data.is_empty():
    return false
  DirAccess.make_dir_recursive_absolute(path.get_base_dir())
  var file := FileAccess.open(path, FileAccess.WRITE)
  if file == null:
    _show_notice("Could not write state file: %s" % path.get_file())
    push_error("SpeedRunner | Could not open state file for write: %s" % path)
    return false
  file.store_buffer(data)
  file.close()
  _quick_state = data
  _show_notice("Saved state to %s (%d bytes)" % [path.get_file(), data.size()])
  print("SpeedRunner | Saved state to '%s' (%d bytes)" % [path, data.size()])
  return true


func load_state_file(path: String) -> bool:
  var data := PackedByteArray()
  if DirAccess.dir_exists_absolute(path):
    var st_path := path.path_join(ChallengeLoader.STATE_ENTRY)
    if not FileAccess.file_exists(st_path):
      _show_notice("No starting-state.state in %s" % path.get_file())
      return false
    data = FileAccess.get_file_as_bytes(st_path)
  elif not FileAccess.file_exists(path):
    _show_notice("State file not found: %s" % path.get_file())
    return false
  elif path.to_lower().ends_with(".challenge") or path.to_lower().ends_with(".zip"):
    var zip := ZIPReader.new()
    var open_err := zip.open(path)
    if open_err != OK:
      _show_notice("Failed to open archive: %s" % path.get_file())
      return false
    if not zip.file_exists("starting-state.state"):
      zip.close()
      _show_notice("No starting-state.state in %s" % path.get_file())
      return false
    data = zip.read_file("starting-state.state")
    zip.close()
  else:
    data = FileAccess.get_file_as_bytes(path)
  if data.is_empty():
    _show_notice("State file is empty: %s" % path.get_file())
    return false
  var ok := load_state_bytes(data)
  if ok:
    _quick_state = data
  return ok


func quick_save_state() -> bool:
  if not host.is_running():
    return false
  return save_state_file(_get_quick_state_path())


func quick_load_state() -> bool:
  if not host.is_running():
    return false
  if not _quick_state.is_empty():
    return load_state_bytes(_quick_state)
  var quick_path := _get_quick_state_path()
  if FileAccess.file_exists(quick_path):
    return load_state_file(quick_path)
  _show_notice("No quick state saved yet (press F5)")
  return false


func _get_quick_state_path() -> String:
  var stem := RomLibrary.get_rom_display_name(_current_rom_path).get_basename()
  if stem.is_empty():
    stem = "quicksave"
  return CoreResolver.get_save_dir().path_join("%s.%s.state" % [stem, _current_core_name])


func _show_notice(message: String, duration_msec: int = 2500) -> void:
  _status_notice = message
  _status_notice_until_msec = Time.get_ticks_msec() + duration_msec
  status_label.text = message


func _on_frame_completed() -> void:
  _frame_count += 1
  var tex := screen_rect.texture
  if tex != null:
    var tsize := Vector2i(tex.get_width(), tex.get_height())
    if tsize.x > 1 and tsize.y > 1 and tsize != _last_canvas_tex_size:
      _last_canvas_tex_size = tsize
      _update_emulator_canvas_size()
  if _active_challenge != null and _run_active and _rule_engine != null and not _in_countdown and not _result_showing and not _rewinding:
    var eval_res := _rule_engine.evaluate(Callable(host, "read_ram_u8"), _run_elapsed_sec)
    var cheers: Variant = eval_res.get("cheers", [])
    if cheers is Array and _cheer_overlay != null:
      for ch_item in cheers:
        if ch_item is Dictionary:
          _cheer_overlay.trigger_cheer(
            str(ch_item.get("effect", "yay")),
            str(ch_item.get("name", "")),
            mute_button.button_pressed
          )
    var status: String = eval_res.get("status", RuleEngine.STATUS_PLAYING)
    if bool(eval_res.get("win_prevented", false)) and not _mission_failed_active:
      _set_mission_failed_indicator(true, str(eval_res.get("win_prevented_message", "")))
    if status == RuleEngine.STATUS_WIN:
      _run_elapsed_sec = float(eval_res.get("elapsed_sec", _run_elapsed_sec))
      _update_timer_label()
      _handle_challenge_win()
      return
    elif status == RuleEngine.STATUS_LOSE:
      _run_elapsed_sec = float(eval_res.get("elapsed_sec", _run_elapsed_sec))
      _update_timer_label()
      _handle_challenge_lose(str(eval_res.get("message", "Challenge failed!")))
      return
    elif status == RuleEngine.STATUS_REWIND:
      _handle_challenge_rewind(
        str(eval_res.get("message", "Rewinding!")),
        float(eval_res.get("rewind_seconds", 3.0)),
      )
      return
    elif eval_res.has("locked_elapsed_sec") and str(eval_res.get("pending_status", "")) != RuleEngine.STATUS_REWIND:
      _run_elapsed_sec = float(eval_res["locked_elapsed_sec"])
      _update_timer_label()

  if _creator_panel != null and _creator_panel.visible and _frame_count % 6 == 0:
    _creator_panel.update_live_ram_preview()
    _sync_studio_playback_ui()

  if _frame_count % 10 == 0:
    if Time.get_ticks_msec() < _status_notice_until_msec and not _status_notice.is_empty():
      status_label.text = _status_notice
      return
    if _is_nes_core(_current_core_name):
      var powerup := host.read_ram_u8(0x0756)
      var page := host.read_ram_u8(0x006D)
      var x_pos := host.read_ram_u8(0x0086)
      var world_x := (page * 256) + x_pos if (page >= 0 and x_pos >= 0) else -1
      status_label.text = "%.1f FPS | Frame %d | RAM %d B | $0756=%d | X=%d" % [
        Engine.get_frames_per_second(),
        _frame_count,
        host.get_ram_size(),
        powerup,
        world_x,
      ]
    else:
      status_label.text = "%.1f FPS | Frame %d | %.0f Hz | RAM %d B" % [
        Engine.get_frames_per_second(),
        _frame_count,
        host.get_sample_rate(),
        host.get_ram_size(),
      ]


func _is_nes_core(core_name: String) -> bool:
  var lower := core_name.to_lower().strip_edges()
  for nes_core in NES_CORES:
    if lower == nes_core or lower.begins_with(nes_core + "_"):
      return true
  return false


func _is_snes_core(core_name: String) -> bool:
  var lower := core_name.to_lower().strip_edges()
  for snes_core in SNES_CORES:
    if lower == snes_core or lower.begins_with(snes_core + "_"):
      return true
  return false


func _is_gb_core(core_name: String) -> bool:
  var lower := core_name.to_lower().strip_edges()
  for gb_core in GB_CORES:
    if lower == gb_core or lower.begins_with(gb_core + "_"):
      return true
  return false


func _select_input_map_for_core(core_name: String) -> void:
  if _is_nes_core(core_name):
    _active_input_map = NES_ACTION_TO_BUTTON
    _active_console_id = InputBindings.CONSOLE_NES
    controls_hint_label.text = "D-Pad | A/B (X/Z): NES A | X/Y (S/A): NES B | Start: Enter | F5/F9: State"
  elif _is_gb_core(core_name):
    _active_input_map = NES_ACTION_TO_BUTTON
    _active_console_id = InputBindings.CONSOLE_GB
    controls_hint_label.text = "D-Pad | A/B (X/Z): GB A | X/Y (S/A): GB B | Start: Enter | F5/F9: State"
  elif _is_snes_core(core_name):
    _active_input_map = SNES_ACTION_TO_BUTTON
    _active_console_id = InputBindings.CONSOLE_SNES
    controls_hint_label.text = "D-Pad | A: SNES B | B: SNES A | X: SNES Y | Y: SNES X | L/R | Start: Enter"
  else:
    _active_input_map = STANDARD_ACTION_TO_BUTTON
    _active_console_id = InputBindings.CONSOLE_NES
    controls_hint_label.text = "D-Pad | ABXY (X/Z/S/A) | L/R (Q/W) | Start: Enter | F5/F9: State"
  _active_button_overrides = AppState.storage.get_console_button_mappings(_active_console_id)
  _sync_controller_indicator_console(core_name)


func _find_default_rom() -> String:
  var home := OS.get_environment("HOME")
  if not home.is_empty():
    var candidate := home.path_join(DEFAULT_NES_ROM_REL)
    if FileAccess.file_exists(candidate):
      return candidate
    var nes_dir := home.path_join("roms/nes")
    if DirAccess.dir_exists_absolute(nes_dir):
      var dir := DirAccess.open(nes_dir)
      if dir:
        for fname in dir.get_files():
          if fname.to_lower().ends_with(".nes"):
            return nes_dir.path_join(fname)
  return ""


func _on_reset_pressed() -> void:
  if not host.is_running():
    return
  if _is_playlist_mode():
    _restart_playlist_from_stage_zero()
  elif _active_challenge != null:
    _reload_active_challenge_from_disk()
    _begin_challenge_countdown()
  else:
    host.reset()
    _frame_count = 0


func _set_creator_tools_visible(show_tools: bool) -> void:
  open_rom_button.visible = show_tools
  save_state_button.visible = show_tools
  load_state_button.visible = show_tools


func _attach_creator_panel() -> void:
  var vbox := _game_stage.get_parent()
  var stage_idx := _game_stage.get_index()
  var split := HBoxContainer.new()
  split.name = "CreatorContentSplit"
  split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  split.size_flags_vertical = Control.SIZE_EXPAND_FILL
  split.add_theme_constant_override("separation", 8)
  vbox.add_child(split)
  vbox.move_child(split, stage_idx)

  _game_stage.reparent(split)
  _game_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _game_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL

  _creator_panel = CreatorPanel.new()
  _creator_panel.name = "CreatorPanel"
  _creator_panel.bind_host(host)
  _creator_panel.state_jump_requested.connect(func(bytes: PackedByteArray) -> void:
    load_state_bytes(bytes)
  )
  _creator_panel.state_file_load_requested.connect(func(spath: String) -> void:
    load_state_file(spath)
  )
  _creator_panel.open_state_picker_requested.connect(func() -> void:
    open_studio_state_picker(false)
  )
  _creator_panel.export_choice_requested.connect(open_studio_export_modal)
  _creator_panel.test_challenge_requested.connect(_on_test_exported_challenge)
  _creator_panel.pause_toggle_requested.connect(toggle_studio_pause)
  _creator_panel.step_frame_requested.connect(step_studio_frame)
  _creator_panel.speed_scale_selected.connect(set_studio_speed_scale)
  _creator_panel.rewind_hold_changed.connect(_set_studio_hold_rewind_mouse)
  _creator_panel.rewind_burst_requested.connect(trigger_studio_rewind)
  split.add_child(_creator_panel)

  var top_bar := reset_button.get_parent()
  _studio_toggle_btn = Button.new()
  _studio_toggle_btn.name = "StudioToggleButton"
  _studio_toggle_btn.text = "Hide Studio"
  _studio_toggle_btn.toggle_mode = true
  _studio_toggle_btn.button_pressed = true
  _studio_toggle_btn.focus_mode = Control.FOCUS_NONE
  _studio_toggle_btn.toggled.connect(func(pressed: bool) -> void:
    if not pressed:
      _stop_studio_hold_rewind()
    _creator_panel.visible = pressed
    _studio_toggle_btn.text = "Hide Studio" if pressed else "Show Studio"
  )
  top_bar.add_child(_studio_toggle_btn)


func _on_test_exported_challenge(challenge_path: String, rom_path: String) -> void:
  var ch := ChallengeLoader.load_challenge(challenge_path)
  if not ch.is_valid():
    _show_notice("Could not load exported challenge: %s" % ch.load_error)
    return
  _cancel_countdown()
  audio_player.stop()
  host.set_audio_playback(null)
  host.unload()
  AppState.select_challenge_for_play(ch, rom_path)
  get_tree().change_scene_to_file("res://scenes/emulator_player.tscn")


func _on_open_rom_pressed() -> void:
  _cancel_countdown()
  var home := OS.get_environment("HOME")
  var rom_dirs := AppState.storage.get_rom_directories()
  if not rom_dirs.is_empty() and DirAccess.dir_exists_absolute(rom_dirs[0]):
    rom_dialog.current_dir = rom_dirs[0]
  elif not home.is_empty() and DirAccess.dir_exists_absolute(home.path_join("roms")):
    rom_dialog.current_dir = home.path_join("roms")
  if host.is_running():
    host.set_paused(true)
    audio_player.stream_paused = true
  rom_dialog.popup_centered_ratio(0.7)


func _on_rom_file_selected(path: String) -> void:
  if RomLibrary.is_archive_filename(path):
    var entries := RomLibrary.list_archive_rom_entries(path)
    if entries.is_empty():
      if path.get_extension().to_lower() == "7z" and RomLibrary.find_7z_binary().is_empty():
        _show_notice("7z CLI not found — cannot open .7z archives", 4000)
      else:
        _show_notice("No supported ROMs found inside %s" % path.get_file(), 4000)
      _on_dialog_canceled()
      return
    if entries.size() == 1:
      _load_selected_rom("%s#%s" % [path, str(entries[0]["entry_name"])])
      return
    _open_archive_rom_picker(path, entries)
    return
  _load_selected_rom(path)


func _set_mission_failed_indicator(active: bool, message: String = "") -> void:
  var was_active := _mission_failed_active
  _mission_failed_active = active
  if _mission_failed_banner != null:
    _mission_failed_banner.visible = active
  if _mission_failed_label != null and active:
    var clean_msg := message.strip_edges()
    if clean_msg.is_empty():
      _mission_failed_label.text = "✕  MISSION FAILED"
    else:
      _mission_failed_label.text = "✕  MISSION FAILED — %s" % clean_msg
  if _game_frame_style != null:
    _game_frame_style.border_color = Color("#e04854") if active else Color("#3a4b70")
  if _mission_failed_tween != null and _mission_failed_tween.is_running():
    _mission_failed_tween.kill()
    _mission_failed_tween = null
  if _mission_failed_material != null:
    if active:
      if not was_active:
        _mission_failed_material.set_shader_parameter("amount", 0.0)
        _mission_failed_tween = create_tween()
        _mission_failed_tween.tween_property(_mission_failed_material, "shader_parameter/amount", 1.0, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
      else:
        _mission_failed_material.set_shader_parameter("amount", 1.0)
    else:
      _mission_failed_material.set_shader_parameter("amount", 0.0)
  if active and not was_active and not mute_button.button_pressed and _beep_player != null and _mission_failed_wah_wav != null:
    _beep_player.stream = _mission_failed_wah_wav
    _beep_player.play()
  _sync_screen_shader_material()


func _load_selected_rom(path: String) -> void:
  _hide_result_overlay()
  _set_mission_failed_indicator(false)
  _active_challenge = null
  _rule_engine = null
  _run_active = false
  _timer_label.visible = false
  host.set_paused(false)
  var inferred_core := CoreResolver.infer_core_for_rom(path)
  _launch_with_core_check(inferred_core, path, PackedByteArray(), "studio")


func _on_save_state_pressed() -> void:
  if not host.is_running():
    _show_notice("No ROM running to save state")
    return
  _state_dialog_saving = true
  state_dialog.title = "Save State"
  state_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
  state_dialog.current_dir = CoreResolver.get_save_dir()
  state_dialog.current_file = _get_quick_state_path().get_file()
  host.set_paused(true)
  audio_player.stream_paused = true
  state_dialog.popup_centered_ratio(0.7)


func _on_load_state_pressed() -> void:
  if not host.is_running():
    _show_notice("Load a ROM before loading a save state")
    return
  _state_dialog_saving = false
  state_dialog.title = "Load Save State"
  state_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
  state_dialog.current_dir = CoreResolver.get_save_dir()
  host.set_paused(true)
  audio_player.stream_paused = true
  state_dialog.popup_centered_ratio(0.7)


func _on_state_file_selected(path: String) -> void:
  if _state_dialog_saving:
    save_state_file(path)
  else:
    load_state_file(path)
  host.set_paused(false)
  audio_player.stream_paused = mute_button.button_pressed


func _on_back_pressed() -> void:
  if not mute_button.button_pressed:
    AppState.play_ui_sfx("back")
  if _core_downloader != null and _core_downloader.is_downloading():
    _core_downloader.cancel()
  _cancel_countdown()
  _cancel_rewind()
  audio_player.stop()
  host.set_audio_playback(null)
  host.unload()
  AppState.fade_in_menu_bgm()
  if _active_challenge != null:
    AppState.clear_active_challenge()
    get_tree().change_scene_to_file("res://scenes/challenge_browser.tscn")
  elif AppState.create_mode:
    AppState.clear_active_challenge()
    AppState.library_initial_tab = 0
    get_tree().change_scene_to_file("res://scenes/library_manager.tscn")
  else:
    AppState.clear_active_challenge()
    get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
