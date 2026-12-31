extends Control


const MAX_VISIBLE_ROM_CARDS := 200

var _downloader: CoreDownloader
var _tabs: TabContainer
var _status_label: Label

# ROMs tab controls
var _rom_dirs_box: VBoxContainer
var _rom_search_edit: LineEdit
var _rom_count_label: Label
var _rom_list_box: VBoxContainer
var _rom_dir_dialog: FileDialog
var _all_roms: Array[Dictionary] = []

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
	back_btn.text = "← Back"
	back_btn.pressed.connect(_on_back_pressed)
	top_bar.add_child(back_btn)

	var title := Label.new()
	title.text = "Library Manager"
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
	_build_cores_tab()

	var footer_hint := ButtonIcon.build_prompt_row(
		["@b", "Back"],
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

	# Folders section
	var folders_header := HBoxContainer.new()
	folders_header.add_theme_constant_override("separation", 10)
	vbox.add_child(folders_header)

	var folders_title := Label.new()
	folders_title.text = "ROM Directories"
	folders_title.add_theme_font_size_override("font_size", 16)
	folders_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	folders_header.add_child(folders_title)

	var add_dir_btn := Button.new()
	add_dir_btn.name = "AddRomFolderButton"
	add_dir_btn.text = "+ Add Folder..."
	add_dir_btn.pressed.connect(_on_add_rom_folder_pressed)
	folders_header.add_child(add_dir_btn)

	var rescan_btn := Button.new()
	rescan_btn.name = "RescanRomsButton"
	rescan_btn.text = "Rescan ROMs"
	rescan_btn.pressed.connect(_on_rescan_roms_pressed)
	folders_header.add_child(rescan_btn)

	var dirs_panel := _make_card_panel("#181a24", "#2e3347")
	vbox.add_child(dirs_panel)

	_rom_dirs_box = VBoxContainer.new()
	_rom_dirs_box.add_theme_constant_override("separation", 4)
	dirs_panel.add_child(_rom_dirs_box)

	# Filter bar
	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 10)
	vbox.add_child(filter_row)

	_rom_search_edit = LineEdit.new()
	_rom_search_edit.name = "RomSearchEdit"
	_rom_search_edit.placeholder_text = "Filter ROMs by filename, system (NES / SNES / GB), or SHA-256..."
	_rom_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rom_search_edit.clear_button_enabled = true
	_rom_search_edit.text_changed.connect(func(_new_text: String) -> void: _populate_rom_list())
	filter_row.add_child(_rom_search_edit)

	_rom_count_label = Label.new()
	_rom_count_label.name = "RomCountLabel"
	_rom_count_label.modulate = Color(0.75, 0.8, 0.88)
	filter_row.add_child(_rom_count_label)

	# Scrollable ROM list
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	_rom_list_box = VBoxContainer.new()
	_rom_list_box.name = "RomListBox"
	_rom_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rom_list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_rom_list_box)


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
	info_lbl.text = "Official Libretro Buildbot cores (%s) → %s" % [
		CoreDownloader.get_platform_subpath(),
		CoreResolver.get_cores_dir(),
	]
	info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_lbl.modulate = Color(0.75, 0.8, 0.9)
	header.add_child(info_lbl)

	var open_cores_btn := Button.new()
	open_cores_btn.name = "OpenCoresDirButton"
	open_cores_btn.text = "Open Cores Folder"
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
	_download_cancel_btn.text = "Cancel"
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
		empty.text = "No ROM folders configured yet. Click '+ Add Folder...' to scan your ROMs."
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
			rm_btn.text = "Remove"
			rm_btn.pressed.connect(func() -> void:
				AppState.storage.remove_rom_directory(dir_path)
				AppState.rescan_roms_async()
				_refresh_roms_tab()
			)
			row.add_child(rm_btn)
			_rom_dirs_box.add_child(row)

	_all_roms = AppState.rom_library.get_all_roms()
	_tabs.set_tab_title(0, "ROMs (%d)" % _all_roms.size())
	_populate_rom_list()


