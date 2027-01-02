extends Control


class TriStateTagButton extends Button:
  # 0 = ignored, 1 = include, -1 = exclude (crossed out)
  var filter_state: int = 0 :
    set(value):
      if filter_state == value:
        return
      filter_state = value
      queue_redraw()

  func _draw() -> void:
    if filter_state != -1:
      return
    var font := get_theme_font("font")
    if font == null:
      return
    var fsize := get_theme_font_size("font_size")
    var tsize := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, fsize)
    var y := size.y * 0.5 + 0.5
    var half_w := minf(tsize.x * 0.5 + 3.0, size.x * 0.5 - 4.0)
    var cx := size.x * 0.5
    draw_line(
      Vector2(cx - half_w, y),
      Vector2(cx + half_w, y),
      Color("#ff7b8d"),
      2.0,
      true
    )


const ROMS_PER_PAGE := 25
const SEARCH_DEBOUNCE_SEC := 0.12
const MAX_DYNAMIC_PAREN_TAGS := 24
const MAX_DYNAMIC_BRACKET_TAGS := 20
const LETTER_BUCKETS := [
  "#", "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M",
  "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z",
]

var _downloader: CoreDownloader
var _tabs: TabContainer
var _status_label: Label

# ROMs tab controls
var _rom_dirs_box: VBoxContainer
var _dir_filter_box: HFlowContainer
var _letter_filter_box: HFlowContainer
var _paren_tag_row: HBoxContainer
var _paren_filter_box: HFlowContainer
var _bracket_tag_row: HBoxContainer
var _bracket_filter_box: HFlowContainer
var _clear_tags_btn: Button
var _rom_search_edit: LineEdit
var _search_debounce_timer: Timer
var _rom_count_label: Label
var _rom_scroll: ScrollContainer
var _rom_list_box: VBoxContainer
var _rom_pager_row: HBoxContainer
var _rom_page_first_btn: Button
var _rom_page_prev_btn: Button
var _rom_page_label: Label
var _rom_page_next_btn: Button
var _rom_page_last_btn: Button
var _rom_dir_dialog: FileDialog
var _total_rom_count: int = 0
var _selected_dir_filter: String = ""
var _selected_letter_filter: String = ""
var _tag_filter_states: Dictionary = {}
var _tag_filter_buttons: Dictionary = {}
var _tag_filter_counts: Dictionary = {}
var _rom_page: int = 0
var _rom_total_pages: int = 1
var _available_dir_names: Array[String] = []
var _dir_counts: Dictionary = {}
var _dir_letter_counts: Dictionary = {}
var _total_letter_counts: Dictionary = {}
var _dir_buttons: Dictionary = {}
var _letter_buttons: Dictionary = {}
var _rom_card_pool: Array[Dictionary] = []
var _rom_empty_label: Label = null
var _current_matching_roms: Array[Dictionary] = []
var _core_installed_cache: Dictionary = {}

# Shared reusable StyleBoxes (avoids hundreds of allocations per page/filter render)
var _chip_normal_style: StyleBoxFlat
var _chip_hover_style: StyleBoxFlat
var _chip_disabled_style: StyleBoxFlat
var _chip_sel_normal_style: StyleBoxFlat
var _chip_sel_hover_style: StyleBoxFlat
var _chip_excl_normal_style: StyleBoxFlat
var _chip_excl_hover_style: StyleBoxFlat
var _rom_card_style: StyleBoxFlat
var _badge_styles: Dictionary = {}

# Cores tab controls
var _download_panel: PanelContainer
var _download_label: Label
var _download_bar: ProgressBar
var _download_cancel_btn: Button
var _core_list_box: VBoxContainer


func _ready() -> void:
  set_anchors_preset(Control.PRESET_FULL_RECT)

  _downloader = CoreDownloader.new()
  _downloader.name = "CoreDownloader"
  _downloader.download_started.connect(_on_download_started)
  _downloader.download_progress.connect(_on_download_progress)
  _downloader.download_finished.connect(_on_download_finished)
  add_child(_downloader)

  _init_shared_styles()
  _load_persisted_tag_filters()
  _build_ui()
  AppState.fade_in_menu_bgm()
  AppState.rom_scan_started.connect(_on_rom_scan_started)
  AppState.rom_scan_progress.connect(_on_rom_scan_progress)
  AppState.rom_scan_finished.connect(_on_rom_scan_finished)

  _refresh_roms_tab()
  _refresh_cores_tab()
  if AppState.storage.has_rom_directories():
    AppState.ensure_roms_scanned_async()
    if AppState.is_rom_scan_in_progress():
      _on_rom_scan_started()
  _tabs.current_tab = clampi(AppState.library_initial_tab, 0, _tabs.get_tab_count() - 1)


func _exit_tree() -> void:
  if AppState.rom_scan_started.is_connected(_on_rom_scan_started):
    AppState.rom_scan_started.disconnect(_on_rom_scan_started)
  if AppState.rom_scan_progress.is_connected(_on_rom_scan_progress):
    AppState.rom_scan_progress.disconnect(_on_rom_scan_progress)
  if AppState.rom_scan_finished.is_connected(_on_rom_scan_finished):
    AppState.rom_scan_finished.disconnect(_on_rom_scan_finished)


func _unhandled_input(event: InputEvent) -> void:
  if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_b"):
    if _rom_search_edit != null and _rom_search_edit.has_focus():
      _rom_search_edit.release_focus()
      get_viewport().set_input_as_handled()
      return
    get_viewport().set_input_as_handled()
    _on_back_pressed()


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

  var back_btn := Button.new()
  back_btn.name = "BackButton"
  back_btn.text = AppState.t("common.back_arrow")
  back_btn.pressed.connect(_on_back_pressed)
  top_bar.add_child(back_btn)

  var title := Label.new()
  title.text = AppState.t("library.title")
  title.add_theme_font_size_override("font_size", 22)
  top_bar.add_child(title)

  _status_label = Label.new()
  _status_label.name = "StatusLabel"
  _status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
  _status_label.modulate = Color(0.75, 0.82, 0.92)
  top_bar.add_child(_status_label)

  # Tab container
  _tabs = TabContainer.new()
  _tabs.name = "LibraryTabs"
  _tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  root_vbox.add_child(_tabs)

  _build_roms_tab()
  _build_rom_config_tab()
  _build_cores_tab()

  var footer_hint := ButtonIcon.build_prompt_row(
    ["@b", AppState.t("common.back")],
    17.0,
    12,
    Color(0.58, 0.64, 0.76),
    BoxContainer.ALIGNMENT_CENTER
  )
  footer_hint.name = "LibraryFooterHint"
  root_vbox.add_child(footer_hint)

  # Directory picker
  _rom_dir_dialog = FileDialog.new()
  _rom_dir_dialog.name = "RomDirDialog"
  _rom_dir_dialog.title = "Add ROM Directory"
  _rom_dir_dialog.access = FileDialog.ACCESS_FILESYSTEM
  _rom_dir_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
  _rom_dir_dialog.dir_selected.connect(_on_rom_dir_selected)
  add_child(_rom_dir_dialog)


