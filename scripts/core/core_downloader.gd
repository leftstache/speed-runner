class_name CoreDownloader
extends Node


signal download_started(core_id: String, url: String)
signal download_progress(core_id: String, downloaded_bytes: int, total_bytes: int)
signal download_finished(core_id: String, ok: bool, message: String)

const BUILDBOT_BASE := "https://buildbot.libretro.com/nightly"
const TEMP_ZIP_PATH := "user://tmp_core_download.zip"

const CORE_CATALOG: Array[Dictionary] = [
  {
    "id": "fceumm",
    "name": "FCEUmm",
    "system": "NES",
    "recommended": true,
    "license": "GPLv2",
    "notes": "Default NES core. Fast, accurate, great save-state & RAM support.",
  },
  {
    "id": "nestopia",
    "name": "Nestopia UE",
    "system": "NES",
    "recommended": false,
    "license": "GPLv2",
    "notes": "High-accuracy alternative NES core.",
  },
  {
    "id": "mesen",
    "name": "Mesen",
    "system": "NES",
    "recommended": false,
    "license": "GPLv3",
    "notes": "Cycle-accurate NES core (heavier CPU usage).",
  },
  {
    "id": "snes9x",
    "name": "Snes9x",
    "system": "SNES",
    "recommended": true,
    "license": "Non-commercial",
    "notes": "Default SNES core. Fast, widely compatible, reliable save states.",
  },
  {
    "id": "bsnes",
    "name": "bsnes",
    "system": "SNES",
    "recommended": false,
    "license": "GPLv3",
    "notes": "High-accuracy alternative SNES core.",
  },
  {
    "id": "gambatte",
    "name": "Gambatte",
    "system": "GB / GBC",
    "recommended": true,
    "license": "GPLv2",
    "notes": "Default Game Boy & Game Boy Color core. Fast and accurate.",
  },
  {
    "id": "sameboy",
    "name": "SameBoy",
    "system": "GB / GBC",
    "recommended": false,
    "license": "MIT",
    "notes": "Highly accurate MIT-licensed GB / GBC core.",
  },
]

var _http: HTTPRequest
var _active_core_id: String = ""
var _downloading: bool = false


func _ready() -> void:
  _http = HTTPRequest.new()
  _http.use_threads = true
  _http.timeout = 60.0
  _http.request_completed.connect(_on_request_completed)
  add_child(_http)


func _process(_delta: float) -> void:
  if not _downloading or _http == null:
    return
  var downloaded := _http.get_downloaded_bytes()
  var total := _http.get_body_size()
  download_progress.emit(_active_core_id, downloaded, total)


func is_downloading() -> bool:
  return _downloading


func get_active_core_id() -> String:
  return _active_core_id


static func normalize_core_id(core_name: String) -> String:
  var clean := core_name.strip_edges().get_file().to_lower()
  for ext in [".so", ".dll", ".dylib"]:
    if clean.ends_with(ext):
      clean = clean.substr(0, clean.length() - ext.length())
      break
  if clean.ends_with("_libretro"):
    clean = clean.substr(0, clean.length() - "_libretro".length())
  return clean


static func get_core_info(core_name: String) -> Dictionary:
  var id := normalize_core_id(core_name)
  if id.is_empty():
    return {}
  for entry in CORE_CATALOG:
    if str(entry.get("id", "")).to_lower() == id:
      return entry
  return {}


static func is_known_core(core_name: String) -> bool:
  return not get_core_info(core_name).is_empty()


static func get_platform_subpath() -> String:
  var arch := Engine.get_architecture_name().to_lower()
  match OS.get_name():
    "Windows":
      return "windows/%s" % ("x86" if arch == "x86_32" else "x86_64")
    "macOS":
      return "apple/osx/%s" % ("arm64" if arch == "arm64" else "x86_64")
    _:
      if arch == "arm64" or arch == "aarch64":
        return "linux/arm64"
      return "linux/x86_64"


static func get_buildbot_url(core_id: String) -> String:
  var filename := CoreResolver.get_core_filename(core_id)
  return "%s/%s/latest/%s.zip" % [BUILDBOT_BASE, get_platform_subpath(), filename]


static func get_installed_info(core_id: String) -> Dictionary:
  var filename := CoreResolver.get_core_filename(core_id)
  var managed_path := CoreResolver.get_cores_dir().path_join(filename)
  if FileAccess.file_exists(managed_path):
    return {
      "installed": true,
      "managed": true,
      "path": managed_path,
      "size": _file_size(managed_path),
    }
  var resolved := CoreResolver.resolve_core_path(core_id)
  if not resolved.is_empty():
    return {
      "installed": true,
      "managed": false,
      "path": resolved,
      "size": _file_size(resolved),
    }
  return {
    "installed": false,
    "managed": false,
    "path": "",
    "size": 0,
  }


