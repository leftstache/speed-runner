class_name InputBindings
extends RefCounted


const CONSOLE_NES := "nes"
const CONSOLE_SNES := "snes"
const CONSOLE_GB := "gb"

const CONSOLES := [CONSOLE_NES, CONSOLE_SNES, CONSOLE_GB]

# Each entry: { "key": String, "label": String, "libretro": int, "default_actions": Array[String], "default_joy": Array[int], "default_keys": Array[int] }
const NES_BUTTONS := [
  { "key": "up", "label": "D-Pad Up", "libretro": LibretroHost.BUTTON_UP, "default_actions": ["pad_up"], "default_joy": [JOY_BUTTON_DPAD_UP], "default_keys": [KEY_UP] },
  { "key": "down", "label": "D-Pad Down", "libretro": LibretroHost.BUTTON_DOWN, "default_actions": ["pad_down"], "default_joy": [JOY_BUTTON_DPAD_DOWN], "default_keys": [KEY_DOWN] },
  { "key": "left", "label": "D-Pad Left", "libretro": LibretroHost.BUTTON_LEFT, "default_actions": ["pad_left"], "default_joy": [JOY_BUTTON_DPAD_LEFT], "default_keys": [KEY_LEFT] },
  { "key": "right", "label": "D-Pad Right", "libretro": LibretroHost.BUTTON_RIGHT, "default_actions": ["pad_right"], "default_joy": [JOY_BUTTON_DPAD_RIGHT], "default_keys": [KEY_RIGHT] },
  { "key": "select", "label": "Select", "libretro": LibretroHost.BUTTON_SELECT, "default_actions": [], "default_joy": [], "default_keys": [] },
  { "key": "start", "label": "Start", "libretro": LibretroHost.BUTTON_START, "default_actions": [], "default_joy": [], "default_keys": [] },
  { "key": "b", "label": "B", "libretro": LibretroHost.BUTTON_B, "default_actions": ["pad_x", "pad_y"], "default_joy": [JOY_BUTTON_X, JOY_BUTTON_Y], "default_keys": [KEY_S, KEY_A] },
  { "key": "a", "label": "A", "libretro": LibretroHost.BUTTON_A, "default_actions": ["pad_a", "pad_b"], "default_joy": [JOY_BUTTON_A, JOY_BUTTON_B], "default_keys": [KEY_X, KEY_Z] },
]

const SNES_BUTTONS := [
  { "key": "up", "label": "D-Pad Up", "libretro": LibretroHost.BUTTON_UP, "default_actions": ["pad_up"], "default_joy": [JOY_BUTTON_DPAD_UP], "default_keys": [KEY_UP] },
  { "key": "down", "label": "D-Pad Down", "libretro": LibretroHost.BUTTON_DOWN, "default_actions": ["pad_down"], "default_joy": [JOY_BUTTON_DPAD_DOWN], "default_keys": [KEY_DOWN] },
  { "key": "left", "label": "D-Pad Left", "libretro": LibretroHost.BUTTON_LEFT, "default_actions": ["pad_left"], "default_joy": [JOY_BUTTON_DPAD_LEFT], "default_keys": [KEY_LEFT] },
  { "key": "right", "label": "D-Pad Right", "libretro": LibretroHost.BUTTON_RIGHT, "default_actions": ["pad_right"], "default_joy": [JOY_BUTTON_DPAD_RIGHT], "default_keys": [KEY_RIGHT] },
  { "key": "select", "label": "Select", "libretro": LibretroHost.BUTTON_SELECT, "default_actions": [], "default_joy": [], "default_keys": [] },
  { "key": "start", "label": "Start", "libretro": LibretroHost.BUTTON_START, "default_actions": [], "default_joy": [], "default_keys": [] },
  { "key": "b", "label": "B", "libretro": LibretroHost.BUTTON_B, "default_actions": ["pad_a"], "default_joy": [JOY_BUTTON_A], "default_keys": [KEY_X] },
  { "key": "a", "label": "A", "libretro": LibretroHost.BUTTON_A, "default_actions": ["pad_b"], "default_joy": [JOY_BUTTON_B], "default_keys": [KEY_Z] },
  { "key": "y", "label": "Y", "libretro": LibretroHost.BUTTON_Y, "default_actions": ["pad_x"], "default_joy": [JOY_BUTTON_X], "default_keys": [KEY_S] },
  { "key": "x", "label": "X", "libretro": LibretroHost.BUTTON_X, "default_actions": ["pad_y"], "default_joy": [JOY_BUTTON_Y], "default_keys": [KEY_A] },
  { "key": "l", "label": "L", "libretro": LibretroHost.BUTTON_L, "default_actions": ["pad_l"], "default_joy": [JOY_BUTTON_LEFT_SHOULDER], "default_keys": [KEY_Q] },
  { "key": "r", "label": "R", "libretro": LibretroHost.BUTTON_R, "default_actions": ["pad_r"], "default_joy": [JOY_BUTTON_RIGHT_SHOULDER], "default_keys": [KEY_W] },
]