func _build_roms_tab() -> void:
  var tab_margin := MarginContainer.new()
  tab_margin.name = "ROMs"
  tab_margin.add_theme_constant_override("margin_left", 14)
  tab_margin.add_theme_constant_override("margin_right", 14)
  tab_margin.add_theme_constant_override("margin_top", 12)
  tab_margin.add_theme_constant_override("margin_bottom", 12)
  _tabs.add_child(tab_margin)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 10)
  tab_margin.add_child(vbox)

  # Directory + First-Letter button filters (both must be chosen before listing ROMs)
  var quick_filters_panel := _make_card_panel("#161924", "#2a3044")
  vbox.add_child(quick_filters_panel)

  var quick_filters_vbox := VBoxContainer.new()
  quick_filters_vbox.add_theme_constant_override("separation", 8)
  quick_filters_panel.add_child(quick_filters_vbox)

  var dir_row := HBoxContainer.new()
  dir_row.add_theme_constant_override("separation", 8)
  quick_filters_vbox.add_child(dir_row)

  var dir_lbl := Label.new()
  dir_lbl.text = AppState.t("library.folder_label")
  dir_lbl.custom_minimum_size = Vector2(70, 0)
  dir_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  dir_lbl.add_theme_font_size_override("font_size", 12)
  dir_lbl.modulate = Color(0.72, 0.78, 0.90)
  dir_row.add_child(dir_lbl)

  _dir_filter_box = HFlowContainer.new()
  _dir_filter_box.name = "DirFilterBox"
  _dir_filter_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _dir_filter_box.add_theme_constant_override("h_separation", 6)
  _dir_filter_box.add_theme_constant_override("v_separation", 6)
  dir_row.add_child(_dir_filter_box)

  var letter_row := HBoxContainer.new()
  letter_row.add_theme_constant_override("separation", 8)
  quick_filters_vbox.add_child(letter_row)

  var letter_lbl := Label.new()
  letter_lbl.text = AppState.t("library.letter_label")
  letter_lbl.custom_minimum_size = Vector2(70, 0)
  letter_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  letter_lbl.add_theme_font_size_override("font_size", 12)
  letter_lbl.modulate = Color(0.72, 0.78, 0.90)
  letter_row.add_child(letter_lbl)

  _letter_filter_box = HFlowContainer.new()
  _letter_filter_box.name = "LetterFilterBox"
  _letter_filter_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _letter_filter_box.add_theme_constant_override("h_separation", 4)
  _letter_filter_box.add_theme_constant_override("v_separation", 4)
  letter_row.add_child(_letter_filter_box)

  # Create the 27 (# + A-Z) letter buttons once and reuse them in place
  for raw_letter in LETTER_BUCKETS:
    var letter := str(raw_letter)
    var lbtn := Button.new()
    lbtn.name = "LetterFilterBtn_" + ("NUM" if letter == "#" else letter)
    lbtn.text = letter
    lbtn.custom_minimum_size = Vector2(28, 26)
    lbtn.add_theme_font_size_override("font_size", 12)
    var captured_letter := letter
    lbtn.pressed.connect(func() -> void: _on_letter_filter_clicked(captured_letter))
    _letter_filter_box.add_child(lbtn)
    _letter_buttons[letter] = lbtn

  # Dynamic (...) tag tri-state filters scanned from library
  _paren_tag_row = HBoxContainer.new()
  _paren_tag_row.add_theme_constant_override("separation", 8)
  quick_filters_vbox.add_child(_paren_tag_row)

  var paren_lbl := Label.new()
  paren_lbl.text = AppState.t("library.round_label")
  paren_lbl.custom_minimum_size = Vector2(70, 0)
  paren_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  paren_lbl.add_theme_font_size_override("font_size", 12)
  paren_lbl.modulate = Color(0.72, 0.78, 0.90)
  _paren_tag_row.add_child(paren_lbl)

  _paren_filter_box = HFlowContainer.new()
  _paren_filter_box.name = "ParenFilterBox"
  _paren_filter_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _paren_filter_box.add_theme_constant_override("h_separation", 4)
  _paren_filter_box.add_theme_constant_override("v_separation", 4)
  _paren_tag_row.add_child(_paren_filter_box)

  _clear_tags_btn = Button.new()
  _clear_tags_btn.name = "ClearTagFiltersBtn"
  _clear_tags_btn.text = AppState.t("library.clear_tags")
  _clear_tags_btn.custom_minimum_size = Vector2(0, 26)
  _clear_tags_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  _clear_tags_btn.add_theme_font_size_override("font_size", 11)
  _clear_tags_btn.tooltip_text = AppState.t("library.clear_tags_tooltip")
  _clear_tags_btn.pressed.connect(_on_clear_tag_filters_pressed)
  _paren_tag_row.add_child(_clear_tags_btn)

  # Dynamic [...] tag tri-state filters scanned from library
  _bracket_tag_row = HBoxContainer.new()
  _bracket_tag_row.add_theme_constant_override("separation", 8)
  quick_filters_vbox.add_child(_bracket_tag_row)

  var bracket_lbl := Label.new()
  bracket_lbl.text = AppState.t("library.square_label")
  bracket_lbl.custom_minimum_size = Vector2(70, 0)
  bracket_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  bracket_lbl.add_theme_font_size_override("font_size", 12)
  bracket_lbl.modulate = Color(0.72, 0.78, 0.90)
  _bracket_tag_row.add_child(bracket_lbl)

  _bracket_filter_box = HFlowContainer.new()
  _bracket_filter_box.name = "BracketFilterBox"
  _bracket_filter_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _bracket_filter_box.add_theme_constant_override("h_separation", 4)
  _bracket_filter_box.add_theme_constant_override("v_separation", 4)
  _bracket_tag_row.add_child(_bracket_filter_box)

  # Debounce timer for keyword search so rapid typing doesn't rebuild cards every keystroke
  _search_debounce_timer = Timer.new()
  _search_debounce_timer.one_shot = true
  _search_debounce_timer.wait_time = SEARCH_DEBOUNCE_SEC
  _search_debounce_timer.timeout.connect(_on_search_debounce_timeout)
  add_child(_search_debounce_timer)

  # Keyword filter bar
  var filter_row := HBoxContainer.new()
  filter_row.add_theme_constant_override("separation", 10)
  vbox.add_child(filter_row)

  _rom_search_edit = LineEdit.new()
  _rom_search_edit.name = "RomSearchEdit"
  _rom_search_edit.placeholder_text = AppState.t("library.search_placeholder")
  _rom_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _rom_search_edit.clear_button_enabled = true
  _rom_search_edit.text_changed.connect(func(_new_text: String) -> void:
    if _search_debounce_timer != null:
      _search_debounce_timer.start()
  )
  _rom_search_edit.text_submitted.connect(func(_t: String) -> void:
    if _search_debounce_timer != null:
      _search_debounce_timer.stop()
    _rom_page = 0
    _refilter_and_render_roms()
  )
  filter_row.add_child(_rom_search_edit)

  _rom_count_label = Label.new()
  _rom_count_label.name = "RomCountLabel"
  _rom_count_label.modulate = Color(0.75, 0.8, 0.88)
  filter_row.add_child(_rom_count_label)

  # Scrollable ROM list
  _rom_scroll = ScrollContainer.new()
  _rom_scroll.name = "RomListScroll"
  _rom_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  _rom_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  vbox.add_child(_rom_scroll)

  _rom_list_box = VBoxContainer.new()
  _rom_list_box.name = "RomListBox"
  _rom_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _rom_list_box.add_theme_constant_override("separation", 8)
  _rom_scroll.add_child(_rom_list_box)

  _rom_empty_label = Label.new()
  _rom_empty_label.name = "FilterPromptLabel"
  _rom_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _rom_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  _rom_empty_label.modulate = Color(0.68, 0.74, 0.84)
  _rom_empty_label.visible = false
  _rom_list_box.add_child(_rom_empty_label)

  _init_rom_card_pool()

  # Pinned pagination controls bar
  _rom_pager_row = HBoxContainer.new()
  _rom_pager_row.name = "RomPagerRow"
  _rom_pager_row.alignment = BoxContainer.ALIGNMENT_CENTER
  _rom_pager_row.add_theme_constant_override("separation", 8)
  _rom_pager_row.visible = false
  vbox.add_child(_rom_pager_row)

  _rom_page_first_btn = Button.new()
  _rom_page_first_btn.name = "RomPageFirstBtn"
  _rom_page_first_btn.text = AppState.t("library.page_first")
  _rom_page_first_btn.pressed.connect(func() -> void: _set_rom_page(0))
  _rom_pager_row.add_child(_rom_page_first_btn)

  _rom_page_prev_btn = Button.new()
  _rom_page_prev_btn.name = "RomPagePrevBtn"
  _rom_page_prev_btn.text = AppState.t("library.page_prev")
  _rom_page_prev_btn.pressed.connect(func() -> void: _set_rom_page(_rom_page - 1))
  _rom_pager_row.add_child(_rom_page_prev_btn)

  _rom_page_label = Label.new()
  _rom_page_label.name = "RomPageLabel"
  _rom_page_label.custom_minimum_size = Vector2(120, 0)
  _rom_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _rom_page_label.add_theme_font_size_override("font_size", 13)
  _rom_page_label.modulate = Color(0.84, 0.88, 0.96)
  _rom_pager_row.add_child(_rom_page_label)

  _rom_page_next_btn = Button.new()
  _rom_page_next_btn.name = "RomPageNextBtn"
  _rom_page_next_btn.text = AppState.t("library.page_next")
  _rom_page_next_btn.pressed.connect(func() -> void: _set_rom_page(_rom_page + 1))
  _rom_pager_row.add_child(_rom_page_next_btn)

  _rom_page_last_btn = Button.new()
  _rom_page_last_btn.name = "RomPageLastBtn"
  _rom_page_last_btn.text = AppState.t("library.page_last")
  _rom_page_last_btn.pressed.connect(func() -> void: _set_rom_page(_rom_total_pages - 1))
  _rom_pager_row.add_child(_rom_page_last_btn)


