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
var _kick := 0.0
var _dip := 0.0
var _flash := 0.0
var _hurt := 0.0
var _muzzle := 0.0
var _muzzle_col := Color.WHITE
var _blast := 0.0
var _blast_pos := Vector3.ZERO
var _blast_col := Color.WHITE
var _beam_light := 0.0
var _beam_stage := 1
var _keep := 0.0
var _dim := 0.0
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
	fx.beam(p, p + Sim.dir_of(sim.cam_yaw) * 12.0, 3)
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
	var T := sim.T
	match e["t"]:
		"stage":
			fx.sparks(astro.cannon.muzzle_world(), sim.cannon_dir(), 4 + int(e["n"]) * 3, CannonView.STAGE_COLORS[int(e["n"]) - 1], 3.0, 1.0, 0.3)
			shake(0.06 * int(e["n"]))
		"fizzle":
			fx.puff(astro.cannon.muzzle_world(), sim.cannon_dir() * 0.6, 0.08, 0.3, 0.5, Color(0.6, 0.55, 0.5, 0.35), Fx.FRAME_STEAM)
		"cancel":
			for i in 2:
				fx.puff(astro.cannon.vent_world(i), Vector3.UP * 1.2, 0.1, 0.5, 0.8, Color(0.75, 0.75, 0.75, 0.45), Fx.FRAME_STEAM)
		"release":
			_dim = 1.0
		"fire":
			var s: int = e["stage"]
			var col := CannonView.STAGE_COLORS[s - 1]
			astro.fire(s)
			_flash = [0.3, 0.5, 0.75][s - 1]
			_kick = [1.5, 3.5, 5.0][s - 1]
			_muzzle = 1.0
			_muzzle_col = col
			_beam_stage = s
			_beam_light = 1.0
			_dim = 0.0
			shake([0.22, 0.45, 0.7][s - 1])
			var from: Vector3 = e["from"]
			var dir: Vector3 = e["dir"]
			fx.flash(from + dir * 0.15, [0.5, 0.85, 1.4][s - 1], Color(col, 1.0), 0.1)
			fx.sparks(from, dir, 4 + s * 4, col, 9.0, 0.5, 0.35)
			fx.beam(sim.beam_from, sim.beam_to, s)
			if s >= 2:
				fx.ripple(Vector3(from.x, 0, from.z), 2.0 + s, 0.9, 0.45)
			fx.puff(from, dir * 1.5 + Vector3.UP * 0.5, 0.15, 0.6, 0.7, Color(0.5, 0.48, 0.45, 0.3), Fx.FRAME_STEAM)
		"impact", "scorch":
			var first: bool = e["t"] == "impact"
			var pos: Vector3 = e["pos"]
			var n: Vector3 = e["normal"]
			var st: int = e["stage"]
			if e["kind"] == "water":
				fx.puff(pos + Vector3(0, 0.1, 0), Vector3(_rng.randf_range(-0.5, 0.5), 2.2, _rng.randf_range(-0.5, 0.5)), 0.25, 1.1,
					1.3, Color(0.8, 0.8, 0.78, 0.5), Fx.FRAME_STEAM)
				if first or _rng.randf() < 0.25:
					fx.ripple(pos, 1.2 + st * 0.5, 1.0, 0.5)
			else:
				fx.scar(pos, n, [0.3, 0.5, 0.8][st - 1])
				fx.sparks(pos, n, (6 + st * 6) if first else 1, CannonView.STAGE_COLORS[st - 1], 7.0, 0.9, 0.6)
			if first:
				fx.flash(pos + n * 0.1, 0.35 + st * 0.3, Color(CannonView.STAGE_COLORS[st - 1], 0.9), 0.14, Fx.FRAME_GLOW)
		"robot_hit":
			var p2: Vector3 = e["pos"]
			var d2: Vector3 = e["dir"]
			_last_part[e["id"]] = e["part"]
			fx.sparks(p2, -d2, 8 + int(e["stage"]) * 6, Color(1.0, 0.75, 0.35, 1.0), 7.0, 1.0, 0.6)
			fx.flash(p2, 0.3 + int(e["stage"]) * 0.25, Color(1.0, 0.8, 0.5, 0.9), 0.12)
			shake(0.1 * int(e["stage"]))
		"limb":
			_cut_limb(e)
		"robot_dead":
			_robot_dead(e)
		"robot_down":
			fx.splash(e["pos"], 2.0)
		"vent_perfect":
			var c: Vector3 = e["pos"]
			for i in 30:
				var a := TAU * i / 30.0
				var out := Vector3(cos(a), 0, sin(a))
				fx.puff(c + out * 0.5 + Vector3(0, 0.5, 0), out * 6.5 + Vector3(0, 0.6, 0), 0.4, 1.3, 0.9, Color(0.85, 0.95, 1.0, 0.6),
					Fx.FRAME_STEAM, 2.2)
			fx.ripple(c, T.blast_radius + 1.5, 0.8, 0.9)
			fx.ripple(c, T.blast_radius * 0.6, 0.5, 0.7)
			_blast = 1.0
			_blast_pos = c + Vector3(0, 1.0, 0)
			_blast_col = Color(0.7, 0.9, 1.0)
			shake(0.35)
		"vent_miss":
			for i in 2:
				fx.puff(astro.cannon.vent_world(i), Vector3.UP * 0.8, 0.1, 0.5, 0.7, Color(0.15, 0.14, 0.13, 0.6))
		"overheat":
			for i in 2:
				fx.sparks(astro.cannon.vent_world(i), Vector3.UP, 12, Color(1.0, 0.5, 0.15, 1.0), 4.0, 1.0, 0.6)
			shake(0.3)
		"dash":
			var back: Vector3 = -(e["dir"] as Vector3)
			var tp := astro.thruster_world()
			fx.flash(tp, 0.5, Color(0.7, 0.85, 1.0, 1.0), 0.18)
			for i in 8:
				fx.puff(tp + back * i * 0.08, back * (2.0 + i * 0.4) + Vector3(0, 0.3, 0), 0.15, 0.75, 0.7, Color(0.85, 0.88, 0.9, 0.5),
					Fx.FRAME_STEAM, 2.0)
			fx.splash(e["pos"], 1.4)
			shake(0.15)
		"dash_cough":
			fx.puff(astro.thruster_world(), Vector3(0, 0.5, 0), 0.08, 0.35, 0.6, Color(0.12, 0.11, 0.1, 0.6))
		"step":
			fx.ripple(e["pos"], 0.75 if e["heavy"] else 0.5, 1.2, 0.42)
			if e["heavy"]:
				fx.splash(e["pos"], 0.45)
			_dip = 0.045 if e["heavy"] else 0.028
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
	if _last_part.get(e["id"], "") == "head" and e["cause"] != "pulse":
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
			var view := RobotView.new(r.id)
			vp.add_child(view)
			_robots[r.id] = [view, r]
	for id: int in _robots:
		var view2: RobotView = _robots[id][0]
		var r2: RobotSim = _robots[id][1]
		if r2.alive or r2.dead_t < 4.0:
			view2.sync(r2, T, dt)
		if view2.eye_power > 0.05:
			var eye := view2.eye_world()
			fx.glow(eye, 0.16 + 0.05 * view2.eye_power, Color(view2.eye_color, minf(0.5 * view2.eye_power, 1.0)))
			if view2.eye_power > 1.3:
				fx.glow(eye, 0.5, Color(view2.eye_color, 0.35), Fx.FRAME_HALO)
	_cannon_fx(sim, dt)
	_camera(sim, real_dt)
	_light(sim, real_dt)
	fx.step(dt, sim.pos)
	# the screen: flash, hurt, heat at the edges, slow motion, the rail's smear
	_flash = maxf(_flash - real_dt / 0.075, 0.0)
	_hurt = maxf(_hurt - real_dt * 1.4, 0.0)
	_dim = maxf(_dim - real_dt * 5.0, 0.0)
	var rail := (sim.cstate == Sim.Cannon.BEAM and sim.beam_stage == 3) or (sim.cstate == Sim.Cannon.CHARGING and sim.stage >= 3)
	_keep = move_toward(_keep, 0.5 if rail else 0.0, real_dt * 3.0)
	_trail.set_shader_parameter(&"keep", _keep)
	_screen.set_shader_parameter(&"flash", _flash)
	var low := 1.0 - sim.hp / T.health
	_screen.set_shader_parameter(&"hurt", maxf(_hurt, low * low * 0.7 * (0.8 + 0.2 * sin(_t * 5.0))))
	_screen.set_shader_parameter(&"dim", _dim * 0.4 + (0.6 if sim.phase == Sim.Phase.DEAD else 0.0))
	var over := sim.cstate == Sim.Cannon.OVERHEAT
	_screen.set_shader_parameter(&"heat", smoothstep(0.7, 1.0, sim.heat_frac()) * (0.6 + (0.4 * sin(_t * 12.0) if over else 0.0)))
	_screen.set_shader_parameter(&"slow", clampf((1.0 - sim.time_scale) / 0.65, 0.0, 1.0))


