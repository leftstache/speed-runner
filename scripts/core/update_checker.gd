class_name UpdateChecker
extends Node


signal check_completed(result: Dictionary)
signal update_download_progress(downloaded_bytes: int, total_bytes: int)
signal update_install_finished(ok: bool, message: String, target_path: String)

const GITHUB_REPO := "leftstache/speed-runner"
const RELEASES_API_URL := "https://api.github.com/repos/leftstache/speed-runner/releases/latest"
const RELEASES_PAGE_URL := "https://github.com/leftstache/speed-runner/releases"

var _http: HTTPRequest = null
var _dl_http: HTTPRequest = null
var _busy: bool = false
var _installing: bool = false
var _install_stage: String = "" # "checksums" | "appimage"
var _install_appimage_url: String = ""
var _install_appimage_name: String = ""
var _install_expected_sha256: String = ""
var _install_target_path: String = ""
var _install_tmp_path: String = ""


func _ready() -> void:
  _http = HTTPRequest.new()
  _http.name = "UpdateHttpRequest"
  _http.timeout = 12.0
  _http.request_completed.connect(_on_request_completed)
  add_child(_http)

  _dl_http = HTTPRequest.new()
  _dl_http.name = "UpdateDownloadHttpRequest"
  _dl_http.use_threads = true
  _dl_http.timeout = 300.0
  _dl_http.request_completed.connect(_on_install_request_completed)
  add_child(_dl_http)


func _process(_delta: float) -> void:
  if not _installing or _install_stage != "appimage" or _dl_http == null:
    return
  update_download_progress.emit(_dl_http.get_downloaded_bytes(), _dl_http.get_body_size())


static func get_current_version() -> String:
  var raw := str(ProjectSettings.get_setting("application/config/version", "0.0.0")).strip_edges()
  if raw.begins_with("v") or raw.begins_with("V"):
    raw = raw.substr(1)
  return raw if not raw.is_empty() else "0.0.0"


static func parse_semver(raw: String) -> PackedInt32Array:
  var s := raw.strip_edges()
  if s.begins_with("v") or s.begins_with("V"):
    s = s.substr(1)
  var dash := s.find("-")
  if dash >= 0:
    s = s.substr(0, dash)
  var plus := s.find("+")
  if plus >= 0:
    s = s.substr(0, plus)
  var parts := s.split(".", false)
  var out := PackedInt32Array([0, 0, 0])
  for i in range(mini(3, parts.size())):
    if parts[i].is_valid_int():
      out[i] = parts[i].to_int()
  return out


static func compare_versions(a: String, b: String) -> int:
  var va := parse_semver(a)
  var vb := parse_semver(b)
  for i in range(3):
    if va[i] < vb[i]:
      return -1
    if va[i] > vb[i]:
      return 1
  return 0


static func is_newer_version(candidate: String, current: String) -> bool:
  return compare_versions(candidate, current) > 0


static func get_running_appimage_path() -> String:
  if OS.get_name() != "Linux":
    return ""
  var p := OS.get_environment("APPIMAGE").strip_edges()
  if p.is_empty() or not FileAccess.file_exists(p):
    return ""
  return p


static func is_appimage_self_update_supported(appimage_path_override: String = "") -> bool:
  var target := appimage_path_override.strip_edges() if not appimage_path_override.is_empty() else get_running_appimage_path()
  if target.is_empty() or not FileAccess.file_exists(target):
    return false
  var parent_dir := target.get_base_dir()
  if parent_dir.is_empty() or not DirAccess.dir_exists_absolute(parent_dir):
    return false
  var probe := parent_dir.path_join(".sr_update_probe_%d" % OS.get_process_id())
  var f := FileAccess.open(probe, FileAccess.WRITE)
  if f == null:
    return false
  f.close()
  DirAccess.remove_absolute(probe)
  return true


static func parse_sha256_for_asset(checksums_text: String, asset_name: String) -> String:
  var target_name := asset_name.strip_edges().get_file()
  if target_name.is_empty():
    return ""
  for raw_line in checksums_text.replace("\r\n", "\n").split("\n"):
    var line := raw_line.strip_edges()
    if line.is_empty() or line.begins_with("#"):
      continue
    var sp := line.find(" ")
    if sp < 0:
      sp = line.find("\t")
    if sp != 64:
      continue
    var digest := line.substr(0, 64).to_lower()
    if not digest.is_valid_hex_number(false):
      continue
    var fname := line.substr(sp).strip_edges()
    if fname.begins_with("*"):
      fname = fname.substr(1).strip_edges()
    if fname.get_file() == target_name:
      return digest
  return ""


