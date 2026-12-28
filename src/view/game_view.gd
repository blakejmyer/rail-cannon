class_name GameView
extends Node
## Draws the game. The 3D picture is rendered small (448 lines by default, at
## the window's shape) and stretched smoothly to the window, as a PS2 game on
## a television was; the HUD is drawn over it at full sharpness elsewhere.
##
## Each frame it reads the rules (Sim) and places the astronaut, the robots,
## the camera and the lights. Things that happen once (a shot, a footstep, a
## limb coming off) arrive as events and are turned into sparks, steam, shake
## and flashes here.

const RAIL := Color(0.75, 0.9, 1.0)
const SHIELD := Color(0.55, 0.85, 1.0)
const BOLT := Color(1.0, 0.25, 0.12)

var vp: SubViewport
var camera: Camera3D
var room: RoomView
var astro: AstronautView
var fx: Fx
var lights := Lights.new()
var render_height := 448
## Camera orbits her slowly instead of following the stick (title screen).
var attract := false

var _trail_vp: SubViewport
var _trail: ShaderMaterial
var _screen: ShaderMaterial
var _screen_rect: ColorRect
var _trail_rect: ColorRect
var _robots := {}
var _last_part := {}
var _limb_mesh := {}
var _scrap: Lit
var _trauma := 0.0
var _dip := 0.0
var _flash := 0.0
var _hurt := 0.0
var _muzzle := 0.0
var _blast := 0.0
var _blast_pos := Vector3.ZERO
var _blast_col := Color.WHITE
var _beam_light := 0.0
var _beam_from := Vector3.ZERO
var _beam_to := Vector3.ZERO
var _shield_mesh: ArrayMesh
var _t := 0.0
var _smoke_acc := 0.0
var _rng := RandomNumberGenerator.new()
var _warm: RobotView


func setup(sim: Sim) -> void:
	Shaders.setup()
	vp = SubViewport.new()
	vp.own_world_3d = true
	vp.audio_listener_enable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.handle_input_locally = false
	add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = lights.fog
	vp.add_child(env)
	camera = Camera3D.new()
	camera.near = 0.12
	camera.far = 140.0
	vp.add_child(camera)
	camera.make_current()
	room = RoomView.new()
	vp.add_child(room)
	room.build(sim.world)
	astro = AstronautView.new()
	vp.add_child(astro)
	fx = Fx.new()
	vp.add_child(fx)
	_scrap = Lit.new("plate")
	_scrap.put(&"gain", 1.15)
	for limb: String in RobotView.LIMB:
		var k := MeshKit.new()
		k.uv_scale = 0.9
		k.shade = 0.4
		RobotView.build_limb(k, limb, false)
		_limb_mesh[limb] = k.build()
	var ks := MeshKit.new()
	ks.uv_scale = 0.9
	ks.shade = 0.4
	RobotView.build_shield(ks, false)
	_shield_mesh = ks.build()
	# the frame-blend buffer: only blends while the rail is charging or firing
	_trail_vp = SubViewport.new()
	_trail_vp.disable_3d = true
	_trail_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	_trail_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_trail_vp)
	_trail_rect = ColorRect.new()
	_trail = ShaderMaterial.new()
	_trail.shader = Shaders.trail()
	_trail.set_shader_parameter(&"view", vp.get_texture())
	_trail_rect.material = _trail
	_trail_vp.add_child(_trail_rect)
	var layer := CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	_screen_rect = ColorRect.new()
	_screen_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen = ShaderMaterial.new()
	_screen.shader = Shaders.screen()
	_screen.set_shader_parameter(&"view", _trail_vp.get_texture())
	_screen_rect.material = _screen
	layer.add_child(_screen_rect)
	get_viewport().size_changed.connect(resize)
	resize()


func resize() -> void:
	var win := get_viewport().get_visible_rect().size
	var aspect := clampf(win.x / maxf(win.y, 1.0), 1.0, 2.6)
	var size := Vector2i(int(round(render_height * aspect * 0.5)) * 2, render_height)
	vp.size = size
	_trail_vp.size = size
	_trail_rect.size = Vector2(size)


func set_height(lines: int) -> void:
	render_height = lines
	resize()


func aspect() -> float:
	return float(vp.size.x) / float(vp.size.y)


