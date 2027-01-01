extends Control


const HOLD_RESET_SECONDS := 1.5
const PLAYLISTS_GROUP_KEY := "__playlists__"

enum BrowserView { GAMES, CHALLENGES }

var _view: BrowserView = BrowserView.GAMES
var _challenges: Array[ChallengeData] = []
# Each group: { "key": String, "title": String, "core": String, "rom_sha256": String, "rom_description": String, "matched_rom": String, "challenges": Array[ChallengeData] }
var _game_groups: Array[Dictionary] = []
var _active_game_key: String = ""
var _selected_challenge: ChallengeData = null
var _selected_rom_path: String = ""
var _selected_playlist: PlaylistData = null
var _selected_playlist_entry: Dictionary = {}
var _last_focused_game_key: String = ""
var _last_focused_challenge_btn: Button = null

var _reset_hold_sec: float = 0.0
var _reset_hold_consumed: bool = false
var _suppress_focus_sfx: bool = true

var _main_content: MarginContainer
var _back_btn: Button
var _top_bar_buttons: Array[Button] = []
var _top_bar_focus_active: bool = false
var _header_title: Label
var _summary_label: Label
var _rom_dir_dialog: FileDialog

# View 1: Games Grid
var _games_scroll: ScrollContainer
var _games_empty_label: Label
var _games_grid: GridContainer
var _games_footer_hint: HBoxContainer

# View 2: Split-Pane Challenges (Left list, Right detail panel)
var _split_pane: HBoxContainer
var _challenge_list_scroll: ScrollContainer
var _challenge_list_box: VBoxContainer
var _challenge_row_buttons: Array[Button] = []

var _detail_scroll: ScrollContainer
var _detail_banner: TextureRect
var _detail_title: Label
var _detail_meta_row: HBoxContainer
var _detail_core_badge: Label
var _detail_limit_badge: Label
var _detail_details: Label
var _detail_rom_panel: PanelContainer
var _detail_rom_label: Label
var _detail_medals_row: HBoxContainer
var _detail_leaderboard_box: VBoxContainer
var _detail_reset_hint: HBoxContainer
var _detail_reset_hint_mode: int = 0
var _detail_reset_bar: ProgressBar
var _detail_play_btn: Button

# ROM directories modal
var _rom_dirs_backdrop: ColorRect
var _rom_dirs_list: VBoxContainer
var _rom_dirs_hint: Label
var _rom_dirs_done_btn: Button
var _rom_dirs_dirty: bool = false

# Challenge collections modal
var _active_collection: ChallengeCollection = null
var _collections_backdrop: ColorRect
var _collections_list: VBoxContainer
var _collections_done_btn: Button
var _collection_dir_dialog: FileDialog
var _collection_git_url_edit: LineEdit
var _collection_git_clone_btn: Button
var _collections_status_label: Label
var _git_thread: Thread = null
var _git_busy: bool = false


func _ready() -> void:
  set_anchors_preset(Control.PRESET_FULL_RECT)
  _build_ui()
  AppState.fade_in_menu_bgm()
  resized.connect(_update_responsive_columns)
  AppState.rom_scan_started.connect(_on_rom_scan_started)
  AppState.rom_scan_progress.connect(_on_rom_scan_progress)
  AppState.rom_scan_finished.connect(_on_rom_scan_finished)

  _refresh_challenges_only()
  if AppState.storage.has_rom_directories():
    AppState.ensure_roms_scanned_async()
  else:
    _open_rom_dirs_modal(true)

  call_deferred("_update_responsive_columns")
  # If returning from a played challenge, jump back to that game's challenge list.
  if not AppState.last_browser_game_key.is_empty():
    var target_group := _find_game_group(AppState.last_browser_game_key)
    if not target_group.is_empty():
      _open_game_challenges(target_group, AppState.last_browser_challenge_id)


func _exit_tree() -> void:
  if AppState.rom_scan_started.is_connected(_on_rom_scan_started):
    AppState.rom_scan_started.disconnect(_on_rom_scan_started)
  if AppState.rom_scan_progress.is_connected(_on_rom_scan_progress):
    AppState.rom_scan_progress.disconnect(_on_rom_scan_progress)
  if AppState.rom_scan_finished.is_connected(_on_rom_scan_finished):
    AppState.rom_scan_finished.disconnect(_on_rom_scan_finished)
  if _git_thread != null and _git_thread.is_started():
    _git_thread.wait_to_finish()
    _git_thread = null


func _process(delta: float) -> void:
  var active_score_key := _get_selected_score_key()
  if _view != BrowserView.CHALLENGES or _is_any_modal_open() or active_score_key.is_empty():
    _reset_hold_sec = 0.0
    _reset_hold_consumed = false
    return

  var has_scores := not AppState.storage.get_top_times(active_score_key, 1).is_empty()
  var holding := Input.is_action_pressed("pad_l") and Input.is_action_pressed("pad_r")
  if not holding:
    _reset_hold_sec = 0.0
    _reset_hold_consumed = false
    _detail_reset_bar.visible = false
    _detail_reset_bar.value = 0.0
    _set_detail_reset_hint_mode(1 if has_scores else 0)
    return

  if not has_scores or _reset_hold_consumed:
    return

  _reset_hold_sec += delta
  _set_detail_reset_hint_mode(2)
  _detail_reset_bar.visible = true
  _detail_reset_bar.value = clampf((_reset_hold_sec / HOLD_RESET_SECONDS) * 100.0, 0.0, 100.0)

  if _reset_hold_sec >= HOLD_RESET_SECONDS:
    _reset_hold_consumed = true
    _reset_hold_sec = 0.0
    _detail_reset_bar.visible = false
    _detail_reset_bar.value = 0.0
    AppState.storage.clear_leaderboard(active_score_key)
    if _selected_playlist != null:
      _refresh_detail_medals_for_target(_selected_playlist)
    else:
      _refresh_detail_medals(_selected_challenge)
    _refresh_detail_leaderboard(active_score_key, true)
    _refresh_challenge_row_subtitles()


func _input(event: InputEvent) -> void:
  if _is_any_modal_open():
    return
  if event.is_action_pressed("pad_x"):
    get_viewport().set_input_as_handled()
    if _top_bar_focus_active or _is_top_bar_focused():
      _exit_top_bar_focus(true)
    else:
      _enter_top_bar_focus()
    return
  if (_top_bar_focus_active or _is_top_bar_focused()) and (event.is_action_pressed("ui_down") or event.is_action_pressed("pad_down")):
    if _can_focus_main_content():
      get_viewport().set_input_as_handled()
      _exit_top_bar_focus(true)
      return


func _unhandled_input(event: InputEvent) -> void:
  if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_b"):
    if _collections_backdrop != null and _collections_backdrop.visible:
      if _collection_git_url_edit != null and _collection_git_url_edit.has_focus():
        if event.is_action_pressed("ui_cancel"):
          _collection_git_url_edit.release_focus()
          get_viewport().set_input_as_handled()
        return
      get_viewport().set_input_as_handled()
      _close_collections_modal()
      return
    get_viewport().set_input_as_handled()
    if _rom_dirs_backdrop.visible:
      _close_rom_dirs_modal()
    elif (_top_bar_focus_active or _is_top_bar_focused()) and _can_focus_main_content():
      _exit_top_bar_focus(true)
    elif _view == BrowserView.CHALLENGES:
      _show_games_view()
    else:
      _on_back_to_menu()