func _build_rom_config_tab() -> void:
  var tab_margin := MarginContainer.new()
  tab_margin.name = "ROM Config"
  tab_margin.add_theme_constant_override("margin_left", 14)
  tab_margin.add_theme_constant_override("margin_right", 14)
  tab_margin.add_theme_constant_override("margin_top", 12)
  tab_margin.add_theme_constant_override("margin_bottom", 12)
  _tabs.add_child(tab_margin)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 10)
  tab_margin.add_child(vbox)

  var folders_header := HBoxContainer.new()
  folders_header.add_theme_constant_override("separation", 10)
  vbox.add_child(folders_header)

  var folders_title := Label.new()
  folders_title.text = AppState.t("library.rom_dirs_title")
  folders_title.add_theme_font_size_override("font_size", 16)
  folders_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  folders_header.add_child(folders_title)

  var add_dir_btn := Button.new()
  add_dir_btn.name = "AddRomFolderButton"
  add_dir_btn.text = AppState.t("library.add_folder")
  add_dir_btn.pressed.connect(_on_add_rom_folder_pressed)
  folders_header.add_child(add_dir_btn)

  var rescan_btn := Button.new()
  rescan_btn.name = "RescanRomsButton"
  rescan_btn.text = AppState.t("library.rescan_roms")
  rescan_btn.pressed.connect(_on_rescan_roms_pressed)
  folders_header.add_child(rescan_btn)

  var hint := Label.new()
  hint.text = AppState.t("library.rom_dirs_hint")
  hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  hint.add_theme_font_size_override("font_size", 12)
  hint.modulate = Color(0.70, 0.76, 0.86)
  vbox.add_child(hint)

  var dirs_panel := _make_card_panel("#181a24", "#2e3347")
  dirs_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
  vbox.add_child(dirs_panel)

  var dirs_scroll := ScrollContainer.new()
  dirs_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  dirs_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  dirs_panel.add_child(dirs_scroll)

  _rom_dirs_box = VBoxContainer.new()
  _rom_dirs_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _rom_dirs_box.add_theme_constant_override("separation", 6)
  dirs_scroll.add_child(_rom_dirs_box)


func _build_cores_tab() -> void:
  var tab_margin := MarginContainer.new()
  tab_margin.name = "Cores"
  tab_margin.add_theme_constant_override("margin_left", 14)
  tab_margin.add_theme_constant_override("margin_right", 14)
  tab_margin.add_theme_constant_override("margin_top", 12)
  tab_margin.add_theme_constant_override("margin_bottom", 12)
  _tabs.add_child(tab_margin)

  var vbox := VBoxContainer.new()
  vbox.add_theme_constant_override("separation", 10)
  tab_margin.add_child(vbox)

  # Header
  var header := HBoxContainer.new()
  header.add_theme_constant_override("separation", 10)
  vbox.add_child(header)

  var info_lbl := Label.new()
  info_lbl.text = AppState.t("library.cores_header", [
    CoreDownloader.get_platform_subpath(),
    CoreResolver.get_cores_dir(),
  ])
  info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  info_lbl.modulate = Color(0.75, 0.8, 0.9)
  header.add_child(info_lbl)

  var open_cores_btn := Button.new()
  open_cores_btn.name = "OpenCoresDirButton"
  open_cores_btn.text = AppState.t("library.open_cores_folder")
  open_cores_btn.pressed.connect(_on_open_cores_dir_pressed)
  header.add_child(open_cores_btn)

  # Active download banner
  _download_panel = _make_card_panel("#1c2438", "#5b7ee6")
  _download_panel.visible = false
  vbox.add_child(_download_panel)

  var dl_vbox := VBoxContainer.new()
  dl_vbox.add_theme_constant_override("separation", 6)
  _download_panel.add_child(dl_vbox)

  var dl_row := HBoxContainer.new()
  dl_vbox.add_child(dl_row)

  _download_label = Label.new()
  _download_label.name = "DownloadLabel"
  _download_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  dl_row.add_child(_download_label)

  _download_cancel_btn = Button.new()
  _download_cancel_btn.name = "DownloadCancelButton"
  _download_cancel_btn.text = AppState.t("common.cancel")
  _download_cancel_btn.pressed.connect(func() -> void: _downloader.cancel())
  dl_row.add_child(_download_cancel_btn)

  _download_bar = ProgressBar.new()
  _download_bar.name = "DownloadProgressBar"
  _download_bar.min_value = 0.0
  _download_bar.max_value = 100.0
  _download_bar.custom_minimum_size = Vector2(0, 14)
  dl_vbox.add_child(_download_bar)

  # Scrollable cores catalog
  var scroll := ScrollContainer.new()
  scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  vbox.add_child(scroll)

  _core_list_box = VBoxContainer.new()
  _core_list_box.name = "CoreListBox"
  _core_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  _core_list_box.add_theme_constant_override("separation", 8)
  scroll.add_child(_core_list_box)