## A point in the world, in window pixels. z is negative when it is behind the camera.
func project(p: Vector3) -> Vector3:
	var win := get_viewport().get_visible_rect().size
	var s := camera.unproject_position(p) * (win / Vector2(vp.size))
	return Vector3(s.x, s.y, -1.0 if camera.is_position_behind(p) else 1.0)


func stats() -> Dictionary:
	var rid := vp.get_viewport_rid()
	return {
		"draws": RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
			RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"tris": RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
			RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
	}


func reset() -> void:
	for id: int in _robots:
		(_robots[id][0] as Node).queue_free()
	_robots.clear()
	_last_part.clear()
	if _warm != null:
		_warm.queue_free()
		_warm = null
	fx.clear()
	astro.reset()
	_trauma = 0.0
	_hurt = 0.0
	_flash = 0.0
	_blast = 0.0
	_beam_light = 0.0


## Draws one of everything in front of the camera, behind the start cover,
## so the first shot of the real fight does not stutter while the phone
## prepares its shaders.
func warm_up(sim: Sim) -> void:
	var p := sim.pos + Vector3(0, 1.2, 0) + Sim.dir_of(sim.cam_yaw) * 2.0
	var floor_p := Vector3(p.x, 0.0, p.z)
	fx.flash(p, 0.5, Color(1, 1, 1, 0.5), 0.4)
	fx.flash(p, 0.5, Color(1, 1, 1, 0.5), 0.4, Fx.FRAME_GLOW)
	fx.sparks(p, Vector3.UP, 8, Color(1.0, 0.7, 0.3, 1.0), 3.0, 1.0, 0.4)
	fx.puff(p, Vector3.UP, 0.2, 0.6, 0.4, Color(1, 1, 1, 0.3), Fx.FRAME_STEAM)
	fx.puff(p, Vector3.UP, 0.2, 0.6, 0.4, Color(0.1, 0.1, 0.1, 0.5))
	fx.ripple(floor_p, 1.0, 0.4, 0.5)
	fx.splash(floor_p, 1.0)
	fx.scar(Vector3(p.x, 0.5, -World.HALF_Z + 0.02), Vector3(0, 0, 1), 0.4)
	fx.rail(p, p + Sim.dir_of(sim.cam_yaw) * 12.0)
	fx.glow(p, 0.3, Color(1, 1, 1, 0.5), Fx.FRAME_RING)
	fx.glow(p, 0.3, Color(1, 1, 1, 0.5), Fx.FRAME_ARC)
	fx.debris(_limb_mesh["arm_l"], _scrap, Transform3D(Basis.IDENTITY, p), Vector3.UP, 0.2)
	if _warm == null:
		_warm = RobotView.new(0)
		vp.add_child(_warm)
		_warm.position = floor_p + Sim.dir_of(sim.cam_yaw) * 4.0
	_trail.set_shader_parameter(&"keep", 0.3)
	_screen.set_shader_parameter(&"flash", 0.1)
	_screen.set_shader_parameter(&"hurt", 0.3)
	_screen.set_shader_parameter(&"heat", 0.3)
	_screen.set_shader_parameter(&"slow", 0.3)


func shake(amount: float, at := Vector3.INF, reach := 14.0) -> void:
	if at != Vector3.INF:
		amount *= clampf(1.0 - camera.global_position.distance_to(at) / reach, 0.0, 1.0)
	_trauma = minf(_trauma + amount, 1.0)


# ------------------------------------------------------------------ events