func _build_ui() -> void:
  var bg := ColorRect.new()
  bg.color = Color("#10121b")
  bg.set_anchors_preset(Control.PRESET_FULL_RECT)
  add_child(bg)

  var margin := MarginContainer.new()
  _main_content = margin
  margin.set_anchors_preset(Control.PRESET_FULL_RECT)
  margin.add_theme_constant_override("margin_left", 20)
  margin.add_theme_constant_override("margin_right", 20)
  margin.add_theme_constant_override("margin_top", 14)
  margin.add_theme_constant_override("margin_bottom", 14)
  add_child(margin)

  var root_vbox := VBoxContainer.new()
  root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
  root_vbox.add_theme_constant_override("separation", 12)
  margin.add_child(root_vbox)

  # Compact top bar (overflow-safe)
  var top_bar := HBoxContainer.new()
  top_bar.add_theme_constant_override("separation", 8)
  root_vbox.add_child(top_bar)

  _back_btn = Button.new()
  _back_btn.name = "BackButton"
  _back_btn.text = AppState.t("browser.back_menu")
  _back_btn.focus_mode = Control.FOCUS_NONE
  _back_btn.pressed.connect(_on_top_back_pressed)
  top_bar.add_child(_back_btn)

  _header_title = Label.new()
  _header_title.name = "HeaderTitle"
  _header_title.text = AppState.t("browser.select_game")
  _header_title.add_theme_font_size_override("font_size", 22)
  _header_title.clip_text = true
  _header_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  _header_title.custom_minimum_size = Vector2(180, 0)
  _header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  top_bar.add_child(_header_title)

  _summary_label = Label.new()
  _summary_label.name = "SummaryLabel"
  _summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
  _summary_label.clip_text = true
  _summary_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  _summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _summary_label.add_theme_font_size_override("font_size", 12)
  _summary_label.modulate = Color(0.68, 0.74, 0.86)
  top_bar.add_child(_summary_label)

  var change_collection_btn := Button.new()
  change_collection_btn.name = "ChangeCollectionButton"
  change_collection_btn.text = AppState.t("browser.change_collection")
  change_collection_btn.focus_mode = Control.FOCUS_NONE
  change_collection_btn.pressed.connect(_open_collections_modal)
  top_bar.add_child(change_collection_btn)

  var rom_dirs_btn := Button.new()
  rom_dirs_btn.name = "RomFoldersButton"
  rom_dirs_btn.text = AppState.t("browser.roms")
  rom_dirs_btn.focus_mode = Control.FOCUS_NONE
  rom_dirs_btn.pressed.connect(func() -> void: _open_rom_dirs_modal(false))
  top_bar.add_child(rom_dirs_btn)

  var library_btn := Button.new()
  library_btn.name = "LibraryButton"
  library_btn.text = AppState.t("browser.cores")
  library_btn.focus_mode = Control.FOCUS_NONE
  library_btn.pressed.connect(_on_open_library)
  top_bar.add_child(library_btn)

  var open_dir_btn := Button.new()
  open_dir_btn.name = "OpenChallengeDirButton"
  open_dir_btn.text = AppState.t("browser.folder")
  open_dir_btn.tooltip_text = AppState.t("browser.folder_tooltip")
  open_dir_btn.focus_mode = Control.FOCUS_NONE
  open_dir_btn.pressed.connect(_on_open_challenge_dir)
  top_bar.add_child(open_dir_btn)

  var refresh_btn := Button.new()
  refresh_btn.name = "RefreshButton"
  refresh_btn.text = AppState.t("browser.refresh")
  refresh_btn.focus_mode = Control.FOCUS_NONE
  refresh_btn.pressed.connect(_refresh_all)
  top_bar.add_child(refresh_btn)

  _top_bar_buttons = [
    change_collection_btn,
    rom_dirs_btn,
    library_btn,
    open_dir_btn,
    refresh_btn,
  ]
  _style_and_wire_top_bar_buttons()

  # --- View 1: Games Picker Grid ---
  _games_scroll = ScrollContainer.new()
  _games_scroll.name = "GamesScroll"
  _games_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _games_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _games_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
  _games_scroll.follow_focus = true
  _games_scroll.clip_contents = true
  _games_scroll.resized.connect(_update_responsive_columns)
  root_vbox.add_child(_games_scroll)

  var games_holder := VBoxContainer.new()
  games_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  games_holder.add_theme_constant_override("separation", 12)
  _games_scroll.add_child(games_holder)

  _games_empty_label = Label.new()
  _games_empty_label.name = "EmptyLabel"
  _games_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _games_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _games_empty_label.visible = false
  games_holder.add_child(_games_empty_label)

  _games_grid = GridContainer.new()
  _games_grid.name = "GamesGrid"
  _games_grid.columns = 3
  _games_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _games_grid.add_theme_constant_override("h_separation", 16)
  _games_grid.add_theme_constant_override("v_separation", 16)
  games_holder.add_child(_games_grid)

  _games_footer_hint = ButtonIcon.build_prompt_row(
    ["@dpad", AppState.t("common.browse"), "·", "@a", AppState.t("common.open"), "·", "@x", AppState.t("browser.top_bar"), "·", "@b", AppState.t("common.menu")],
    18.0,
    12,
    Color(0.58, 0.64, 0.76),
    BoxContainer.ALIGNMENT_CENTER
  )
  _games_footer_hint.name = "GamesFooterHint"
  root_vbox.add_child(_games_footer_hint)

  # --- View 2: Split-Pane Challenge Browser ---
  _split_pane = HBoxContainer.new()
  _split_pane.name = "ChallengeSplitPane"
  _split_pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _split_pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _split_pane.add_theme_constant_override("separation", 16)
  _split_pane.visible = false
  root_vbox.add_child(_split_pane)

  # Left pane: challenge list with icon + name
  var left_panel := PanelContainer.new()
  left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
  left_panel.size_flags_stretch_ratio = 0.40
  left_panel.clip_contents = true
  var left_style := StyleBoxFlat.new()
  left_style.bg_color = Color("#161925")
  left_style.border_color = Color("#2b3248")
  left_style.set_border_width_all(1)
  left_style.set_corner_radius_all(10)
  left_style.set_content_margin_all(10)
  left_panel.add_theme_stylebox_override("panel", left_style)
  _split_pane.add_child(left_panel)

  _challenge_list_scroll = ScrollContainer.new()
  _challenge_list_scroll.name = "ChallengeListScroll"
  _challenge_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _challenge_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _challenge_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
  _challenge_list_scroll.follow_focus = true
  _challenge_list_scroll.clip_contents = true
  left_panel.add_child(_challenge_list_scroll)

  _challenge_list_box = VBoxContainer.new()
  _challenge_list_box.name = "ChallengeListBox"
  _challenge_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _challenge_list_box.add_theme_constant_override("separation", 8)
  _challenge_list_scroll.add_child(_challenge_list_box)

  # Right pane: banner, description, ROM status, high scores, pinned Play button
  var right_panel := PanelContainer.new()
  right_panel.name = "ChallengeDetailPane"
  right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
  right_panel.size_flags_stretch_ratio = 0.60
  right_panel.clip_contents = true
  var right_style := StyleBoxFlat.new()
  right_style.bg_color = Color("#161925")
  right_style.border_color = Color("#2b3248")
  right_style.set_border_width_all(1)
  right_style.set_corner_radius_all(10)
  right_style.set_content_margin_all(16)
  right_panel.add_theme_stylebox_override("panel", right_style)
  _split_pane.add_child(right_panel)

  var right_outer := VBoxContainer.new()
  right_outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  right_outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
  right_outer.add_theme_constant_override("separation", 12)
  right_panel.add_child(right_outer)

  _detail_scroll = ScrollContainer.new()
  _detail_scroll.name = "DetailScroll"
  _detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
  _detail_scroll.clip_contents = true
  right_outer.add_child(_detail_scroll)

  var detail_vbox := VBoxContainer.new()
  detail_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  detail_vbox.add_theme_constant_override("separation", 10)
  _detail_scroll.add_child(detail_vbox)

  var banner_frame := PanelContainer.new()
  banner_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  banner_frame.clip_contents = true
  var bf_style := StyleBoxFlat.new()
  bf_style.bg_color = Color("#0c0e15")
  bf_style.set_corner_radius_all(8)
  bf_style.set_content_margin_all(4)
  banner_frame.add_theme_stylebox_override("panel", bf_style)
  detail_vbox.add_child(banner_frame)

  _detail_banner = TextureRect.new()
  _detail_banner.name = "DetailBanner"
  _detail_banner.custom_minimum_size = Vector2(0, 168)
  _detail_banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _detail_banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  _detail_banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  _detail_banner.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
  banner_frame.add_child(_detail_banner)

  _detail_title = Label.new()
  _detail_title.name = "DetailTitle"
  _detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _detail_title.add_theme_font_size_override("font_size", 22)
  _detail_title.add_theme_color_override("font_color", Color("#f2f5ff"))
  detail_vbox.add_child(_detail_title)

  _detail_meta_row = HBoxContainer.new()
  _detail_meta_row.add_theme_constant_override("separation", 10)
  detail_vbox.add_child(_detail_meta_row)

  _detail_core_badge = Label.new()
  _detail_core_badge.name = "DetailCore"
  _detail_core_badge.add_theme_font_size_override("font_size", 12)
  _detail_core_badge.modulate = Color(0.55, 0.82, 1.0)
  _detail_meta_row.add_child(_detail_core_badge)

  _detail_limit_badge = Label.new()
  _detail_limit_badge.name = "DetailTimeLimit"
  _detail_limit_badge.add_theme_font_size_override("font_size", 12)
  _detail_limit_badge.modulate = Color(1.0, 0.82, 0.45)
  _detail_meta_row.add_child(_detail_limit_badge)

  _detail_details = Label.new()
  _detail_details.name = "DetailDescription"
  _detail_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _detail_details.add_theme_font_size_override("font_size", 14)
  _detail_details.modulate = Color(0.84, 0.88, 0.95)
  detail_vbox.add_child(_detail_details)

  _detail_rom_panel = PanelContainer.new()
  _detail_rom_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  detail_vbox.add_child(_detail_rom_panel)

  _detail_rom_label = Label.new()
  _detail_rom_label.name = "DetailRomStatus"
  _detail_rom_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _detail_rom_label.add_theme_font_size_override("font_size", 12)
  _detail_rom_panel.add_child(_detail_rom_label)

  _detail_medals_row = HBoxContainer.new()
  _detail_medals_row.name = "DetailMedalsRow"
  _detail_medals_row.add_theme_constant_override("separation", 14)
  _detail_medals_row.visible = false
  detail_vbox.add_child(_detail_medals_row)

  var lb_heading := Label.new()
  lb_heading.text = AppState.t("browser.leaderboard")
  lb_heading.add_theme_font_size_override("font_size", 15)
  lb_heading.modulate = Color(0.9, 0.92, 0.98)
  detail_vbox.add_child(lb_heading)

  _detail_leaderboard_box = VBoxContainer.new()
  _detail_leaderboard_box.name = "DetailLeaderboard"
  _detail_leaderboard_box.add_theme_constant_override("separation", 4)
  detail_vbox.add_child(_detail_leaderboard_box)

  _detail_reset_hint = HBoxContainer.new()
  _detail_reset_hint.name = "DetailResetHint"
  _detail_reset_hint.add_theme_constant_override("separation", 5)
  _detail_reset_hint.visible = false
  detail_vbox.add_child(_detail_reset_hint)

  _detail_reset_bar = ProgressBar.new()
  _detail_reset_bar.name = "DetailResetBar"
  _detail_reset_bar.min_value = 0.0
  _detail_reset_bar.max_value = 100.0
  _detail_reset_bar.show_percentage = false
  _detail_reset_bar.custom_minimum_size = Vector2(0, 7)
  _detail_reset_bar.visible = false
  detail_vbox.add_child(_detail_reset_bar)

  # Pinned footer action bar (always visible, never cut off)
  var footer := HBoxContainer.new()
  footer.alignment = BoxContainer.ALIGNMENT_END
  footer.add_theme_constant_override("separation", 10)
  right_outer.add_child(footer)

  var nav_hint := ButtonIcon.build_prompt_row(
    ["@dpad_ud", AppState.t("common.select"), "·", "@a", AppState.t("common.play"), "·", "@x", AppState.t("browser.top_bar"), "·", "@b", AppState.t("common.back"), "·", AppState.t("browser.hold"), "@select", AppState.t("browser.fast")],
    17.0,
    12,
    Color(0.58, 0.64, 0.76),
    BoxContainer.ALIGNMENT_BEGIN
  )
  nav_hint.name = "ChallengeNavHint"
  nav_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  nav_hint.clip_contents = true
  footer.add_child(nav_hint)

  _detail_play_btn = Button.new()
  _detail_play_btn.name = "DetailPlayButton"
  _detail_play_btn.text = AppState.t("browser.play_challenge")
  _detail_play_btn.custom_minimum_size = Vector2(170, 40)
  _detail_play_btn.focus_mode = Control.FOCUS_ALL
  var play_style := StyleBoxFlat.new()
  play_style.bg_color = Color("#1e6f50")
  play_style.border_color = Color("#38d9a9")
  play_style.set_border_width_all(2)
  play_style.set_corner_radius_all(8)
  var play_hov: StyleBoxFlat = play_style.duplicate()
  play_hov.bg_color = Color("#289168")
  _detail_play_btn.add_theme_stylebox_override("normal", play_style)
  _detail_play_btn.add_theme_stylebox_override("hover", play_hov)
  _detail_play_btn.add_theme_stylebox_override("focus", play_hov)
  _detail_play_btn.add_theme_stylebox_override("pressed", play_hov)
  _detail_play_btn.focus_entered.connect(func() -> void:
    if not _suppress_focus_sfx:
      AppState.play_ui_sfx("move")
  )
  _detail_play_btn.pressed.connect(_on_play_selected_challenge)
  footer.add_child(_detail_play_btn)

  # Directory picker dialog
  _rom_dir_dialog = FileDialog.new()
  _rom_dir_dialog.name = "RomDirDialog"
  _rom_dir_dialog.title = "Select ROM Directory"
  _rom_dir_dialog.access = FileDialog.ACCESS_FILESYSTEM
  _rom_dir_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
  _rom_dir_dialog.dir_selected.connect(_on_rom_dir_selected)
  add_child(_rom_dir_dialog)

  _collection_dir_dialog = FileDialog.new()
  _collection_dir_dialog.name = "CollectionDirDialog"
  _collection_dir_dialog.title = "Add Challenge Collection Directory"
  _collection_dir_dialog.access = FileDialog.ACCESS_FILESYSTEM
  _collection_dir_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
  _collection_dir_dialog.dir_selected.connect(_on_collection_dir_selected)
  add_child(_collection_dir_dialog)

  _build_rom_dirs_modal()
  _build_collections_modal()


func _build_rom_dirs_modal() -> void:
  _rom_dirs_backdrop = ColorRect.new()
  _rom_dirs_backdrop.name = "RomDirsBackdrop"
  _rom_dirs_backdrop.color = Color(0.0, 0.0, 0.0, 0.72)
  _rom_dirs_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
  _rom_dirs_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
  _rom_dirs_backdrop.visible = false
  add_child(_rom_dirs_backdrop)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  _rom_dirs_backdrop.add_child(center)

  var panel := PanelContainer.new()
  panel.custom_minimum_size = Vector2(540, 0)
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#1b1d27")
  style.border_color = Color("#3b4158")
  style.set_border_width_all(2)
  style.set_corner_radius_all(10)
  style.set_content_margin_all(20)
  panel.add_theme_stylebox_override("panel", style)
  center.add_child(panel)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 12)
  panel.add_child(vbox)

  var heading := Label.new()
  heading.text = "ROM Directories"
  heading.add_theme_font_size_override("font_size", 20)
  vbox.add_child(heading)

  _rom_dirs_hint = Label.new()
  _rom_dirs_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _rom_dirs_hint.text = "Choose one or more folders containing your ROMs. SpeedRunner hashes and caches SHA-256 values locally to match challenges."
  vbox.add_child(_rom_dirs_hint)

  _rom_dirs_list = VBoxContainer.new()
  _rom_dirs_list.add_theme_constant_override("separation", 6)
  vbox.add_child(_rom_dirs_list)

  var actions := HBoxContainer.new()
  actions.alignment = BoxContainer.ALIGNMENT_END
  actions.add_theme_constant_override("separation", 10)
  vbox.add_child(actions)

  var add_btn := Button.new()
  add_btn.name = "AddRomFolderButton"
  add_btn.text = "+ Add ROM Folder..."
  add_btn.pressed.connect(_on_add_rom_folder_pressed)
  actions.add_child(add_btn)

  _rom_dirs_done_btn = Button.new()
  _rom_dirs_done_btn.name = "RomDirsDoneButton"
  _rom_dirs_done_btn.text = "Done"
  _rom_dirs_done_btn.pressed.connect(_close_rom_dirs_modal)
  actions.add_child(_rom_dirs_done_btn)


