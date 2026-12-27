extends Node
## Step 1 build: the controller screen. Replaced as the game comes together.

var _layer: CanvasLayer
var _title: Control
var _panel: PadPanel
var _setup: PadSetup
var _frames := 0


func _ready() -> void:
	_layer = CanvasLayer.new()
	add_child(_layer)
	_title = Control.new()
	_title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.draw.connect(_draw_title)
	_layer.add_child(_title)
	_panel = PadPanel.new()
	_layer.add_child(_panel)
	_setup = PadSetup.new()
	_layer.add_child(_setup)


func _process(_dt: float) -> void:
	_frames += 1
	if _frames == 3:
		G.tell_ready()
	G.pad.poll()
	if G.pad.needs_setup() and not _setup.visible:
		_setup.begin()
	_title.queue_redraw()


func _draw_title() -> void:
	var s := UI.scale(_title)
	var c := _title.size * 0.5
	UI.text(_title, Vector2(c.x, 150.0 * s), "RAILCANNON", 64.0 * s, UI.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	UI.text(_title, Vector2(c.x, 200.0 * s), "CONTROLLER CHECK", 22.0 * s, UI.BONE, HORIZONTAL_ALIGNMENT_CENTER)
	var msg := "PRESS EVERY BUTTON AND MOVE BOTH STICKS: EACH SHOULD LIGHT UP BELOW"
	if not G.pad.connected():
		msg = "PRESS ANY BUTTON ON YOUR CONTROLLER"
	UI.text(_title, Vector2(c.x, 250.0 * s), msg, 18.0 * s, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	var info := G.page_pads()
	if info != "":
		UI.text(_title, Vector2(c.x, 290.0 * s), "BROWSER REPORTS: " + info.replace("\n", "   ").left(90), 13.0 * s, UI.FAINT,
			HORIZONTAL_ALIGNMENT_CENTER, -1.0, false)