## What the cannon gives off each frame: charge glow, beam, steam, smoke.
func _cannon_fx(sim: Sim, dt: float) -> void:
	var cannon := astro.cannon
	if not cannon.visible:
		return
	var muzzle := cannon.muzzle_world()
	var h := sim.heat_frac()
	fx.glow(astro.lamp_world(), 0.09, Color(1.0, 0.95, 0.8, 0.9))
	match sim.cstate:
		Sim.Cannon.CHARGING, Sim.Cannon.PREFIRE:
			var k := sim.charge_frac()
			var col := CannonView.STAGE_COLORS[clampi(sim.stage - 1, 0, 2)]
			if sim.cstate == Sim.Cannon.CHARGING:
				fx.glow(muzzle, 0.08 + 0.3 * k + 0.03 * sin(_t * 50.0) * sim.stage, Color(col, 0.55 + 0.4 * k))
			if sim.stage >= 2 and _rng.randf() < 0.3 * sim.stage:
				var cb := cannon.global_transform
				fx.glow(cb * Vector3(_rng.randf_range(-0.12, 0.12), _rng.randf_range(-0.12, 0.12), _rng.randf_range(-1.0, -0.5)),
					_rng.randf_range(0.08, 0.2), Color(col, 0.9), Fx.FRAME_ARC, _rng.randf() * TAU)
			if sim.stage >= 3:
				fx.glow(muzzle, 0.7 + 0.15 * sin(_t * 43.0), Color(col, 0.5), Fx.FRAME_FLARE, _t * 3.0)
				if _rng.randf() < 0.5:
					fx.sparks(muzzle, fx.rand_dir(), 1, col, 2.5, 1.0, 0.3)
		Sim.Cannon.BEAM:
			if sim.beam_stage >= 2:
				fx.beam(sim.beam_from, sim.beam_to, sim.beam_stage)
				_beam_light = 1.0
				var col2 := CannonView.STAGE_COLORS[sim.beam_stage - 1]
				fx.glow(muzzle, 0.5 if sim.beam_stage == 2 else 0.9, Color(col2, 0.9), Fx.FRAME_FLARE, _t * 9.0)
				fx.glow(sim.beam_to, 0.7 if sim.beam_stage == 2 else 1.3, Color(col2, 0.8))
				if sim.beam_stage == 3:
					_trauma = maxf(_trauma, 0.42)
					var back := -sim.beam_dir
					fx.puff(muzzle, back * 0.5 + Vector3(0, 0.8, 0), 0.12, 0.5, 0.6, Color(0.6, 0.58, 0.55, 0.25), Fx.FRAME_STEAM)
		Sim.Cannon.VENTING:
			if sim.vent_t >= sim.T.vent_plant:
				var side := cannon.global_transform.basis.x
				var band := sim.vent_in_band
				for i in 2:
					var out := side * (1.0 if i == 0 else -1.0)
					fx.puff(cannon.vent_world(i), out * _rng.randf_range(2.5, 4.2) + Vector3(0, _rng.randf_range(0.8, 1.6), 0) + fx.rand_dir() * 0.4,
						0.1, 0.75, 0.75, Color(0.75, 0.95, 1.0, 0.7) if band else Color(0.86, 0.86, 0.84, 0.5), Fx.FRAME_STEAM, 2.4)
		Sim.Cannon.OVERHEAT:
			_smoke_acc += dt * 16.0
			if _rng.randf() < dt * 6.0:
				fx.sparks(cannon.vent_world(_rng.randi() % 2), Vector3.UP, 2, Color(1.0, 0.5, 0.15, 1.0), 3.0, 1.0, 0.4)
		_:
			if h > 0.5:
				_smoke_acc += dt * (h - 0.45) * 14.0
	# hot metal makes the air above it waver
	if h > 0.35:
		var cb2 := cannon.global_transform
		for i in 2:
			var along := -0.2 - 0.5 * i + 0.08 * sin(_t * (7.0 + i * 3.0))
			fx.glow(cb2 * Vector3(0.03 * sin(_t * 11.0 + i), 0.24 + 0.05 * sin(_t * 9.0 + i * 2.0), along), 0.3,
				Color(1.0, 0.45, 0.15, 0.1 * (h - 0.3)), Fx.FRAME_HAZE, _t * (0.6 + 0.3 * i))
	while _smoke_acc >= 1.0:
		_smoke_acc -= 1.0
		var dark := sim.cstate == Sim.Cannon.OVERHEAT
		fx.puff(cannon.vent_world(_rng.randi() % 2) + Vector3(0, 0.12, 0), Vector3(_rng.randf_range(-0.2, 0.2), 0.9, _rng.randf_range(-0.2, 0.2)),
			0.07, 0.5 if dark else 0.32, 1.5 if dark else 1.0, Color(0.07, 0.065, 0.06, 0.65) if dark else Color(0.5, 0.48, 0.45, 0.3),
			Fx.FRAME_SMOKE if dark else Fx.FRAME_WISP)
	_muzzle = maxf(_muzzle - dt * 9.0, 0.0)