func _build_collections_modal() -> void:
  _collections_backdrop = ColorRect.new()
  _collections_backdrop.name = "CollectionsBackdrop"
  _collections_backdrop.color = Color(0.0, 0.0, 0.0, 0.72)
  _collections_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
  _collections_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
  _collections_backdrop.visible = false
  add_child(_collections_backdrop)

  var center := CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  _collections_backdrop.add_child(center)

  var panel := PanelContainer.new()
  panel.name = "CollectionsModalPanel"
  panel.custom_minimum_size = Vector2(660, 0)
  var style := StyleBoxFlat.new()
  style.bg_color = Color("#1b1d27")
  style.border_color = Color("#3b4158")
  style.set_border_width_all(2)
  style.set_corner_radius_all(10)
  style.set_content_margin_all(20)
  panel.add_theme_stylebox_override("panel", style)
  center.add_child(panel)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 12)
  panel.add_child(vbox)

  var header := HBoxContainer.new()
  header.add_theme_constant_override("separation", 10)
  vbox.add_child(header)

  var heading := Label.new()
  heading.text = "Challenge Collections"
  heading.add_theme_font_size_override("font_size", 20)
  heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  header.add_child(heading)

  var add_btn := Button.new()
  add_btn.name = "AddCollectionFolderButton"
  add_btn.text = AppState.t("browser.add_folder")
  add_btn.pressed.connect(_on_add_collection_folder_pressed)
  header.add_child(add_btn)

  var hint := Label.new()
  hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  hint.add_theme_font_size_override("font_size", 12)
  hint.modulate = Color(0.72, 0.78, 0.88)
  hint.text = AppState.t("browser.collections_hint")
  vbox.add_child(hint)

  # Clone from public Git repository URL row
  var git_row := HBoxContainer.new()
  git_row.add_theme_constant_override("separation", 8)
  vbox.add_child(git_row)

  _collection_git_url_edit = LineEdit.new()
  _collection_git_url_edit.name = "CollectionGitUrlEdit"
  _collection_git_url_edit.placeholder_text = AppState.t("browser.git_url_placeholder")
  _collection_git_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _collection_git_url_edit.clear_button_enabled = true
  _collection_git_url_edit.text_submitted.connect(func(_t: String) -> void: _on_clone_collection_pressed())
  git_row.add_child(_collection_git_url_edit)

  _collection_git_clone_btn = Button.new()
  _collection_git_clone_btn.name = "CloneCollectionButton"
  _collection_git_clone_btn.text = AppState.t("browser.clone_repo")
  _collection_git_clone_btn.custom_minimum_size = Vector2(104, 32)
  _collection_git_clone_btn.pressed.connect(_on_clone_collection_pressed)
  git_row.add_child(_collection_git_clone_btn)

  _collections_status_label = Label.new()
  _collections_status_label.name = "CollectionsStatusLabel"
  _collections_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _collections_status_label.add_theme_font_size_override("font_size", 12)
  _collections_status_label.visible = false
  vbox.add_child(_collections_status_label)

  var scroll := ScrollContainer.new()
  scroll.custom_minimum_size = Vector2(0, 300)
  scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
  scroll.follow_focus = true
  scroll.clip_contents = true
  vbox.add_child(scroll)

  _collections_list = VBoxContainer.new()
  _collections_list.name = "CollectionsList"
  _collections_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _collections_list.add_theme_constant_override("separation", 8)
  scroll.add_child(_collections_list)

  var actions := HBoxContainer.new()
  actions.alignment = BoxContainer.ALIGNMENT_END
  actions.add_theme_constant_override("separation", 10)
  vbox.add_child(actions)

  _collections_done_btn = Button.new()
  _collections_done_btn.name = "CollectionsDoneButton"
  _collections_done_btn.text = AppState.t("common.done")
  _collections_done_btn.custom_minimum_size = Vector2(100, 34)
  _collections_done_btn.pressed.connect(_close_collections_modal)
  actions.add_child(_collections_done_btn)


func _update_responsive_columns() -> void:
  if _games_grid == null:
    return
  var root_w := (size.x if size.x > 100.0 else get_viewport_rect().size.x) - 40.0
  var scroll_w := _games_scroll.size.x if (_games_scroll != null and _games_scroll.visible and _games_scroll.size.x > 100.0) else root_w
  # On the frame _games_scroll transitions from hidden to visible (e.g. returning from a played game),
  # its size.x can briefly remain at its stale minimum width (~310px) until layout runs.
  if root_w > 100.0 and scroll_w < root_w - 60.0:
    scroll_w = root_w
  var avail_w := maxf(300.0, scroll_w - 16.0)
  _games_grid.columns = clampi(int(avail_w / 320.0), 1, 4)


func _scroll_control_into_view(scroll: ScrollContainer, ctrl: Control, padding: float = 12.0) -> void:
  if scroll == null or ctrl == null or not is_instance_valid(ctrl) or not scroll.is_visible_in_tree():
    return
  if scroll.get_child_count() == 0:
    return
  var content := scroll.get_child(0) as Control
  if content == null:
    scroll.ensure_control_visible(ctrl)
    return
  var ctrl_rect := ctrl.get_global_rect()
  var content_rect := content.get_global_rect()
  var view_h := scroll.size.y
  if view_h <= 0.0 or ctrl_rect.size.y <= 0.0:
    return
  var ctrl_top := ctrl_rect.position.y - content_rect.position.y
  var ctrl_bottom := ctrl_top + ctrl_rect.size.y
  var view_top := float(scroll.scroll_vertical)
  var view_bottom := view_top + view_h
  if ctrl_top < view_top + padding:
    scroll.scroll_vertical = maxi(0, int(round(ctrl_top - padding)))
  elif ctrl_bottom > view_bottom - padding:
    scroll.scroll_vertical = maxi(0, int(round(ctrl_bottom - view_h + padding)))


func _refresh_all() -> void:
  _refresh_challenges_only()
  AppState.rescan_roms_async()


func _update_summary_label() -> void:
  if _summary_label == null:
    return
  var col_prefix := ""
  if _active_collection != null and not _active_collection.name.is_empty():
    if not _active_collection.is_default or _active_collection.has_manifest:
      col_prefix = "%s · " % _active_collection.name
  if AppState.is_rom_scan_in_progress():
    var prog := AppState.get_rom_scan_progress()
    if prog.y > 0:
      _summary_label.text = AppState.t("browser.summary_scanning_progress", [
        col_prefix,
        _game_groups.size(),
        _challenges.size(),
        prog.x,
        prog.y,
      ])
    else:
      _summary_label.text = AppState.t("browser.summary_scanning", [
        col_prefix,
        _game_groups.size(),
        _challenges.size(),
      ])
  else:
    _summary_label.text = AppState.t("browser.summary_ready", [
      col_prefix,
      _game_groups.size(),
      _challenges.size(),
      AppState.rom_library.get_rom_count(),
    ])


func _on_rom_scan_started() -> void:
  _update_summary_label()


func _on_rom_scan_progress(_done: int, _total: int, _hashed_now: int) -> void:
  _update_summary_label()


func _on_rom_scan_finished(summary: Dictionary) -> void:
  var changed := bool(summary.get("changed", false))
  var had_missing := false
  for grp in _game_groups:
    if str(grp.get("matched_rom", "")).is_empty():
      had_missing = true
      break
  if changed or had_missing:
    _refresh_challenges_only()
  else:
    _update_summary_label()


func _refresh_challenges_only() -> void:
  _active_collection = AppState.storage.get_active_collection()
  _challenges = AppState.load_challenges()
  _rebuild_game_groups()
  _populate_games_grid()
  _update_summary_label()
  if _view == BrowserView.CHALLENGES:
    var grp := _find_game_group(_active_game_key)
    if grp.is_empty():
      _show_games_view(false)
    else:
      var keep_id := ""
      if _selected_playlist != null:
        keep_id = _selected_playlist.id
      elif _selected_challenge != null:
        keep_id = _selected_challenge.id
      _open_game_challenges(grp, keep_id)


func _rebuild_game_groups() -> void:
  _game_groups.clear()
  var by_key: Dictionary = {}

  for ch in _challenges:
    var key := _compute_game_key(ch)
    if not by_key.has(key):
      var matched_rom := ""
      if ch.is_valid():
        matched_rom = AppState.rom_library.find_rom_by_sha256(ch.rom_sha256)
      var list: Array[ChallengeData] = [ch]
      var grp := {
        "key": key,
        "title": _derive_game_title(ch),
        "core": ch.core,
        "rom_sha256": ch.rom_sha256,
        "rom_description": ch.rom_description,
        "matched_rom": matched_rom,
        "challenges": list,
      }
      by_key[key] = grp
      _game_groups.append(grp)
    else:
      var grp: Dictionary = by_key[key]
      var list: Array[ChallengeData] = grp["challenges"]
      list.append(ch)
      if str(grp["matched_rom"]).is_empty() and ch.is_valid():
        grp["matched_rom"] = AppState.rom_library.find_rom_by_sha256(ch.rom_sha256)

  for grp in _game_groups:
    var list: Array[ChallengeData] = grp["challenges"]
    list.sort_custom(func(a: ChallengeData, b: ChallengeData) -> bool:
      var a_name := _get_challenge_display_name(a)
      var b_name := _get_challenge_display_name(b)
      var cmp := a_name.naturalnocasecmp_to(b_name)
      if cmp != 0:
        return cmp < 0
      return a.id.naturalnocasecmp_to(b.id) < 0
    )
    if not list.is_empty():
      grp["title"] = _derive_game_title(list[0])

  _game_groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
    return str(a["title"]).naturalnocasecmp_to(str(b["title"])) < 0
  )

  # Prepend Playlists group if the active collection defines any playlists
  if _active_collection != null and not _active_collection.playlists.is_empty():
    var resolved_playlists: Array[Dictionary] = []
    var any_ready := false
    for pl in _active_collection.playlists:
      var entry := _resolve_playlist_entry(pl)
      if bool(entry.get("ready", false)):
        any_ready = true
      resolved_playlists.append(entry)
    if not resolved_playlists.is_empty():
      var pl_group := {
        "key": PLAYLISTS_GROUP_KEY,
        "is_playlists": true,
        "title": AppState.t("browser.super_challenges"),
        "core": "PLAYLIST",
        "rom_sha256": "",
        "rom_description": "",
        "matched_rom": "ready" if any_ready else "",
        "playlists": resolved_playlists,
        "challenges": [],
      }
      _game_groups.insert(0, pl_group)


