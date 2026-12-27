class_name Lit
extends RefCounted
## One surface look, as a pair of materials: the surface itself and its
## upside-down twin that is drawn under the water as the reflection.
## Set a value with put() and both stay in step.

var main := ShaderMaterial.new()
var mirror := ShaderMaterial.new()
var glow := PackedVector3Array()


func _init(tex: String, scissor := false) -> void:
	main.shader = Shaders.lit(false, scissor)
	mirror.shader = Shaders.lit(true, scissor)
	glow.resize(8)
	put(&"tex", Tex.of(tex))
	put(&"fade", 0.82)


func put(key: StringName, v: Variant) -> void:
	main.set_shader_parameter(key, v)
	mirror.set_shader_parameter(key, v)


## Sets one glow slot (1 to 7); call push_glow() once all are set.
func set_glow(slot: int, c: Color, strength := 1.0) -> void:
	glow[slot] = Vector3(c.r, c.g, c.b) * strength


func push_glow() -> void:
	put(&"emit", glow)


## Gives a mesh this look and its reflection. Things that move get a wide
## margin so the reflection is not culled when the thing itself is off screen.
func dress(mi: GeometryInstance3D, margin := 6.0, reflect := true) -> void:
	mi.material_override = main
	mi.material_overlay = mirror if reflect else null
	mi.extra_cull_margin = margin