func on_event(e: Dictionary, sim: Sim) -> void:
	match e["t"]:
		"shot":
			var from: Vector3 = e["from"]
			var dir: Vector3 = e["dir"]
			var to: Vector3 = e["to"]
			_flash = 0.0 if sim.still_camera else 0.32
			_muzzle = 1.0
			_beam_light = 1.0
			_beam_from = from
			_beam_to = to
			if not sim.still_camera:
				shake(0.32)
			fx.flash(from + dir * 0.12, 0.8, Color(RAIL, 1.0), 0.09)
			fx.sparks(from, dir, 10, RAIL, 11.0, 0.35, 0.3)
			fx.rail(from, to)
			fx.ripple(Vector3(from.x, 0, from.z), 3.0, 0.8, 0.4)
			fx.puff(from, dir * 1.2 + Vector3.UP * 0.4, 0.1, 0.45, 0.6, Color(0.6, 0.62, 0.65, 0.3), Fx.FRAME_STEAM)
			for c: Dictionary in e["contacts"]:
				if c["kind"] == "world":
					_scenery_hit(c["pos"], c["normal"], c["surface"])
		"latch":
			astro.cannon.latch()
		"reload_transfer":
			fx.puff(astro.cannon.socket_world("rail"), Vector3.UP * 0.5, 0.05, 0.25, 0.5, Color(0.7, 0.72, 0.75, 0.3), Fx.FRAME_STEAM)
		"robot_hit":
			_robot_hit(e)
		"limb":
			_cut_limb(e)
		"robot_dead":
			_robot_dead(e)
		"bolt":
			var bf: Vector3 = e["from"]
			fx.flash(bf, 0.7, Color(BOLT, 1.0), 0.12)
			fx.sparks(bf, e["dir"], 8, BOLT, 6.0, 0.6, 0.3)
		"bolt_hit":
			var bp: Vector3 = e["pos"]
			fx.flash(bp, 0.6, Color(BOLT, 0.9), 0.14)
			fx.sparks(bp, e["normal"], 10, BOLT, 5.0, 0.9, 0.45)
			if e["kind"] != "player":
				fx.scar(bp, e["normal"], 0.25)
		"step":
			fx.ripple(e["pos"], 0.75 if e["heavy"] else 0.5, 1.2, 0.42)
			if e["heavy"]:
				fx.splash(e["pos"], 0.45)
			_dip = 0.0 if sim.still_camera else (0.045 if e["heavy"] else 0.028)
		"robot_step":
			fx.ripple(e["pos"], 1.3, 1.5, 0.5)
			fx.splash(e["pos"], 0.7)
			shake(0.1, e["pos"], 9.0)
		"slam":
			fx.splash(e["pos"], 2.6)
			fx.sparks((e["pos"] as Vector3) + Vector3(0, 0.2, 0), Vector3.UP, 14, Color(1.0, 0.7, 0.3, 1.0), 6.0, 1.0, 0.5)
			shake(0.75, e["pos"], 16.0)
		"ram":
			fx.splash(e["pos"], 1.6)
		"hurt":
			_hurt = 1.0
			astro.hurt()
			shake(0.8)
			fx.sparks(sim.pos + Vector3(0, 1.2, 0), e["dir"], 12, Color(1.0, 0.8, 0.4, 1.0), 5.0, 1.0, 0.5)
		"dead":
			shake(1.0)
			fx.splash(sim.pos, 2.0)


## Where a shot stops on the room itself: a dull knock, dust and a scar.
func _scenery_hit(pos: Vector3, n: Vector3, surface: String) -> void:
	if surface == "water":
		fx.puff(pos + Vector3(0, 0.1, 0), Vector3(0, 2.6, 0), 0.25, 1.2, 1.2, Color(0.8, 0.8, 0.78, 0.5), Fx.FRAME_STEAM)
		fx.ripple(pos, 2.2, 1.0, 0.6)
		fx.splash(pos, 1.2)
		return
	fx.scar(pos, n, 0.55)
	fx.sparks(pos, n, 12, Color(1.0, 0.6, 0.25, 1.0), 6.0, 0.9, 0.5)
	fx.flash(pos + n * 0.1, 0.5, Color(1.0, 0.7, 0.4, 0.8), 0.1, Fx.FRAME_GLOW)
	for i in 3:
		fx.puff(pos + n * 0.1, n * 1.2 + fx.rand_dir() * 0.6, 0.15, 0.7, 0.9, Color(0.35, 0.33, 0.3, 0.45))


