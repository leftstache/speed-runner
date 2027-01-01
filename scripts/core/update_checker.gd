class_name UpdateChecker
extends Node


signal check_completed(result: Dictionary)

const GITHUB_REPO := "leftstache/speed-runner"
const RELEASES_API_URL := "https://api.github.com/repos/leftstache/speed-runner/releases/latest"
const RELEASES_PAGE_URL := "https://github.com/leftstache/speed-runner/releases"

var _http: HTTPRequest = null
var _busy: bool = false


func _ready() -> void:
  _http = HTTPRequest.new()
  _http.name = "UpdateHttpRequest"
  _http.timeout = 12.0
  _http.request_completed.connect(_on_request_completed)
  add_child(_http)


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


func is_checking() -> bool:
  return _busy


func check_for_updates() -> Error:
  if _busy or _http == null:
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
      "error": "HTTP request failed (%d)" % err,
    })
  return err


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

  check_completed.emit({
    "ok": true,
    "update_available": not latest.is_empty() and is_newer_version(latest, current),
    "current_version": current,
    "latest_version": latest if not latest.is_empty() else current,
    "release_url": rel_url,
    "release_name": rel_name,
    "error": "",
  })
