class_name LocaleManager
extends RefCounted


const LOCALES_DIR := "res://assets/locales"
const DEFAULT_LOCALE := "en"

var _active_locale: String = DEFAULT_LOCALE
var _fallback_strings: Dictionary = {}
var _active_strings: Dictionary = {}
var _available_locales: Array[Dictionary] = []


func _init() -> void:
  reload_locales()


func reload_locales() -> void:
  _available_locales.clear()
  _fallback_strings = _load_locale_dict(DEFAULT_LOCALE)
  _scan_available_locales()
  set_locale(_active_locale)


func _scan_available_locales() -> void:
  var found: Dictionary = {}
  var dir := DirAccess.open(LOCALES_DIR)
  if dir != null:
    dir.list_dir_begin()
    var fname := dir.get_next()
    while not fname.is_empty():
      if not dir.current_is_dir() and fname.to_lower().ends_with(".json"):
        var code := fname.get_basename().strip_edges().to_lower()
        if not code.is_empty():
          var data := _load_locale_dict(code)
          var display_name := str(data.get("_meta_name", code.to_upper())).strip_edges()
          if display_name.is_empty():
            display_name = code.to_upper()
          found[code] = display_name
      fname = dir.get_next()
    dir.list_dir_end()

  if not found.has(DEFAULT_LOCALE):
    found[DEFAULT_LOCALE] = "English"

  var codes: Array[String] = []
  for c in found.keys():
    codes.append(str(c))
  codes.sort_custom(func(a: String, b: String) -> bool:
    if a == DEFAULT_LOCALE:
      return true
    if b == DEFAULT_LOCALE:
      return false
    return a < b
  )
  for c in codes:
    _available_locales.append({
      "code": c,
      "name": str(found[c]),
    })


func _load_locale_dict(code: String) -> Dictionary:
  var clean := code.strip_edges().to_lower()
  if clean.is_empty():
    clean = DEFAULT_LOCALE
  var path := LOCALES_DIR.path_join("%s.json" % clean)
  if not FileAccess.file_exists(path):
    return {}
  var text := FileAccess.get_file_as_string(path)
  var parsed: Variant = JSON.parse_string(text)
  if parsed is Dictionary:
    return parsed
  return {}


func get_locale() -> String:
  return _active_locale


func get_available_locales() -> Array[Dictionary]:
  return _available_locales.duplicate(true)


func has_locale(code: String) -> bool:
  var clean := code.strip_edges().to_lower()
  for item in _available_locales:
    if str(item["code"]) == clean:
      return true
  return false


func set_locale(code: String) -> String:
  var clean := code.strip_edges().to_lower()
  if clean.is_empty() or not has_locale(clean):
    clean = DEFAULT_LOCALE
  _active_locale = clean
  if clean == DEFAULT_LOCALE:
    _active_strings = _fallback_strings
  else:
    _active_strings = _load_locale_dict(clean)
  return _active_locale


func translate(key: String, args: Array = []) -> String:
  var raw := ""
  if _active_strings.has(key):
    raw = str(_active_strings[key])
  elif _fallback_strings.has(key):
    raw = str(_fallback_strings[key])
  else:
    raw = key
  if args.is_empty():
    return raw
  return raw % args
