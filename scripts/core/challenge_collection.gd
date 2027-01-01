class_name ChallengeCollection
extends RefCounted


const MANIFEST_FILENAME := "challenge-collection.yml"
const MANIFEST_ALT_FILENAME := "challenge-collection.yaml"
const ICON_FILENAME := "icon.png"

var path: String = ""
var is_default: bool = false
var is_git_repo: bool = false
var exists: bool = false
var has_manifest: bool = false

var name: String = ""
var version: String = ""
var author: String = ""
var description: String = ""
var icon_texture: Texture2D = null
var playlists: Array[PlaylistData] = []


static func is_git_repository(dir_path: String) -> bool:
  var clean := dir_path.strip_edges().simplify_path()
  if clean.is_empty() or not DirAccess.dir_exists_absolute(clean):
    return false
  var git_marker := clean.path_join(".git")
  return DirAccess.dir_exists_absolute(git_marker) or FileAccess.file_exists(git_marker)


static func normalize_git_url(raw_input: String) -> Dictionary:
  var cleaned := raw_input.strip_edges()
  if cleaned.is_empty():
    return { "ok": false, "error": "Enter a public Git repository URL (e.g. https://github.com/user/repo)." }
  if cleaned.begins_with("-"):
    return { "ok": false, "error": "Invalid repository URL." }
  if cleaned.contains(" ") or cleaned.contains("\t") or cleaned.contains("\n"):
    return { "ok": false, "error": "Repository URL cannot contain spaces." }

  var clone_url := cleaned
  var has_scheme := cleaned.begins_with("https://") \
    or cleaned.begins_with("http://") \
    or cleaned.begins_with("git://") \
    or cleaned.begins_with("ssh://") \
    or cleaned.begins_with("file://") \
    or cleaned.begins_with("git@")

  if not has_scheme:
    # Support GitHub NAME/REPO shorthand (e.g. NAME/REPO -> https://github.com/NAME/REPO)
    var parts := cleaned.split("/", false)
    if parts.size() == 2 and not parts[0].is_empty() and not parts[1].is_empty() and not parts[0].contains(":"):
      clone_url = "https://github.com/%s/%s" % [parts[0], parts[1]]
    else:
      return { "ok": false, "error": "Use a full URL (https://github.com/NAME/REPO) or NAME/REPO shorthand." }

  # Extract repository name from the last path segment
  var tail := clone_url
  while tail.ends_with("/"):
    tail = tail.substr(0, tail.length() - 1)
  var slash_idx := tail.rfind("/")
  var colon_idx := tail.rfind(":")
  var sep_idx := maxi(slash_idx, colon_idx)
  var raw_name := tail.substr(sep_idx + 1) if sep_idx >= 0 else tail
  if raw_name.to_lower().ends_with(".git"):
    raw_name = raw_name.substr(0, raw_name.length() - 4)

  var safe_name := _sanitize_folder_name(raw_name)
  if safe_name.is_empty():
    return { "ok": false, "error": "Could not determine repository name from URL." }

  return {
    "ok": true,
    "clone_url": clone_url,
    "repo_name": safe_name,
    "error": "",
  }


static func _sanitize_folder_name(raw_name: String) -> String:
  var out := ""
  for i in range(raw_name.length()):
    var ch := raw_name[i]
    var code := ch.unicode_at(0)
    var is_alnum := (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122)
    if is_alnum or ch == "-" or ch == "_" or ch == ".":
      out += ch
    else:
      out += "-"
  out = out.strip_edges()
  while out.begins_with(".") or out.begins_with("-"):
    out = out.substr(1)
  while out.ends_with(".") or out.ends_with("-"):
    out = out.substr(0, out.length() - 1)
  return out