func _refresh_roms_tab() -> void:
  for child in _rom_dirs_box.get_children():
    child.queue_free()

  var dirs := AppState.storage.get_rom_directories()
  if dirs.is_empty():
    var empty := Label.new()
    empty.text = AppState.t("library.no_rom_dirs_hint")
    empty.modulate = Color(0.95, 0.76, 0.45)
    _rom_dirs_box.add_child(empty)
  else:
    for dir_path in dirs:
      var row := HBoxContainer.new()
      row.add_theme_constant_override("separation", 8)
      var lbl := Label.new()
      lbl.text = dir_path
      lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
      row.add_child(lbl)

      var rm_btn := Button.new()
      rm_btn.text = AppState.t("common.remove")
      rm_btn.pressed.connect(func() -> void:
        AppState.storage.remove_rom_directory(dir_path)
        AppState.rescan_roms_async()
        _refresh_roms_tab()
      )
      row.add_child(rm_btn)
      _rom_dirs_box.add_child(row)

  var summary := AppState.rom_library.get_browse_summary()
  _available_dir_names = summary["dir_names"]
  _dir_counts = summary["dir_counts"]
  _dir_letter_counts = summary["dir_letter_counts"]
  _total_letter_counts = summary["total_letter_counts"]
  _total_rom_count = int(summary["total_roms"])
  if not _selected_dir_filter.is_empty() and not _available_dir_names.has(_selected_dir_filter):
    _selected_dir_filter = ""

  _tabs.set_tab_title(0, AppState.t("library.tab_roms", [_total_rom_count]))
  _tabs.set_tab_title(1, AppState.t("library.tab_rom_config", [dirs.size()]))
  _rebuild_dir_filter_buttons()
  _update_letter_filter_buttons()
  _rebuild_dynamic_tag_filters()
  _refilter_and_render_roms()


func _init_shared_styles() -> void:
  _chip_normal_style = StyleBoxFlat.new()
  _chip_normal_style.set_corner_radius_all(5)
  _chip_normal_style.content_margin_left = 8
  _chip_normal_style.content_margin_right = 8
  _chip_normal_style.content_margin_top = 3
  _chip_normal_style.content_margin_bottom = 3
  _chip_normal_style.bg_color = Color("#202536")
  _chip_normal_style.border_color = Color("#343c54")
  _chip_normal_style.set_border_width_all(1)

  _chip_hover_style = _chip_normal_style.duplicate()
  _chip_hover_style.bg_color = Color("#2a3147")
  _chip_hover_style.border_color = Color("#5ce1e6")

  _chip_disabled_style = _chip_normal_style.duplicate()
  _chip_disabled_style.bg_color = Color("#171a24")
  _chip_disabled_style.border_color = Color("#242938")

  _chip_sel_normal_style = _chip_normal_style.duplicate()
  _chip_sel_normal_style.bg_color = Color("#1e4666")
  _chip_sel_normal_style.border_color = Color("#5ce1e6")
  _chip_sel_normal_style.set_border_width_all(2)

  _chip_sel_hover_style = _chip_sel_normal_style.duplicate()
  _chip_sel_hover_style.bg_color = Color("#295c85")

  _chip_excl_normal_style = _chip_normal_style.duplicate()
  _chip_excl_normal_style.bg_color = Color("#4a1c24")
  _chip_excl_normal_style.border_color = Color("#e05a6d")
  _chip_excl_normal_style.set_border_width_all(2)

  _chip_excl_hover_style = _chip_excl_normal_style.duplicate()
  _chip_excl_hover_style.bg_color = Color("#612530")

  _rom_card_style = StyleBoxFlat.new()
  _rom_card_style.bg_color = Color("#1b1f2e")
  _rom_card_style.border_color = Color("#323952")
  _rom_card_style.set_border_width_all(1)
  _rom_card_style.set_corner_radius_all(6)
  _rom_card_style.set_content_margin_all(10)

  for pair in [["NES", "#b83b3b"], ["SNES", "#644bb8"], ["GB", "#368c54"], ["GBC", "#368c54"], ["GBA", "#368c54"], ["ROM", "#455270"]]:
    var bs := StyleBoxFlat.new()
    bs.bg_color = Color(str(pair[1]))
    bs.border_color = Color(str(pair[1]))
    bs.set_border_width_all(1)
    bs.set_corner_radius_all(6)
    bs.set_content_margin_all(10)
    _badge_styles[str(pair[0])] = bs


func _apply_filter_chip_style(btn: Button, selected: bool) -> void:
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
  btn.add_theme_stylebox_override("disabled", _chip_disabled_style)
  btn.add_theme_color_override("font_disabled_color", Color(0.42, 0.46, 0.56, 0.6))


func _load_persisted_tag_filters() -> void:
  _tag_filter_states.clear()
  var saved := AppState.storage.get_rom_tag_filters()
  for k in saved.keys():
    var tag := str(k)
    if (tag.begins_with("(") and tag.ends_with(")")) or (tag.begins_with("[") and tag.ends_with("]")):
      var v := int(saved[k])
      if v == 1 or v == -1:
        _tag_filter_states[tag] = v


static func _tag_inner_name(tag: String) -> String:
  if tag.length() >= 2 and ((tag.begins_with("(") and tag.ends_with(")")) or (tag.begins_with("[") and tag.ends_with("]"))):
    return tag.substr(1, tag.length() - 2)
  return tag


static func _tag_sort_bucket(inner: String) -> int:
  if inner.is_empty():
    return 0
  var c := inner.unicode_at(0)
  var is_letter := (c >= 65 and c <= 90) or (c >= 97 and c <= 122)
  var is_digit := (c >= 48 and c <= 57)
  if not is_letter and not is_digit:
    return 0
  if is_digit:
    return 1
  return 2


static func _compare_tag_names(a: String, b: String) -> bool:
  var ia := _tag_inner_name(a)
  var ib := _tag_inner_name(b)
  var ba := _tag_sort_bucket(ia)
  var bb := _tag_sort_bucket(ib)
  if ba != bb:
    return ba < bb
  var cmp := ia.naturalnocasecmp_to(ib)
  if cmp != 0:
    return cmp < 0
  return ia < ib


