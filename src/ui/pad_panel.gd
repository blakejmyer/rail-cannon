class_name PadPanel
extends Control
## The controller readout: a drawing of the pad that lights each stick,
## trigger and button as it is pressed, and what the browser reports about
## it. Shown until a pad is found, and from the pause menu.

## 0 to 1: how visible the panel is.
var show_k := 1.0
var show_raw := true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(_dt: float) -> void:
	if visible:
		queue_redraw()


func _draw() -> void:
	var s := UI.scale(self)
	var pad := G.pad
	var w := 560.0 * s
	var h := 236.0 * s
	var o := Vector2((size.x - w) * 0.5, size.y - h - 34.0 * s - G.insets.w)
	var a := show_k
	UI.chamfer(self, Rect2(o, Vector2(w, h)), 14.0 * s, Color(0.05, 0.04, 0.03, 0.78 * a))
	UI.chamfer(self, Rect2(o, Vector2(w, h)), 14.0 * s, Color(UI.AMBER, 0.5 * a), false, 1.5 * s)
	var title := "NO CONTROLLER FOUND"
	var sub := "PRESS ANY BUTTON ON IT TO WAKE IT"
	var col := UI.DIM
	if pad.connected():
		title = pad.name.to_upper().left(34)
		if pad.has_map():
			sub = "YOUR OWN LAYOUT"
			col = UI.COOL
		elif pad.known:
			sub = "STANDARD LAYOUT"
			col = UI.COOL
		else:
			sub = "UNKNOWN LAYOUT: SETUP NEEDED"
			col = UI.RED
	UI.text(self, o + Vector2(22, 34) * s, title, 19.0 * s, Color(UI.BONE, a))
	UI.text(self, o + Vector2(w - 22.0 * s, 34.0 * s), sub, 14.0 * s, Color(col, a), HORIZONTAL_ALIGNMENT_RIGHT)
	var lit := Color(UI.AMBER, a)
	var dark := Color(UI.BONE, 0.2 * a)
	var line := Color(UI.BONE, 0.55 * a)
	var c := o + Vector2(w * 0.5, 138.0 * s)
	# sticks
	_stick(c + Vector2(-112, 26) * s, pad.move, 30.0 * s, lit, line)
	_stick(c + Vector2(72, 26) * s, pad.look, 30.0 * s, lit, line)
	if pad.down["swap"]:
		draw_circle(c + Vector2(72, 26) * s, 12.0 * s, lit)
	# d-pad
	var d := c + Vector2(-196, -10) * s
	var k := 15.0 * s
	for e: Array in [["up", Vector2(0, -1)], ["down", Vector2(0, 1)], ["left", Vector2(-1, 0)], ["right", Vector2(1, 0)]]:
		var p: Vector2 = d + (e[1] as Vector2) * k * 1.15
		draw_rect(Rect2(p - Vector2(k, k) * 0.5, Vector2(k, k)), lit if pad.down[e[0]] else dark)
	# face buttons
	var f := c + Vector2(196, -10) * s
	for e2: Array in [["accept", Vector2(0, 1), "A"], ["cancel", Vector2(1, 0), "B"], ["reload", Vector2(-1, 0), "X"], ["top", Vector2(0, -1), "Y"]]:
		var p2: Vector2 = f + (e2[1] as Vector2) * 21.0 * s
		draw_circle(p2, 11.0 * s, lit if pad.down[e2[0]] else dark)
		UI.text(self, p2 + Vector2(0, 5.0 * s), e2[2], 13.0 * s, Color(UI.INK if pad.down[e2[0]] else UI.BONE, a), HORIZONTAL_ALIGNMENT_CENTER)
	# triggers and shoulders
	_bar(c + Vector2(-226, -78) * s, Vector2(92, 12) * s, pad.aim, "L2", lit, dark, a)
	_bar(c + Vector2(134, -78) * s, Vector2(92, 12) * s, pad.fire, "R2", lit, dark, a)
	draw_rect(Rect2(c + Vector2(-226, -60) * s, Vector2(92, 6) * s), lit if pad.down["l1"] else dark)
	draw_rect(Rect2(c + Vector2(134, -60) * s, Vector2(92, 6) * s), lit if pad.down["r1"] else dark)
	# menu
	draw_rect(Rect2(c + Vector2(-16, -34) * s, Vector2(32, 10) * s), lit if pad.down["pause"] else dark)
	UI.text(self, c + Vector2(0, -42) * s, "MENU", 11.0 * s, Color(UI.DIM, a), HORIZONTAL_ALIGNMENT_CENTER)
	if show_raw and pad.connected():
		var axes := PackedStringArray()
		for i in 6:
			axes.append("%+.2f" % pad.raw_axis(i))
		var btns := PackedStringArray()
		for i in Pad.RAW_BUTTONS:
			if pad.raw_button(i):
				btns.append(str(i))
		UI.text(self, o + Vector2(22.0 * s, h - 14.0 * s), "AXES " + " ".join(axes) + "   BUTTONS " + (",".join(btns) if btns.size() > 0 else "-"),
			11.5 * s, Color(UI.DIM, a), HORIZONTAL_ALIGNMENT_LEFT, -1.0, false)


func _stick(c: Vector2, v: Vector2, r: float, lit: Color, line: Color) -> void:
	draw_arc(c, r, 0.0, TAU, 32, line, maxf(r * 0.06, 1.0), true)
	var p := c + Vector2(v.x, -v.y).limit_length(1.0) * r * 0.8
	draw_circle(p, r * 0.42, lit if v.length() > 0.15 else Color(line, line.a * 0.6))


func _bar(p: Vector2, sz: Vector2, v: float, label: String, lit: Color, dark: Color, a: float) -> void:
	draw_rect(Rect2(p, sz), dark)
	draw_rect(Rect2(p, Vector2(sz.x * clampf(v, 0.0, 1.0), sz.y)), lit)
	# the press point
	draw_rect(Rect2(p + Vector2(sz.x * G.tuning.trigger_press, -2), Vector2(maxf(sz.y * 0.12, 1.0), sz.y + 4)), Color(UI.BONE, 0.8 * a))
	UI.text(self, p + Vector2(0, -6.0 * UI.scale(self)), label, 12.0 * UI.scale(self), Color(UI.DIM, a))
