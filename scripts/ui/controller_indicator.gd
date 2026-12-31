class_name ControllerIndicator
extends Control


const CONSOLE_NES := "nes"
const CONSOLE_SNES := "snes"
const CONSOLE_GB := "gb"

const LIT_DPAD_COLOR := Color("#5ce1e6")
const LIT_DPAD_GLOW := Color(0.36, 0.88, 0.90, 0.45)
const LIT_META_COLOR := Color("#72efdd")
const LIT_NES_AB_COLOR := Color("#ff6b6b")
const LIT_NES_AB_GLOW := Color(1.0, 0.42, 0.42, 0.55)
const LIT_SNES_FACE_COLOR := Color("#ffe066")
const LIT_SNES_FACE_GLOW := Color(1.0, 0.88, 0.40, 0.55)
const LIT_SNES_SHOULDER_COLOR := Color("#5ce1e6")
const LIT_GB_AB_COLOR := Color("#ff70a6")
const LIT_GB_AB_GLOW := Color(1.0, 0.44, 0.65, 0.55)

var _console_type: String = CONSOLE_NES
var _button_mask: int = 0


func _ready() -> void:
  mouse_filter = Control.MOUSE_FILTER_IGNORE
  custom_minimum_size = Vector2(152.0, 68.0)


func set_console_type(console_type: String) -> void:
  var clean := console_type.strip_edges().to_lower()
  if clean != CONSOLE_NES and clean != CONSOLE_SNES and clean != CONSOLE_GB:
    clean = CONSOLE_NES
  if _console_type == clean:
    return
  _console_type = clean
  queue_redraw()


func get_console_type() -> String:
  return _console_type


func set_button_mask(mask: int) -> void:
  if _button_mask == mask:
    return
  _button_mask = mask
  queue_redraw()


func get_button_mask() -> int:
  return _button_mask


func is_button_pressed(button_id: int) -> bool:
  return (_button_mask & (1 << button_id)) != 0


func _draw() -> void:
  match _console_type:
    CONSOLE_SNES:
      _draw_snes_controller()
    CONSOLE_GB:
      _draw_gb_controller()
    _:
      _draw_nes_controller()


func _draw_nes_controller() -> void:
  var w := size.x
  var h := size.y
  if w < 20.0 or h < 20.0:
    return

  # Outer light-gray NES shell (classic 2.3 : 1 aspect)
  var pad := 3.0
  var bw := w - pad * 2.0
  var bh := minf(h - pad * 2.0, bw * 0.44)
  var bx := (w - bw) * 0.5
  var by := (h - bh) * 0.5
  var outer := Rect2(bx, by, bw, bh)

  _draw_rounded_rect(outer, 6.0, Color("#d4d7de"), Color("#6d7384"), 1.5)

  # Dark inner faceplate
  var inset := 5.0
  var face := Rect2(bx + inset, by + inset + 2.0, bw - inset * 2.0, bh - inset * 2.0 - 2.0)
  _draw_rounded_rect(face, 3.0, Color("#262933"), Color("#15171e"), 1.0)

  # Iconic center gray stripes + Select/Start tray
  var tray_w := face.size.x * 0.30
  var tray_x := face.position.x + face.size.x * 0.35
  var stripe_col := Color("#7c8294")
  var stripe_h := maxf(2.5, face.size.y * 0.11)
  draw_rect(Rect2(tray_x, face.position.y + 3.0, tray_w, stripe_h), stripe_col)
  draw_rect(Rect2(tray_x, face.position.y + 3.0 + stripe_h + 2.5, tray_w, stripe_h), stripe_col)
  draw_rect(Rect2(tray_x, face.end.y - stripe_h - 3.0, tray_w, stripe_h), stripe_col)

  var tray_y := face.position.y + face.size.y * 0.46
  var tray_h := face.size.y * 0.28
  _draw_rounded_rect(Rect2(tray_x, tray_y, tray_w, tray_h), 2.5, Color("#b6bac6"), Color("#1a1d26"), 1.0)

  # Select & Start horizontal pills
  var pill_w := tray_w * 0.36
  var pill_h := maxf(4.5, tray_h * 0.46)
  var pill_y := tray_y + (tray_h - pill_h) * 0.5
  var sel_rect := Rect2(tray_x + tray_w * 0.10, pill_y, pill_w, pill_h)
  var sta_rect := Rect2(tray_x + tray_w * 0.54, pill_y, pill_w, pill_h)
  _draw_pill_button(sel_rect, is_button_pressed(LibretroHost.BUTTON_SELECT), Color("#232630"), LIT_META_COLOR)
  _draw_pill_button(sta_rect, is_button_pressed(LibretroHost.BUTTON_START), Color("#232630"), LIT_META_COLOR)

  # D-Pad on the left
  var dpad_center := Vector2(face.position.x + face.size.x * 0.18, face.position.y + face.size.y * 0.54)
  var dpad_arm := minf(face.size.x * 0.125, face.size.y * 0.33)
  var dpad_thick := dpad_arm * 0.62
  _draw_dpad(dpad_center, dpad_arm, dpad_thick, Color("#15171e"), Color("#3e4456"))

  # Classic white square sockets + Red B & A buttons on the right
  var btn_y := face.position.y + face.size.y * 0.60
  var b_center := Vector2(face.position.x + face.size.x * 0.745, btn_y)
  var a_center := Vector2(face.position.x + face.size.x * 0.895, btn_y)
  var sock := minf(face.size.x * 0.125, face.size.y * 0.34)
  var btn_r := sock * 0.39

  for c in [b_center, a_center]:
    _draw_rounded_rect(Rect2(c.x - sock * 0.5, c.y - sock * 0.5, sock, sock), 2.5, Color("#d4d7de"), Color("#161820"), 1.0)

  _draw_round_button(b_center, btn_r, is_button_pressed(LibretroHost.BUTTON_B), Color("#b8292f"), LIT_NES_AB_COLOR, LIT_NES_AB_GLOW)
  _draw_round_button(a_center, btn_r, is_button_pressed(LibretroHost.BUTTON_A), Color("#b8292f"), LIT_NES_AB_COLOR, LIT_NES_AB_GLOW)