func _resolve_playlist_entry(pl: PlaylistData) -> Dictionary:
  var res := pl.resolve_challenges(_challenges)
  var resolved_challenges: Array[ChallengeData] = res["challenges"]
  var missing_refs: Array[String] = res["missing_refs"]
  var rom_paths: Array[String] = []
  var missing_roms: Array[String] = []
  var invalid_challenges: Array[String] = []

  for ch in resolved_challenges:
    if not ch.is_valid():
      invalid_challenges.append(ch.name if not ch.name.is_empty() else ch.id)
      rom_paths.append("")
      continue
    var matched := AppState.rom_library.find_rom_by_sha256(ch.rom_sha256)
    rom_paths.append(matched)
    if matched.is_empty():
      var label := ch.rom_description if not ch.rom_description.is_empty() else ch.name
      if not missing_roms.has(label):
        missing_roms.append(label)

  var ready := (not resolved_challenges.is_empty()) \
    and missing_refs.is_empty() \
    and missing_roms.is_empty() \
    and invalid_challenges.is_empty()

  return {
    "playlist": pl,
    "challenges": resolved_challenges,
    "roms": rom_paths,
    "missing_refs": missing_refs,
    "missing_roms": missing_roms,
    "invalid_challenges": invalid_challenges,
    "icon_texture": PlaylistData.build_composite_icon(resolved_challenges, 64),
    "ready": ready,
  }


func _get_selected_score_key() -> String:
  if _selected_playlist != null:
    return _selected_playlist.get_score_key()
  if _selected_challenge != null:
    return _selected_challenge.get_score_key()
  return ""


static func _get_challenge_display_name(ch: ChallengeData) -> String:
  var n := ch.name.strip_edges()
  return n if not n.is_empty() else ch.id


static func _compute_game_key(ch: ChallengeData) -> String:
  if not ch.rom_sha256.strip_edges().is_empty():
    return ch.rom_sha256.strip_edges().to_lower()
  if not ch.rom_description.strip_edges().is_empty():
    return ch.rom_description.strip_edges().to_lower()
  return ch.id.to_lower()


static func _derive_game_title(ch: ChallengeData) -> String:
  var raw := ch.rom_description.strip_edges()
  if raw.is_empty():
    return ch.name if not ch.name.is_empty() else ch.id
  var base := raw.get_file().get_basename()
  # Strip standard ROM tags like (World), (V1.1), (E), [!], [b1]
  var rx := RegEx.new()
  rx.compile("\\s*[\\(\\[][^\\)\\]]*[\\)\\]]")
  var cleaned := rx.sub(base, "", true).strip_edges()
  return cleaned if not cleaned.is_empty() else base


static func _format_platform_badge(core_name: String) -> String:
  var c := core_name.to_lower()
  if c.begins_with("snes9x") or c.begins_with("bsnes") or c.begins_with("mesen-s"):
    return "SNES"
  if c.begins_with("gambatte") or c.begins_with("sameboy") or c.begins_with("tgbdual"):
    return "GB"
  if c.begins_with("fceumm") or c.begins_with("nestopia") or c.begins_with("mesen") or c.begins_with("quicknes"):
    return "NES"
  return core_name.to_upper()


func _find_game_group(game_key: String) -> Dictionary:
  for grp in _game_groups:
    if str(grp["key"]) == game_key:
      return grp
  return {}


func _populate_games_grid() -> void:
  for child in _games_grid.get_children():
    _games_grid.remove_child(child)
    child.queue_free()

  _update_responsive_columns()

  if _game_groups.is_empty():
    _games_empty_label.visible = true
    _games_empty_label.text = AppState.t("browser.no_challenges_found", [AppState.storage.get_challenge_directory()])
    if _view == BrowserView.GAMES and not _is_any_modal_open():
      _enter_top_bar_focus(false)
    return

  _games_empty_label.visible = false
  var target_focus: Button = null

  for grp in _game_groups:
    var card := _create_game_card(grp)
    _games_grid.add_child(card)
    if target_focus == null or str(grp["key"]) == _last_focused_game_key:
      target_focus = card

  if _view == BrowserView.GAMES and target_focus != null and not _is_any_modal_open() and not _top_bar_focus_active:
    _focus_silently(target_focus)


func _focus_silently(ctrl: Control) -> void:
  _suppress_focus_sfx = true
  call_deferred("_apply_silent_focus", ctrl)


func _apply_silent_focus(ctrl: Control) -> void:
  if is_instance_valid(ctrl) and ctrl.is_inside_tree() and ctrl.focus_mode != Control.FOCUS_NONE:
    ctrl.grab_focus()
  _suppress_focus_sfx = false


func _create_game_card(grp: Dictionary) -> Button:
  var is_playlists := bool(grp.get("is_playlists", false))
  var first_cover_tex: Texture2D = null
  var first_icon_tex: Texture2D = null
  var matched_rom: String = str(grp["matched_rom"])
  var is_missing := matched_rom.is_empty()
  var count_str := ""
  var plat_str := ""

  if is_playlists:
    var pl_entries: Array = grp.get("playlists", [])
    if not pl_entries.is_empty():
      var first_pl: Dictionary = pl_entries[0]
      first_icon_tex = first_pl.get("icon_texture", null)
      first_cover_tex = first_icon_tex
    count_str = AppState.t("browser.super_count_one" if pl_entries.size() == 1 else "browser.super_count_many", [pl_entries.size()])
    plat_str = AppState.t("browser.multi_game")
  else:
    var challenges: Array[ChallengeData] = grp["challenges"]
    var first_ch: ChallengeData = challenges[0]
    first_icon_tex = first_ch.icon_texture
    first_cover_tex = first_ch.banner_texture if first_ch.banner_texture != null else first_ch.icon_texture
    count_str = AppState.t("browser.challenge_count_one" if challenges.size() == 1 else "browser.challenge_count_many", [challenges.size()])
    plat_str = _format_platform_badge(str(grp["core"]))

  var btn := Button.new()
  btn.name = "GameCard_" + ChallengeExporter.slugify(str(grp["title"]))
  btn.set_meta("game_key", str(grp["key"]))
  btn.custom_minimum_size = Vector2(310, 236)
  btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
  btn.clip_contents = true

  var normal := StyleBoxFlat.new()
  normal.bg_color = Color("#2a1b20") if is_missing else (Color("#172233") if is_playlists else Color("#181d2c"))
  normal.border_color = Color("#d96b4e") if is_missing else (Color("#4b88c9") if is_playlists else Color("#313b59"))
  normal.set_border_width_all(2)
  normal.set_corner_radius_all(12)
  normal.set_content_margin_all(10)

  var hover: StyleBoxFlat = normal.duplicate()
  hover.bg_color = Color("#382228") if is_missing else Color("#21283e")
  hover.border_color = Color("#ff8e6e") if is_missing else Color("#5ce1e6")
  hover.set_border_width_all(3)

  btn.add_theme_stylebox_override("normal", normal)
  btn.add_theme_stylebox_override("hover", hover)
  btn.add_theme_stylebox_override("focus", hover)
  btn.add_theme_stylebox_override("pressed", hover)

  var vbox := VBoxContainer.new()
  vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
  vbox.offset_left = 10
  vbox.offset_right = -10
  vbox.offset_top = 10
  vbox.offset_bottom = -10
  vbox.add_theme_constant_override("separation", 8)
  vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
  btn.add_child(vbox)

  # Cover art from first challenge or playlist composite icon
  var art_bg := ColorRect.new()
  art_bg.color = Color("#0c0f17")
  art_bg.custom_minimum_size = Vector2(0, 126)
  art_bg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  art_bg.clip_contents = true
  art_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
  vbox.add_child(art_bg)

  var cover := TextureRect.new()
  cover.set_anchors_preset(Control.PRESET_FULL_RECT)
  cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  cover.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
  cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
  cover.texture = first_cover_tex
  art_bg.add_child(cover)

  # Title + small icon row
  var info_row := HBoxContainer.new()
  info_row.add_theme_constant_override("separation", 8)
  info_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
  vbox.add_child(info_row)

  if first_icon_tex != null:
    var small_icon := TextureRect.new()
    small_icon.custom_minimum_size = Vector2(40, 40)
    small_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    small_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    small_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    small_icon.texture = first_icon_tex
    small_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
    info_row.add_child(small_icon)

  var text_col := VBoxContainer.new()
  text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  text_col.add_theme_constant_override("separation", 2)
  text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
  info_row.add_child(text_col)

  var title_lbl := Label.new()
  title_lbl.text = str(grp["title"])
  title_lbl.clip_text = true
  title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  title_lbl.add_theme_font_size_override("font_size", 17)
  title_lbl.add_theme_color_override("font_color", Color("#f2f5ff"))
  title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
  text_col.add_child(title_lbl)

  var sub_lbl := Label.new()
  sub_lbl.clip_text = true
  sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  sub_lbl.add_theme_font_size_override("font_size", 12)
  sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
  if is_missing:
    sub_lbl.text = "%s · %s · %s" % [plat_str, count_str, AppState.t("browser.missing_rom")]
    sub_lbl.modulate = Color(1.0, 0.72, 0.45)
  else:
    sub_lbl.text = "%s · %s" % [plat_str, count_str]
    sub_lbl.modulate = Color(0.55, 0.85, 1.0) if is_playlists else Color(0.52, 0.90, 0.72)
  text_col.add_child(sub_lbl)

  btn.focus_entered.connect(func() -> void:
    if not _suppress_focus_sfx:
      AppState.play_ui_sfx("move")
    call_deferred("_scroll_control_into_view", _games_scroll, btn, 12.0)
  )
  btn.pressed.connect(func() -> void:
    AppState.play_ui_sfx("confirm")
    _set_top_bar_focusable(false)
    _last_focused_game_key = str(grp["key"])
    _open_game_challenges(grp)
  )
  return btn


func _show_games_view(play_back_sfx: bool = true) -> void:
  if play_back_sfx:
    AppState.play_ui_sfx("back")
  _set_top_bar_focusable(false)
  _view = BrowserView.GAMES
  _active_game_key = ""
  _selected_challenge = null
  _selected_rom_path = ""
  _selected_playlist = null
  _selected_playlist_entry = {}
  AppState.last_browser_game_key = ""
  AppState.last_browser_challenge_id = ""
  _back_btn.text = AppState.t("browser.back_menu")
  _header_title.text = AppState.t("browser.select_game")
  _games_scroll.visible = true
  if _games_footer_hint != null:
    _games_footer_hint.visible = true
  _split_pane.visible = false
  _populate_games_grid()
  call_deferred("_update_responsive_columns")


