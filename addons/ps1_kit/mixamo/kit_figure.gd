class_name KitFigure
extends Node3D
## A ready-to-use character: the kit's Mixamo skeleton wearing a baked skin
## (tools/bake_skin.gd), drawn with the toon shader, playing the kit's clips,
## with SpringSway on its hair and jacket. Faces +Z.
##
##   var f := KitFigure.make()                         # the kit's generic base body
##   var g := KitFigure.make(load("res://chars/guard/guard_skin.res"),
##                           load("res://chars/guard/guard.png"))
##   add_child(f)
##   f.play("walking")
##   f.wind = Vector3(8, 0, 0)

const BASE_SKIN := "res://addons/ps1_kit/body/base/base_skin.res"
const BASE_TEX := "res://addons/ps1_kit/body/base/base.png"
## Clips that loop on the spot (hips pinned so the game moves the figure).
const LOOPS := ["idle", "walking", "fast_run", "crouching_idle", "crouching_walk", "pistol_aim_idle",
	"pistol_walk", "carrying_idle", "walking_carrying", "wall_idle", "firing_rifle", "being_carried",
	"kneeling_inspecting", "talking_on_phone", "strangling", "being_strangled", "sneak_walk",
	"cover_sneak_left", "cover_sneak_right"]
const PINNED := ["stand_to_roll", "hit_reaction", "petting"]

static var _female: AnimationLibrary

var skeleton: Skeleton3D
var anim: AnimationPlayer
var mesh: MeshInstance3D
var material: ShaderMaterial
var sway := SpringSway.new()
## World-space wind on the hair and jacket, roughly metres per second.
var wind := Vector3.ZERO
var speed := 1.0


static func make(skin: Mesh = null, texture: Texture2D = null) -> KitFigure:
	var f := KitFigure.new()
	f._build(skin if skin else load(BASE_SKIN), texture if texture else load(BASE_TEX))
	return f


## The kit's female clip library, shared by every figure.
static func library() -> AnimationLibrary:
	if _female == null:
		_female = MixamoLibrary.load_dir(MixamoLibrary.FEMALE, LOOPS, PINNED)
	return _female


func _build(skin: Mesh, texture: Texture2D) -> void:
	var scene: Node3D = (load(MixamoLibrary.BASE) as PackedScene).instantiate()
	scene.scale = Vector3.ONE * MixamoLibrary.FBX_SCALE
	add_child(scene)
	skeleton = scene.find_child("Skeleton3D", true, false)
	anim = scene.find_child("AnimationPlayer", true, false)
	mesh = scene.find_children("*", "MeshInstance3D", true, false)[0]
	mesh.mesh = skin
	mesh.extra_cull_margin = 4.0      # skinned bounds are tiny at the FBX's scale
	material = Ps1Kit.material("toon")
	material.set_shader_parameter("tex", texture)
	for i in mesh.mesh.get_surface_count():
		mesh.set_surface_override_material(i, material)
	for lib in anim.get_animation_library_list():
		anim.remove_animation_library(lib)
	anim.add_animation_library("", library())
	sway.faces_x = false
	play("idle", 0.0)


func play(clip: String, blend := 0.15) -> void:
	if anim.has_animation(clip):
		anim.play(clip, blend, speed)


func _process(dt: float) -> void:
	sway.update(dt, global_transform, wind)
	sway.apply(material)