func _draw_snes_controller() -> void:
  var w := size.x
  var h := size.y
  if w < 20.0 or h < 20.0:
    return

  # SNES rounded dogbone proportions
  var pad_x := 4.0
  var top_shoulder_h := 5.0
  var body_w := w - pad_x * 2.0
  var lobe_r := minf((h - top_shoulder_h - 6.0) * 0.5, body_w * 0.23)
  var cy := top_shoulder_h + 3.0 + lobe_r
  var left_cx := w * 0.5 - (body_w * 0.5 - lobe_r)
  var right_cx := w * 0.5 + (body_w * 0.5 - lobe_r)

  # Shoulder buttons L and R peeking along the top arcs
  var sh_w := lobe_r * 1.15
  var sh_h := 7.0
  var l_rect := Rect2(left_cx - sh_w * 0.45, cy - lobe_r - 3.5, sh_w, sh_h)
  var r_rect := Rect2(right_cx - sh_w * 0.55, cy - lobe_r - 3.5, sh_w, sh_h)
  _draw_pill_button(l_rect, is_button_pressed(LibretroHost.BUTTON_L), Color("#8e94a4"), LIT_SNES_SHOULDER_COLOR)
  _draw_pill_button(r_rect, is_button_pressed(LibretroHost.BUTTON_R), Color("#8e94a4"), LIT_SNES_SHOULDER_COLOR)

  # Outer dogbone silhouette (bridge + two lobes)
  var shell_col := Color("#c8cbd4")
  var outline_col := Color("#6a7082")
  var bridge_h := lobe_r * 1.56
  var bridge_y := cy - lobe_r * 0.90

  # Draw outline slightly larger, then fill cleanly
  draw_circle(Vector2(left_cx, cy), lobe_r + 1.5, outline_col)
  draw_circle(Vector2(right_cx, cy), lobe_r + 1.5, outline_col)
  draw_rect(Rect2(left_cx, bridge_y - 1.5, right_cx - left_cx, bridge_h + 3.0), outline_col)

  draw_circle(Vector2(left_cx, cy), lobe_r, shell_col)
  draw_circle(Vector2(right_cx, cy), lobe_r, shell_col)
  draw_rect(Rect2(left_cx, bridge_y, right_cx - left_cx, bridge_h), shell_col)

  # Darker circular button pad on right lobe
  var pad_r := lobe_r * 0.80
  draw_circle(Vector2(right_cx, cy), pad_r, Color("#8b909f"))

  # Subtle recessed circle behind D-pad on left lobe
  draw_circle(Vector2(left_cx, cy), lobe_r * 0.66, Color("#b5b9c4"))

  # D-Pad on left lobe
  var dpad_arm := lobe_r * 0.54
  var dpad_thick := dpad_arm * 0.60
  _draw_dpad(Vector2(left_cx, cy), dpad_arm, dpad_thick, Color("#2b2f3b"), Color("#4d5368"))

  # Angled Select & Start rubber pills in center bridge
  var mid_x := (left_cx + right_cx) * 0.5
  var pill_y := cy + lobe_r * 0.14
  var pill_len := maxf(6.5, (right_cx - left_cx) * 0.105)
  var pill_w := 3.5
  var pill_dx := maxf(7.5, pill_len * 0.82)
  _draw_angled_pill(
    Vector2(mid_x - pill_dx, pill_y),
    pill_len,
    pill_w,
    -0.55,
    is_button_pressed(LibretroHost.BUTTON_SELECT),
    Color("#444957"),
    LIT_META_COLOR
  )
  _draw_angled_pill(
    Vector2(mid_x + pill_dx, pill_y),
    pill_len,
    pill_w,
    -0.55,
    is_button_pressed(LibretroHost.BUTTON_START),
    Color("#444957"),
    LIT_META_COLOR
  )

  # Diagonal oval recesses behind Y-X and B-A (authentic SNES detail)
  var off := pad_r * 0.50
  var btn_r := pad_r * 0.255
  var pos_x := Vector2(right_cx, cy - off)
  var pos_b := Vector2(right_cx, cy + off)
  var pos_y := Vector2(right_cx - off, cy)
  var pos_a := Vector2(right_cx + off, cy)

  # North American SNES purple/lavender palette (Y & X lavender, B & A deep violet)
  var col_xy := Color("#9e8fd4")
  var col_ab := Color("#5c449e")
  _draw_round_button(pos_x, btn_r, is_button_pressed(LibretroHost.BUTTON_X), col_xy, LIT_SNES_FACE_COLOR, LIT_SNES_FACE_GLOW)
  _draw_round_button(pos_y, btn_r, is_button_pressed(LibretroHost.BUTTON_Y), col_xy, LIT_SNES_FACE_COLOR, LIT_SNES_FACE_GLOW)
  _draw_round_button(pos_a, btn_r, is_button_pressed(LibretroHost.BUTTON_A), col_ab, LIT_SNES_FACE_COLOR, LIT_SNES_FACE_GLOW)
  _draw_round_button(pos_b, btn_r, is_button_pressed(LibretroHost.BUTTON_B), col_ab, LIT_SNES_FACE_COLOR, LIT_SNES_FACE_GLOW)