func _open_game_challenges(grp: Dictionary, select_challenge_id: String = "") -> void:
  _view = BrowserView.CHALLENGES
  _active_game_key = str(grp["key"])
  _last_focused_game_key = _active_game_key
  AppState.last_browser_game_key = _active_game_key

  _back_btn.text = AppState.t("browser.back_games")
  _header_title.text = str(grp["title"])
  _games_scroll.visible = false
  if _games_footer_hint != null:
    _games_footer_hint.visible = false
  _split_pane.visible = true

  for child in _challenge_list_box.get_children():
    _challenge_list_box.remove_child(child)
    child.queue_free()
  _challenge_row_buttons.clear()

  if bool(grp.get("is_playlists", false)):
    var pl_entries: Array = grp.get("playlists", [])
    var pl_idx := 0
    for i in range(pl_entries.size()):
      var pl_entry: Dictionary = pl_entries[i]
      var pl: PlaylistData = pl_entry["playlist"]
      var row_btn := _create_playlist_row(pl_entry)
      _challenge_list_box.add_child(row_btn)
      _challenge_row_buttons.append(row_btn)
      if not select_challenge_id.is_empty() and pl.id == select_challenge_id:
        pl_idx = i

    if not _challenge_row_buttons.is_empty():
      _select_playlist_for_detail(pl_entries[pl_idx], _challenge_row_buttons[pl_idx])
      if not _is_any_modal_open() and not _top_bar_focus_active:
        _focus_silently(_challenge_row_buttons[pl_idx])
    return

  var challenges: Array[ChallengeData] = grp["challenges"]
  var matched_rom: String = str(grp["matched_rom"])
  var initial_idx := 0

  for i in range(challenges.size()):
    var ch := challenges[i]
    var ch_rom := matched_rom
    if ch.is_valid() and ch_rom.is_empty():
      ch_rom = AppState.rom_library.find_rom_by_sha256(ch.rom_sha256)
    var row_btn := _create_challenge_row(ch, ch_rom)
    _challenge_list_box.add_child(row_btn)
    _challenge_row_buttons.append(row_btn)
    if not select_challenge_id.is_empty() and ch.id == select_challenge_id:
      initial_idx = i

  if not _challenge_row_buttons.is_empty():
    var first_ch := challenges[initial_idx]
    var first_rom := matched_rom
    if first_ch.is_valid() and first_rom.is_empty():
      first_rom = AppState.rom_library.find_rom_by_sha256(first_ch.rom_sha256)
    _select_challenge_for_detail(first_ch, first_rom, _challenge_row_buttons[initial_idx])
    if not _is_any_modal_open() and not _top_bar_focus_active:
      _focus_silently(_challenge_row_buttons[initial_idx])


func _create_challenge_row(challenge: ChallengeData, matched_rom: String) -> Button:
  var btn := Button.new()
  btn.name = "ChallengeRow_" + challenge.id
  btn.custom_minimum_size = Vector2(0, 68)
  btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  btn.clip_contents = true
  btn.focus_mode = Control.FOCUS_ALL

  var normal := StyleBoxFlat.new()
  normal.bg_color = Color("#1d2132")
  normal.border_color = Color("#2c344d")
  normal.set_border_width_all(1)
  normal.set_corner_radius_all(8)
  normal.set_content_margin_all(8)

  var active := StyleBoxFlat.new()
  active.bg_color = Color("#26304b")
  active.border_color = Color("#5ce1e6")
  active.set_border_width_all(2)
  active.set_corner_radius_all(8)
  active.set_content_margin_all(8)

  btn.add_theme_stylebox_override("normal", normal)
  btn.add_theme_stylebox_override("hover", active)
  btn.add_theme_stylebox_override("focus", active)
  btn.add_theme_stylebox_override("pressed", active)

  var hbox := HBoxContainer.new()
  hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
  hbox.offset_left = 8
  hbox.offset_right = -8
  hbox.offset_top = 6
  hbox.offset_bottom = -6
  hbox.add_theme_constant_override("separation", 10)
  hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
  btn.add_child(hbox)

  var icon_wrap := Control.new()
  icon_wrap.name = "RowIconWrap"
  icon_wrap.custom_minimum_size = Vector2(52, 52)
  icon_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  icon_wrap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  icon_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
  hbox.add_child(icon_wrap)

  var icon_rect := TextureRect.new()
  icon_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
  icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
  icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
  icon_rect.texture = challenge.icon_texture if challenge.icon_texture != null else challenge.banner_texture
  icon_wrap.add_child(icon_rect)

  var check_overlay := TextureRect.new()
  check_overlay.name = "BeatenCheckOverlay"
  check_overlay.texture = MedalBadge.get_checkmark_texture()
  check_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  check_overlay.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  check_overlay.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
  check_overlay.offset_left = -20
  check_overlay.offset_top = -20
  check_overlay.offset_right = 2
  check_overlay.offset_bottom = 2
  check_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
  check_overlay.visible = false
  icon_wrap.add_child(check_overlay)

  var text_col := VBoxContainer.new()
  text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  text_col.add_theme_constant_override("separation", 3)
  text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
  hbox.add_child(text_col)

  var name_lbl := Label.new()
  name_lbl.text = challenge.name if not challenge.name.is_empty() else challenge.id
  name_lbl.clip_text = true
  name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  name_lbl.add_theme_font_size_override("font_size", 15)
  name_lbl.add_theme_color_override("font_color", Color("#f2f5ff"))
  name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
  text_col.add_child(name_lbl)

  var sub_row := HBoxContainer.new()
  sub_row.add_theme_constant_override("separation", 5)
  sub_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
  text_col.add_child(sub_row)

  var row_medal := MedalBadge.new("", 16.0)
  row_medal.name = "RowMedalBadge"
  sub_row.add_child(row_medal)

  var sub_lbl := Label.new()
  sub_lbl.name = "RowSubLabel"
  sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  sub_lbl.clip_text = true
  sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  sub_lbl.add_theme_font_size_override("font_size", 12)
  sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
  sub_row.add_child(sub_lbl)
  _update_row_sub_label(sub_lbl, row_medal, check_overlay, challenge, matched_rom)

  btn.set_meta("challenge", challenge)
  btn.set_meta("matched_rom", matched_rom)
  btn.set_meta("sub_lbl", sub_lbl)
  btn.set_meta("row_medal", row_medal)
  btn.set_meta("row_check", check_overlay)

  btn.focus_entered.connect(func() -> void:
    if not _suppress_focus_sfx:
      AppState.play_ui_sfx("move")
    _select_challenge_for_detail(challenge, matched_rom, btn)
    call_deferred("_scroll_control_into_view", _challenge_list_scroll, btn, 10.0)
  )
  btn.mouse_entered.connect(func() -> void:
    _select_challenge_for_detail(challenge, matched_rom, btn)
  )
  btn.pressed.connect(func() -> void:
    _select_challenge_for_detail(challenge, matched_rom, btn)
    if challenge.is_valid() and not matched_rom.is_empty():
      _on_play_selected_challenge()
  )
  return btn


func _update_row_sub_label(sub_lbl: Label, row_medal: MedalBadge, check_overlay: TextureRect, challenge: ChallengeData, matched_rom: String) -> void:
  var best := AppState.storage.get_top_times(challenge.get_score_key(), 1)
  if check_overlay != null:
    check_overlay.visible = challenge.is_valid() and not best.is_empty()
  if not challenge.is_valid():
    sub_lbl.text = AppState.t("browser.invalid_manifest")
    sub_lbl.modulate = Color(1.0, 0.55, 0.55)
    row_medal.set_medal("")
    return
  if matched_rom.is_empty():
    sub_lbl.text = AppState.t("browser.rom_missing")
    sub_lbl.modulate = Color(1.0, 0.72, 0.45)
    row_medal.set_medal("")
    return
  if best.is_empty():
    sub_lbl.text = AppState.t("browser.no_times_yet")
    sub_lbl.modulate = Color(0.62, 0.68, 0.78)
    row_medal.set_medal("")
  else:
    var best_ms := int(best[0].get("time_ms", 0))
    sub_lbl.text = AppState.t("browser.best_time", [UserStorage.format_time_ms(best_ms)])
    sub_lbl.modulate = Color(0.45, 0.92, 0.68)
    row_medal.set_medal(challenge.get_medal_for_time_ms(best_ms))


func _create_playlist_row(pl_entry: Dictionary) -> Button:
  var pl: PlaylistData = pl_entry["playlist"]
  var btn := Button.new()
  btn.name = "PlaylistRow_" + pl.id
  btn.custom_minimum_size = Vector2(0, 68)
  btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  btn.clip_contents = true
  btn.focus_mode = Control.FOCUS_ALL

  var normal := StyleBoxFlat.new()
  normal.bg_color = Color("#1d2132")
  normal.border_color = Color("#2c344d")
  normal.set_border_width_all(1)
  normal.set_corner_radius_all(8)
  normal.set_content_margin_all(8)

  var active := StyleBoxFlat.new()
  active.bg_color = Color("#26304b")
  active.border_color = Color("#5ce1e6")
  active.set_border_width_all(2)
  active.set_corner_radius_all(8)
  active.set_content_margin_all(8)

  btn.add_theme_stylebox_override("normal", normal)
  btn.add_theme_stylebox_override("hover", active)
  btn.add_theme_stylebox_override("focus", active)
  btn.add_theme_stylebox_override("pressed", active)

  var hbox := HBoxContainer.new()
  hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
  hbox.offset_left = 8
  hbox.offset_right = -8
  hbox.offset_top = 6
  hbox.offset_bottom = -6
  hbox.add_theme_constant_override("separation", 10)
  hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
  btn.add_child(hbox)

  var icon_wrap := Control.new()
  icon_wrap.name = "RowIconWrap"
  icon_wrap.custom_minimum_size = Vector2(52, 52)
  icon_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  icon_wrap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  icon_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
  hbox.add_child(icon_wrap)

  var icon_rect := TextureRect.new()
  icon_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
  icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
  icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
  icon_rect.texture = pl_entry.get("icon_texture", null)
  icon_wrap.add_child(icon_rect)

  var check_overlay := TextureRect.new()
  check_overlay.name = "BeatenCheckOverlay"
  check_overlay.texture = MedalBadge.get_checkmark_texture()
  check_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  check_overlay.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  check_overlay.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
  check_overlay.offset_left = -20
  check_overlay.offset_top = -20
  check_overlay.offset_right = 2
  check_overlay.offset_bottom = 2
  check_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
  check_overlay.visible = false
  icon_wrap.add_child(check_overlay)

  var text_col := VBoxContainer.new()
  text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  text_col.add_theme_constant_override("separation", 3)
  text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
  hbox.add_child(text_col)

  var name_lbl := Label.new()
  name_lbl.text = pl.name
  name_lbl.clip_text = true
  name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  name_lbl.add_theme_font_size_override("font_size", 15)
  name_lbl.add_theme_color_override("font_color", Color("#f2f5ff"))
  name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
  text_col.add_child(name_lbl)

  var sub_row := HBoxContainer.new()
  sub_row.add_theme_constant_override("separation", 5)
  sub_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
  text_col.add_child(sub_row)

  var row_medal := MedalBadge.new("", 16.0)
  row_medal.name = "RowMedalBadge"
  sub_row.add_child(row_medal)

  var sub_lbl := Label.new()
  sub_lbl.name = "RowSubLabel"
  sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  sub_lbl.clip_text = true
  sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  sub_lbl.add_theme_font_size_override("font_size", 12)
  sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
  sub_row.add_child(sub_lbl)
  _update_playlist_row_sub_label(sub_lbl, row_medal, check_overlay, pl_entry)

  btn.set_meta("playlist_entry", pl_entry)
  btn.set_meta("sub_lbl", sub_lbl)
  btn.set_meta("row_medal", row_medal)
  btn.set_meta("row_check", check_overlay)

  btn.focus_entered.connect(func() -> void:
    if not _suppress_focus_sfx:
      AppState.play_ui_sfx("move")
    _select_playlist_for_detail(pl_entry, btn)
    call_deferred("_scroll_control_into_view", _challenge_list_scroll, btn, 10.0)
  )
  btn.mouse_entered.connect(func() -> void:
    _select_playlist_for_detail(pl_entry, btn)
  )
  btn.pressed.connect(func() -> void:
    _select_playlist_for_detail(pl_entry, btn)
    if bool(pl_entry.get("ready", false)):
      _on_play_selected_challenge()
  )
  return btn


