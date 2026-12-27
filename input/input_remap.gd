class_name InputRemap
extends RefCounted
## Rebindable controls with keyboard and pad defaults, saved as a plain
## Dictionary, and button prompts that follow the pad in use (PlayStation,
## Xbox or Nintendo names).
##
##   var remap := InputRemap.new({
##       "interact": ["Interact", KEY_E, JOY_BUTTON_A],     # label, key, pad button (or -1)
##       "jump": ["Jump", KEY_SPACE, JOY_BUTTON_B],
##   })
##   remap.binds = save_data["binds"]     # the saved overrides, edited in place
##   remap.apply()
##   remap.rebind("jump", "key", KEY_J)
##   label.text = remap.glyph("jump", using_pad)
##
## Fixed actions (sticks, triggers, menus) are set up with InputRemap.act().

## action -> [label, default keycode, default pad button or -1]
var actions: Dictionary
## action -> {"key": keycode, "pad": button}: only what the player changed.
var binds: Dictionary = {}
## action -> extra keycodes that stay bound while the action keeps its default key
var extra_keys: Dictionary = {}
## 0 follow the pad last touched, 1 PlayStation, 2 Xbox, 3 Nintendo
var style := 0
## the device id of the pad that last sent input (set it from _input)
var last_pad := -1

const PAD_STYLES := ["AUTO", "PLAYSTATION", "XBOX", "NINTENDO"]
const XBOX_NAMES := {
	JOY_BUTTON_A: "(A)", JOY_BUTTON_B: "(B)", JOY_BUTTON_X: "(X)", JOY_BUTTON_Y: "(Y)",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_START: "START", JOY_BUTTON_BACK: "SELECT",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_DPAD_UP: "D-UP", JOY_BUTTON_DPAD_DOWN: "D-DOWN",
	JOY_BUTTON_DPAD_LEFT: "D-LEFT", JOY_BUTTON_DPAD_RIGHT: "D-RIGHT",
}
# PlayStation naming is the reference layout: it is used for Sony pads and for
# any pad that cannot be identified. Only pads that report as Xbox show ABXY.
const PS_NAMES := {
	JOY_BUTTON_A: "×", JOY_BUTTON_B: "○", JOY_BUTTON_X: "□", JOY_BUTTON_Y: "△",
	JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1",
	JOY_BUTTON_START: "OPTIONS", JOY_BUTTON_BACK: "SHARE",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_DPAD_UP: "D-UP", JOY_BUTTON_DPAD_DOWN: "D-DOWN",
	JOY_BUTTON_DPAD_LEFT: "D-LEFT", JOY_BUTTON_DPAD_RIGHT: "D-RIGHT",
}
# Nintendo pads put A on the right and B at the bottom: names follow the position.
const NS_NAMES := {
	JOY_BUTTON_A: "(B)", JOY_BUTTON_B: "(A)", JOY_BUTTON_X: "(Y)", JOY_BUTTON_Y: "(X)",
	JOY_BUTTON_LEFT_SHOULDER: "L", JOY_BUTTON_RIGHT_SHOULDER: "R",
	JOY_BUTTON_START: "+", JOY_BUTTON_BACK: "-",
	JOY_BUTTON_LEFT_STICK: "L-STICK CLICK", JOY_BUTTON_RIGHT_STICK: "R-STICK CLICK",
	JOY_BUTTON_DPAD_UP: "D-UP", JOY_BUTTON_DPAD_DOWN: "D-DOWN",
	JOY_BUTTON_DPAD_LEFT: "D-LEFT", JOY_BUTTON_DPAD_RIGHT: "D-RIGHT",
}
## Trigger names per style (PlayStation, Xbox, Nintendo).
const LEFT_TRIGGER := ["L2", "LT", "ZL"]
const RIGHT_TRIGGER := ["R2", "RT", "ZR"]


func _init(action_table: Dictionary = {}) -> void:
	actions = action_table


# ------------------------------------------------------------ events ----

static func key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code as Key
	return e


static func btn(b: int) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b as JoyButton
	return e


static func axis(a: int, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = a as JoyAxis
	e.axis_value = v
	return e


static func mouse(b: int) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = b as MouseButton
	return e


## (Re)creates an action with exactly these events.
static func act(action: String, events: Array, deadzone := 0.3) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action, deadzone)
	for e in events:
		InputMap.action_add_event(action, e)


# ---------------------------------------------------------- bindings ----

## Builds every rebindable action from its binding (or its default).
func apply() -> void:
	for a in actions:
		var k := bind_code(a, "key")
		var p := bind_code(a, "pad")
		act(a, [key(k)] + ([btn(p)] if p >= 0 else []))
		if k == int(actions[a][1]):
			for extra in extra_keys.get(a, []):
				InputMap.action_add_event(a, key(extra))


## kind is "key" or "pad".
func rebind(action: String, kind: String, code: int) -> void:
	if not binds.has(action):
		binds[action] = {"key": actions[action][1], "pad": actions[action][2]}
	binds[action][kind] = code
	apply()


func reset() -> void:
	binds.clear()
	apply()


func bind_code(action: String, kind: String) -> int:
	if binds.has(action) and binds[action].has(kind):
		return int(binds[action][kind])
	return int(actions[action][1 if kind == "key" else 2])


# ----------------------------------------------------------- prompts ----

## Which names the button prompts use: 1 PlayStation, 2 Xbox, 3 Nintendo. On
## style 0 it follows the name of the pad last touched; unknown reads as PlayStation.
func pad_style() -> int:
	if style > 0:
		return style
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return 1
	var id: int = last_pad if pads.has(last_pad) else pads[0]
	var n := Input.get_joy_name(id).to_lower()
	if n.contains("xbox") or n.contains("xinput") or n.contains("x-box") or n.contains("microsoft"):
		return 2
	if n.contains("nintendo") or n.contains("switch") or n.contains("joy-con") or n.contains("joycon") or n.contains("pro controller"):
		return 3
	return 1


## The prompt for a rebindable action: its pad button or its key.
func glyph(action: String, on_pad: bool) -> String:
	if not actions.has(action):
		return "?"
	if on_pad:
		return pad_name(bind_code(action, "pad"))
	return key_name(bind_code(action, "key"))


func pad_name(code: int) -> String:
	return ([PS_NAMES, XBOX_NAMES, NS_NAMES][pad_style() - 1] as Dictionary).get(code, "PAD")


func trigger_name(left: bool) -> String:
	return (LEFT_TRIGGER if left else RIGHT_TRIGGER)[pad_style() - 1]


static func key_name(code: int) -> String:
	var s := OS.get_keycode_string(code as Key).to_upper()
	match s:
		"ESCAPE":
			return "ESC"
		"CONTROL":
			return "CTRL"
	return s


## The D-pad as a direction, from any connected pad.
static func dpad() -> Vector2:
	var v := Vector2.ZERO
	for id in Input.get_connected_joypads():
		v.x += float(Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_RIGHT)) - float(Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_LEFT))
		v.y += float(Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_DOWN)) - float(Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_UP))
	return v
