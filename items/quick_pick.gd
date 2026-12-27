class_name QuickPick
extends RefCounted
## One item slot for everything the player carries. A tap of the item button
## moves to the next thing; held, it opens the quick pick (slow the world and
## draw the row while open is true), left and right move along the row, and
## letting go keeps the choice.
##
##   var pick := QuickPick.new()
##   func _physics_process(dt):
##       match pick.tick(dt, owned_items()):
##           "opened": Engine.time_scale = 0.3
##           "closed": Engine.time_scale = 1.0
##       if Input.is_action_just_pressed("fire"):
##           use(pick.selected)

## Input actions it reads.
var item_action := "item"
var left_action := "menu_left"
var right_action := "menu_right"
## Seconds the button must be held before the pick opens.
var hold_time := 0.22

## The selected item ("" when nothing is carried).
var selected := ""
## The quick pick is open (the button is held).
var open := false

var _hold := -1.0


## Call every frame with what is carried, in row order. Returns what happened:
## "opened", "moved" (selection changed), "closed", or "".
func tick(dt: float, owned: Array) -> String:
	if owned.is_empty():
		selected = ""
		open = false
		_hold = -1.0
		return ""
	if not owned.has(selected):
		selected = owned[0]
	if Input.is_action_just_pressed(item_action):
		_hold = 0.0
	if _hold < 0.0:
		return ""
	if Input.is_action_pressed(item_action):
		_hold += dt
		if _hold > hold_time and not open:
			open = true
			return "opened"
		if open:
			var d := int(Input.is_action_just_pressed(right_action)) - int(Input.is_action_just_pressed(left_action))
			if d != 0 and owned.size() > 1:
				selected = owned[posmod(owned.find(selected) + d, owned.size())]
				return "moved"
		return ""
	# let go
	_hold = -1.0
	if open:
		open = false
		return "closed"
	# a tap: on to the next thing. Using it is the game's job
	if owned.size() > 1:
		selected = owned[posmod(owned.find(selected) + 1, owned.size())]
		return "moved"
	return ""


## Drops the hold, as when something takes the controls away.
func cancel() -> void:
	_hold = -1.0
	open = false