static func git_clone_collection(raw_url: String, challenges_root: String) -> Dictionary:
  var norm := normalize_git_url(raw_url)
  if not bool(norm.get("ok", false)):
    return norm

  var clone_url: String = str(norm["clone_url"])
  var repo_name: String = str(norm["repo_name"])
  var clean_root := challenges_root.strip_edges().simplify_path()
  if clean_root.is_empty():
    return { "ok": false, "error": "Invalid challenges directory." }

  var mk_err := DirAccess.make_dir_recursive_absolute(clean_root)
  if mk_err != OK:
    return { "ok": false, "error": "Could not create challenges folder (%d)." % mk_err }

  var dest_dir := clean_root.path_join(repo_name)
  if DirAccess.dir_exists_absolute(dest_dir):
    if is_git_repository(dest_dir):
      var pull_res := git_pull_collection(dest_dir)
      pull_res["already_cloned"] = true
      return pull_res
    # Avoid clobbering an unrelated non-git directory
    var suffix := 2
    while DirAccess.dir_exists_absolute(clean_root.path_join("%s-%d" % [repo_name, suffix])):
      suffix += 1
    dest_dir = clean_root.path_join("%s-%d" % [repo_name, suffix])

  var output: Array = []
  var args := PackedStringArray([
    "-c", "credential.helper=",
    "-c", "core.askPass=",
    "clone", "--",
    clone_url,
    dest_dir,
  ])
  var rc := OS.execute("git", args, output, true)
  var combined := "\n".join(PackedStringArray(output)).strip_edges()
  if rc != 0:
    if DirAccess.dir_exists_absolute(dest_dir) and not is_git_repository(dest_dir):
      RomLibrary._remove_dir_recursive(dest_dir)
    var err_msg := combined if not combined.is_empty() else "git clone failed (exit code %d)" % rc
    return { "ok": false, "path": "", "output": combined, "error": err_msg }

  return {
    "ok": true,
    "path": dest_dir,
    "repo_name": dest_dir.get_file(),
    "already_cloned": false,
    "output": combined,
    "error": "",
  }


static func git_pull_collection(dir_path: String) -> Dictionary:
  var clean := dir_path.strip_edges().simplify_path()
  if not is_git_repository(clean):
    return { "ok": false, "path": clean, "output": "", "error": "Not a git repository: %s" % clean }

  var output: Array = []
  var args := PackedStringArray([
    "-C", clean,
    "-c", "credential.helper=",
    "-c", "core.askPass=",
    "pull", "--ff-only",
  ])
  var rc := OS.execute("git", args, output, true)
  var combined := "\n".join(PackedStringArray(output)).strip_edges()
  if rc != 0:
    var err_msg := combined if not combined.is_empty() else "git pull failed (exit code %d)" % rc
    return { "ok": false, "path": clean, "output": combined, "error": err_msg }

  return {
    "ok": true,
    "path": clean,
    "output": combined,
    "error": "",
  }


static func load_from_directory(dir_path: String, default_dir: String = "", locale_code: String = "") -> ChallengeCollection:
  var col := ChallengeCollection.new()
  var clean := dir_path.strip_edges().simplify_path()
  while clean.length() > 1 and (clean.ends_with("/") or clean.ends_with("\\")):
    clean = clean.substr(0, clean.length() - 1)

  var clean_default := default_dir.strip_edges().simplify_path()
  while clean_default.length() > 1 and (clean_default.ends_with("/") or clean_default.ends_with("\\")):
    clean_default = clean_default.substr(0, clean_default.length() - 1)

  col.path = clean
  col.is_default = (not clean_default.is_empty() and clean == clean_default)
  col.exists = DirAccess.dir_exists_absolute(clean)
  col.is_git_repo = col.exists and is_git_repository(clean)

  # Default display name fallback if no challenge-collection.yml provides one
  if col.is_default:
    col.name = "Default Collection"
  else:
    var folder_name := clean.get_file()
    col.name = folder_name if not folder_name.is_empty() else clean

  if not col.exists:
    return col

  # Parse optional challenge-collection.yml (or .yaml)
  var manifest_path := clean.path_join(MANIFEST_FILENAME)
  if not FileAccess.file_exists(manifest_path):
    var alt_path := clean.path_join(MANIFEST_ALT_FILENAME)
    if FileAccess.file_exists(alt_path):
      manifest_path = alt_path

  if FileAccess.file_exists(manifest_path):
    var text := FileAccess.get_file_as_string(manifest_path)
    var parsed: Variant = MiniYamlParser.parse(text)
    if parsed is Dictionary:
      var root: Dictionary = parsed
      col.has_manifest = true
      var parsed_name := ChallengeLoader.resolve_localized_field(root, "name", locale_code, "")
      if not parsed_name.is_empty():
        col.name = parsed_name
      col.version = str(root.get("version", "")).strip_edges()
      col.author = str(root.get("author", "")).strip_edges()
      var desc := ChallengeLoader.resolve_localized_field(root, "description", locale_code, "")
      if desc.is_empty():
        desc = ChallengeLoader.resolve_localized_field(root, "details", locale_code, "")
      col.description = desc
      col.playlists = _parse_playlists(root, col.path, locale_code)

  # Load optional root icon.png
  var icon_path := clean.path_join(ICON_FILENAME)
  if FileAccess.file_exists(icon_path):
    var bytes := FileAccess.get_file_as_bytes(icon_path)
    if not bytes.is_empty():
      var img := Image.new()
      if img.load_png_from_buffer(bytes) == OK:
        col.icon_texture = ImageTexture.create_from_image(img)

  return col


