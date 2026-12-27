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
var aim := false
## R2 travel, 0 to 1.
var trigger := 0.0
var vent := false
var zoom := false
## These three are true only on the frame the button goes down.
var dash := false
var cancel := false
var swap := false
