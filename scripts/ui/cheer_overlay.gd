class_name CheerOverlay
extends Control


const PALETTE: Array[Color] = [
  Color("#ffd166"),
  Color("#38d9a9"),
  Color("#4cc9f0"),
  Color("#ff6b6b"),
  Color("#c77dff"),
  Color("#ff9f43"),
]

const SFX_PATHS := {
  "yay": "res://assets/sfx/cheer_yay.wav",
  "cheer": "res://assets/sfx/cheer_cheer.wav",
  "fireworks": "res://assets/sfx/cheer_fireworks.wav",
  "confetti": "res://assets/sfx/cheer_confetti.wav",
}

var _rng := RandomNumberGenerator.new()
var _particles: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_tween: Tween = null

var _sfx_player: AudioStreamPlayer
var _sfx_cache: Dictionary = {}


func _ready() -> void:
  mouse_filter = Control.MOUSE_FILTER_IGNORE
  set_anchors_preset(Control.PRESET_FULL_RECT)
  clip_contents = true
  _rng.randomize()

  _sfx_player = AudioStreamPlayer.new()
  _sfx_player.name = "CheerSfxPlayer"
  _sfx_player.volume_db = -10.0
  add_child(_sfx_player)

  for eff_key in SFX_PATHS:
    _sfx_cache[eff_key] = load(str(SFX_PATHS[eff_key])) as AudioStream

  _toast_panel = PanelContainer.new()
  _toast_panel.name = "CheerToast"
  _toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _toast_panel.visible = false
  var st := StyleBoxFlat.new()
  st.bg_color = Color(0.08, 0.11, 0.18, 0.82)
  st.border_color = Color("#ffd166")
  st.set_border_width_all(2)
  st.set_corner_radius_all(20)
  st.set_content_margin_all(8)
  st.content_margin_left = 18
  st.content_margin_right = 18
  _toast_panel.add_theme_stylebox_override("panel", st)
  _toast_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
  _toast_panel.offset_top = 14
  add_child(_toast_panel)

  _toast_label = Label.new()
  _toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  _toast_label.add_theme_font_size_override("font_size", 16)
  _toast_label.add_theme_color_override("font_color", Color("#ffe599"))
  _toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _toast_panel.add_child(_toast_label)


func clear_effects() -> void:
  _particles.clear()
  _rings.clear()
  if _toast_tween != null and _toast_tween.is_running():
    _toast_tween.kill()
  if _toast_panel != null:
    _toast_panel.visible = false
  queue_redraw()


func trigger_cheer(effect: String, cheer_name: String, muted: bool = false) -> void:
  var eff := effect.strip_edges().to_lower()
  if not _sfx_cache.has(eff):
    eff = "yay"

  if not muted and _sfx_player != null:
    _sfx_player.stream = _sfx_cache[eff]
    _sfx_player.play()

  var w := maxf(240.0, size.x)
  var h := maxf(200.0, size.y)

  match eff:
    "yay":
      _spawn_yay(w, h)
      _show_toast("★  %s  ★" % (cheer_name if not cheer_name.is_empty() else "YAY!"), Color("#ffd166"))
    "cheer":
      _spawn_cheer(w, h)
      _show_toast("♫  %s  ♫" % (cheer_name if not cheer_name.is_empty() else "NICE!"), Color("#38d9a9"))
    "fireworks":
      _spawn_fireworks(w, h)
      _show_toast("✦  %s  ✦" % (cheer_name if not cheer_name.is_empty() else "BOOM!"), Color("#4cc9f0"))
    "confetti":
      _spawn_confetti(w, h)
      _show_toast("◆  %s  ◆" % (cheer_name if not cheer_name.is_empty() else "CELEBRATE!"), Color("#ff9f43"))

  queue_redraw()


