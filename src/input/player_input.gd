class_name PlayerInput
extends RefCounted
## Turns the controller (or, on a desktop, the keyboard and mouse) into the
## Controls the rules read. R3 is two controls in one: a quick click swaps
## shoulders, holding it zooms.

const TAP := 0.22

var c := Controls.new()
## Mouse movement since the last frame, gathered by main.gd.
var mouse := Vector2.ZERO
var _r3_t := 0.0
var _r3_was := false
var _keys_was := {}


func read(dt: float, pad: Pad, T: Tuning) -> Controls:
	c.dash = pad.pressed["dash"]
	c.cancel = pad.pressed["cancel"]
	c.swap = false
	c.move = pad.move
	c.look = pad.look
	c.aim = pad.aim > 0.4
	c.trigger = pad.fire
	c.vent = pad.down["vent"]
	var r3: bool = pad.down["swap"] or Input.is_physical_key_pressed(KEY_V)
	if r3:
		_r3_t += dt
	elif _r3_was:
		c.swap = _r3_t <= TAP
		_r3_t = 0.0
	_r3_was = r3
	c.zoom = (r3 and _r3_t > TAP) or Input.is_physical_key_pressed(KEY_Z)
	# keyboard and mouse, for playing at a desk
	var kx := float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	var ky := float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
	if kx != 0.0 or ky != 0.0:
		c.move = Vector2(kx, ky).normalized()
	c.vent = c.vent or Input.is_physical_key_pressed(KEY_F) or Input.is_physical_key_pressed(KEY_Q)
	c.dash = c.dash or _hit(KEY_SPACE)
	c.cancel = c.cancel or _hit(KEY_C)
	c.look_delta = Vector2.ZERO
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		c.look_delta = mouse * deg_to_rad(T.mouse_sens)
		c.aim = c.aim or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			c.trigger = 1.0
	mouse = Vector2.ZERO
	return c


func _hit(key: Key) -> bool:
	var now := Input.is_physical_key_pressed(key)
	var was: bool = _keys_was.get(key, false)
	_keys_was[key] = now
	return now and not was