## A rail shot on a robot. Each outcome looks different: a shield rings and
## throws the shot off, the joint behind it arcs, bare machinery bursts.
func _robot_hit(e: Dictionary) -> void:
	var p: Vector3 = e["pos"]
	var d: Vector3 = e["dir"]
	_last_part[e["id"]] = e["zone"]
	var entry: Array = _robots.get(e["id"], [])
	var view: RobotView = entry[0] if not entry.is_empty() else null
	match e["outcome"]:
		"fracture", "shield_break":
			var broke: bool = e["outcome"] == "shield_break"
			fx.flash(p - d * 0.1, 1.5 if broke else 1.0, Color(SHIELD, 1.0), 0.16)
			fx.glow(p - d * 0.1, 0.9, Color(SHIELD, 0.9), Fx.FRAME_RING)
			fx.sparks(p, -d, 26 if broke else 16, SHIELD, 9.0, 1.0, 0.5)
			_blast = 0.8
			_blast_pos = p - d * 0.3
			_blast_col = SHIELD
			shake(0.3, p, 30.0)
			if view != null:
				view.crack(int(e["fractures"]))
				if broke:
					_drop_shield(view, d)
		"actuator":
			fx.flash(p, 1.1, Color(1.0, 0.85, 0.5, 1.0), 0.16)
			fx.sparks(p, -d + Vector3.UP, 30, Color(1.0, 0.75, 0.3, 1.0), 8.0, 1.0, 0.8)
			for i in 4:
				fx.glow(p + fx.rand_dir() * 0.25, 0.3, Color(0.7, 0.9, 1.0, 0.9), Fx.FRAME_ARC, _rng.randf() * TAU)
			_blast = 0.8
			_blast_pos = p
			_blast_col = Color(1.0, 0.7, 0.3)
			shake(0.35, p, 30.0)
			if view != null:
				_drop_shield(view, d)
				fx.emitter("sparks", func() -> Vector3: return view.actuator_world() if is_instance_valid(view) else Vector3.ZERO, 2.0, 9.0)
		"stop":
			# armour: a small hard spark, nothing more
			fx.sparks(p, -d, 6, Color(0.9, 0.9, 1.0, 1.0), 6.0, 0.6, 0.25)
			fx.flash(p, 0.25, Color(1, 1, 1, 0.7), 0.06)
		_:
			fx.sparks(p, -d, 20, Color(1.0, 0.75, 0.35, 1.0), 7.0, 1.0, 0.6)
			fx.sparks(p, d, 14, Color(1.0, 0.75, 0.35, 1.0), 10.0, 0.5, 0.5)
			fx.flash(p, 0.8, Color(1.0, 0.8, 0.5, 0.9), 0.12)
			shake(0.2, p, 30.0)


func _drop_shield(view: RobotView, dir: Vector3) -> void:
	var at := view.shield_world()
	view.drop_shield()
	fx.debris(_shield_mesh, _scrap, at, dir * 2.0 - view.global_transform.basis.x * 2.5 + Vector3(0, 2.5, 0), 0.1)
	fx.splash(Vector3(at.origin.x, 0, at.origin.z), 1.5)


func _cut_limb(e: Dictionary) -> void:
	var entry: Array = _robots.get(e["id"], [])
	if entry.is_empty():
		return
	var view: RobotView = entry[0]
	var limb: String = e["limb"]
	var bone: int = RobotView.LIMB[limb][0]
	var at := view.skel.global_transform * view.skel.get_bone_global_pose(bone)
	view.cut(limb)
	var dir: Vector3 = e["dir"]
	var side := view.global_transform.basis.x * (-1.0 if limb.ends_with("_l") else 1.0)
	fx.debris(_limb_mesh[limb], _scrap, at, dir * 2.5 + side * 2.2 + Vector3(0, 3.2, 0), 0.18)
	fx.sparks(at.origin, side + Vector3.UP * 0.5, 26, Color(1.0, 0.7, 0.3, 1.0), 7.0, 0.9, 0.8)
	fx.flash(at.origin, 0.9, Color(1.0, 0.8, 0.5, 1.0), 0.16)
	fx.emitter("sparks", func() -> Vector3: return view.joint_world(limb) if is_instance_valid(view) else Vector3.ZERO, 1.6, 9.0)
	shake(0.3)
	_blast = 0.7
	_blast_pos = at.origin
	_blast_col = Color(1.0, 0.6, 0.25)


func _robot_dead(e: Dictionary) -> void:
	var entry: Array = _robots.get(e["id"], [])
	if entry.is_empty():
		return
	var view: RobotView = entry[0]
	var core := view.core_world()
	if _last_part.get(e["id"], "") == "head" and e["kind"] == "scout":
		core = view.eye_world()
		view.lose_head()
	fx.flash(core, 1.6, Color(1.0, 0.85, 0.6, 1.0), 0.22)
	fx.sparks(core, Vector3.UP, 36, Color(1.0, 0.7, 0.3, 1.0), 8.0, 1.0, 0.9)
	for i in 5:
		fx.puff(core, fx.rand_dir() * 1.5 + Vector3(0, 1.0, 0), 0.4, 1.5, 1.6, Color(0.08, 0.075, 0.07, 0.7))
	fx.emitter("smoke", func() -> Vector3: return view.core_world() if is_instance_valid(view) else Vector3.ZERO, 5.0, 5.0)
	_blast = 1.0
	_blast_pos = core
	_blast_col = Color(1.0, 0.65, 0.3)
	shake(0.45, core, 30.0)