func _update_playlist_row_sub_label(sub_lbl: Label, row_medal: MedalBadge, check_overlay: TextureRect, pl_entry: Dictionary) -> void:
  var pl: PlaylistData = pl_entry["playlist"]
  var ready := bool(pl_entry.get("ready", false))
  var best := AppState.storage.get_top_times(pl.get_score_key(), 1)
  if check_overlay != null:
    check_overlay.visible = ready and not best.is_empty()
  var missing_refs: Array = pl_entry.get("missing_refs", [])
  var missing_roms: Array = pl_entry.get("missing_roms", [])
  var invalid_ch: Array = pl_entry.get("invalid_challenges", [])
  if not missing_refs.is_empty() or not invalid_ch.is_empty():
    sub_lbl.text = AppState.t("browser.missing_invalid_challenge")
    sub_lbl.modulate = Color(1.0, 0.55, 0.55)
    row_medal.set_medal("")
    return
  if not missing_roms.is_empty():
    sub_lbl.text = AppState.t("browser.missing_rom_count", [missing_roms.size()])
    sub_lbl.modulate = Color(1.0, 0.72, 0.45)
    row_medal.set_medal("")
    return
  if best.is_empty():
    var stage_count := (pl_entry.get("challenges", []) as Array).size()
    var stage_lbl := AppState.t("browser.stage_count_one" if stage_count == 1 else "browser.stage_count_many", [stage_count])
    sub_lbl.text = AppState.t("browser.stage_no_times", [stage_lbl])
    sub_lbl.modulate = Color(0.62, 0.68, 0.78)
    row_medal.set_medal("")
  else:
    var best_ms := int(best[0].get("time_ms", 0))
    sub_lbl.text = AppState.t("browser.best_time", [UserStorage.format_time_ms(best_ms)])
    sub_lbl.modulate = Color(0.45, 0.92, 0.68)
    row_medal.set_medal(pl.get_medal_for_time_ms(best_ms))


func _select_playlist_for_detail(pl_entry: Dictionary, source_btn: Button) -> void:
  var pl: PlaylistData = pl_entry["playlist"]
  var challenges: Array[ChallengeData] = pl_entry["challenges"]
  var missing_refs: Array = pl_entry.get("missing_refs", [])
  var missing_roms: Array = pl_entry.get("missing_roms", [])
  var invalid_ch: Array = pl_entry.get("invalid_challenges", [])
  var ready := bool(pl_entry.get("ready", false))

  _selected_challenge = null
  _selected_rom_path = ""
  _selected_playlist = pl
  _selected_playlist_entry = pl_entry
  _last_focused_challenge_btn = source_btn
  AppState.last_browser_challenge_id = pl.id

  var art: Texture2D = pl_entry.get("icon_texture", null)
  _detail_banner.texture = art
  _detail_banner.get_parent().visible = (art != null)
  _detail_title.text = pl.name

  var platforms: PackedStringArray = []
  for ch in challenges:
    var p := _format_platform_badge(ch.core)
    if not p.is_empty() and not platforms.has(p):
      platforms.append(p)
  var plat_summary := " / ".join(platforms) if not platforms.is_empty() else AppState.t("browser.super_challenge")
  var stage_lbl := AppState.t("browser.stage_count_one" if challenges.size() == 1 else "browser.stage_count_many", [challenges.size()])
  _detail_core_badge.text = "%s · %s" % [stage_lbl, plat_summary]
  _detail_limit_badge.visible = false

  var desc_lines: PackedStringArray = []
  if not pl.details.is_empty():
    desc_lines.append(pl.details)
    desc_lines.append("")
  desc_lines.append(AppState.t("browser.stages_heading"))
  for i in range(challenges.size()):
    var ch := challenges[i]
    desc_lines.append("%d. %s" % [i + 1, _get_challenge_display_name(ch)])
  if not missing_refs.is_empty():
    for mref in missing_refs:
      desc_lines.append(AppState.t("browser.stage_missing", [str(mref)]))
  _detail_details.text = "\n".join(desc_lines)

  var rom_style := StyleBoxFlat.new()
  rom_style.set_corner_radius_all(6)
  rom_style.set_content_margin_all(8)
  rom_style.set_border_width_all(1)

  if not missing_refs.is_empty():
    rom_style.bg_color = Color("#3a1b1f")
    rom_style.border_color = Color("#e05252")
    _detail_rom_label.text = AppState.t("browser.missing_challenges_detail", [", ".join(PackedStringArray(missing_refs))])
    _detail_play_btn.disabled = true
  elif not invalid_ch.is_empty():
    rom_style.bg_color = Color("#3a1b1f")
    rom_style.border_color = Color("#e05252")
    _detail_rom_label.text = AppState.t("browser.invalid_challenges_detail", [", ".join(PackedStringArray(invalid_ch))])
    _detail_play_btn.disabled = true
  elif not missing_roms.is_empty():
    rom_style.bg_color = Color("#352218")
    rom_style.border_color = Color("#e08b4f")
    _detail_rom_label.text = AppState.t("browser.missing_roms_detail", [", ".join(PackedStringArray(missing_roms))])
    _detail_play_btn.disabled = true
  elif not ready:
    rom_style.bg_color = Color("#3a1b1f")
    rom_style.border_color = Color("#e05252")
    _detail_rom_label.text = AppState.t("browser.super_no_playable")
    _detail_play_btn.disabled = true
  else:
    rom_style.bg_color = Color("#162920")
    rom_style.border_color = Color("#3c9e64")
    _detail_rom_label.text = AppState.t("browser.all_stage_roms_ready", [challenges.size()])
    _detail_play_btn.disabled = false

  _detail_rom_panel.add_theme_stylebox_override("panel", rom_style)
  _refresh_detail_medals_for_target(pl)

  _reset_hold_sec = 0.0
  _reset_hold_consumed = false
  _detail_reset_bar.visible = false
  _detail_reset_bar.value = 0.0
  _refresh_detail_leaderboard(pl.get_score_key(), false)
  _detail_scroll.scroll_vertical = 0


func _refresh_challenge_row_subtitles() -> void:
  for btn in _challenge_row_buttons:
    if not is_instance_valid(btn):
      continue
    var lbl: Label = btn.get_meta("sub_lbl")
    var medal: MedalBadge = btn.get_meta("row_medal")
    var check: TextureRect = btn.get_meta("row_check")
    if btn.has_meta("playlist_entry"):
      var pl_entry: Dictionary = btn.get_meta("playlist_entry")
      _update_playlist_row_sub_label(lbl, medal, check, pl_entry)
    else:
      var ch: ChallengeData = btn.get_meta("challenge")
      var rom: String = str(btn.get_meta("matched_rom"))
      _update_row_sub_label(lbl, medal, check, ch, rom)


func _select_challenge_for_detail(challenge: ChallengeData, matched_rom: String, source_btn: Button) -> void:
  _selected_playlist = null
  _selected_playlist_entry = {}
  _selected_challenge = challenge
  _selected_rom_path = matched_rom
  _last_focused_challenge_btn = source_btn
  AppState.last_browser_challenge_id = challenge.id

  var art := challenge.banner_texture if challenge.banner_texture != null else challenge.icon_texture
  _detail_banner.texture = art
  _detail_banner.get_parent().visible = (art != null)
  _detail_title.text = challenge.name if not challenge.name.is_empty() else challenge.id
  _detail_core_badge.text = "%s (%s)" % [_format_platform_badge(challenge.core), challenge.core]
  if challenge.has_time_limit():
    _detail_limit_badge.text = AppState.t("browser.time_limit_badge", [UserStorage.format_time_ms(int(round(challenge.time_limit_seconds * 1000.0)))])
    _detail_limit_badge.visible = true
  else:
    _detail_limit_badge.visible = false
  _detail_details.text = challenge.details if not challenge.details.is_empty() else AppState.t("browser.no_description")

  var rom_style := StyleBoxFlat.new()
  rom_style.set_corner_radius_all(6)
  rom_style.set_content_margin_all(8)
  rom_style.set_border_width_all(1)

  if not challenge.is_valid():
    rom_style.bg_color = Color("#3a1b1f")
    rom_style.border_color = Color("#e05252")
    _detail_rom_label.text = AppState.t("browser.challenge_error", [challenge.load_error])
    _detail_play_btn.disabled = true
  elif matched_rom.is_empty():
    rom_style.bg_color = Color("#352218")
    rom_style.border_color = Color("#e08b4f")
    _detail_rom_label.text = AppState.t("browser.missing_rom_detail", [
      challenge.rom_description,
      challenge.rom_sha256,
    ])
    _detail_play_btn.disabled = true
  else:
    rom_style.bg_color = Color("#162920")
    rom_style.border_color = Color("#3c9e64")
    var rom_parsed := RomLibrary.parse_rom_path(matched_rom)
    if bool(rom_parsed["is_archive"]):
      _detail_rom_label.text = AppState.t("browser.rom_ready_archive", [
        str(rom_parsed["display_filename"]),
        str(rom_parsed["archive_path"]).get_file(),
      ])
    else:
      _detail_rom_label.text = AppState.t("browser.rom_ready", [matched_rom.get_file()])
    _detail_play_btn.disabled = false

  _detail_rom_panel.add_theme_stylebox_override("panel", rom_style)

  # Medal target times strip (secret until earned)
  _refresh_detail_medals(challenge)

  _reset_hold_sec = 0.0
  _reset_hold_consumed = false
  _detail_reset_bar.visible = false
  _detail_reset_bar.value = 0.0
  _refresh_detail_leaderboard(challenge.get_score_key(), false)
  _detail_scroll.scroll_vertical = 0


func _refresh_detail_medals(challenge: ChallengeData) -> void:
  _refresh_detail_medals_for_target(challenge)


func _refresh_detail_medals_for_target(target: Variant) -> void:
  for child in _detail_medals_row.get_children():
    _detail_medals_row.remove_child(child)
    child.queue_free()
  if target == null or not target.has_medals():
    _detail_medals_row.visible = false
    return

  var best := AppState.storage.get_top_times(target.get_score_key(), 1)
  var best_ms := int(best[0].get("time_ms", -1)) if not best.is_empty() else -1
  for pair in [
    ["gold", target.gold_time_seconds],
    ["silver", target.silver_time_seconds],
    ["bronze", target.bronze_time_seconds],
  ]:
    var tier: String = str(pair[0])
    var sec_v: float = float(pair[1])
    if sec_v <= 0.0 or not target.has_earned_medal(tier, best_ms):
      continue
    var item := HBoxContainer.new()
    item.add_theme_constant_override("separation", 5)
    item.add_child(MedalBadge.new(tier, 20.0))
    var lbl := Label.new()
    lbl.text = UserStorage.format_time_ms(int(round(sec_v * 1000.0)))
    lbl.add_theme_font_size_override("font_size", 13)
    lbl.modulate = Color(0.84, 0.88, 0.96)
    item.add_child(lbl)
    _detail_medals_row.add_child(item)
  _detail_medals_row.visible = (_detail_medals_row.get_child_count() > 0)


func _set_detail_reset_hint_mode(mode: int) -> void:
  if _detail_reset_hint == null:
    return
  if _detail_reset_hint_mode == mode and _detail_reset_hint.visible == (mode != 0):
    return
  _detail_reset_hint_mode = mode
  if mode == 0:
    _detail_reset_hint.visible = false
    return
  _detail_reset_hint.visible = true
  if mode == 1:
    ButtonIcon.populate_prompt_row(
      _detail_reset_hint,
      [AppState.t("browser.hold"), "@l", "+", "@r", AppState.t("browser.hold_reset_scores")],
      16.0,
      11,
      Color(0.62, 0.68, 0.78)
    )
  else:
    ButtonIcon.populate_prompt_row(
      _detail_reset_hint,
      [AppState.t("browser.hold"), "@l", "+", "@r", AppState.t("browser.keep_holding_clear")],
      16.0,
      11,
      Color(1.0, 0.65, 0.45)
    )


