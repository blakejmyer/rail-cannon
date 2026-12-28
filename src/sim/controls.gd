class_name Controls
extends RefCounted
## What the player is asking for this frame, whatever it came from: a pad,
## the keyboard and mouse, or the test bot.

## Left stick: x is right, y is forward. Length 0 to 1.
var move := Vector2.ZERO
## Right stick: x is right, y is up.
var look := Vector2.ZERO
## Mouse movement this frame, already in radians (x right, y down).
var look_delta := Vector2.ZERO
## The view is being turned with a mouse: aim assistance never touches it.
var mouse := false
## L2 held: the cannon is ready.
var aim := false
## R2 travel, 0 to 1. A shot needs a fresh press.
var trigger := 0.0
## Shift held, for a keyboard: sprint for as long as it is down.
var sprint_hold := false
## These are true only on the frame the button goes down.
var swap := false
var precision := false
var reload := false
var sprint := false