# -------------------------------------------------------------------- frame

func sync(sim: Sim, dt: float, real_dt: float) -> void:
	_t += dt
	var T := sim.T
	sim.cam_aspect = aspect()
	astro.sync(sim, dt)
	for r in sim.robots:
		if not _robots.has(r.id):
			var view := RobotView.new(r.id, r.kind)
			vp.add_child(view)
			_robots[r.id] = [view, r]
	for id: int in _robots:
		var view2: RobotView = _robots[id][0]
		var r2: RobotSim = _robots[id][1]
		if r2.alive or r2.dead_t < 4.0:
			view2.sync(r2, T, dt)
		if r2.alive and r2.st == RobotSim.St.AIM:
			# a carrier about to fire: its gun burns and a thin line shows where
			var k := r2.windup_k()
			var gun := r2.gun_point()
			fx.glow(gun, 0.15 + 0.35 * k, Color(BOLT, 0.5 + 0.5 * k))
			if k > 0.75:
				fx.glow(gun, 0.9, Color(BOLT, 0.5), Fx.FRAME_FLARE, _t * 9.0)
			var to := r2.aim_at - gun
			for i in 7:
				fx.glow(gun + to * ((i + 1) / 8.0), 0.05, Color(BOLT, 0.25 + 0.5 * k))
		if view2.eye_power > 0.05:
			var eye := view2.eye_world()
			fx.glow(eye, 0.16 + 0.05 * view2.eye_power, Color(view2.eye_color, minf(0.5 * view2.eye_power, 1.0)))
			if view2.eye_power > 1.3:
				fx.glow(eye, 0.5, Color(view2.eye_color, 0.35), Fx.FRAME_HALO)
	_cannon_fx(sim, dt)
	_camera(sim, real_dt)
	_light(sim, real_dt)
	fx.step(dt, sim.pos)
	# the screen: flash, hurt
	_flash = maxf(_flash - real_dt / 0.075, 0.0)
	_hurt = maxf(_hurt - real_dt * 1.4, 0.0)
	_trail.set_shader_parameter(&"keep", 0.0)
	_screen.set_shader_parameter(&"flash", _flash)
	var low := 1.0 - sim.hp / T.health
	_screen.set_shader_parameter(&"hurt", maxf(_hurt, low * low * 0.7 * (0.8 + 0.2 * sin(_t * 5.0))))
	_screen.set_shader_parameter(&"dim", 0.6 if sim.phase == Sim.Phase.DEAD else 0.0)
	_screen.set_shader_parameter(&"heat", 0.0)
	_screen.set_shader_parameter(&"slow", 0.0)


## What the cannon and the robots' shots give off each frame.
func _cannon_fx(sim: Sim, dt: float) -> void:
	var cannon := astro.cannon
	_muzzle = maxf(_muzzle - dt * 9.0, 0.0)
	for b in sim.bolts:
		var bp: Vector3 = b["pos"]
		fx.glow(bp, 0.3, Color(BOLT, 0.95))
		fx.glow(bp - (b["dir"] as Vector3) * 0.35, 0.2, Color(BOLT, 0.5))
		fx.glow(bp, 0.7, Color(BOLT, 0.3), Fx.FRAME_HALO)
	if not cannon.visible:
		return
	fx.glow(astro.lamp_world(), 0.09, Color(1.0, 0.95, 0.8, 0.9))
	# just after a shot the barrel breathes a little steam
	var age := CannonView.shot_age(sim)
	if age > 0.08 and age < 0.5:
		_smoke_acc += dt * 14.0
	while _smoke_acc >= 1.0:
		_smoke_acc -= 1.0
		fx.puff(cannon.muzzle_world(), Vector3(_rng.randf_range(-0.2, 0.2), 0.7, _rng.randf_range(-0.2, 0.2)), 0.05, 0.3, 0.9,
			Color(0.6, 0.62, 0.65, 0.25), Fx.FRAME_WISP)