func _collect_sorted_tags(counts: Dictionary, prefix: String, max_count: int) -> Array[String]:
  var items: Array[Dictionary] = []
  for k in counts.keys():
    var tag := str(k)
    items.append({ "tag": tag, "count": int(counts[k]) })
  items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
    var ca := int(a["count"])
    var cb := int(b["count"])
    if ca != cb:
      return ca > cb
    return _compare_tag_names(str(a["tag"]), str(b["tag"]))
  )

  var selected: Array[String] = []
  var cap := mini(max_count, items.size())
  for i in range(cap):
    selected.append(str(items[i]["tag"]))

  # Always keep any persisted active filter of this group visible even if rare or absent in this folder
  for k in _tag_filter_states.keys():
    var tag := str(k)
    if tag.begins_with(prefix) and not selected.has(tag):
      selected.append(tag)

  selected.sort_custom(_compare_tag_names)
  return selected


func _rebuild_dynamic_tag_filters() -> void:
  if _paren_filter_box == null or _bracket_filter_box == null:
    return
  for child in _paren_filter_box.get_children():
    _paren_filter_box.remove_child(child)
    child.queue_free()
  for child in _bracket_filter_box.get_children():
    _bracket_filter_box.remove_child(child)
    child.queue_free()
  _tag_filter_buttons.clear()
  _tag_filter_counts.clear()

  var tag_counts := AppState.rom_library.get_tag_counts(_selected_dir_filter)
  var paren_counts: Dictionary = tag_counts["parens"]
  var bracket_counts: Dictionary = tag_counts["brackets"]

  var paren_tags := _collect_sorted_tags(paren_counts, "(", MAX_DYNAMIC_PAREN_TAGS)
  var bracket_tags := _collect_sorted_tags(bracket_counts, "[", MAX_DYNAMIC_BRACKET_TAGS)

  if paren_tags.is_empty():
    var none_p := Label.new()
    none_p.text = AppState.t("library.none_found")
    none_p.add_theme_font_size_override("font_size", 12)
    none_p.modulate = Color(0.54, 0.60, 0.70)
    _paren_filter_box.add_child(none_p)
  else:
    for tag in paren_tags:
      var cnt := int(paren_counts.get(tag, 0))
      _tag_filter_counts[tag] = cnt
      _add_tag_filter_button(_paren_filter_box, tag)

  if bracket_tags.is_empty():
    var none_b := Label.new()
    none_b.text = AppState.t("library.none_found")
    none_b.add_theme_font_size_override("font_size", 12)
    none_b.modulate = Color(0.54, 0.60, 0.70)
    _bracket_filter_box.add_child(none_b)
  else:
    for tag in bracket_tags:
      var cnt := int(bracket_counts.get(tag, 0))
      _tag_filter_counts[tag] = cnt
      _add_tag_filter_button(_bracket_filter_box, tag)

  _sync_all_tag_filter_buttons()


func _add_tag_filter_button(parent: Control, tag: String) -> void:
  var btn := TriStateTagButton.new()
  btn.name = "TagFilterBtn_" + tag.replace("(", "P_").replace(")", "").replace("[", "B_").replace("]", "").replace("!", "BANG").replace(" ", "_")
  btn.text = tag
  btn.custom_minimum_size = Vector2(30, 26)
  btn.add_theme_font_size_override("font_size", 12)
  var captured_tag := tag
  btn.pressed.connect(func() -> void: _on_tag_filter_clicked(captured_tag))
  parent.add_child(btn)
  _tag_filter_buttons[tag] = btn


func _apply_tag_chip_style(btn: TriStateTagButton, state: int, tag: String, count: int) -> void:
  btn.filter_state = state
  if state == 1:
    btn.add_theme_stylebox_override("normal", _chip_sel_normal_style)
    btn.add_theme_stylebox_override("hover", _chip_sel_hover_style)
    btn.add_theme_stylebox_override("focus", _chip_sel_hover_style)
    btn.add_theme_stylebox_override("pressed", _chip_sel_hover_style)
    btn.add_theme_color_override("font_color", Color("#ffffff"))
    btn.tooltip_text = AppState.t("library.tag_included_tooltip", [tag, count])
  elif state == -1:
    btn.add_theme_stylebox_override("normal", _chip_excl_normal_style)
    btn.add_theme_stylebox_override("hover", _chip_excl_hover_style)
    btn.add_theme_stylebox_override("focus", _chip_excl_hover_style)
    btn.add_theme_stylebox_override("pressed", _chip_excl_hover_style)
    btn.add_theme_color_override("font_color", Color("#ff9aa8"))
    btn.tooltip_text = AppState.t("library.tag_excluded_tooltip", [tag, count])
  else:
    btn.add_theme_stylebox_override("normal", _chip_normal_style)
    btn.add_theme_stylebox_override("hover", _chip_hover_style)
    btn.add_theme_stylebox_override("focus", _chip_hover_style)
    btn.add_theme_stylebox_override("pressed", _chip_hover_style)
    btn.add_theme_color_override("font_color", Color("#cbd5e8"))
    btn.tooltip_text = AppState.t("library.tag_ignored_tooltip", [tag, count])


func _sync_all_tag_filter_buttons() -> void:
  var any_active := not _tag_filter_states.is_empty()
  for tag in _tag_filter_buttons.keys():
    var btn: TriStateTagButton = _tag_filter_buttons[tag]
    if not is_instance_valid(btn):
      continue
    var state := int(_tag_filter_states.get(tag, 0))
    if state != 1 and state != -1:
      state = 0
    _apply_tag_chip_style(btn, state, str(tag), int(_tag_filter_counts.get(tag, 0)))
  if _clear_tags_btn != null:
    _clear_tags_btn.disabled = not any_active
    _clear_tags_btn.modulate = Color.WHITE if any_active else Color(0.65, 0.70, 0.80, 0.55)


func _on_tag_filter_clicked(tag: String) -> void:
  AppState.play_ui_sfx("move")
  var cur := int(_tag_filter_states.get(tag, 0))
  var next_state := 1 if cur == 0 else (-1 if cur == 1 else 0)
  if next_state == 0:
    _tag_filter_states.erase(tag)
  else:
    _tag_filter_states[tag] = next_state
  AppState.storage.set_rom_tag_filters(_tag_filter_states)
  _rom_page = 0
  _sync_all_tag_filter_buttons()
  _refilter_and_render_roms()


func _on_clear_tag_filters_pressed() -> void:
  if _tag_filter_states.is_empty():
    return
  AppState.play_ui_sfx("move")
  _tag_filter_states.clear()
  AppState.storage.set_rom_tag_filters(_tag_filter_states)
  _rom_page = 0
  _rebuild_dynamic_tag_filters()
  _refilter_and_render_roms()


static func _rom_matches_tag_filters(rom: Dictionary, include_tags: Array[String], exclude_tags: Array[String]) -> bool:
  var tag_set: Dictionary
  if rom.has("_tag_set"):
    tag_set = rom["_tag_set"]
  else:
    tag_set = RomLibrary.extract_filename_tags(str(rom.get("filename", "")))
    rom["_tag_set"] = tag_set

  for ex_tag in exclude_tags:
    if tag_set.has(ex_tag):
      return false
  for inc_tag in include_tags:
    if not tag_set.has(inc_tag):
      return false
  return true