static func compute_file_sha256(file_path: String) -> String:
  var f := FileAccess.open(file_path, FileAccess.READ)
  if f == null:
    return ""
  var ctx := HashingContext.new()
  ctx.start(HashingContext.HASH_SHA256)
  while not f.eof_reached():
    var chunk := f.get_buffer(65536)
    if chunk.is_empty():
      break
    ctx.update(chunk)
  f.close()
  return ctx.finish().hex_encode().to_lower()


static func replace_appimage_file(tmp_path: String, target_path: String, expected_sha256: String = "") -> Dictionary:
  if tmp_path.is_empty() or target_path.is_empty() or not FileAccess.file_exists(tmp_path):
    return { "ok": false, "error": "Downloaded update file is missing." }

  var f := FileAccess.open(tmp_path, FileAccess.READ)
  if f == null:
    return { "ok": false, "error": "Could not open downloaded update file." }
  var flen := f.get_length()
  var magic := f.get_buffer(4)
  f.close()

  if flen < 1024 or magic.size() < 4 or magic[0] != 0x7F or magic[1] != 0x45 or magic[2] != 0x4C or magic[3] != 0x46:
    DirAccess.remove_absolute(tmp_path)
    return { "ok": false, "error": "Downloaded file is not a valid Linux AppImage executable." }

  if not expected_sha256.is_empty():
    var actual := compute_file_sha256(tmp_path)
    if actual.is_empty() or actual != expected_sha256.strip_edges().to_lower():
      DirAccess.remove_absolute(tmp_path)
      return { "ok": false, "error": "SHA-256 checksum verification failed." }

  var chmod_out: Array = []
  var chmod_rc := OS.execute("chmod", PackedStringArray(["+x", tmp_path]), chmod_out, true)
  if chmod_rc != 0:
    DirAccess.remove_absolute(tmp_path)
    return { "ok": false, "error": "Failed to mark updated AppImage as executable (chmod exit %d)." % chmod_rc }

  var rename_err := DirAccess.rename_absolute(tmp_path, target_path)
  if rename_err != OK:
    DirAccess.remove_absolute(tmp_path)
    return { "ok": false, "error": "Failed to replace AppImage on disk (error %d)." % rename_err }

  return { "ok": true, "error": "" }


static func relaunch_appimage(target_path: String) -> bool:
  if target_path.is_empty() or not FileAccess.file_exists(target_path):
    return false
  var args := PackedStringArray([
    "-u", "APPIMAGE",
    "-u", "APPDIR",
    "-u", "ARGV0",
    "-u", "OWD",
    "-u", "APPIMAGE_EXTRACT_AND_RUN",
    target_path,
  ])
  var pid := OS.create_process("/usr/bin/env", args)
  return pid > 0


func is_checking() -> bool:
  return _busy


func is_installing() -> bool:
  return _installing


func check_for_updates() -> Error:
  if _busy or _installing or _http == null:
    return ERR_BUSY
  _busy = true
  var headers := PackedStringArray([
    "User-Agent: SpeedRunner/%s" % get_current_version(),
    "Accept: application/vnd.github+json",
  ])
  var err := _http.request(RELEASES_API_URL, headers)
  if err != OK:
    _busy = false
    check_completed.emit({
      "ok": false,
      "update_available": false,
      "current_version": get_current_version(),
      "latest_version": "",
      "release_url": RELEASES_PAGE_URL,
      "release_name": "",
      "appimage_url": "",
      "appimage_name": "",
      "checksums_url": "",
      "error": "HTTP request failed (%d)" % err,
    })
  return err


func download_and_install_appimage(
    appimage_url: String,
    appimage_name: String,
    checksums_url: String = "",
    target_override: String = ""
) -> Error:
  if _installing or _dl_http == null:
    return ERR_BUSY
  var target := target_override.strip_edges() if not target_override.is_empty() else get_running_appimage_path()
  if target.is_empty() or appimage_url.strip_edges().is_empty():
    return ERR_INVALID_PARAMETER
  if not is_appimage_self_update_supported(target):
    return ERR_UNAUTHORIZED

  _installing = true
  _install_appimage_url = appimage_url.strip_edges()
  _install_appimage_name = appimage_name.strip_edges()
  _install_expected_sha256 = ""
  _install_target_path = target
  _install_tmp_path = target + ".update.tmp"
  if FileAccess.file_exists(_install_tmp_path):
    DirAccess.remove_absolute(_install_tmp_path)

  var headers := PackedStringArray(["User-Agent: SpeedRunner/%s" % get_current_version()])
  if not checksums_url.strip_edges().is_empty():
    _install_stage = "checksums"
    _dl_http.download_file = ""
    var err := _dl_http.request(checksums_url.strip_edges(), headers)
    if err != OK:
      _finish_install(false, "Could not download SHA256SUMS.txt (error %d)." % err)
    return err

  return _start_appimage_binary_download()


