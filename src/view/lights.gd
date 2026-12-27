class_name Lights
extends RefCounted
## The four moving lights every surface answers (see Shaders). Slot 0 is her
## suit lamp, a cone; the others are points or, for the beam, a line.
##
## All colours here and in the shaders are ordinary screen (sRGB) values: the
## renderer draws unshaded surfaces as given, so the lighting sums are done in
## that space, as they were on the consoles this look comes from.

const LAMP := 0
const CANNON := 1
const BEAM := 2
const SPARE := 3

var _a: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
var _b: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
var _c: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
var ambient := Color(0.40, 0.38, 0.34)
var shafts := 1.0
var fog := Color(0.285, 0.25, 0.2)
var fog_range := Vector4(8, 58, 6, 19)
var lamp_dir := Vector3.FORWARD
var lamp_cos := 0.82
var time := 0.0


func point(slot: int, pos: Vector3, reach: float, c: Color, strength := 1.0) -> void:
	line(slot, pos, pos, reach, c, strength)


func line(slot: int, from: Vector3, to: Vector3, reach: float, c: Color, strength := 1.0) -> void:
	_a[slot] = Vector4(from.x, from.y, from.z, reach)
	_b[slot] = Vector4(to.x, to.y, to.z, 0.0)
	_c[slot] = Vector4(c.r * strength, c.g * strength, c.b * strength, 0.0)


func off(slot: int) -> void:
	_c[slot] = Vector4.ZERO


func apply() -> void:
	for i in 4:
		Shaders.set_global("rc_la%d" % i, _a[i])
		Shaders.set_global("rc_lb%d" % i, _b[i])
		Shaders.set_global("rc_lc%d" % i, _c[i])
	Shaders.set_global("rc_lamp", Vector4(lamp_dir.x, lamp_dir.y, lamp_dir.z, lamp_cos))
	Shaders.set_global("rc_ambient", Vector4(ambient.r, ambient.g, ambient.b, shafts))
	Shaders.set_global("rc_fog", Vector4(fog.r, fog.g, fog.b, 0.0))
	Shaders.set_global("rc_fog_range", fog_range)
	Shaders.set_global("rc_time", Vector4(time, 0, 0, 0))