func _rebuild_dir_filter_buttons() -> void:
  if _dir_filter_box == null:
    return
  for child in _dir_filter_box.get_children():
    _dir_filter_box.remove_child(child)
    child.queue_free()
  _dir_buttons.clear()

  if _available_dir_names.is_empty():
    var none_lbl := Label.new()
    none_lbl.text = AppState.t("library.no_folders_indexed")
    none_lbl.add_theme_font_size_override("font_size", 12)
    none_lbl.modulate = Color(0.58, 0.64, 0.74)
    _dir_filter_box.add_child(none_lbl)
    return

  for dir_name in _available_dir_names:
    var btn := Button.new()
    btn.name = "DirFilterBtn_" + ChallengeExporter.slugify(dir_name)
    btn.text = dir_name
    btn.tooltip_text = "%d ROM(s) in %s" % [int(_dir_counts.get(dir_name, 0)), dir_name]
    btn.add_theme_font_size_override("font_size", 12)
    _apply_filter_chip_style(btn, dir_name == _selected_dir_filter)
    var captured_dir := dir_name
    btn.pressed.connect(func() -> void: _on_dir_filter_clicked(captured_dir))
    _dir_filter_box.add_child(btn)
    _dir_buttons[dir_name] = btn


func _update_dir_filter_styles() -> void:
  for dir_name in _dir_buttons.keys():
    var btn: Button = _dir_buttons[dir_name]
    if is_instance_valid(btn):
      _apply_filter_chip_style(btn, str(dir_name) == _selected_dir_filter)


func _update_letter_filter_buttons() -> void:
  var counts: Dictionary = _total_letter_counts
  if not _selected_dir_filter.is_empty() and _dir_letter_counts.has(_selected_dir_filter):
    counts = _dir_letter_counts[_selected_dir_filter]

  for raw_letter in LETTER_BUCKETS:
    var letter := str(raw_letter)
    var btn: Button = _letter_buttons.get(letter, null)
    if btn == null or not is_instance_valid(btn):
      continue
    var cnt := int(counts.get(letter, 0))
    var selected := (letter == _selected_letter_filter)
    btn.disabled = (cnt == 0 and not selected)
    btn.tooltip_text = "%d ROM(s) starting with %s" % [cnt, letter]
    _apply_filter_chip_style(btn, selected)


func _on_dir_filter_clicked(dir_name: String) -> void:
  AppState.play_ui_sfx("move")
  _selected_dir_filter = "" if _selected_dir_filter == dir_name else dir_name
  _rom_page = 0
  _update_dir_filter_styles()
  _update_letter_filter_buttons()
  _rebuild_dynamic_tag_filters()
  _refilter_and_render_roms()


func _on_letter_filter_clicked(letter: String) -> void:
  AppState.play_ui_sfx("move")
  _selected_letter_filter = "" if _selected_letter_filter == letter else letter
  _rom_page = 0
  _update_letter_filter_buttons()
  _refilter_and_render_roms()


func _on_search_debounce_timeout() -> void:
  _rom_page = 0
  _refilter_and_render_roms()


func _set_rom_page(page_idx: int) -> void:
  var clamped := clampi(page_idx, 0, maxi(0, _rom_total_pages - 1))
  if clamped == _rom_page:
    return
  AppState.play_ui_sfx("move")
  _rom_page = clamped
  _render_current_page()
  if _rom_scroll != null:
    _rom_scroll.scroll_vertical = 0


func _update_rom_pager(total_matching: int, total_pages: int) -> void:
  _rom_total_pages = maxi(1, total_pages)
  if _rom_pager_row == null:
    return
  if total_matching <= 0 or _rom_total_pages <= 1:
    _rom_pager_row.visible = false
    return
  _rom_pager_row.visible = true
  _rom_page_label.text = AppState.t("library.page_label", [_rom_page + 1, _rom_total_pages])
  _rom_page_first_btn.disabled = (_rom_page <= 0)
  _rom_page_prev_btn.disabled = (_rom_page <= 0)
  _rom_page_next_btn.disabled = (_rom_page >= _rom_total_pages - 1)
  _rom_page_last_btn.disabled = (_rom_page >= _rom_total_pages - 1)


func _populate_rom_list() -> void:
  _refilter_and_render_roms()


func _init_rom_card_pool() -> void:
  _rom_card_pool.clear()
  for slot in range(ROMS_PER_PAGE):
    var card := PanelContainer.new()
    card.add_theme_stylebox_override("panel", _rom_card_style)
    card.visible = false
    _rom_list_box.add_child(card)

    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    card.add_child(row)

    var badge_panel := PanelContainer.new()
    badge_panel.custom_minimum_size = Vector2(72, 0)
    badge_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    row.add_child(badge_panel)

    var badge_lbl := Label.new()
    badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    badge_lbl.add_theme_font_size_override("font_size", 12)
    badge_panel.add_child(badge_lbl)

    var info := VBoxContainer.new()
    info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    info.add_theme_constant_override("separation", 2)
    row.add_child(info)

    var name_lbl := Label.new()
    name_lbl.add_theme_font_size_override("font_size", 15)
    name_lbl.clip_text = true
    name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    info.add_child(name_lbl)

    var path_lbl := Label.new()
    path_lbl.add_theme_font_size_override("font_size", 11)
    path_lbl.modulate = Color(0.62, 0.67, 0.76)
    path_lbl.clip_text = true
    path_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    info.add_child(path_lbl)

    var sha_lbl := Label.new()
    sha_lbl.add_theme_font_size_override("font_size", 11)
    sha_lbl.modulate = Color(0.55, 0.78, 0.92)
    sha_lbl.clip_text = true
    sha_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    info.add_child(sha_lbl)

    var slot_data := {
      "card": card,
      "badge_panel": badge_panel,
      "badge_lbl": badge_lbl,
      "name_lbl": name_lbl,
      "path_lbl": path_lbl,
      "sha_lbl": sha_lbl,
      "play_btn": null,
      "sha": "",
      "fname": "",
      "core_id": "",
      "full_path": "",
    }

    var copy_btn := Button.new()
    copy_btn.text = AppState.t("library.copy_sha")
    copy_btn.pressed.connect(func() -> void:
      DisplayServer.clipboard_set(str(slot_data["sha"]))
      _status_label.text = AppState.t("library.copied_sha", [str(slot_data["fname"])])
    )
    row.add_child(copy_btn)

    var create_btn := Button.new()
    create_btn.name = "CreateChallengeBtn"
    create_btn.pressed.connect(func() -> void:
      _launch_create_challenge(str(slot_data["core_id"]), str(slot_data["full_path"]))
    )
    row.add_child(create_btn)
    slot_data["create_btn"] = create_btn

    _rom_card_pool.append(slot_data)


var _showing_recent_roms: bool = false