func _camera(sim: Sim, dt: float) -> void:
	var T := sim.T
	_trauma = maxf(_trauma - dt * 1.5, 0.0)
	_kick = move_toward(_kick * exp(-dt * 9.0), 0.0, dt * 2.0)
	_dip = _dip * exp(-dt * 9.0)
	var pos := sim.cam_pos
	var dir := sim.cam_dir()
	if attract:
		var a := _t * 0.12 + 2.4
		pos = sim.pos + Vector3(sin(a) * 4.4, 1.75 + 0.2 * sin(_t * 0.2), cos(a) * 4.4)
		dir = (sim.pos + Vector3(0, 1.15, 0) - pos).normalized()
	# the tremble of a charge, the jolt of a shot, the weight of a step
	var amp := _trauma * _trauma * T.shake
	if sim.cstate == Sim.Cannon.CHARGING:
		amp += [0.0, 0.012, 0.03, 0.07][sim.stage] * T.shake
	var t := _t * 31.0
	var jitter := Vector3(sin(t * 1.3) + sin(t * 2.9 + 1.0), sin(t * 1.7 + 2.0) + sin(t * 3.7), sin(t * 2.3 + 4.0)) * 0.5
	pos += Vector3(jitter.x, jitter.y, 0) * amp * 0.09 - Vector3(0, _dip, 0) - dir * _kick * 0.03
	pos.y = maxf(pos.y, 0.25)
	camera.look_at_from_position(pos, pos + dir + Vector3(jitter.y, jitter.x, 0) * amp * 0.035, Vector3.UP)
	camera.rotate_object_local(Vector3.FORWARD, jitter.z * amp * 0.05)
	camera.fov = sim.cam_fov + _kick


