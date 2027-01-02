class_name CoreResolver
extends RefCounted


static func get_app_data_dir() -> String:
  return OS.get_data_dir().path_join("speed-runner")


static func get_cores_dir() -> String:
  return get_app_data_dir().path_join("cores")


static func get_system_dir() -> String:
  var dir_path := get_app_data_dir().path_join("system")
  DirAccess.make_dir_recursive_absolute(dir_path)
  return dir_path


static func get_save_dir() -> String:
  var dir_path := get_app_data_dir().path_join("saves")
  DirAccess.make_dir_recursive_absolute(dir_path)
  return dir_path


static func get_patch_cache_dir() -> String:
  var dir_path := get_app_data_dir().path_join("patch-cache")
  DirAccess.make_dir_recursive_absolute(dir_path)
  return dir_path


static func get_core_extension() -> String:
  match OS.get_name():
    "Windows":
      return "dll"
    "macOS":
      return "dylib"
    _:
      return "so"


static func get_core_filename(core_name: String) -> String:
  var clean := core_name.strip_edges()
  if clean.ends_with("_libretro." + get_core_extension()):
    return clean
  if clean.ends_with("_libretro"):
    return "%s.%s" % [clean, get_core_extension()]
  return "%s_libretro.%s" % [clean, get_core_extension()]


static func infer_core_for_rom(rom_path: String) -> String:
  var ext := rom_path.get_extension().to_lower()
  match ext:
    "sfc", "smc":
      return "snes9x"
    "gb", "gbc":
      return "gambatte"
    _:
      return "fceumm"


static func resolve_core_path(core_name: String) -> String:
  var filename := get_core_filename(core_name)
  var candidates: PackedStringArray = [
    get_cores_dir().path_join(filename),
    ProjectSettings.globalize_path("user://cores").path_join(filename),
    OS.get_executable_path().get_base_dir().path_join("cores").path_join(filename),
  ]

  if OS.get_name() == "Linux":
    var home := OS.get_environment("HOME")
    if not home.is_empty():
      candidates.append(home.path_join(".config/retroarch/cores").path_join(filename))
    candidates.append("/usr/lib/libretro".path_join(filename))
    candidates.append("/usr/lib/x86_64-linux-gnu/libretro".path_join(filename))

  for path in candidates:
    if FileAccess.file_exists(path):
      return path
  return ""