func _camera(sim: Sim, dt: float) -> void:
	var T := sim.T
	_trauma = maxf(_trauma - dt * 1.5, 0.0)
	_dip = _dip * exp(-dt * 9.0)
	var pos := sim.cam_pos
	var dir := sim.view_dir()
	if attract:
		var a := _t * 0.12 + 2.4
		pos = sim.pos + Vector3(sin(a) * 4.4, 1.75 + 0.2 * sin(_t * 0.2), cos(a) * 4.4)
		dir = (sim.pos + Vector3(0, 1.15, 0) - pos).normalized()
	# the jolt of a hit and the weight of a step: the camera moves, never where it looks
	var amp := _trauma * _trauma * T.shake
	var t := _t * 31.0
	var jitter := Vector3(sin(t * 1.3) + sin(t * 2.9 + 1.0), sin(t * 1.7 + 2.0) + sin(t * 3.7), sin(t * 2.3 + 4.0)) * 0.5
	pos += Vector3(jitter.x, jitter.y, 0) * amp * 0.05 - Vector3(0, _dip, 0)
	pos.y = maxf(pos.y, 0.25)
	camera.look_at_from_position(pos, pos + dir, Vector3.UP)
	camera.rotate_object_local(Vector3.FORWARD, jitter.z * amp * 0.03)
	camera.fov = sim.cam_fov


func _light(sim: Sim, dt: float) -> void:
	lights.time = _t
	var cannon := astro.cannon
	var low := sim.hp < 35.0 and sim.phase == Sim.Phase.FIGHT
	var lamp := 1.4
	if low:
		lamp *= 0.8 + 0.2 * signf(sin(_t * 23.0) + 0.6)
	if sim.phase == Sim.Phase.DEAD:
		lamp *= maxf(1.0 - sim.phase_t * 1.5, 0.15)
	lights.lamp_dir = Sim.dir_of(sim.turret_yaw, sim.cannon_pitch * 0.6 - 0.06)
	lights.point(Lights.LAMP, astro.lamp_world(), 19.0, Color(1.0, 0.92, 0.78), lamp)
	# the cannon's own light: the muzzle flash, then the hot seam while the round seats
	var age := CannonView.shot_age(sim)
	if _muzzle > 0.0:
		lights.point(Lights.CANNON, cannon.muzzle_world(), 14.0, RAIL, 3.0 * _muzzle)
	elif age < sim.T.cycle:
		lights.point(Lights.CANNON, cannon.socket_world("rail"), 3.0, CannonView.HOT, 0.6 * (1.0 - age / sim.T.cycle))
	else:
		lights.off(Lights.CANNON)
	# the shot lights everything along its length for a moment
	_beam_light = maxf(_beam_light - dt * 7.0, 0.0)
	if _beam_light > 0.0:
		lights.line(Lights.BEAM, _beam_from, _beam_to, 9.0, RAIL, 2.2 * _beam_light)
	else:
		lights.off(Lights.BEAM)
	# the spare light goes to whatever is brightest: a blast, a fresh scar, an angry robot
	_blast = maxf(_blast - dt * 3.5, 0.0)
	var hot := fx.hot_spot()
	if attract:
		# the title: a warm light from beside the camera, so her face and suit read
		lights.point(Lights.SPARE, camera.global_position + camera.global_transform.basis.x * 1.5 + Vector3(0, 0.8, 0), 11.0,
			Color(1.0, 0.82, 0.6), 1.5)
	elif _blast > 0.0:
		lights.point(Lights.SPARE, _blast_pos, 13.0, _blast_col, 2.6 * _blast)
	elif not hot.is_empty():
		var heat: float = hot["heat"]
		lights.point(Lights.SPARE, hot["pos"], 6.0, Color(1.0, 0.5, 0.15), 1.6 * heat * heat)
	else:
		var best: RobotView = null
		var near := 1.0e9
		for id: int in _robots:
			var v: RobotView = _robots[id][0]
			var d := v.position.distance_to(sim.pos)
			if v.eye_power > 0.5 and d < near:
				near = d
				best = v
		if best != null:
			lights.point(Lights.SPARE, best.core_world() + best.global_transform.basis.z * -0.5, 5.5, best.eye_color, 0.45 * best.eye_power)
		else:
			lights.off(Lights.SPARE)
	lights.apply()
