extends Node
## The order of play: warm up behind the start cover, the title, the fight,
## the pause menu, the room-clear card. The rules live in Sim and the picture
## in GameView; this script carries the controller's state to the first and
## what happened to the second, to the HUD and to the sound.

enum Mode { BOOT, TITLE, PLAY, PAUSE, CLEAR }

const WARM_FRAMES := 24

var sim: Sim
var view: GameView
var hud: Hud
var menu: Menu
var panel: PadPanel
var setup: PadSetup
var sound: Sound
var input := PlayerInput.new()
var bot: Bot
var mode := Mode.BOOT

var _frames := 0
var _dead_t := 0.0
var _slow_t := 0.0
var _slow_n := 0
## The frame rate and picture size the speed watch last stepped down from.
var _slow_from := 0.0
var _slow_height := 0
var _watch_done := false
var _fps := 60.0
var _state_t := 0.0
var _had_pad := false
var _setup_from_play := false
var _focus_lost := false
var _debug: DebugDrive


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var seed_arg := G.arg("seed")
	sim = Sim.new(G.tuning, int(seed_arg) if seed_arg != "" else 1)
	view = GameView.new()
	view.render_height = int(G.settings["render_height"])
	add_child(view)
	view.setup(sim)
	view.attract = true
	sound = Sound.new()
	view.vp.add_child(sound)
	sound.setup(view)
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 1
	add_child(hud_layer)
	hud = Hud.new()
	hud.sim = sim
	hud.view = view
	hud.want_show = false
	hud_layer.add_child(hud)
	var menu_layer := CanvasLayer.new()
	menu_layer.layer = 2
	add_child(menu_layer)
	menu = Menu.new()
	menu.sim = sim
	menu_layer.add_child(menu)
	panel = PadPanel.new()
	panel.visible = false
	menu_layer.add_child(panel)
	menu.panel = panel
	setup = PadSetup.new()
	menu_layer.add_child(setup)
	menu.start.connect(_begin_play)
	menu.resume.connect(_resume)
	menu.restart.connect(_begin_play)
	menu.remap.connect(func() -> void: setup.begin())
	menu.lines_changed.connect(func() -> void: view.set_height(int(G.settings["render_height"])))
	menu.cue.connect(sound.cue)
	setup.finished.connect(_setup_done)
	if G.arg("bot") != "":
		bot = Bot.new(sim)
	_debug = DebugDrive.new(self)
	sim.step(0.016, Controls.new())
	sim.events.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focus_lost = true


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		input.mouse += (event as InputEventMouseMotion).relative
	elif event is InputEventMouseButton and event.pressed and mode == Mode.PLAY and not DisplayServer.is_touchscreen_available():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(dt: float) -> void:
	_frames += 1
	var pad := G.pad
	pad.poll()
	if pad.connected():
		_had_pad = true
	menu.lines_now = view.render_height
	sim.assist_profile = int(G.settings["assist"]) as Sim.Assist
	sim.aim_toggle = G.settings["aim_toggle"]
	sim.auto_reload = G.settings["auto_reload"]
	sim.still_camera = G.settings["still_camera"]
	sim.invert_y = G.settings["invert_y"]
	if pad.needs_setup() and not setup.visible and mode != Mode.BOOT:
		_setup_from_play = mode == Mode.PLAY
		if mode == Mode.PLAY:
			_pause("")
		setup.begin()
	match mode:
		Mode.BOOT:
			_boot(dt)
		Mode.TITLE:
			_idle(dt)
		Mode.PLAY:
			_play(dt)
		Mode.PAUSE:
			pass
		Mode.CLEAR:
			_run(dt, Controls.new())
	sound.frame(sim, dt, mode == Mode.PLAY or mode == Mode.CLEAR, mode == Mode.PAUSE)
	_watch_speed(dt)
	_tell_page(dt)
	_debug.frame()
	_focus_lost = false


# --------------------------------------------------------------------- modes

func _boot(dt: float) -> void:
	# one of everything is drawn behind the cover, then cleared away
	if _frames == 3:
		view.warm_up(sim)
		sound.warm_up()
	_idle(dt)
	if _frames >= WARM_FRAMES:
		view.reset()
		mode = Mode.TITLE
		menu.open(Menu.Page.TITLE)
		G.tell_ready()
		if _debug.skip_title:
			_begin_play()


## The room with nobody fighting: she stands, the camera drifts round her.
func _idle(dt: float) -> void:
	if mode == Mode.TITLE and not G.started():
		menu._page_t = 0.0
	sim.cam_aspect = view.aspect()
	view.sync(sim, dt, dt)


func _begin_play() -> void:
	sim.reset()
	sim.step(0.016, Controls.new())
	sim.events.clear()
	if bot != null:
		bot = Bot.new(sim)
	view.reset()
	view.attract = false
	hud.reset()
	hud.want_show = true
	menu.open(Menu.Page.NONE)
	sound.begin()
	_dead_t = 0.0
	mode = Mode.PLAY
	_debug.on_begin()


