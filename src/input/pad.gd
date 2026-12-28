class_name Pad
extends RefCounted
## Reads one controller. A pad the browser reports with the standard layout
## (a Backbone does) is read by its named buttons. Any other pad is read
## through a map the player makes once, by pressing each control when asked
## (see pad_setup.gd); the map is saved under the pad's name.

## Every control the game uses, with what the setup screen asks for.
const CONTROLS: Array = [
	["move_up", "PUSH THE LEFT STICK UP"],
	["move_right", "PUSH THE LEFT STICK RIGHT"],
	["look_up", "PUSH THE RIGHT STICK UP"],
	["look_right", "PUSH THE RIGHT STICK RIGHT"],
	["aim", "HOLD L2"],
	["fire", "HOLD R2"],
	["accept", "PRESS THE BOTTOM BUTTON  (A / CROSS)"],
	["cancel", "PRESS THE RIGHT BUTTON  (B / CIRCLE)"],
	["reload", "PRESS THE LEFT BUTTON  (X / SQUARE)"],
	["swap", "CLICK THE RIGHT STICK  (R3)"],
	["sprint", "CLICK THE LEFT STICK  (L3)"],
	["r1", "PRESS R1"],
	["pause", "PRESS MENU / OPTIONS"],
	["up", "PRESS D-PAD UP"],
	["down", "PRESS D-PAD DOWN"],
	["left", "PRESS D-PAD LEFT"],
	["right", "PRESS D-PAD RIGHT"],
]
const BUTTONS: Array[String] = ["accept", "cancel", "reload", "swap", "sprint", "pause", "up", "down", "left", "right", "top", "l1", "r1"]
const STANDARD_BUTTONS := {
	"accept": JOY_BUTTON_A, "cancel": JOY_BUTTON_B, "reload": JOY_BUTTON_X, "top": JOY_BUTTON_Y,
	"swap": JOY_BUTTON_RIGHT_STICK, "sprint": JOY_BUTTON_LEFT_STICK, "pause": JOY_BUTTON_START,
	"up": JOY_BUTTON_DPAD_UP, "down": JOY_BUTTON_DPAD_DOWN, "left": JOY_BUTTON_DPAD_LEFT, "right": JOY_BUTTON_DPAD_RIGHT,
	"l1": JOY_BUTTON_LEFT_SHOULDER, "r1": JOY_BUTTON_RIGHT_SHOULDER,
}
const RAW_AXES := 10
const RAW_BUTTONS := 32

## The pad in use, or -1.
var device := -1
var name := ""
## True when the pad has a layout Godot knows, so no setup is needed.
var known := true
## pad name -> {control: [kind, index, sign]} where kind is "a" (axis) or "b".
var maps := {}

var move := Vector2.ZERO
var look := Vector2.ZERO
var aim := 0.0
var fire := 0.0
var down := {}
var pressed := {}
## Any button or stick was touched this frame: used for "press any button".
var any := false
var any_pressed := false

var _was_any := false


func _init() -> void:
	for b in BUTTONS:
		down[b] = false
		pressed[b] = false


## Follow the pad that was touched last.
func see(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5):
		if event.device != device:
			device = event.device
			refresh()


func refresh() -> void:
	var pads := Input.get_connected_joypads()
	if not pads.has(device):
		device = pads[0] if pads.size() > 0 else -1
	if device >= 0:
		name = Input.get_joy_name(device)
		known = Input.is_joy_known(device)
	else:
		name = ""
		known = true


func connected() -> bool:
	return device >= 0


## A map made for an earlier version lacks the newer controls and is made again.
func has_map() -> bool:
	return maps.has(name) and (maps[name] as Dictionary).has("sprint")


## True when this pad cannot be read until the player maps it.
func needs_setup() -> bool:
	return connected() and not known and not has_map()


func poll() -> void:
	if device < 0 and Input.get_connected_joypads().size() > 0:
		refresh()
	for b in BUTTONS:
		pressed[b] = false
	move = Vector2.ZERO
	look = Vector2.ZERO
	aim = 0.0
	fire = 0.0
	any = false
	if device < 0:
		for b in BUTTONS:
			down[b] = false
		any_pressed = false
		_was_any = false
		return
	var now := {}
	if has_map():
		var m: Dictionary = maps[name]
		move = Vector2(_mapped(m, "move_right"), _mapped(m, "move_up"))
		look = Vector2(_mapped(m, "look_right"), _mapped(m, "look_up"))
		aim = maxf(_mapped(m, "aim"), 0.0)
		fire = maxf(_mapped(m, "fire"), 0.0)
		for b in BUTTONS:
			now[b] = _mapped(m, b) > 0.5
	else:
		move = Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X), -Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))
		look = Vector2(Input.get_joy_axis(device, JOY_AXIS_RIGHT_X), -Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y))
		aim = maxf(Input.get_joy_axis(device, JOY_AXIS_TRIGGER_LEFT), 0.0)
		fire = maxf(Input.get_joy_axis(device, JOY_AXIS_TRIGGER_RIGHT), 0.0)
		for b in BUTTONS:
			now[b] = Input.is_joy_button_pressed(device, STANDARD_BUTTONS[b])
	for b in BUTTONS:
		pressed[b] = now[b] and not down[b]
		down[b] = now[b]
		any = any or now[b]
	any = any or move.length() > 0.5 or look.length() > 0.5 or aim > 0.5 or fire > 0.5
	any_pressed = any and not _was_any
	_was_any = any


func _mapped(m: Dictionary, control: String) -> float:
	if not m.has(control):
		return 0.0
	var e: Array = m[control]
	if e[0] == "b":
		return 1.0 if Input.is_joy_button_pressed(device, int(e[1])) else 0.0
	return Input.get_joy_axis(device, int(e[1])) * float(e[2])


# ------------------------------------------------------------- raw readout

func raw_axis(i: int) -> float:
	return Input.get_joy_axis(device, i) if device >= 0 else 0.0


func raw_button(i: int) -> bool:
	return device >= 0 and Input.is_joy_button_pressed(device, i)


## What is being pushed right now, for the setup screen: ["b", index, 1] or
## ["a", index, sign], or [] when nothing is. rest holds the axes at rest.
func raw_active(rest: PackedFloat32Array) -> Array:
	if device < 0:
		return []
	for b in RAW_BUTTONS:
		if Input.is_joy_button_pressed(device, b):
			return ["b", b, 1]
	var best := -1
	var best_v := 0.0
	for a in RAW_AXES:
		var v := Input.get_joy_axis(device, a) - (rest[a] if a < rest.size() else 0.0)
		if absf(v) > 0.6 and absf(v) > absf(best_v):
			best = a
			best_v = v
	if best >= 0:
		return ["a", best, signf(best_v)]
	return []


func raw_rest() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for a in RAW_AXES:
		out.append(raw_axis(a))
	return out
