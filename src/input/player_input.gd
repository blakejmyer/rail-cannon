class_name PlayerInput
extends RefCounted
## Turns the controller (or, on a desktop, the keyboard and mouse) into the
## Controls the rules read.
##
##   L2 hold    ready the cannon           right mouse button
##   R2 press   fire                       left mouse button
##   R3         swap shoulder              Q
##   R1         precision, while ready     middle mouse button, or F
##   X          reload                     R
##   L3         sprint                     Shift (held)

var c := Controls.new()
## Mouse movement since the last frame, gathered by main.gd.
var mouse := Vector2.ZERO
var _keys_was := {}
var _mouse_last := false
var _mid_was := false


func read(_dt: float, pad: Pad, T: Tuning) -> Controls:
	c.move = pad.move
	c.look = pad.look
	c.aim = pad.aim > 0.4
	c.trigger = pad.fire
	c.swap = pad.pressed["swap"] or _hit(KEY_Q)
	c.precision = pad.pressed["r1"] or _hit(KEY_F)
	c.reload = pad.pressed["reload"] or _hit(KEY_R)
	c.sprint = pad.pressed["sprint"]
	c.sprint_hold = Input.is_physical_key_pressed(KEY_SHIFT)
	# keyboard and mouse, for playing at a desk
	var kx := float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	var ky := float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
	if kx != 0.0 or ky != 0.0:
		c.move = Vector2(kx, ky).normalized()
	c.look_delta = Vector2.ZERO
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if captured:
		c.look_delta = mouse * deg_to_rad(T.mouse_sens)
		c.aim = c.aim or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			c.trigger = 1.0
		var mid := Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
		c.precision = c.precision or (mid and not _mid_was)
		_mid_was = mid
	# whichever was used last decides whether aim assistance applies: a mouse gets none
	if mouse.length() > 0.0 and captured:
		_mouse_last = true
	elif pad.look.length() > 0.3 or pad.aim > 0.4 or pad.fire > 0.4:
		_mouse_last = false
	c.mouse = _mouse_last
	mouse = Vector2.ZERO
	return c



func _hit(key: Key) -> bool:
	var now := Input.is_physical_key_pressed(key)
	var was: bool = _keys_was.get(key, false)
	_keys_was[key] = now
	return now and not was