func _play(dt: float) -> void:
	var pad := G.pad
	var lost_pad := _had_pad and not pad.connected()
	if lost_pad:
		_had_pad = false
	if pad.pressed["pause"] or lost_pad or G.page_hidden() or _focus_lost or input._hit(KEY_ESCAPE) or input._hit(KEY_P):
		_pause("CONTROLLER DISCONNECTED" if lost_pad else "")
		return
	var c := bot.think(dt) if bot != null else input.read(dt, pad, sim.T)
	_debug.drive(c)
	_run(dt, c)
	if sim.phase == Sim.Phase.DEAD:
		_dead_t += dt
		if _dead_t >= sim.T.restart_delay:
			_begin_play()
	elif sim.phase == Sim.Phase.CLEAR and sim.phase_t > 1.3:
		mode = Mode.CLEAR
		hud.want_show = false
		menu.stats = {"time": sim.fight_time, "shots": sim.shots, "multi": sim.best_multi, "limbs": sim.limbs_cut,
			"shields": sim.shields_broken}
		menu.open(Menu.Page.CLEAR)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _run(dt: float, c: Controls) -> void:
	var before := sim.time
	sim.cam_aspect = view.aspect()
	sim.advance(dt, c)
	for e in sim.events:
		view.on_event(e, sim)
		hud.on_event(e)
		sound.on_event(e, sim)
	sim.events.clear()
	view.sync(sim, sim.time - before, dt)


func _pause(why: String) -> void:
	# a press waiting to fire is forgotten, and the trigger must be let go first
	sim.clear_input()
	mode = Mode.PAUSE
	menu.reason = why
	menu.open(Menu.Page.PAUSE)
	hud.want_show = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _resume() -> void:
	if mode != Mode.PAUSE or setup.visible:
		return
	mode = Mode.PLAY
	menu.open(Menu.Page.NONE)
	hud.want_show = true


func _setup_done(_saved: bool) -> void:
	if mode == Mode.PAUSE and menu.page == Menu.Page.PAD:
		menu._page_t = 0.0


# --------------------------------------------------------------- housekeeping

## A phone that cannot hold the frame rate gets a smaller 3D picture: the
## HUD stays sharp and the game stays smooth.
func _watch_speed(dt: float) -> void:
	if mode != Mode.PLAY or dt <= 0.0:
		_slow_t = 0.0
		_slow_n = 0
		return
	_fps = lerpf(_fps, 1.0 / dt, 0.05)
	if _watch_done or G.arg("lines") != "" or G.lines_chosen:
		return
	if _fps >= 50.0:
		_slow_t = 0.0
		_slow_n = 0
		return
	_slow_t += dt
	_slow_n += 1
	if _slow_t <= 3.0:
		return
	# the plain average over these three seconds: steadier than the smoothed reading
	var rate := _slow_n / _slow_t
	_slow_t = 0.0
	_slow_n = 0
	if _slow_from > 0.0 and rate < _slow_from * 1.1:
		# the smaller picture bought nothing, so drawing is not what holds the
		# frame rate down (a phone in Low Power Mode shows 30 a second whatever
		# the load): take the sharper picture back and leave it alone
		_watch_done = true
		view.set_height(_slow_height)
		G.auto_lowered = view.render_height < int(G.settings["render_height"])
	elif view.render_height > 288:
		# 448 lines, then 360, then 288: never saved, so the next visit starts sharp again
		_slow_from = rate
		_slow_height = view.render_height
		G.auto_lowered = true
		view.set_height(360 if view.render_height > 360 else 288)
	else:
		_watch_done = true


## A few facts for the browser tests, on the page as window.rc.state.
func _tell_page(dt: float) -> void:
	if not G.is_web:
		return
	_state_t -= dt
	if _state_t > 0.0:
		return
	_state_t = 0.2
	var st := view.stats()
	var live := sim.live_robots()
	G.js("window.rc && (window.rc.state = %s)" % JSON.stringify({
		"mode": Mode.keys()[mode], "page": Menu.Page.keys()[menu.page], "phase": Sim.Phase.keys()[sim.phase],
		"cannon": Sim.Weapon.keys()[sim.wstate], "view": Sim.View.keys()[sim.view], "mag": sim.mag, "reserve": sim.reserve,
		"hp": snappedf(sim.hp, 0.1), "lane": sim.lane, "reject": sim.reject,
		"wave": sim.wave, "robots": live, "kills": sim.kills, "shots": sim.shots, "fps": int(round(_fps)),
		"draws": st["draws"], "tris": st["tris"], "lines": view.render_height, "pad": G.pad.name, "frames": _frames,
		"limbs": sim.limbs_cut, "shields": sim.shields_broken, "time": snappedf(sim.time, 0.01), "started": G.started(),
	}))