func _draw_gb_controller() -> void:
  var w := size.x
  var h := size.y
  if w < 20.0 or h < 20.0:
    return

  # Compact Game Boy control face (warm DMG gray shell with dark bezel strip at top)
  var pad := 3.0
  var bw := w - pad * 2.0
  var bh := minf(h - pad * 2.0, bw * 0.48)
  var bx := (w - bw) * 0.5
  var by := (h - bh) * 0.5
  var outer := Rect2(bx, by, bw, bh)

  _draw_rounded_rect(outer, 7.0, Color("#cfd0c4"), Color("#6d7169"), 1.5)

  # Subtle screen-bezel edge accent along top
  draw_rect(Rect2(bx + 12.0, by + 3.0, bw - 24.0, 4.0), Color("#4f545e"))

  # D-Pad on the left
  var dpad_center := Vector2(bx + bw * 0.21, by + bh * 0.49)
  var dpad_arm := minf(bw * 0.115, bh * 0.30)
  var dpad_thick := dpad_arm * 0.60
  _draw_dpad(dpad_center, dpad_arm, dpad_thick, Color("#1a1c22"), Color("#3e424e"))

  # Angled Select / Start pills at bottom center
  var mid_x := bx + bw * 0.50
  var pill_y := by + bh * 0.77
  _draw_angled_pill(
    Vector2(mid_x - 11.0, pill_y),
    12.0,
    4.0,
    -0.45,
    is_button_pressed(LibretroHost.BUTTON_SELECT),
    Color("#5a5f6b"),
    LIT_META_COLOR
  )
  _draw_angled_pill(
    Vector2(mid_x + 11.0, pill_y),
    12.0,
    4.0,
    -0.45,
    is_button_pressed(LibretroHost.BUTTON_START),
    Color("#5a5f6b"),
    LIT_META_COLOR
  )

  # Classic tilted burgundy B (lower-left) & A (upper-right) buttons
  var b_pos := Vector2(bx + bw * 0.73, by + bh * 0.56)
  var a_pos := Vector2(bx + bw * 0.86, by + bh * 0.41)
  var btn_r := minf(bw * 0.055, bh * 0.145)
  _draw_round_button(b_pos, btn_r, is_button_pressed(LibretroHost.BUTTON_B), Color("#942352"), LIT_GB_AB_COLOR, LIT_GB_AB_GLOW)
  _draw_round_button(a_pos, btn_r, is_button_pressed(LibretroHost.BUTTON_A), Color("#942352"), LIT_GB_AB_COLOR, LIT_GB_AB_GLOW)