func _start_appimage_binary_download() -> Error:
  _install_stage = "appimage"
  _dl_http.download_file = _install_tmp_path
  var headers := PackedStringArray(["User-Agent: SpeedRunner/%s" % get_current_version()])
  var err := _dl_http.request(_install_appimage_url, headers)
  if err != OK:
    _finish_install(false, "Could not start AppImage download (error %d)." % err)
  return err


func _on_install_request_completed(
    result: int,
    response_code: int,
    _headers: PackedStringArray,
    body: PackedByteArray
) -> void:
  if not _installing:
    return

  if result != HTTPRequest.RESULT_SUCCESS:
    _finish_install(false, "Network error (code %d)." % result)
    return

  if response_code < 200 or response_code >= 300:
    _finish_install(false, "Server returned HTTP %d." % response_code)
    return

  if _install_stage == "checksums":
    var text := body.get_string_from_utf8()
    _install_expected_sha256 = parse_sha256_for_asset(text, _install_appimage_name)
    _start_appimage_binary_download()
    return

  if _install_stage == "appimage":
    var res := replace_appimage_file(_install_tmp_path, _install_target_path, _install_expected_sha256)
    if bool(res.get("ok", false)):
      _finish_install(true, "")
    else:
      _finish_install(false, str(res.get("error", "Update failed.")))


func _finish_install(ok: bool, message: String) -> void:
  var target := _install_target_path
  if not ok and not _install_tmp_path.is_empty() and FileAccess.file_exists(_install_tmp_path):
    DirAccess.remove_absolute(_install_tmp_path)
  if _dl_http != null:
    _dl_http.download_file = ""
  _installing = false
  _install_stage = ""
  update_install_finished.emit(ok, message, target)


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
  _busy = false
  var current := get_current_version()

  if result != HTTPRequest.RESULT_SUCCESS:
    check_completed.emit({
      "ok": false,
      "update_available": false,
      "current_version": current,
      "latest_version": "",
      "release_url": RELEASES_PAGE_URL,
      "release_name": "",
      "appimage_url": "",
      "appimage_name": "",
      "checksums_url": "",
      "error": "Network error (%d)" % result,
    })
    return

  if response_code == 404:
    check_completed.emit({
      "ok": true,
      "update_available": false,
      "current_version": current,
      "latest_version": current,
      "release_url": RELEASES_PAGE_URL,
      "release_name": "",
      "appimage_url": "",
      "appimage_name": "",
      "checksums_url": "",
      "error": "",
    })
    return

  if response_code < 200 or response_code >= 300:
    check_completed.emit({
      "ok": false,
      "update_available": false,
      "current_version": current,
      "latest_version": "",
      "release_url": RELEASES_PAGE_URL,
      "release_name": "",
      "appimage_url": "",
      "appimage_name": "",
      "checksums_url": "",
      "error": "HTTP %d" % response_code,
    })
    return

  var text := body.get_string_from_utf8()
  var parsed: Variant = JSON.parse_string(text)
  if not (parsed is Dictionary):
    check_completed.emit({
      "ok": false,
      "update_available": false,
      "current_version": current,
      "latest_version": "",
      "release_url": RELEASES_PAGE_URL,
      "release_name": "",
      "appimage_url": "",
      "appimage_name": "",
      "checksums_url": "",
      "error": "Invalid JSON response",
    })
    return

  var data: Dictionary = parsed
  var tag := str(data.get("tag_name", "")).strip_edges()
  var latest := tag.substr(1) if (tag.begins_with("v") or tag.begins_with("V")) else tag
  var rel_url := str(data.get("html_url", RELEASES_PAGE_URL)).strip_edges()
  if rel_url.is_empty():
    rel_url = RELEASES_PAGE_URL
  var rel_name := str(data.get("name", tag)).strip_edges()

  var appimage_url := ""
  var appimage_name := ""
  var checksums_url := ""
  var assets_raw: Variant = data.get("assets", [])
  if assets_raw is Array:
    for item in (assets_raw as Array):
      if not (item is Dictionary):
        continue
      var asset: Dictionary = item
      var aname := str(asset.get("name", "")).strip_edges()
      var aurl := str(asset.get("browser_download_url", "")).strip_edges()
      if aurl.is_empty():
        continue
      var low := aname.to_lower()
      if low == "sha256sums.txt":
        checksums_url = aurl
      elif low.ends_with(".appimage") and (low.contains("x86_64") or low.contains("amd64") or appimage_url.is_empty()):
        appimage_url = aurl
        appimage_name = aname

  check_completed.emit({
    "ok": true,
    "update_available": not latest.is_empty() and is_newer_version(latest, current),
    "current_version": current,
    "latest_version": latest if not latest.is_empty() else current,
    "release_url": rel_url,
    "release_name": rel_name,
    "appimage_url": appimage_url,
    "appimage_name": appimage_name,
    "checksums_url": checksums_url,
    "error": "",
  })