func _light(sim: Sim, dt: float) -> void:
	lights.time = _t
	var cannon := astro.cannon
	var low := sim.hp < 35.0 and sim.phase == Sim.Phase.FIGHT
	var lamp := 1.4
	if low or sim.cstate == Sim.Cannon.OVERHEAT:
		lamp *= 0.8 + 0.2 * signf(sin(_t * 23.0) + 0.6)
	if sim.phase == Sim.Phase.DEAD:
		lamp *= maxf(1.0 - sim.phase_t * 1.5, 0.15)
	lights.lamp_dir = Sim.dir_of(sim.turret_yaw, sim.cannon_pitch * 0.6 - 0.06)
	lights.point(Lights.LAMP, astro.lamp_world(), 19.0, Color(1.0, 0.92, 0.78), lamp)
	# the cannon's own light: the charge building, the muzzle flash, hot metal
	var muzzle := cannon.muzzle_world()
	var stage_col := CannonView.STAGE_COLORS[clampi(sim.stage - 1, 0, 2)]
	if _muzzle > 0.0:
		lights.point(Lights.CANNON, muzzle, 14.0, _muzzle_col, 3.0 * _muzzle)
	elif sim.cstate == Sim.Cannon.CHARGING:
		var k := sim.charge_frac()
		lights.point(Lights.CANNON, muzzle, 5.0 + 3.0 * sim.stage, stage_col, (0.25 + 1.3 * k) * (1.0 + 0.1 * sin(_t * 40.0) * sim.stage))
	elif sim.cstate == Sim.Cannon.OVERHEAT:
		lights.point(Lights.CANNON, cannon.vent_world(0), 4.5, Color(1.0, 0.2, 0.05), 0.7 + 0.3 * sin(_t * 14.0))
	elif sim.cstate == Sim.Cannon.VENTING:
		lights.point(Lights.CANNON, cannon.vent_world(0), 5.0, Color(0.7, 0.9, 1.0), 0.5 + 0.15 * sin(_t * 30.0))
	elif sim.heat_frac() > 0.3:
		lights.point(Lights.CANNON, cannon.vent_world(0), 3.2, Color(1.0, 0.4, 0.1), 0.5 * sim.heat_frac())
	else:
		lights.off(Lights.CANNON)
	# the beam lights everything along its length
	_beam_light = maxf(_beam_light - dt * 5.0, 0.0)
	if _beam_light > 0.0:
		lights.line(Lights.BEAM, sim.beam_from, sim.beam_to, [7.0, 9.0, 13.0][_beam_stage - 1],
			CannonView.STAGE_COLORS[_beam_stage - 1], [1.6, 2.0, 2.6][_beam_stage - 1] * _beam_light)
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