static func remove_core(core_id: String) -> Error:
  var filename := CoreResolver.get_core_filename(core_id)
  var managed_path := CoreResolver.get_cores_dir().path_join(filename)
  if not FileAccess.file_exists(managed_path):
    return ERR_FILE_NOT_FOUND
  return DirAccess.remove_absolute(managed_path)


func download_core(core_id: String) -> Error:
  if _downloading:
    return ERR_BUSY
  var clean_id := core_id.strip_edges().to_lower()
  if clean_id.is_empty():
    return ERR_INVALID_PARAMETER

  var url := get_buildbot_url(clean_id)
  var global_tmp := ProjectSettings.globalize_path(TEMP_ZIP_PATH)
  if FileAccess.file_exists(global_tmp):
    DirAccess.remove_absolute(global_tmp)

  _http.download_file = TEMP_ZIP_PATH
  var err := _http.request(url, ["User-Agent: SpeedRunner/1.0"])
  if err != OK:
    return err

  _active_core_id = clean_id
  _downloading = true
  download_started.emit(clean_id, url)
  return OK


func cancel() -> void:
  if not _downloading:
    return
  var core_id := _active_core_id
  _http.cancel_request()
  _downloading = false
  _active_core_id = ""
  _cleanup_temp_zip()
  download_finished.emit(core_id, false, "Download canceled.")


func _on_request_completed(
    result: int,
    response_code: int,
    _headers: PackedStringArray,
    _body: PackedByteArray
) -> void:
  var core_id := _active_core_id
  _downloading = false
  _active_core_id = ""

  if result != HTTPRequest.RESULT_SUCCESS:
    _cleanup_temp_zip()
    download_finished.emit(core_id, false, "Network error (code %d)." % result)
    return

  if response_code < 200 or response_code >= 300:
    _cleanup_temp_zip()
    download_finished.emit(core_id, false, "Server returned HTTP %d." % response_code)
    return

  var extract_res := _extract_downloaded_core(core_id)
  _cleanup_temp_zip()
  download_finished.emit(core_id, bool(extract_res["ok"]), str(extract_res["message"]))


func _extract_downloaded_core(core_id: String) -> Dictionary:
  var global_zip := ProjectSettings.globalize_path(TEMP_ZIP_PATH)
  var zip := ZIPReader.new()
  var open_err := zip.open(global_zip)
  if open_err != OK:
    return { "ok": false, "message": "Downloaded archive is invalid (error %d)." % open_err }

  var expected_name := CoreResolver.get_core_filename(core_id)
  var target_entry := ""
  if zip.file_exists(expected_name):
    target_entry = expected_name
  else:
    var ext := "." + CoreResolver.get_core_extension()
    for fname in zip.get_files():
      if fname.to_lower().ends_with(ext):
        target_entry = fname
        break

  if target_entry.is_empty():
    zip.close()
    return { "ok": false, "message": "Archive did not contain '%s'." % expected_name }

  var core_bytes := zip.read_file(target_entry)
  zip.close()
  if core_bytes.is_empty():
    return { "ok": false, "message": "Extracted core file was empty." }

  var cores_dir := CoreResolver.get_cores_dir()
  var mk_err := DirAccess.make_dir_recursive_absolute(cores_dir)
  if mk_err != OK:
    return { "ok": false, "message": "Could not create cores directory (%d)." % mk_err }

  var final_path := cores_dir.path_join(expected_name)
  var tmp_path := final_path + ".tmp"
  var out := FileAccess.open(tmp_path, FileAccess.WRITE)
  if out == null:
    return { "ok": false, "message": "Could not write core file to %s." % cores_dir }
  out.store_buffer(core_bytes)
  out.close()

  var rename_err := DirAccess.rename_absolute(tmp_path, final_path)
  if rename_err != OK:
    DirAccess.remove_absolute(tmp_path)
    return { "ok": false, "message": "Could not finalize core install (%d)." % rename_err }

  return {
    "ok": true,
    "message": "Installed %s (%s)" % [expected_name, RomLibrary.format_bytes(core_bytes.size())],
  }


static func _cleanup_temp_zip() -> void:
  var global_tmp := ProjectSettings.globalize_path(TEMP_ZIP_PATH)
  if FileAccess.file_exists(global_tmp):
    DirAccess.remove_absolute(global_tmp)


static func _file_size(path: String) -> int:
  var f := FileAccess.open(path, FileAccess.READ)
  if f == null:
    return 0
  var s := f.get_length()
  f.close()
  return s