const GB_BUTTONS := [
  { "key": "up", "label": "D-Pad Up", "libretro": LibretroHost.BUTTON_UP, "default_actions": ["pad_up"], "default_joy": [JOY_BUTTON_DPAD_UP], "default_keys": [KEY_UP] },
  { "key": "down", "label": "D-Pad Down", "libretro": LibretroHost.BUTTON_DOWN, "default_actions": ["pad_down"], "default_joy": [JOY_BUTTON_DPAD_DOWN], "default_keys": [KEY_DOWN] },
  { "key": "left", "label": "D-Pad Left", "libretro": LibretroHost.BUTTON_LEFT, "default_actions": ["pad_left"], "default_joy": [JOY_BUTTON_DPAD_LEFT], "default_keys": [KEY_LEFT] },
  { "key": "right", "label": "D-Pad Right", "libretro": LibretroHost.BUTTON_RIGHT, "default_actions": ["pad_right"], "default_joy": [JOY_BUTTON_DPAD_RIGHT], "default_keys": [KEY_RIGHT] },
  { "key": "select", "label": "Select", "libretro": LibretroHost.BUTTON_SELECT, "default_actions": [], "default_joy": [], "default_keys": [] },
  { "key": "start", "label": "Start", "libretro": LibretroHost.BUTTON_START, "default_actions": [], "default_joy": [], "default_keys": [] },
  { "key": "b", "label": "B", "libretro": LibretroHost.BUTTON_B, "default_actions": ["pad_x", "pad_y"], "default_joy": [JOY_BUTTON_X, JOY_BUTTON_Y], "default_keys": [KEY_S, KEY_A] },
  { "key": "a", "label": "A", "libretro": LibretroHost.BUTTON_A, "default_actions": ["pad_a", "pad_b"], "default_joy": [JOY_BUTTON_A, JOY_BUTTON_B], "default_keys": [KEY_X, KEY_Z] },
]


static func get_buttons_for_console(console_id: String) -> Array:
  match console_id.strip_edges().to_lower():
    CONSOLE_SNES:
      return SNES_BUTTONS
    CONSOLE_GB:
      return GB_BUTTONS
    _:
      return NES_BUTTONS


static func get_button_def(console_id: String, button_key: String) -> Dictionary:
  var clean_key := button_key.strip_edges().to_lower()
  for bdef in get_buttons_for_console(console_id):
    if str(bdef["key"]) == clean_key:
      return bdef
  return {}


static func is_button_bound(console_id: String, button_key: String, console_overrides: Dictionary) -> bool:
  var bdef := get_button_def(console_id, button_key)
  if bdef.is_empty():
    return false
  var clean_key := str(bdef["key"])
  var ov: Variant = console_overrides.get(clean_key, null)
  if ov is Dictionary:
    var ov_dict: Dictionary = ov
    if ov_dict.has("joy") and int(ov_dict["joy"]) >= 0:
      return true
    if ov_dict.has("key") and int(ov_dict["key"]) > 0:
      return true
  if not (bdef["default_joy"] as Array).is_empty():
    return true
  if not (bdef["default_keys"] as Array).is_empty():
    return true
  if not (bdef["default_actions"] as Array).is_empty():
    return true
  return false


static func get_unbound_buttons(
    console_id: String,
    required_keys: PackedStringArray,
    console_overrides: Dictionary
) -> Array[Dictionary]:
  var unbound: Array[Dictionary] = []
  var req_set: Dictionary = {}
  for rk in required_keys:
    var norm := rk.strip_edges().to_lower()
    if not norm.is_empty():
      req_set[norm] = true
  for bdef in get_buttons_for_console(console_id):
    var bkey := str(bdef["key"])
    if req_set.has(bkey) and not is_button_bound(console_id, bkey, console_overrides):
      unbound.append(bdef)
  return unbound