func _refresh_detail_leaderboard(challenge_key: String, just_cleared: bool) -> void:
  for child in _detail_leaderboard_box.get_children():
    child.queue_free()
  var top_times := AppState.storage.get_top_times(challenge_key, 5)
  if top_times.is_empty():
    var none_lbl := Label.new()
    none_lbl.text = AppState.t("browser.scores_cleared") if just_cleared else AppState.t("browser.no_times_recorded")
    none_lbl.modulate = Color(1.0, 0.75, 0.5) if just_cleared else Color(0.62, 0.68, 0.78)
    _detail_leaderboard_box.add_child(none_lbl)
    _set_detail_reset_hint_mode(0)
  else:
    for i in range(top_times.size()):
      var t_ms := int(top_times[i].get("time_ms", 0))
      var row_hbox := HBoxContainer.new()
      row_hbox.add_theme_constant_override("separation", 8)
      var row_lbl := Label.new()
      row_lbl.text = "#%d   %s" % [i + 1, UserStorage.format_time_ms(t_ms)]
      if i == 0:
        row_lbl.add_theme_color_override("font_color", Color("#ffd166"))
      row_hbox.add_child(row_lbl)
      var medal_tier := ""
      if _selected_playlist != null:
        medal_tier = _selected_playlist.get_medal_for_time_ms(t_ms)
      elif _selected_challenge != null:
        medal_tier = _selected_challenge.get_medal_for_time_ms(t_ms)
      if not medal_tier.is_empty():
        row_hbox.add_child(MedalBadge.new(medal_tier, 20.0))
      _detail_leaderboard_box.add_child(row_hbox)
    _set_detail_reset_hint_mode(1)


func _is_any_modal_open() -> bool:
  return (_rom_dirs_backdrop != null and _rom_dirs_backdrop.visible) \
    or (_collections_backdrop != null and _collections_backdrop.visible)


func _sync_modal_focus_traps() -> void:
  var any_modal := _is_any_modal_open()
  var bg_focus := Control.FOCUS_BEHAVIOR_DISABLED if any_modal else Control.FOCUS_BEHAVIOR_INHERITED
  var bg_mouse := Control.MOUSE_BEHAVIOR_DISABLED if any_modal else Control.MOUSE_BEHAVIOR_INHERITED
  _main_content.focus_behavior_recursive = bg_focus
  _main_content.mouse_behavior_recursive = bg_mouse


func _style_and_wire_top_bar_buttons() -> void:
  var normal := StyleBoxFlat.new()
  normal.bg_color = Color("#1e2334")
  normal.border_color = Color("#313a54")
  normal.set_border_width_all(1)
  normal.set_corner_radius_all(6)
  normal.content_margin_left = 10
  normal.content_margin_right = 10
  normal.content_margin_top = 5
  normal.content_margin_bottom = 5

  var focused := StyleBoxFlat.new()
  focused.bg_color = Color("#243b55")
  focused.border_color = Color("#5ce1e6")
  focused.set_border_width_all(2)
  focused.set_corner_radius_all(6)
  focused.content_margin_left = 9
  focused.content_margin_right = 9
  focused.content_margin_top = 4
  focused.content_margin_bottom = 4

  var count := _top_bar_buttons.size()
  for i in range(count):
    var btn := _top_bar_buttons[i]
    btn.add_theme_stylebox_override("normal", normal)
    btn.add_theme_stylebox_override("hover", focused)
    btn.add_theme_stylebox_override("focus", focused)
    btn.add_theme_stylebox_override("pressed", focused)
    btn.focus_entered.connect(func() -> void:
      if not _suppress_focus_sfx:
        AppState.play_ui_sfx("move")
    )
    var prev_btn := _top_bar_buttons[(i - 1 + count) % count]
    var next_btn := _top_bar_buttons[(i + 1) % count]
    btn.focus_neighbor_left = btn.get_path_to(prev_btn)
    btn.focus_neighbor_right = btn.get_path_to(next_btn)
    btn.focus_neighbor_top = btn.get_path_to(btn)


func _set_top_bar_focusable(enabled: bool) -> void:
  _top_bar_focus_active = enabled
  var mode := Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
  for btn in _top_bar_buttons:
    if is_instance_valid(btn):
      btn.focus_mode = mode


func _is_top_bar_focused() -> bool:
  var vp := get_viewport()
  if vp == null:
    return false
  var owner := vp.gui_get_focus_owner()
  return owner != null and _top_bar_buttons.has(owner)


func _can_focus_main_content() -> bool:
  if _view == BrowserView.CHALLENGES:
    return is_instance_valid(_last_focused_challenge_btn) or not _challenge_row_buttons.is_empty()
  return _games_grid != null and _games_grid.get_child_count() > 0


func _enter_top_bar_focus(play_sfx: bool = true) -> void:
  if _top_bar_buttons.is_empty():
    return
  _set_top_bar_focusable(true)
  if play_sfx:
    AppState.play_ui_sfx("move")
  _focus_silently(_top_bar_buttons[0])


func _exit_top_bar_focus(play_sfx: bool = false) -> void:
  if not _can_focus_main_content():
    return
  _set_top_bar_focusable(false)
  if play_sfx:
    AppState.play_ui_sfx("move")
  _restore_main_view_focus()


func _restore_main_view_focus() -> void:
  _set_top_bar_focusable(false)
  if _view == BrowserView.CHALLENGES:
    if is_instance_valid(_last_focused_challenge_btn):
      _focus_silently(_last_focused_challenge_btn)
    elif not _challenge_row_buttons.is_empty() and is_instance_valid(_challenge_row_buttons[0]):
      _focus_silently(_challenge_row_buttons[0])
  elif _view == BrowserView.GAMES and _games_grid.get_child_count() > 0:
    var target_card: Control = _games_grid.get_child(0) as Control
    for child in _games_grid.get_children():
      if child is Button and child.has_meta("game_key") and str(child.get_meta("game_key")) == _last_focused_game_key:
        target_card = child
        break
    if target_card != null:
      _focus_silently(target_card)
  elif not _is_any_modal_open():
    _enter_top_bar_focus(false)


func _open_collections_modal() -> void:
  AppState.play_ui_sfx("confirm")
  _set_collections_status("")
  _rebuild_collections_list()
  _collections_backdrop.visible = true
  _sync_modal_focus_traps()
  _collections_done_btn.grab_focus()


func _rebuild_collections_list() -> void:
  if _collections_list == null:
    return
  for child in _collections_list.get_children():
    _collections_list.remove_child(child)
    child.queue_free()

  var collections := AppState.storage.get_all_collections()
  var active_dir := AppState.storage.get_challenge_directory()

  for idx in range(collections.size()):
    var col := collections[idx]
    var is_active := (col.path == active_dir)

    var card := PanelContainer.new()
    card.name = "CollectionCard_%d" % idx
    card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var card_style := StyleBoxFlat.new()
    card_style.bg_color = Color("#1d283b") if is_active else Color("#161a26")
    card_style.border_color = Color("#5ce1e6") if is_active else Color("#2e354c")
    card_style.set_border_width_all(2 if is_active else 1)
    card_style.set_corner_radius_all(8)
    card_style.set_content_margin_all(10)
    card.add_theme_stylebox_override("panel", card_style)
    _collections_list.add_child(card)

    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    card.add_child(row)

    # Optional root icon.png (or crisp monogram fallback)
    var icon_panel := PanelContainer.new()
    icon_panel.custom_minimum_size = Vector2(52, 52)
    icon_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    var icon_style := StyleBoxFlat.new()
    icon_style.bg_color = Color("#0e1018")
    icon_style.border_color = Color("#313a54")
    icon_style.set_border_width_all(1)
    icon_style.set_corner_radius_all(6)
    icon_style.set_content_margin_all(4)
    icon_panel.add_theme_stylebox_override("panel", icon_style)
    row.add_child(icon_panel)

    if col.icon_texture != null:
      var icon_rect := TextureRect.new()
      icon_rect.name = "CollectionIcon"
      icon_rect.custom_minimum_size = Vector2(44, 44)
      icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
      icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
      icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
      icon_rect.texture = col.icon_texture
      icon_panel.add_child(icon_rect)
    else:
      var fallback_lbl := Label.new()
      fallback_lbl.text = col.name.left(1).to_upper() if not col.name.is_empty() else "C"
      fallback_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
      fallback_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
      fallback_lbl.add_theme_font_size_override("font_size", 22)
      fallback_lbl.modulate = Color(0.55, 0.65, 0.82)
      icon_panel.add_child(fallback_lbl)

    # Text details: name, version, author, path
    var info_col := VBoxContainer.new()
    info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    info_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    info_col.add_theme_constant_override("separation", 2)
    row.add_child(info_col)

    var title_row := HBoxContainer.new()
    title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    title_row.add_theme_constant_override("separation", 8)
    info_col.add_child(title_row)

    var name_lbl := Label.new()
    name_lbl.name = "CollectionName"
    name_lbl.text = col.name
    name_lbl.clip_text = true
    name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    name_lbl.add_theme_font_size_override("font_size", 16)
    name_lbl.add_theme_color_override("font_color", Color("#f2f5ff"))
    title_row.add_child(name_lbl)

    if not col.version.is_empty():
      var ver_lbl := Label.new()
      ver_lbl.name = "CollectionVersion"
      ver_lbl.text = "v%s" % col.version if not col.version.to_lower().begins_with("v") else col.version
      ver_lbl.add_theme_font_size_override("font_size", 12)
      ver_lbl.add_theme_color_override("font_color", Color("#72efdd"))
      title_row.add_child(ver_lbl)

    if is_active:
      var active_lbl := Label.new()
      active_lbl.name = "CollectionActiveBadge"
      active_lbl.text = "ACTIVE"
      active_lbl.add_theme_font_size_override("font_size", 11)
      active_lbl.add_theme_color_override("font_color", Color("#4ce07a"))
      title_row.add_child(active_lbl)

    var meta_parts: PackedStringArray = []
    if not col.author.is_empty():
      meta_parts.append("by %s" % col.author)
    if col.is_default:
      meta_parts.append("Default")
    elif col.is_git_repo:
      meta_parts.append("Git Repo")
    if not col.exists:
      meta_parts.append("Folder not found")
    if not meta_parts.is_empty():
      var meta_lbl := Label.new()
      meta_lbl.name = "CollectionMeta"
      meta_lbl.text = " · ".join(meta_parts)
      meta_lbl.clip_text = true
      meta_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
      meta_lbl.add_theme_font_size_override("font_size", 12)
      meta_lbl.modulate = Color(1.0, 0.72, 0.45) if not col.exists else Color(0.75, 0.82, 0.94)
      info_col.add_child(meta_lbl)

    var path_lbl := Label.new()
    path_lbl.name = "CollectionPath"
    path_lbl.text = col.path
    path_lbl.clip_text = true
    path_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    path_lbl.add_theme_font_size_override("font_size", 11)
    path_lbl.modulate = Color(0.56, 0.62, 0.74)
    info_col.add_child(path_lbl)

    # Action buttons
    var btns := HBoxContainer.new()
    btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    btns.add_theme_constant_override("separation", 6)
    row.add_child(btns)

    var col_path := col.path
    var col_name := col.name
    if col.is_git_repo:
      var upd_btn := Button.new()
      upd_btn.name = "UpdateCollectionBtn_%d" % idx
      upd_btn.text = "Update"
      upd_btn.disabled = _git_busy
      upd_btn.custom_minimum_size = Vector2(72, 30)
      upd_btn.pressed.connect(func() -> void: _on_update_collection_pressed(col_path, col_name))
      btns.add_child(upd_btn)

    var select_btn := Button.new()
    select_btn.name = "SelectCollectionBtn_%d" % idx
    select_btn.text = "Active" if is_active else "Select"
    select_btn.disabled = is_active or _git_busy
    select_btn.custom_minimum_size = Vector2(72, 30)
    select_btn.pressed.connect(func() -> void: _select_collection(col_path))
    btns.add_child(select_btn)

    if not col.is_default:
      var rm_btn := Button.new()
      rm_btn.name = "RemoveCollectionBtn_%d" % idx
      rm_btn.text = "Remove"
      rm_btn.disabled = _git_busy
      rm_btn.custom_minimum_size = Vector2(72, 30)
      rm_btn.pressed.connect(func() -> void: _remove_collection(col_path))
      btns.add_child(rm_btn)