func _draw_dpad(center: Vector2, arm_len: float, thickness: float, base_col: Color, rim_col: Color) -> void:
  var half_t := thickness * 0.5
  var h_bar := Rect2(center.x - arm_len, center.y - half_t, arm_len * 2.0, thickness)
  var v_bar := Rect2(center.x - half_t, center.y - arm_len, thickness, arm_len * 2.0)

  # Subtle rim + base cross
  draw_rect(h_bar.grow(1.0), rim_col)
  draw_rect(v_bar.grow(1.0), rim_col)
  draw_rect(h_bar, base_col)
  draw_rect(v_bar, base_col)

  # Highlight individual pressed directions
  var tip_len := arm_len - half_t
  var inset := 1.0
  if is_button_pressed(LibretroHost.BUTTON_UP):
    var r := Rect2(center.x - half_t + inset, center.y - arm_len + inset, thickness - inset * 2.0, tip_len)
    draw_rect(r.grow(1.5), LIT_DPAD_GLOW)
    draw_rect(r, LIT_DPAD_COLOR)
  if is_button_pressed(LibretroHost.BUTTON_DOWN):
    var r := Rect2(center.x - half_t + inset, center.y + half_t - inset, thickness - inset * 2.0, tip_len)
    draw_rect(r.grow(1.5), LIT_DPAD_GLOW)
    draw_rect(r, LIT_DPAD_COLOR)
  if is_button_pressed(LibretroHost.BUTTON_LEFT):
    var r := Rect2(center.x - arm_len + inset, center.y - half_t + inset, tip_len, thickness - inset * 2.0)
    draw_rect(r.grow(1.5), LIT_DPAD_GLOW)
    draw_rect(r, LIT_DPAD_COLOR)
  if is_button_pressed(LibretroHost.BUTTON_RIGHT):
    var r := Rect2(center.x + half_t - inset, center.y - half_t + inset, tip_len, thickness - inset * 2.0)
    draw_rect(r.grow(1.5), LIT_DPAD_GLOW)
    draw_rect(r, LIT_DPAD_COLOR)

  # Subtle center dimple
  draw_circle(center, half_t * 0.45, Color(0.0, 0.0, 0.0, 0.28))


func _draw_round_button(center: Vector2, radius: float, lit: bool, base_col: Color, lit_col: Color, glow_col: Color) -> void:
  if lit:
    draw_circle(center, radius + 3.0, glow_col)
    draw_circle(center, radius, lit_col)
    draw_arc(center, radius, 0.0, TAU, 24, Color.WHITE, 1.3, true)
  else:
    draw_circle(center, radius, base_col)
    draw_arc(center, radius, 0.0, TAU, 24, Color(0.0, 0.0, 0.0, 0.35), 1.0, true)


func _draw_pill_button(rect: Rect2, lit: bool, base_col: Color, lit_col: Color) -> void:
  var r := minf(rect.size.x, rect.size.y) * 0.5
  if lit:
    _draw_rounded_rect(rect.grow(1.8), r + 1.5, Color(lit_col.r, lit_col.g, lit_col.b, 0.45), Color.TRANSPARENT, 0.0)
    _draw_rounded_rect(rect, r, lit_col, Color.WHITE, 1.0)
  else:
    _draw_rounded_rect(rect, r, base_col, Color(0.0, 0.0, 0.0, 0.38), 1.0)


func _draw_angled_pill(center: Vector2, length: float, width: float, angle_rad: float, lit: bool, base_col: Color, lit_col: Color) -> void:
  var dir := Vector2(cos(angle_rad), sin(angle_rad))
  var p1 := center - dir * (length * 0.5)
  var p2 := center + dir * (length * 0.5)
  var r := width * 0.5
  if lit:
    var glow := Color(lit_col.r, lit_col.g, lit_col.b, 0.45)
    draw_line(p1, p2, glow, width + 3.5, true)
    draw_circle(p1, r + 1.75, glow)
    draw_circle(p2, r + 1.75, glow)
    draw_line(p1, p2, lit_col, width, true)
    draw_circle(p1, r, lit_col)
    draw_circle(p2, r, lit_col)
  else:
    draw_line(p1, p2, base_col, width, true)
    draw_circle(p1, r, base_col)
    draw_circle(p2, r, base_col)


func _draw_rounded_rect(rect: Rect2, radius: float, fill: Color, border: Color, border_w: float) -> void:
  var sb := StyleBoxFlat.new()
  sb.bg_color = fill
  sb.set_corner_radius_all(int(roundf(radius)))
  if border_w > 0.0 and border.a > 0.0:
    sb.border_color = border
    sb.set_border_width_all(maxi(1, int(roundf(border_w))))
  draw_style_box(sb, rect)