func _refilter_and_render_roms() -> void:
  _showing_recent_roms = false
  if _selected_dir_filter.is_empty() and _selected_letter_filter.is_empty():
    var recent_paths := AppState.storage.get_recent_roms()
    var recent_entries: Array[Dictionary] = []
    for rp in recent_paths:
      var entry := AppState.rom_library.get_rom_entry_by_path(rp)
      if not entry.is_empty():
        recent_entries.append(entry)
    if not recent_entries.is_empty():
      _showing_recent_roms = true
      _current_matching_roms = _apply_query_and_tag_filters(recent_entries)
      _render_current_page()
      return
    _current_matching_roms = []
    _render_current_page()
    return

  if _total_rom_count == 0 or _selected_dir_filter.is_empty() or _selected_letter_filter.is_empty():
    _current_matching_roms = []
    _render_current_page()
    return

  var bucket := AppState.rom_library.get_roms_in_bucket(_selected_dir_filter, _selected_letter_filter)
  _current_matching_roms = _apply_query_and_tag_filters(bucket)
  _render_current_page()


func _apply_query_and_tag_filters(source_list: Array[Dictionary]) -> Array[Dictionary]:
  var query := _rom_search_edit.text.strip_edges().to_lower()

  var include_tags: Array[String] = []
  var exclude_tags: Array[String] = []
  for tag in _tag_filter_states.keys():
    var st := int(_tag_filter_states[tag])
    if st == -1:
      exclude_tags.append(str(tag))
    elif st == 1:
      include_tags.append(str(tag))

  var has_tag_filters := not include_tags.is_empty() or not exclude_tags.is_empty()

  if query.is_empty() and not has_tag_filters:
    return source_list

  var filtered: Array[Dictionary] = []
  for rom in source_list:
    if not query.is_empty():
      if not (str(rom["filename_lower"]).contains(query) \
          or str(rom["system_lower"]).contains(query) \
          or str(rom["sha256"]).contains(query) \
          or str(rom["archive_name_lower"]).contains(query)):
        continue
    if has_tag_filters and not _rom_matches_tag_filters(rom, include_tags, exclude_tags):
      continue
    filtered.append(rom)
  return filtered


func _hide_all_pooled_cards() -> void:
  for slot in _rom_card_pool:
    (slot["card"] as Control).visible = false


func _render_current_page() -> void:
  if _total_rom_count == 0 and not _showing_recent_roms:
    _hide_all_pooled_cards()
    if AppState.storage.has_rom_directories():
      _rom_empty_label.text = AppState.t("library.no_roms_indexed")
    else:
      _rom_empty_label.text = AppState.t("library.no_rom_dirs_tab_hint")
    _rom_empty_label.visible = true
    _rom_count_label.text = AppState.t("library.count_of_total", [0, 0])
    _update_rom_pager(0, 1)
    return

  if not _showing_recent_roms and (_selected_dir_filter.is_empty() or _selected_letter_filter.is_empty()):
    _hide_all_pooled_cards()
    if _selected_dir_filter.is_empty() and _selected_letter_filter.is_empty():
      _rom_empty_label.text = AppState.t("library.select_folder_and_letter")
    elif _selected_dir_filter.is_empty():
      _rom_empty_label.text = AppState.t("library.select_folder_for_letter", [_selected_letter_filter])
    else:
      _rom_empty_label.text = AppState.t("library.select_letter_for_folder", [_selected_dir_filter])
    _rom_empty_label.visible = true
    _rom_count_label.text = AppState.t("library.count_shown_total", [_total_rom_count])
    _update_rom_pager(0, 1)
    return

  var matched := _current_matching_roms.size()
  if matched == 0:
    _hide_all_pooled_cards()
    _rom_empty_label.text = AppState.t("library.no_matching_roms")
    _rom_empty_label.visible = true
    _rom_count_label.text = AppState.t("library.count_of_total", [0, _total_rom_count])
    _update_rom_pager(0, 1)
    return

  _rom_empty_label.visible = false
  @warning_ignore("integer_division")
  var total_pages := maxi(1, (matched + ROMS_PER_PAGE - 1) / ROMS_PER_PAGE)
  _rom_page = clampi(_rom_page, 0, total_pages - 1)
  var start_idx := _rom_page * ROMS_PER_PAGE
  var end_idx := mini(matched, start_idx + ROMS_PER_PAGE)
  var shown_count := end_idx - start_idx

  for slot_idx in range(_rom_card_pool.size()):
    var slot: Dictionary = _rom_card_pool[slot_idx]
    var card: PanelContainer = slot["card"]
    if slot_idx >= shown_count:
      card.visible = false
      continue

    var rom := _current_matching_roms[start_idx + slot_idx]
    var fname := str(rom["filename"])
    var sys := str(rom["system"])
    var sha := str(rom["sha256"])
    var full_path := str(rom["path"])
    var core_id := str(rom["core"])

    slot["sha"] = sha
    slot["fname"] = fname
    slot["core_id"] = core_id
    slot["full_path"] = full_path

    var badge_panel: PanelContainer = slot["badge_panel"]
    var badge_style: StyleBoxFlat = _badge_styles.get(sys, _badge_styles.get("ROM"))
    if badge_style != null:
      badge_panel.add_theme_stylebox_override("panel", badge_style)
    (slot["badge_lbl"] as Label).text = sys
    (slot["name_lbl"] as Label).text = "%s   (%s)" % [fname, RomLibrary.format_bytes(int(rom["size"]))]
    if bool(rom.get("is_archive", false)):
      (slot["path_lbl"] as Label).text = "%s  →  %s" % [str(rom.get("archive_path", "")), str(rom.get("entry_name", fname))]
    else:
      (slot["path_lbl"] as Label).text = full_path
    (slot["sha_lbl"] as Label).text = "SHA-256: %s" % sha

    var core_installed: bool
    if _core_installed_cache.has(core_id):
      core_installed = bool(_core_installed_cache[core_id])
    else:
      core_installed = not CoreResolver.resolve_core_path(core_id).is_empty()
      _core_installed_cache[core_id] = core_installed
    var create_btn: Button = slot["create_btn"]
    create_btn.text = AppState.t("library.create_challenge") if core_installed else AppState.t("library.need_core", [core_id])
    create_btn.disabled = not core_installed
    card.visible = true

  if _showing_recent_roms:
    _rom_count_label.text = AppState.t("library.recent_roms_count", [matched, _total_rom_count])
  elif total_pages > 1:
    _rom_count_label.text = AppState.t("library.count_paged", [start_idx + 1, end_idx, matched, _total_rom_count])
  else:
    _rom_count_label.text = AppState.t("library.count_of_total", [matched, _total_rom_count])
  _update_rom_pager(matched, total_pages)


