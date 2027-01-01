class_name PlaylistData
extends RefCounted


var id: String = ""
var name: String = ""
var details: String = ""
var collection_path: String = ""
var challenge_refs: Array[String] = []

var gold_time_seconds: float = -1.0
var silver_time_seconds: float = -1.0
var bronze_time_seconds: float = -1.0


func get_score_key() -> String:
  var clean := collection_path.strip_edges().simplify_path()
  while clean.length() > 1 and (clean.ends_with("/") or clean.ends_with("\\")):
    clean = clean.substr(0, clean.length() - 1)
  var slug := id.strip_edges()
  if slug.is_empty():
    slug = ChallengeExporter.slugify(name)
  if not clean.is_empty():
    return "%s::playlist::%s" % [clean, slug]
  return "playlist::%s" % slug


func has_medals() -> bool:
  return gold_time_seconds > 0.0 or silver_time_seconds > 0.0 or bronze_time_seconds > 0.0


func get_medal_for_time_ms(time_ms: int) -> String:
  if not has_medals() or time_ms < 0:
    return ""
  if gold_time_seconds > 0.0 and time_ms <= int(round(gold_time_seconds * 1000.0)):
    return "gold"
  if silver_time_seconds > 0.0 and time_ms <= int(round(silver_time_seconds * 1000.0)):
    return "silver"
  if bronze_time_seconds > 0.0 and time_ms <= int(round(bronze_time_seconds * 1000.0)):
    return "bronze"
  return ""


func has_earned_medal(tier: String, best_time_ms: int) -> bool:
  if best_time_ms < 0:
    return false
  match tier.strip_edges().to_lower():
    "gold":
      return gold_time_seconds > 0.0 and best_time_ms <= int(round(gold_time_seconds * 1000.0))
    "silver":
      return silver_time_seconds > 0.0 and best_time_ms <= int(round(silver_time_seconds * 1000.0))
    "bronze":
      return bronze_time_seconds > 0.0 and best_time_ms <= int(round(bronze_time_seconds * 1000.0))
    _:
      return false


func get_discovered_medal_for_time_ms(time_ms: int, best_time_ms: int) -> String:
  if not has_medals() or time_ms < 0 or best_time_ms < 0:
    return ""
  if has_earned_medal("gold", best_time_ms) and time_ms <= int(round(gold_time_seconds * 1000.0)):
    return "gold"
  if has_earned_medal("silver", best_time_ms) and time_ms <= int(round(silver_time_seconds * 1000.0)):
    return "silver"
  if has_earned_medal("bronze", best_time_ms) and time_ms <= int(round(bronze_time_seconds * 1000.0)):
    return "bronze"
  return ""


func resolve_challenges(all_challenges: Array[ChallengeData]) -> Dictionary:
  var by_id: Dictionary = {}
  var by_stem: Dictionary = {}
  var by_name: Dictionary = {}
  var by_slug: Dictionary = {}

  for ch in all_challenges:
    var id_key := ch.id.strip_edges().to_lower()
    if not id_key.is_empty() and not by_id.has(id_key):
      by_id[id_key] = ch
    var fname := ch.file_path.get_file().to_lower()
    if fname.ends_with(".challenge"):
      fname = fname.substr(0, fname.length() - 10)
    if not fname.is_empty() and not by_stem.has(fname):
      by_stem[fname] = ch
    var nkey := ch.name.strip_edges().to_lower()
    if not nkey.is_empty() and not by_name.has(nkey):
      by_name[nkey] = ch
    var skey := ChallengeExporter.slugify(ch.name).to_lower()
    if not skey.is_empty() and not by_slug.has(skey):
      by_slug[skey] = ch

  var resolved: Array[ChallengeData] = []
  var missing: Array[String] = []
  for raw_ref in challenge_refs:
    var clean := raw_ref.strip_edges()
    if clean.is_empty():
      continue
    var low := clean.to_lower()
    var stem := low.substr(0, low.length() - 10) if low.ends_with(".challenge") else low
    var found: ChallengeData = null
    if by_id.has(stem):
      found = by_id[stem]
    elif by_stem.has(stem):
      found = by_stem[stem]
    elif by_name.has(low):
      found = by_name[low]
    elif by_slug.has(stem):
      found = by_slug[stem]
    if found != null:
      resolved.append(found)
    else:
      missing.append(clean)

  return {
    "challenges": resolved,
    "missing_refs": missing,
  }


static func build_composite_icon(challenges: Array[ChallengeData], cell_size: int = 64) -> ImageTexture:
  var icons: Array[Image] = []
  var limit := mini(4, challenges.size())
  for i in range(limit):
    var ch := challenges[i]
    if ch == null:
      continue
    var tex: Texture2D = ch.icon_texture if ch.icon_texture != null else ch.banner_texture
    if tex == null:
      continue
    var img := tex.get_image()
    if img != null and not img.is_empty():
      var copy := img.duplicate() as Image
      if copy.get_format() != Image.FORMAT_RGBA8:
        copy.convert(Image.FORMAT_RGBA8)
      icons.append(copy)

  if icons.is_empty():
    return null

  const GAP := 2
  var total_size := cell_size * 2 + GAP
  var canvas := Image.create(total_size, total_size, false, Image.FORMAT_RGBA8)
  canvas.fill(Color("#0c0f17"))

  if icons.size() == 1:
    _blit_aspect_fit(canvas, icons[0], Rect2i(0, 0, total_size, total_size))
    return ImageTexture.create_from_image(canvas)

  var cells := [
    Rect2i(0, 0, cell_size, cell_size),
    Rect2i(cell_size + GAP, 0, cell_size, cell_size),
    Rect2i(0, cell_size + GAP, cell_size, cell_size),
    Rect2i(cell_size + GAP, cell_size + GAP, cell_size, cell_size),
  ]

  for idx in range(4):
    var rect: Rect2i = cells[idx]
    canvas.fill_rect(rect, Color("#151926"))
    if idx < icons.size():
      _blit_aspect_fit(canvas, icons[idx], rect)

  return ImageTexture.create_from_image(canvas)


static func _blit_aspect_fit(dest: Image, src: Image, target_rect: Rect2i) -> void:
  var sw := src.get_width()
  var sh := src.get_height()
  if sw <= 0 or sh <= 0 or target_rect.size.x <= 0 or target_rect.size.y <= 0:
    return
  var scale := minf(float(target_rect.size.x) / float(sw), float(target_rect.size.y) / float(sh))
  var dw := maxi(1, int(roundf(float(sw) * scale)))
  var dh := maxi(1, int(roundf(float(sh) * scale)))
  var resized := src.duplicate() as Image
  resized.resize(dw, dh, Image.INTERPOLATE_NEAREST)
  var dx := target_rect.position.x + int((target_rect.size.x - dw) / 2.0)
  var dy := target_rect.position.y + int((target_rect.size.y - dh) / 2.0)
  dest.blit_rect(resized, Rect2i(0, 0, dw, dh), Vector2i(dx, dy))