func _set_collections_status(text: String, color: Color = Color(0.75, 0.85, 0.98)) -> void:
  if _collections_status_label == null:
    return
  if text.is_empty():
    _collections_status_label.visible = false
    _collections_status_label.text = ""
  else:
    _collections_status_label.visible = true
    _collections_status_label.text = text
    _collections_status_label.modulate = color


func _set_git_busy(busy: bool) -> void:
  _git_busy = busy
  if _collection_git_url_edit != null:
    _collection_git_url_edit.editable = not busy
  if _collection_git_clone_btn != null:
    _collection_git_clone_btn.disabled = busy
  if _collections_done_btn != null:
    _collections_done_btn.disabled = busy
  _rebuild_collections_list()


func _on_clone_collection_pressed() -> void:
  if _git_busy or _collection_git_url_edit == null:
    return
  var raw_url := _collection_git_url_edit.text.strip_edges()
  var norm := ChallengeCollection.normalize_git_url(raw_url)
  if not bool(norm.get("ok", false)):
    _set_collections_status(str(norm.get("error", "Invalid Git URL.")), Color(1.0, 0.58, 0.58))
    return

  var challenges_root := AppState.storage.get_cloned_collections_root()
  _set_git_busy(true)
  _set_collections_status("Cloning %s..." % str(norm["clone_url"]), Color(0.68, 0.86, 1.0))

  _git_thread = Thread.new()
  var err := _git_thread.start(_git_clone_worker.bind(raw_url, challenges_root))
  if err != OK:
    _git_thread = null
    var fallback := ChallengeCollection.git_clone_collection(raw_url, challenges_root)
    _on_git_clone_finished(fallback)


func _git_clone_worker(raw_url: String, challenges_root: String) -> void:
  var res := ChallengeCollection.git_clone_collection(raw_url, challenges_root)
  call_deferred("_on_git_clone_finished", res)


func _on_git_clone_finished(res: Dictionary) -> void:
  if _git_thread != null and _git_thread.is_started():
    _git_thread.wait_to_finish()
  _git_thread = null
  _git_busy = false
  if _collection_git_url_edit != null:
    _collection_git_url_edit.editable = true
  if _collection_git_clone_btn != null:
    _collection_git_clone_btn.disabled = false
  if _collections_done_btn != null:
    _collections_done_btn.disabled = false

  if not bool(res.get("ok", false)):
    _set_collections_status("Clone failed: %s" % str(res.get("error", "Unknown error")), Color(1.0, 0.55, 0.55))
    _rebuild_collections_list()
    return

  var dest_path := str(res.get("path", ""))
  if _collection_git_url_edit != null:
    _collection_git_url_edit.text = ""
  AppState.storage.set_active_collection_directory(dest_path)
  AppState.last_browser_game_key = ""
  AppState.last_browser_challenge_id = ""
  _last_focused_game_key = ""
  if _view == BrowserView.CHALLENGES:
    _show_games_view(false)
  _refresh_challenges_only()
  _rebuild_collections_list()

  var loaded := ChallengeCollection.load_from_directory(dest_path, AppState.storage.get_default_collection_directory())
  if bool(res.get("already_cloned", false)):
    _set_collections_status("Updated existing collection '%s'!" % loaded.name, Color(0.45, 0.92, 0.65))
  else:
    _set_collections_status("Cloned '%s' to %s" % [loaded.name, dest_path], Color(0.45, 0.92, 0.65))


func _on_update_collection_pressed(dir_path: String, display_name: String) -> void:
  if _git_busy:
    return
  _set_git_busy(true)
  _set_collections_status("Updating '%s' (git pull)..." % display_name, Color(0.68, 0.86, 1.0))

  _git_thread = Thread.new()
  var err := _git_thread.start(_git_pull_worker.bind(dir_path, display_name))
  if err != OK:
    _git_thread = null
    var fallback := ChallengeCollection.git_pull_collection(dir_path)
    _on_git_pull_finished(fallback, display_name)


func _git_pull_worker(dir_path: String, display_name: String) -> void:
  var res := ChallengeCollection.git_pull_collection(dir_path)
  call_deferred("_on_git_pull_finished", res, display_name)


func _on_git_pull_finished(res: Dictionary, display_name: String) -> void:
  if _git_thread != null and _git_thread.is_started():
    _git_thread.wait_to_finish()
  _git_thread = null
  _git_busy = false
  if _collection_git_url_edit != null:
    _collection_git_url_edit.editable = true
  if _collection_git_clone_btn != null:
    _collection_git_clone_btn.disabled = false
  if _collections_done_btn != null:
    _collections_done_btn.disabled = false

  if not bool(res.get("ok", false)):
    _set_collections_status("Update failed for '%s': %s" % [display_name, str(res.get("error", "Unknown error"))], Color(1.0, 0.55, 0.55))
    _rebuild_collections_list()
    return

  var out_line := str(res.get("output", "")).strip_edges()
  var first_line := out_line.split("\n")[0] if not out_line.is_empty() else "Up to date."
  _set_collections_status("Updated '%s': %s" % [display_name, first_line], Color(0.45, 0.92, 0.65))
  if AppState.storage.get_challenge_directory() == str(res.get("path", "")):
    _refresh_challenges_only()
  _rebuild_collections_list()


func _select_collection(dir_path: String) -> void:
  AppState.play_ui_sfx("confirm")
  AppState.storage.set_active_collection_directory(dir_path)
  AppState.last_browser_game_key = ""
  AppState.last_browser_challenge_id = ""
  _last_focused_game_key = ""
  _collections_backdrop.visible = false
  _sync_modal_focus_traps()
  if _view == BrowserView.CHALLENGES:
    _show_games_view(false)
  _refresh_challenges_only()
  _restore_main_view_focus()


func _remove_collection(dir_path: String) -> void:
  var prev_active := AppState.storage.get_challenge_directory()
  if not AppState.storage.remove_collection_directory(dir_path):
    return
  var new_active := AppState.storage.get_challenge_directory()
  if prev_active != new_active:
    AppState.last_browser_game_key = ""
    AppState.last_browser_challenge_id = ""
    _last_focused_game_key = ""
    if _view == BrowserView.CHALLENGES:
      _show_games_view(false)
    _refresh_challenges_only()
  _rebuild_collections_list()


func _on_add_collection_folder_pressed() -> void:
  var home := OS.get_environment("HOME")
  if not home.is_empty():
    _collection_dir_dialog.current_dir = home
  _collection_dir_dialog.popup_centered_ratio(0.7)


func _on_collection_dir_selected(dir_path: String) -> void:
  AppState.storage.set_active_collection_directory(dir_path)
  AppState.last_browser_game_key = ""
  AppState.last_browser_challenge_id = ""
  _last_focused_game_key = ""
  if _view == BrowserView.CHALLENGES:
    _show_games_view(false)
  _refresh_challenges_only()
  _rebuild_collections_list()


func _close_collections_modal() -> void:
  if _git_busy:
    return
  AppState.play_ui_sfx("back")
  _collections_backdrop.visible = false
  _sync_modal_focus_traps()
  _restore_main_view_focus()


func _on_play_selected_challenge() -> void:
  if _selected_playlist != null and bool(_selected_playlist_entry.get("ready", false)):
    var pl_challenges: Array[ChallengeData] = _selected_playlist_entry["challenges"]
    var pl_roms: Array[String] = _selected_playlist_entry["roms"]
    if pl_challenges.is_empty() or pl_roms.size() != pl_challenges.size():
      return
    AppState.play_ui_sfx("confirm")
    AppState.last_browser_game_key = PLAYLISTS_GROUP_KEY
    AppState.last_browser_challenge_id = _selected_playlist.id
    AppState.select_playlist_for_play(_selected_playlist, pl_challenges, pl_roms)
    get_tree().change_scene_to_file("res://scenes/emulator_player.tscn")
    return
  if _selected_challenge == null or _selected_rom_path.is_empty():
    return
  AppState.play_ui_sfx("confirm")
  AppState.last_browser_game_key = _active_game_key
  AppState.last_browser_challenge_id = _selected_challenge.id
  AppState.select_challenge_for_play(_selected_challenge, _selected_rom_path)
  get_tree().change_scene_to_file("res://scenes/emulator_player.tscn")


func _open_rom_dirs_modal(is_first_run: bool) -> void:
  _rom_dirs_dirty = false
  if not is_first_run:
    AppState.play_ui_sfx("confirm")
  if is_first_run:
    _rom_dirs_hint.text = AppState.t("browser.rom_dirs_first_run")
  else:
    _rom_dirs_hint.text = AppState.t("browser.rom_dirs_hint")
  _rebuild_rom_dirs_list()
  _rom_dirs_backdrop.visible = true
  _sync_modal_focus_traps()
  _rom_dirs_done_btn.grab_focus()


func _rebuild_rom_dirs_list() -> void:
  for child in _rom_dirs_list.get_children():
    child.queue_free()

  var dirs := AppState.storage.get_rom_directories()
  if dirs.is_empty():
    var empty := Label.new()
    empty.text = AppState.t("browser.no_rom_dirs")
    empty.modulate = Color(0.85, 0.72, 0.5)
    _rom_dirs_list.add_child(empty)
    return

  for dir_path in dirs:
    var row := HBoxContainer.new()
    var lbl := Label.new()
    lbl.text = dir_path
    lbl.clip_text = true
    lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    row.add_child(lbl)

    var rm := Button.new()
    rm.text = "Remove"
    rm.pressed.connect(func() -> void:
      AppState.storage.remove_rom_directory(dir_path)
      _rom_dirs_dirty = true
      _rebuild_rom_dirs_list()
    )
    row.add_child(rm)
    _rom_dirs_list.add_child(row)


func _on_add_rom_folder_pressed() -> void:
  var home := OS.get_environment("HOME")
  if not home.is_empty():
    var roms_dir := home.path_join("roms")
    if DirAccess.dir_exists_absolute(roms_dir):
      _rom_dir_dialog.current_dir = roms_dir
    else:
      _rom_dir_dialog.current_dir = home
  _rom_dir_dialog.popup_centered_ratio(0.7)


func _on_rom_dir_selected(dir_path: String) -> void:
  AppState.storage.add_rom_directory(dir_path)
  _rom_dirs_dirty = true
  _rebuild_rom_dirs_list()


func _close_rom_dirs_modal() -> void:
  AppState.play_ui_sfx("back")
  _rom_dirs_backdrop.visible = false
  _sync_modal_focus_traps()
  if _rom_dirs_dirty:
    _rom_dirs_dirty = false
    _refresh_all()
  _restore_main_view_focus()


func _on_top_back_pressed() -> void:
  if _view == BrowserView.CHALLENGES:
    _show_games_view()
  else:
    _on_back_to_menu()


func _on_open_challenge_dir() -> void:
  AppState.storage.open_challenge_directory()


func _on_open_library() -> void:
  AppState.play_ui_sfx("confirm")
  AppState.library_return_scene = "res://scenes/challenge_browser.tscn"
  AppState.library_initial_tab = 2
  get_tree().change_scene_to_file("res://scenes/library_manager.tscn")


func _on_back_to_menu() -> void:
  AppState.play_ui_sfx("back")
  AppState.last_browser_game_key = ""
  AppState.last_browser_challenge_id = ""
  get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
