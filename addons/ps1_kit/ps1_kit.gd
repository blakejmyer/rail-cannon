class_name Ps1Kit
extends RefCounted
## Entry point for the 2am PS1 kit. Call Ps1Kit.setup() once at start-up,
## before any kit shader is loaded, so a project that has not declared the
## kit's global shader uniforms in Project Settings still works.

const SHADERS := "res://addons/ps1_kit/shaders/"


## Declares the global uniforms the kit's shaders read, if the project has not.
static func setup() -> void:
	if not ProjectSettings.has_setting("shader_globals/ps1_wobble"):
		RenderingServer.global_shader_parameter_add("ps1_wobble", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0)


## Vertex snapping on (1) or off (0) for every kit shader at once.
static func set_wobble(k: float) -> void:
	RenderingServer.global_shader_parameter_set("ps1_wobble", k)


## A ShaderMaterial on one of the kit's shaders, by name ("world", "toon", ...).
static func material(shader_name: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADERS + shader_name + ".gdshader")
	return m