func _refresh_cores_tab() -> void:
  for child in _core_list_box.get_children():
    child.queue_free()

  var installed_count := 0
  var busy := _downloader.is_downloading()

  for item in CoreDownloader.CORE_CATALOG:
    var core_id := str(item["id"])
    var info := CoreDownloader.get_installed_info(core_id)
    var installed := bool(info["installed"])
    var managed := bool(info["managed"])
    if installed:
      installed_count += 1

    var border_col := "#3c8c5c" if installed else "#323952"
    var card := _make_card_panel("#1b1f2e", border_col)
    card.name = "CoreCard_" + core_id
    _core_list_box.add_child(card)

    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    card.add_child(row)

    row.add_child(_make_system_badge(str(item["system"])))

    var details := VBoxContainer.new()
    details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    details.add_theme_constant_override("separation", 2)
    row.add_child(details)

    var rec_tag := AppState.t("library.recommended") if bool(item.get("recommended", false)) else ""
    var title_lbl := Label.new()
    title_lbl.text = "%s  [%s]  (%s)%s" % [item["name"], core_id, item["license"], rec_tag]
    title_lbl.add_theme_font_size_override("font_size", 15)
    details.add_child(title_lbl)

    var notes_lbl := Label.new()
    notes_lbl.text = str(item["notes"])
    notes_lbl.add_theme_font_size_override("font_size", 12)
    notes_lbl.modulate = Color(0.72, 0.76, 0.84)
    details.add_child(notes_lbl)

    var status_lbl := Label.new()
    status_lbl.add_theme_font_size_override("font_size", 12)
    if installed:
      status_lbl.text = AppState.t("library.core_installed", [RomLibrary.format_bytes(int(info["size"])), str(info["path"])])
      status_lbl.modulate = Color(0.55, 0.92, 0.65)
    else:
      status_lbl.text = AppState.t("library.core_not_installed", [CoreDownloader.get_buildbot_url(core_id)])
      status_lbl.modulate = Color(0.95, 0.75, 0.45)
    details.add_child(status_lbl)

    var dl_btn := Button.new()
    dl_btn.name = "DownloadBtn_" + core_id
    dl_btn.custom_minimum_size = Vector2(105, 32)
    dl_btn.text = AppState.t("common.update") if installed else AppState.t("library.download")
    dl_btn.disabled = busy
    dl_btn.pressed.connect(func() -> void: _start_core_download(core_id))
    row.add_child(dl_btn)

    if installed and managed:
      var rm_btn := Button.new()
      rm_btn.name = "RemoveBtn_" + core_id
      rm_btn.text = AppState.t("common.remove")
      rm_btn.disabled = busy
      rm_btn.pressed.connect(func() -> void: _remove_core(core_id))
      row.add_child(rm_btn)

  _tabs.set_tab_title(2, AppState.t("library.tab_cores", [installed_count, CoreDownloader.CORE_CATALOG.size()]))


func _start_core_download(core_id: String) -> void:
  var err := _downloader.download_core(core_id)
  if err != OK:
    _status_label.text = "Could not start download for '%s' (err %d)" % [core_id, err]
  else:
    _refresh_cores_tab()


func _remove_core(core_id: String) -> void:
  var err := CoreDownloader.remove_core(core_id)
  if err == OK:
    _status_label.text = AppState.t("library.core_removed", [core_id])
  else:
    _status_label.text = AppState.t("library.core_remove_failed", [core_id, err])
  _core_installed_cache.clear()
  _refresh_cores_tab()
  _render_current_page()


func _on_download_started(core_id: String, url: String) -> void:
  _download_panel.visible = true
  _download_bar.value = 0.0
  _download_label.text = AppState.t("library.downloading_from", [core_id, url])
  _status_label.text = AppState.t("library.downloading_core", [core_id])


func _on_download_progress(core_id: String, downloaded_bytes: int, total_bytes: int) -> void:
  if total_bytes > 0:
    var pct := clampf((float(downloaded_bytes) / float(total_bytes)) * 100.0, 0.0, 100.0)
    _download_bar.value = pct
    _download_label.text = AppState.t("library.downloading_progress", [
      core_id,
      RomLibrary.format_bytes(downloaded_bytes),
      RomLibrary.format_bytes(total_bytes),
      pct,
    ])
  else:
    _download_label.text = AppState.t("library.downloading_bytes", [core_id, RomLibrary.format_bytes(downloaded_bytes)])


func _on_download_finished(core_id: String, ok: bool, message: String) -> void:
  _download_panel.visible = false
  _status_label.text = ("%s: %s" % [core_id, message]) if ok else AppState.t("library.download_failed", [core_id, message])
  _core_installed_cache.clear()
  _refresh_cores_tab()
  _render_current_page()


func _on_add_rom_folder_pressed() -> void:
  var home := OS.get_environment("HOME")
  if not home.is_empty():
    var roms_dir := home.path_join("roms")
    _rom_dir_dialog.current_dir = roms_dir if DirAccess.dir_exists_absolute(roms_dir) else home
  _rom_dir_dialog.popup_centered_ratio(0.7)


func _on_rom_dir_selected(dir_path: String) -> void:
  AppState.storage.add_rom_directory(dir_path)
  AppState.rescan_roms_async()
  _refresh_roms_tab()


func _on_rescan_roms_pressed() -> void:
  AppState.rescan_roms_async()


func _on_rom_scan_started() -> void:
  _status_label.text = AppState.t("library.scanning_roms")


func _on_rom_scan_progress(done: int, total: int, hashed_now: int) -> void:
  if total > 0:
    _status_label.text = AppState.t("library.scanning_progress", [done, total, hashed_now])
  else:
    _status_label.text = AppState.t("library.scanning_roms")


func _on_rom_scan_finished(summary: Dictionary) -> void:
  _status_label.text = AppState.t("library.indexed_summary", [
    int(summary.get("total_roms", 0)),
    int(summary.get("cached_hits", 0)),
    int(summary.get("hashed_now", 0)),
  ])
  _refresh_roms_tab()


func _on_open_cores_dir_pressed() -> void:
  var dir_path := CoreResolver.get_cores_dir()
  DirAccess.make_dir_recursive_absolute(dir_path)
  OS.shell_open(dir_path)


func _launch_create_challenge(_core_id: String, rom_path: String) -> void:
  AppState.play_ui_sfx("confirm")
  AppState.enter_create_mode(rom_path)
  get_tree().change_scene_to_file("res://scenes/emulator_player.tscn")


func _on_back_pressed() -> void:
  AppState.play_ui_sfx("back")
  if _downloader.is_downloading():
    _downloader.cancel()
  var target := AppState.library_return_scene
  if target.is_empty():
    target = "res://scenes/main_menu.tscn"
  get_tree().change_scene_to_file(target)


static func _make_card_panel(bg_hex: String, border_hex: String) -> PanelContainer:
  var panel := PanelContainer.new()
  var style := StyleBoxFlat.new()
  style.bg_color = Color(bg_hex)
  style.border_color = Color(border_hex)
  style.set_border_width_all(1)
  style.set_corner_radius_all(6)
  style.set_content_margin_all(10)
  panel.add_theme_stylebox_override("panel", style)
  return panel


static func _make_system_badge(system_name: String) -> PanelContainer:
  var col := "#455270"
  if system_name == "NES":
    col = "#b83b3b"
  elif system_name == "SNES":
    col = "#644bb8"
  elif system_name.begins_with("GB"):
    col = "#368c54"
  var panel := _make_card_panel(col, col)
  panel.custom_minimum_size = Vector2(72, 0)
  panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  var lbl := Label.new()
  lbl.text = system_name
  lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  lbl.add_theme_font_size_override("font_size", 12)
  panel.add_child(lbl)
  return panel