static func format_joy_button(button_index: int) -> String:
  match button_index:
    JOY_BUTTON_A:
      return "A (South)"
    JOY_BUTTON_B:
      return "B (East)"
    JOY_BUTTON_X:
      return "X (West)"
    JOY_BUTTON_Y:
      return "Y (North)"
    JOY_BUTTON_BACK:
      return "Select / Back"
    JOY_BUTTON_GUIDE:
      return "Home"
    JOY_BUTTON_START:
      return "Start"
    JOY_BUTTON_LEFT_STICK:
      return "L3"
    JOY_BUTTON_RIGHT_STICK:
      return "R3"
    JOY_BUTTON_LEFT_SHOULDER:
      return "L1 / LB"
    JOY_BUTTON_RIGHT_SHOULDER:
      return "R1 / RB"
    JOY_BUTTON_DPAD_UP:
      return "D-Pad Up"
    JOY_BUTTON_DPAD_DOWN:
      return "D-Pad Down"
    JOY_BUTTON_DPAD_LEFT:
      return "D-Pad Left"
    JOY_BUTTON_DPAD_RIGHT:
      return "D-Pad Right"
    _:
      return "Pad #%d" % button_index


static func format_keycode(keycode: int) -> String:
  if keycode <= 0:
    return "—"
  return OS.get_keycode_string(keycode)


static func describe_binding(button_def: Dictionary, override_entry: Dictionary, unbound_label: String = "Unbound") -> String:
  var joy_str := ""
  if override_entry.has("joy"):
    joy_str = format_joy_button(int(override_entry["joy"]))
  else:
    var def_joys: Array = button_def["default_joy"]
    var jnames: PackedStringArray = []
    for jb in def_joys:
      jnames.append(format_joy_button(int(jb)))
    joy_str = " / ".join(jnames)
  if joy_str.is_empty():
    joy_str = unbound_label

  var key_str := ""
  if override_entry.has("key"):
    key_str = format_keycode(int(override_entry["key"]))
  else:
    var def_keys: Array = button_def["default_keys"]
    var knames: PackedStringArray = []
    for kc in def_keys:
      knames.append(format_keycode(int(kc)))
    key_str = " / ".join(knames)
  if key_str.is_empty():
    key_str = unbound_label

  return "Pad: %s   ·   Key: %s" % [joy_str, key_str]


static func read_console_mask(console_id: String, console_overrides: Dictionary) -> int:
  var buttons := get_buttons_for_console(console_id)
  var connected_pads := Input.get_connected_joypads()
  var mask := 0

  for bdef in buttons:
    var bkey := str(bdef["key"])
    var libretro_btn := int(bdef["libretro"])
    var ov: Variant = console_overrides.get(bkey, null)
    var pressed := false

    if ov is Dictionary and (ov.has("joy") or ov.has("key")):
      var ov_dict: Dictionary = ov
      if ov_dict.has("key"):
        if Input.is_key_pressed(int(ov_dict["key"])):
          pressed = true
      else:
        for kc in (bdef["default_keys"] as Array):
          if Input.is_key_pressed(int(kc)):
            pressed = true
            break

      if not pressed:
        if ov_dict.has("joy"):
          var target_joy := int(ov_dict["joy"])
          for dev in connected_pads:
            if Input.is_joy_button_pressed(dev, target_joy):
              pressed = true
              break
        else:
          for jb in (bdef["default_joy"] as Array):
            for dev in connected_pads:
              if Input.is_joy_button_pressed(dev, int(jb)):
                pressed = true
                break
            if pressed:
              break

      # Preserve analog stick directions for D-Pad even when D-Pad is customized on keyboard
      if not pressed and not ov_dict.has("joy"):
        pressed = _is_analog_direction_pressed(bkey, connected_pads)
    else:
      for act in (bdef["default_actions"] as Array):
        if Input.is_action_pressed(str(act)):
          pressed = true
          break

    if pressed:
      mask |= (1 << libretro_btn)

  return mask


static func _is_analog_direction_pressed(bkey: String, pads: Array[int]) -> bool:
  const DEADZONE := 0.5
  for dev in pads:
    match bkey:
      "up":
        if Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y) <= -DEADZONE:
          return true
      "down":
        if Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y) >= DEADZONE:
          return true
      "left":
        if Input.get_joy_axis(dev, JOY_AXIS_LEFT_X) <= -DEADZONE:
          return true
      "right":
        if Input.get_joy_axis(dev, JOY_AXIS_LEFT_X) >= DEADZONE:
          return true
  return false