func _populate_rom_list() -> void:
	for child in _rom_list_box.get_children():
		child.queue_free()

	var query := _rom_search_edit.text.strip_edges().to_lower()
	var matched := 0
	var shown := 0
	var core_installed_cache: Dictionary = {}

	for rom in _all_roms:
		var fname := str(rom["filename"])
		var sys := str(rom["system"])
		var sha := str(rom["sha256"])
		var full_path := str(rom["path"])
		var archive_name := str(rom.get("archive_name", ""))
		if not query.is_empty():
			if not (fname.to_lower().contains(query) or sys.to_lower().contains(query) or sha.contains(query) or archive_name.to_lower().contains(query)):
				continue

		matched += 1
		if shown >= MAX_VISIBLE_ROM_CARDS:
			continue
		shown += 1
		var card := _make_card_panel("#1b1f2e", "#323952")
		_rom_list_box.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)

		var badge := _make_system_badge(sys)
		row.add_child(badge)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)

		var name_lbl := Label.new()
		name_lbl.text = "%s   (%s)" % [fname, RomLibrary.format_bytes(int(rom["size"]))]
		name_lbl.add_theme_font_size_override("font_size", 15)
		info.add_child(name_lbl)

		var path_lbl := Label.new()
		if bool(rom.get("is_archive", false)):
			path_lbl.text = "%s  →  %s" % [str(rom.get("archive_path", "")), str(rom.get("entry_name", fname))]
		else:
			path_lbl.text = full_path
		path_lbl.add_theme_font_size_override("font_size", 11)
		path_lbl.modulate = Color(0.62, 0.67, 0.76)
		info.add_child(path_lbl)

		var sha_lbl := Label.new()
		sha_lbl.text = "SHA-256: %s" % sha
		sha_lbl.add_theme_font_size_override("font_size", 11)
		sha_lbl.modulate = Color(0.55, 0.78, 0.92)
		info.add_child(sha_lbl)

		var copy_btn := Button.new()
		copy_btn.text = "Copy SHA"
		copy_btn.pressed.connect(func() -> void:
			DisplayServer.clipboard_set(sha)
			_status_label.text = "Copied SHA-256 for %s" % fname
		)
		row.add_child(copy_btn)

		var core_id := str(rom["core"])
		var core_installed: bool
		if core_installed_cache.has(core_id):
			core_installed = bool(core_installed_cache[core_id])
		else:
			core_installed = not CoreResolver.resolve_core_path(core_id).is_empty()
			core_installed_cache[core_id] = core_installed
		var play_btn := Button.new()
		play_btn.text = "Play" if core_installed else "Need %s" % core_id
		play_btn.disabled = not core_installed
		play_btn.pressed.connect(func() -> void: _launch_rom_direct(core_id, full_path))
		row.add_child(play_btn)

	if matched > shown:
		var more_lbl := Label.new()
		more_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		more_lbl.text = "Showing first %d of %d matching ROMs — use Search above to narrow results." % [shown, matched]
		more_lbl.modulate = Color(0.75, 0.80, 0.90)
		_rom_list_box.add_child(more_lbl)

	if shown == 0:
		var empty := Label.new()
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.text = "No matching ROMs found." if not _all_roms.is_empty() else "No ROMs indexed yet."
		empty.modulate = Color(0.68, 0.72, 0.8)
		_rom_list_box.add_child(empty)

	_rom_count_label.text = "%d of %d ROM(s)" % [matched, _all_roms.size()]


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

		var rec_tag := "  ★ Recommended" if bool(item.get("recommended", false)) else ""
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
			status_lbl.text = "Installed (%s) — %s" % [RomLibrary.format_bytes(int(info["size"])), str(info["path"])]
			status_lbl.modulate = Color(0.55, 0.92, 0.65)
		else:
			status_lbl.text = "Not installed — official source: %s" % CoreDownloader.get_buildbot_url(core_id)
			status_lbl.modulate = Color(0.95, 0.75, 0.45)
		details.add_child(status_lbl)

		var dl_btn := Button.new()
		dl_btn.name = "DownloadBtn_" + core_id
		dl_btn.custom_minimum_size = Vector2(105, 32)
		dl_btn.text = "Update" if installed else "Download"
		dl_btn.disabled = busy
		dl_btn.pressed.connect(func() -> void: _start_core_download(core_id))
		row.add_child(dl_btn)

		if installed and managed:
			var rm_btn := Button.new()
			rm_btn.name = "RemoveBtn_" + core_id
			rm_btn.text = "Remove"
			rm_btn.disabled = busy
			rm_btn.pressed.connect(func() -> void: _remove_core(core_id))
			row.add_child(rm_btn)

	_tabs.set_tab_title(1, "Cores (%d/%d)" % [installed_count, CoreDownloader.CORE_CATALOG.size()])