static func _parse_playlists(root: Dictionary, collection_path: String, locale_code: String = "") -> Array[PlaylistData]:
  var out: Array[PlaylistData] = []
  var raw_list: Variant = root.get("playlist", root.get("playlists", []))
  if not (raw_list is Array):
    return out

  var used_ids: Dictionary = {}
  for idx in range(raw_list.size()):
    var item: Variant = raw_list[idx]
    if not (item is Dictionary):
      continue
    var entry: Dictionary = item
    var base_name := str(entry.get("name", "")).strip_edges()
    var pname := ChallengeLoader.resolve_localized_field(entry, "name", locale_code, base_name)
    if pname.is_empty():
      pname = "Super Challenge %d" % (idx + 1)

    var base_id := str(entry.get("id", "")).strip_edges()
    if base_id.is_empty():
      base_id = ChallengeExporter.slugify(base_name if not base_name.is_empty() else pname)
    if base_id.is_empty():
      base_id = "playlist-%d" % (idx + 1)
    var unique_id := base_id
    var suffix := 2
    while used_ids.has(unique_id):
      unique_id = "%s-%d" % [base_id, suffix]
      suffix += 1
    used_ids[unique_id] = true

    var pl := PlaylistData.new()
    pl.id = unique_id
    pl.name = pname
    var pdetails := ChallengeLoader.resolve_localized_field(entry, "details", locale_code, "")
    if pdetails.is_empty():
      pdetails = ChallengeLoader.resolve_localized_field(entry, "description", locale_code, "")
    pl.details = pdetails
    pl.collection_path = collection_path

    var raw_medals: Variant = entry.get("medals", {})
    if raw_medals is Dictionary:
      var medals_dict: Dictionary = raw_medals
      if medals_dict.has("gold") and medals_dict["gold"] != null:
        pl.gold_time_seconds = ChallengeLoader.parse_duration_seconds(str(medals_dict["gold"]))
      if medals_dict.has("silver") and medals_dict["silver"] != null:
        pl.silver_time_seconds = ChallengeLoader.parse_duration_seconds(str(medals_dict["silver"]))
      if medals_dict.has("bronze") and medals_dict["bronze"] != null:
        pl.bronze_time_seconds = ChallengeLoader.parse_duration_seconds(str(medals_dict["bronze"]))

    var raw_challenges: Variant = entry.get("challenges", [])
    if raw_challenges is Array:
      for raw_ref in raw_challenges:
        var ref := str(raw_ref).strip_edges()
        if not ref.is_empty():
          pl.challenge_refs.append(ref)

    if not pl.challenge_refs.is_empty():
      out.append(pl)

  return out


func get_metadata_summary() -> String:
  var parts: PackedStringArray = []
  if not version.is_empty():
    parts.append("v%s" % version if not version.to_lower().begins_with("v") else version)
  if not author.is_empty():
    parts.append("by %s" % author)
  if is_default:
    parts.append("Default")
  elif is_git_repo:
    parts.append("Git")
  return " · ".join(parts)