func _show_toast(text: String, accent: Color) -> void:
  if _toast_panel == null or _toast_label == null:
    return
  var st := _toast_panel.get_theme_stylebox("panel") as StyleBoxFlat
  if st != null:
    st.border_color = accent
  _toast_label.text = text
  _toast_label.add_theme_color_override("font_color", accent.lightened(0.25))
  _toast_panel.visible = true
  _toast_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)
  _toast_panel.reset_size()
  var pw := _toast_panel.get_combined_minimum_size().x
  _toast_panel.offset_left = -pw * 0.5
  _toast_panel.offset_right = pw * 0.5
  _toast_panel.offset_top = 8.0

  if _toast_tween != null and _toast_tween.is_running():
    _toast_tween.kill()
  _toast_tween = create_tween()
  _toast_tween.set_parallel(true)
  _toast_tween.tween_property(_toast_panel, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
  _toast_tween.tween_property(_toast_panel, "offset_top", 18.0, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
  _toast_tween.chain().tween_interval(1.15)
  _toast_tween.chain().tween_property(_toast_panel, "modulate:a", 0.0, 0.35)
  _toast_tween.chain().tween_callback(func() -> void: _toast_panel.visible = false)


func _spawn_yay(w: float, h: float) -> void:
  # Bright golden & cyan sparkles rising along the top/edges
  for i in range(28):
    var edge_x := _rng.randf_range(24.0, w - 24.0)
    var start_y := _rng.randf_range(h * 0.12, h * 0.32)
    _particles.append({
      "kind": "star",
      "pos": Vector2(edge_x, start_y),
      "vel": Vector2(_rng.randf_range(-45.0, 45.0), _rng.randf_range(-110.0, -35.0)),
      "grav": 90.0,
      "size": _rng.randf_range(5.0, 10.0),
      "rot": _rng.randf_range(0.0, TAU),
      "vrot": _rng.randf_range(-4.0, 4.0),
      "color": PALETTE[i % 3],
      "age": 0.0,
      "life": _rng.randf_range(0.85, 1.45),
    })


func _spawn_cheer(w: float, h: float) -> void:
  # Expanding celebratory pulse rings near upper corners + sparkling streamers
  var centers := [
    Vector2(w * 0.20, h * 0.18),
    Vector2(w * 0.80, h * 0.18),
    Vector2(w * 0.50, h * 0.12),
  ]
  for idx in range(centers.size()):
    _rings.append({
      "pos": centers[idx],
      "r": 8.0,
      "max_r": 58.0,
      "color": PALETTE[(idx + 1) % PALETTE.size()],
      "age": 0.0,
      "life": 0.75,
    })
  for i in range(32):
    var from_left := (i % 2 == 0)
    var start := Vector2(12.0 if from_left else w - 12.0, _rng.randf_range(h * 0.10, h * 0.42))
    var vx := _rng.randf_range(70.0, 190.0) * (1.0 if from_left else -1.0)
    _particles.append({
      "kind": "star",
      "pos": start,
      "vel": Vector2(vx, _rng.randf_range(-120.0, -30.0)),
      "grav": 180.0,
      "size": _rng.randf_range(4.5, 8.5),
      "rot": _rng.randf_range(0.0, TAU),
      "vrot": _rng.randf_range(-6.0, 6.0),
      "color": PALETTE[i % PALETTE.size()],
      "age": 0.0,
      "life": _rng.randf_range(0.9, 1.5),
    })


func _spawn_fireworks(w: float, h: float) -> void:
  var bursts := [
    Vector2(w * 0.20, h * 0.20),
    Vector2(w * 0.80, h * 0.22),
    Vector2(w * 0.36, h * 0.15),
    Vector2(w * 0.65, h * 0.16),
  ]
  for b_idx in range(bursts.size()):
    var origin: Vector2 = bursts[b_idx]
    var col: Color = PALETTE[(b_idx * 2) % PALETTE.size()]
    var delay_age := -float(b_idx) * 0.14
    _rings.append({
      "pos": origin,
      "r": 4.0,
      "max_r": 64.0,
      "color": col,
      "age": delay_age,
      "life": 0.55,
    })
    for s in range(18):
      var ang := (TAU * float(s) / 18.0) + _rng.randf_range(-0.12, 0.12)
      var spd := _rng.randf_range(65.0, 155.0)
      _particles.append({
        "kind": "spark",
        "pos": origin,
        "vel": Vector2(cos(ang), sin(ang)) * spd,
        "grav": 135.0,
        "size": _rng.randf_range(3.5, 6.0),
        "rot": ang,
        "vrot": 0.0,
        "color": col if (s % 3 != 0) else Color.WHITE,
        "age": delay_age,
        "life": _rng.randf_range(0.75, 1.25),
      })


func _spawn_confetti(w: float, _h: float) -> void:
  for i in range(54):
    _particles.append({
      "kind": "confetti",
      "pos": Vector2(_rng.randf_range(16.0, w - 16.0), _rng.randf_range(-28.0, 18.0)),
      "vel": Vector2(_rng.randf_range(-38.0, 38.0), _rng.randf_range(55.0, 140.0)),
      "grav": 42.0,
      "sway_phase": _rng.randf_range(0.0, TAU),
      "size": _rng.randf_range(6.0, 10.0),
      "rot": _rng.randf_range(0.0, TAU),
      "vrot": _rng.randf_range(-8.0, 8.0),
      "color": PALETTE[i % PALETTE.size()],
      "age": 0.0,
      "life": _rng.randf_range(1.4, 2.2),
    })


func _process(delta: float) -> void:
  if _particles.is_empty() and _rings.is_empty():
    return

  var keep_p: Array[Dictionary] = []
  for p in _particles:
    var age: float = float(p["age"]) + delta
    p["age"] = age
    if age >= float(p["life"]):
      continue
    if age >= 0.0:
      var vel: Vector2 = p["vel"]
      vel.y += float(p["grav"]) * delta
      if str(p["kind"]) == "confetti":
        vel.x += sin(age * 6.0 + float(p.get("sway_phase", 0.0))) * 45.0 * delta
        vel *= 0.992
      else:
        vel *= 0.985
      p["vel"] = vel
      p["pos"] = (p["pos"] as Vector2) + vel * delta
      p["rot"] = float(p["rot"]) + float(p["vrot"]) * delta
    keep_p.append(p)
  _particles = keep_p

  var keep_r: Array[Dictionary] = []
  for r in _rings:
    var age: float = float(r["age"]) + delta
    r["age"] = age
    if age >= float(r["life"]):
      continue
    keep_r.append(r)
  _rings = keep_r

  queue_redraw()


func _draw() -> void:
  for r in _rings:
    var age: float = float(r["age"])
    if age < 0.0:
      continue
    var t := clampf(age / float(r["life"]), 0.0, 1.0)
    var col: Color = r["color"]
    col.a = (1.0 - t) * 0.75
    var rad := lerpf(float(r["r"]), float(r["max_r"]), 1.0 - pow(1.0 - t, 2.0))
    draw_arc(r["pos"], rad, 0.0, TAU, 32, col, 3.0 * (1.0 - t * 0.6), true)

  for p in _particles:
    var age: float = float(p["age"])
    if age < 0.0:
      continue
    var t := clampf(age / float(p["life"]), 0.0, 1.0)
    var alpha := (1.0 - pow(t, 2.0)) * 0.92
    var col: Color = p["color"]
    col.a = alpha
    var pos: Vector2 = p["pos"]
    var sz: float = float(p["size"])
    var kind: String = str(p["kind"])

    match kind:
      "star":
        _draw_star(pos, sz, float(p["rot"]), col)
      "spark":
        var vel: Vector2 = p["vel"]
        var tail := pos - vel.normalized() * minf(14.0, vel.length() * 0.08)
        draw_line(tail, pos, col, 2.5, true)
        draw_circle(pos, sz * 0.55, col)
      "confetti":
        var rot: float = float(p["rot"])
        var tilt := absf(cos(rot * 1.3))
        var half := Vector2(sz * 0.55, maxf(2.0, sz * 0.34 * tilt))
        var c := cos(rot)
        var s := sin(rot)
        var pts := PackedVector2Array([
          pos + Vector2(-half.x * c - -half.y * s, -half.x * s + -half.y * c),
          pos + Vector2(half.x * c - -half.y * s, half.x * s + -half.y * c),
          pos + Vector2(half.x * c - half.y * s, half.x * s + half.y * c),
          pos + Vector2(-half.x * c - half.y * s, -half.x * s + half.y * c),
        ])
        draw_colored_polygon(pts, col)


func _draw_star(center: Vector2, radius: float, rot: float, col: Color) -> void:
  var pts := PackedVector2Array()
  for i in range(8):
    var r := radius if (i % 2 == 0) else radius * 0.40
    var ang := rot + (TAU * float(i) / 8.0)
    pts.append(center + Vector2(cos(ang), sin(ang)) * r)
  draw_colored_polygon(pts, col)