func _start_core_download(core_id: String) -> void:
	var err := _downloader.download_core(core_id)
	if err != OK:
		_status_label.text = "Could not start download for '%s' (err %d)" % [core_id, err]
	else:
		_refresh_cores_tab()


func _remove_core(core_id: String) -> void:
	var err := CoreDownloader.remove_core(core_id)
	if err == OK:
		_status_label.text = "Removed core '%s'" % core_id
	else:
		_status_label.text = "Failed to remove '%s' (err %d)" % [core_id, err]
	_refresh_cores_tab()
	_populate_rom_list()


func _on_download_started(core_id: String, url: String) -> void:
	_download_panel.visible = true
	_download_bar.value = 0.0
	_download_label.text = "Downloading %s from %s..." % [core_id, url]
	_status_label.text = "Downloading %s..." % core_id


func _on_download_progress(core_id: String, downloaded_bytes: int, total_bytes: int) -> void:
	if total_bytes > 0:
		var pct := clampf((float(downloaded_bytes) / float(total_bytes)) * 100.0, 0.0, 100.0)
		_download_bar.value = pct
		_download_label.text = "Downloading %s: %s / %s (%.0f%%)" % [
			core_id,
			RomLibrary.format_bytes(downloaded_bytes),
			RomLibrary.format_bytes(total_bytes),
			pct,
		]
	else:
		_download_label.text = "Downloading %s: %s..." % [core_id, RomLibrary.format_bytes(downloaded_bytes)]


func _on_download_finished(core_id: String, ok: bool, message: String) -> void:
	_download_panel.visible = false
	_status_label.text = ("%s: %s" if ok else "Download failed (%s): %s") % [core_id, message]
	_refresh_cores_tab()
	_populate_rom_list()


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
	_status_label.text = "Scanning ROM directories..."


func _on_rom_scan_progress(done: int, total: int, hashed_now: int) -> void:
	if total > 0:
		_status_label.text = "Scanning ROMs: %d / %d (%d newly hashed)..." % [done, total, hashed_now]
	else:
		_status_label.text = "Scanning ROM directories..."


func _on_rom_scan_finished(summary: Dictionary) -> void:
	_status_label.text = "Indexed %d ROM(s) (%d cached, %d hashed)" % [
		int(summary.get("total_roms", 0)),
		int(summary.get("cached_hits", 0)),
		int(summary.get("hashed_now", 0)),
	]
	_refresh_roms_tab()


func _on_open_cores_dir_pressed() -> void:
	var dir_path := CoreResolver.get_cores_dir()
	DirAccess.make_dir_recursive_absolute(dir_path)
	OS.shell_open(dir_path)


func _launch_rom_direct(_core_id: String, rom_path: String) -> void:
	AppState.play_ui_sfx("confirm")
	AppState.clear_active_challenge()
	AppState.active_rom_path = rom_path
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
