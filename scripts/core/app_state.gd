extends Node


signal rom_scan_started()
signal rom_scan_progress(done: int, total: int, hashed_now: int)
signal rom_scan_finished(summary: Dictionary)
signal locale_changed(locale_code: String)

const MENU_BGM_PATH := "res://assets/music/menu_bgm.wav"
const BGM_TARGET_DB := -14.0
const BGM_SILENT_DB := -48.0
const BGM_FADE_OUT_SEC := 0.35
const BGM_FADE_IN_SEC := 0.45

const UI_SFX_PATHS := {
  "carousel": "res://assets/sfx/ui_carousel.wav",
  "move": "res://assets/sfx/ui_move.wav",
  "confirm": "res://assets/sfx/ui_confirm.wav",
  "back": "res://assets/sfx/ui_back.wav",
  "pause": "res://assets/sfx/ui_pause.wav",
}

var storage: UserStorage
var locale_manager: LocaleManager
var rom_library: RomLibrary
var active_challenge: ChallengeData = null
var active_rom_path: String = ""
var active_playlist: PlaylistData = null
var active_playlist_challenges: Array[ChallengeData] = []
var active_playlist_roms: Array[String] = []
var create_mode: bool = false
var library_return_scene: String = "res://scenes/main_menu.tscn"
var library_initial_tab: int = 0
var last_browser_game_key: String = ""
var last_browser_challenge_id: String = ""
var fast_start_requested: bool = false

var _ui_sfx_streams: Dictionary = {}
var _ui_sfx_players: Array[AudioStreamPlayer] = []
var _ui_sfx_cursor: int = 0

var _bgm_player: AudioStreamPlayer = null
var _bgm_tween: Tween = null
var _bgm_want_playing: bool = false

var _rom_scan_thread: Thread = null
var _rom_scan_in_progress: bool = false
var _rom_scan_done_this_session: bool = false
var _rom_scan_pending_rescan: bool = false
var _rom_scan_progress_done: int = 0
var _rom_scan_progress_total: int = 0


func _ready() -> void:
  _apply_default_window_mode()
  _apply_window_icon()
  storage = UserStorage.new()
  storage.load_all()
  locale_manager = LocaleManager.new()
  locale_manager.set_locale(storage.get_locale())
  rom_library = RomLibrary.new()
  rom_library.load_cache()
  _init_ui_sfx()
  _init_menu_bgm()
  call_deferred("ensure_roms_scanned_async")


func _exit_tree() -> void:
  if _rom_scan_thread != null and _rom_scan_thread.is_started():
    _rom_scan_thread.wait_to_finish()
    _rom_scan_thread = null


func _apply_default_window_mode() -> void:
  if DisplayServer.get_name() == "headless":
    return
  if OS.has_feature("release") and not OS.is_debug_build():
    DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _apply_window_icon() -> void:
  if DisplayServer.get_name() == "headless":
    return
  var tex := load("res://icon.svg") as Texture2D
  if tex == null:
    return
  var img := tex.get_image()
  if img == null or img.is_empty():
    return
  if img.is_compressed():
    img.decompress()
  DisplayServer.set_icon(img)


func _unhandled_input(event: InputEvent) -> void:
  if event is InputEventKey and event.pressed and not event.echo:
    if event.keycode == KEY_F11 or (event.keycode == KEY_ENTER and event.alt_pressed):
      toggle_fullscreen()
      get_viewport().set_input_as_handled()


func toggle_fullscreen() -> void:
  if DisplayServer.get_name() == "headless":
    return
  var cur := DisplayServer.window_get_mode()
  if cur == DisplayServer.WINDOW_MODE_FULLSCREEN or cur == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
    DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
  else:
    DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _init_menu_bgm() -> void:
  _bgm_player = AudioStreamPlayer.new()
  _bgm_player.name = "MenuBgmPlayer"
  _bgm_player.volume_db = BGM_SILENT_DB
  add_child(_bgm_player)

  var stream := load(MENU_BGM_PATH) as AudioStream
  if stream is AudioStreamWAV:
    var wav := (stream as AudioStreamWAV).duplicate() as AudioStreamWAV
    wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
    wav.loop_begin = 0
    var bytes_per_frame := (2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if wav.stereo else 1)
    if bytes_per_frame > 0 and wav.data.size() > 0:
      @warning_ignore("integer_division")
      wav.loop_end = wav.data.size() / bytes_per_frame
    _bgm_player.stream = wav
  elif stream != null:
    _bgm_player.stream = stream


