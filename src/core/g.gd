extends Node
## Autoload "G": what every part of the game shares. The tuning numbers, the
## saved settings, the controller, and the few things the web page tells us
## (whether the start cover has been tapped, the notch insets, URL options).

const SETTINGS_PATH := "user://settings.json"

var tuning := Tuning.new()
var pad := Pad.new()
var is_web := OS.has_feature("web")
var font: FontFile
var font_bold: FontFile
## Saved between visits.
var settings := {
	## 0 manual, 1 assisted, 2 body lock.
	"assist": 1,
	"aim_toggle": false,
	"auto_reload": true,
	"still_camera": false,
	"overlay": false,
	"invert_y": false,
	"readout": false,
	"render_height": 448,
	"pad_maps": {},
}
## Space the HUD must leave clear of the notch and rounded corners, in window
## pixels: left, top, right, bottom.
var insets := Vector4.ZERO
## Set when the frame rate stays low and the 3D view has been made smaller.
var auto_lowered := false
## Set when the player picks a picture size in the options: their choice then stands.
var lines_chosen := false

var _args := {}
var _inset_timer := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	font = load("res://assets/fonts/ChakraPetch-Medium.ttf")
	font_bold = load("res://assets/fonts/ChakraPetch-SemiBold.ttf")
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_load_settings()
	tuning.load_saved()
	pad.maps = settings["pad_maps"]
	Input.joy_connection_changed.connect(_on_joy)
	_read_insets()


func _process(dt: float) -> void:
	_inset_timer -= dt
	if _inset_timer <= 0.0:
		_inset_timer = 1.0
		_read_insets()


func _input(event: InputEvent) -> void:
	pad.see(event)


func _on_joy(_device: int, _connected: bool) -> void:
	pad.refresh()


# ------------------------------------------------------------------ settings

func _load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
	if data is Dictionary:
		for k: String in settings:
			if (data as Dictionary).has(k) and typeof(data[k]) == typeof(settings[k]):
				settings[k] = data[k]
			elif (data as Dictionary).has(k) and settings[k] is int and data[k] is float:
				settings[k] = int(data[k])


func save_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))


# ------------------------------------------------------------------ the page

func js(code: String) -> Variant:
	if not is_web:
		return null
	return JavaScriptBridge.eval(code, true)


## A yes or no from the page. The browser hands a JavaScript true back as the
## number 1, so the answer is read loosely.
func js_yes(code: String, otherwise := false) -> bool:
	if not is_web:
		return otherwise
	var v: Variant = JavaScriptBridge.eval(code, true)
	if v is bool:
		return v
	if v is int or v is float:
		return float(v) != 0.0
	return otherwise


## An option from the page address (?name=value) or, on desktop, from the
## command line after "--" (--name=value). Empty when not given.
func arg(key: String) -> String:
	if _args.has(key):
		return _args[key]
	if is_web:
		var v: Variant = js("window.rc && window.rc.params.has('%s') ? (window.rc.params.get('%s') || '1') : ''" % [key, key])
		if v is String:
			_args[key] = v
			return v
	return ""


## The game has finished warming up: the page may offer "tap to start".
func tell_ready() -> void:
	js("window.rc && (window.rc.ready = true)")


## True once the player has tapped the page's start cover (always, off the web).
func started() -> bool:
	return js_yes("window.rc ? !!window.rc.started : true", true)


func page_hidden() -> bool:
	return js_yes("window.rc ? !!window.rc.hidden : false")


func standalone() -> bool:
	return js_yes("window.rc ? !!window.rc.standalone() : false")


## Shows text in a box on the page with a Copy button: a tap is the only thing
## a phone browser accepts as permission to use the clipboard.
func show_copy(text: String) -> void:
	if is_web:
		js("window.rc && window.rc.showCopy(%s)" % JSON.stringify(text))
	else:
		DisplayServer.clipboard_set(text)


## What the browser itself says about the pads: "index|mapping|id" per line.
func page_pads() -> String:
	var v: Variant = js("window.rc ? window.rc.padInfo() : ''")
	return v if v is String else ""


func _read_insets() -> void:
	if not is_web:
		var a := _args.get("insets", "") as String
		if a != "":
			var p := a.split(",")
			insets = Vector4(float(p[0]), float(p[1]), float(p[2]), float(p[3]))
		return
	var v: Variant = js("window.rc ? window.rc.insets() + ',' + (window.devicePixelRatio || 1) : ''")
	if v is String and v != "":
		var parts := (v as String).split(",")
		if parts.size() == 5:
			var s := float(parts[4])
			insets = Vector4(float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3])) * s