func fade_in_menu_bgm(duration_sec: float = BGM_FADE_IN_SEC) -> void:
  if _bgm_player == null or _bgm_player.stream == null:
    return
  if _bgm_want_playing and _bgm_player.playing and not _bgm_player.stream_paused and absf(_bgm_player.volume_db - BGM_TARGET_DB) < 0.5:
    return
  _bgm_want_playing = true
  if _bgm_tween != null and _bgm_tween.is_running():
    _bgm_tween.kill()
  if not _bgm_player.playing:
    _bgm_player.volume_db = BGM_SILENT_DB
    _bgm_player.stream_paused = false
    _bgm_player.play()
  elif _bgm_player.stream_paused:
    _bgm_player.volume_db = BGM_SILENT_DB
    _bgm_player.stream_paused = false
  _bgm_tween = create_tween()
  _bgm_tween.tween_property(_bgm_player, "volume_db", BGM_TARGET_DB, maxf(0.05, duration_sec)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func fade_out_menu_bgm(duration_sec: float = BGM_FADE_OUT_SEC) -> void:
  if _bgm_player == null:
    return
  _bgm_want_playing = false
  if _bgm_tween != null and _bgm_tween.is_running():
    _bgm_tween.kill()
  if not _bgm_player.playing or _bgm_player.stream_paused:
    _bgm_player.stream_paused = true
    _bgm_player.volume_db = BGM_SILENT_DB
    return
  _bgm_tween = create_tween()
  _bgm_tween.tween_property(_bgm_player, "volume_db", BGM_SILENT_DB, maxf(0.05, duration_sec)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
  _bgm_tween.tween_callback(func() -> void:
    if not _bgm_want_playing and _bgm_player != null:
      _bgm_player.stream_paused = true
  )


func is_menu_bgm_active() -> bool:
  return _bgm_want_playing and _bgm_player != null and _bgm_player.playing and not _bgm_player.stream_paused


func _init_ui_sfx() -> void:
  for key in UI_SFX_PATHS:
    _ui_sfx_streams[key] = load(str(UI_SFX_PATHS[key])) as AudioStream
  for i in range(3):
    var p := AudioStreamPlayer.new()
    p.name = "UiSfxPlayer%d" % i
    p.volume_db = -10.0
    add_child(p)
    _ui_sfx_players.append(p)


func play_ui_sfx(sfx_name: String) -> void:
  if _ui_sfx_players.is_empty():
    return
  var stream: AudioStream = _ui_sfx_streams.get(sfx_name, null)
  if stream == null:
    return
  var player := _ui_sfx_players[_ui_sfx_cursor]
  _ui_sfx_cursor = (_ui_sfx_cursor + 1) % _ui_sfx_players.size()
  player.stream = stream
  player.play()


func rescan_roms() -> Dictionary:
  var summary := rom_library.scan_directories(storage.get_rom_directories())
  _rom_scan_done_this_session = true
  return summary


func is_rom_scan_in_progress() -> bool:
  return _rom_scan_in_progress


func get_rom_scan_progress() -> Vector2i:
  return Vector2i(_rom_scan_progress_done, _rom_scan_progress_total)


func ensure_roms_scanned_async() -> void:
  if not storage.has_rom_directories():
    return
  if _rom_scan_done_this_session or _rom_scan_in_progress:
    return
  rescan_roms_async()


func rescan_roms_async() -> void:
  if _rom_scan_in_progress:
    _rom_scan_pending_rescan = true
    return
  var dirs := storage.get_rom_directories()
  if dirs.is_empty():
    var empty_summary := rom_library.scan_directories(dirs)
    _rom_scan_done_this_session = true
    rom_scan_finished.emit(empty_summary)
    return

  _rom_scan_in_progress = true
  _rom_scan_pending_rescan = false
  _rom_scan_progress_done = 0
  _rom_scan_progress_total = 0
  rom_scan_started.emit()

  var snapshot := rom_library.get_cache_snapshot()
  _rom_scan_thread = Thread.new()
  var err := _rom_scan_thread.start(_rom_scan_worker.bind(dirs, snapshot))
  if err != OK:
    _rom_scan_thread = null
    _rom_scan_in_progress = false
    var fallback := rescan_roms()
    rom_scan_finished.emit(fallback)


func _rom_scan_worker(dirs: PackedStringArray, snapshot: Dictionary) -> void:
  var progress_cb := func(done: int, total: int, hashed_now: int) -> void:
    call_deferred("_on_rom_scan_worker_progress", done, total, hashed_now)
  var result := RomLibrary.scan_directories_into_snapshot(dirs, snapshot, progress_cb)
  call_deferred("_on_rom_scan_worker_finished", result)


func _on_rom_scan_worker_progress(done: int, total: int, hashed_now: int) -> void:
  _rom_scan_progress_done = done
  _rom_scan_progress_total = total
  rom_scan_progress.emit(done, total, hashed_now)


func _on_rom_scan_worker_finished(result: Dictionary) -> void:
  if _rom_scan_thread != null and _rom_scan_thread.is_started():
    _rom_scan_thread.wait_to_finish()
  _rom_scan_thread = null
  _rom_scan_in_progress = false
  _rom_scan_done_this_session = true

  var summary := rom_library.apply_scan_result(result)
  rom_scan_finished.emit(summary)

  if _rom_scan_pending_rescan:
    _rom_scan_pending_rescan = false
    rescan_roms_async()


func t(key: String, args: Array = []) -> String:
  if locale_manager == null:
    return key if args.is_empty() else (key % args)
  return locale_manager.translate(key, args)


func get_locale() -> String:
  if locale_manager != null:
    return locale_manager.get_locale()
  if storage != null:
    return storage.get_locale()
  return LocaleManager.DEFAULT_LOCALE


func set_locale(code: String) -> String:
  var applied := LocaleManager.DEFAULT_LOCALE
  if locale_manager != null:
    applied = locale_manager.set_locale(code)
  else:
    applied = code.strip_edges().to_lower()
  if storage != null:
    storage.set_locale(applied)
  locale_changed.emit(applied)
  return applied


func load_challenges() -> Array[ChallengeData]:
  return ChallengeLoader.load_all_in_directory(storage.get_challenge_directory(), get_locale())


func select_challenge_for_play(challenge: ChallengeData, rom_path: String) -> void:
  create_mode = false
  active_playlist = null
  active_playlist_challenges = []
  active_playlist_roms = []
  active_challenge = challenge
  active_rom_path = rom_path
  fast_start_requested = Input.is_action_pressed("pad_select")


func select_playlist_for_play(playlist: PlaylistData, challenges: Array[ChallengeData], rom_paths: Array[String]) -> void:
  create_mode = false
  active_playlist = playlist
  active_playlist_challenges = challenges
  active_playlist_roms = rom_paths
  active_challenge = challenges[0] if not challenges.is_empty() else null
  active_rom_path = rom_paths[0] if not rom_paths.is_empty() else ""
  fast_start_requested = Input.is_action_pressed("pad_select")


func consume_fast_start() -> bool:
  var flag := fast_start_requested
  fast_start_requested = false
  return flag


func enter_create_mode(rom_path: String = "") -> void:
  active_challenge = null
  active_rom_path = rom_path
  active_playlist = null
  active_playlist_challenges = []
  active_playlist_roms = []
  fast_start_requested = false
  create_mode = true


func clear_active_challenge() -> void:
  active_challenge = null
  active_rom_path = ""
  active_playlist = null
  active_playlist_challenges = []
  active_playlist_roms = []
  fast_start_requested = false
  create_mode = false
