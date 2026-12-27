class_name Tuning
extends RefCounted
## Every number that shapes how RailCannon feels, in one place.
##
## The pause menu's Tuning page edits the entries listed in SLIDERS while the
## game runs. Changed values are saved on the device and can be copied out as
## text, so numbers found by feel on a phone can be pasted back here as the
## new defaults.

# ---------------------------------------------------------------- movement
## Metres per second at full stick.
var walk_speed := 2.2
var aim_speed := 1.4
var charge_speed := 1.0
var stage3_speed := 0.6
## Her speed while the cannon is overheated, as a share of walk_speed.
var overheat_speed := 0.6
## Share of the current top speed she manages in reverse.
var reverse_speed := 0.75
## Seconds to reach top speed, and to slide to a stop.
var accel_time := 0.5
var stop_time := 0.35
## Degrees per second the legs turn.
var hull_turn := 110.0
## How far the torso may twist away from the legs before the legs shuffle round.
var twist_limit := 70.0
var player_radius := 0.45
## Metres between footsteps.
var stride := 0.7

# ------------------------------------------------------------------ camera
var cam_height := 1.52
var cam_dist := 3.6
var cam_side := 0.7
var cam_fov := 60.0
## With her back to a wall the camera cannot drop behind her, so it climbs
## this far and looks over her helmet.
var cam_lift := 0.75
var aim_dist := 2.1
var aim_side := 0.62
var aim_fov := 50.0
var zoom_fov := 32.0
## Seconds to ease in and out of the aiming view.
var aim_ease := 0.18
## Degrees per second at full stick.
var stick_speed := 200.0
var aim_stick_speed := 90.0
## Looking up and down is slower than turning.
var pitch_speed := 0.62
var stick_deadzone := 0.08
## Stick response exponent: 1 is linear, higher is finer near the centre.
var stick_curve := 1.8
var pitch_min := -38.0
var pitch_max := 52.0
## Share of stick speed lost while the bracket is near a robot.
var aim_assist := 0.35
## Degrees from a robot at which aim assist begins.
var aim_assist_angle := 5.5
var mouse_sens := 0.12

# ------------------------------------------------------------------ cannon
## Degrees per second the cannon chases the camera.
var swing := 140.0
var swing_stage3 := 60.0
## While the rail beam is firing.
var swing_beam := 30.0
## Seconds of holding the trigger to reach each stage.
var stage_time: Array[float] = [0.6, 1.4, 2.4]
## Scales every stage time: above 1 charges slower.
var charge_scale := 1.0
var stage_heat: Array[float] = [25.0, 50.0, 90.0]
## Metres she slides backward.
var stage_recoil: Array[float] = [0.4, 1.2, 3.0]
## Seconds the world stops on firing.
var stage_freeze: Array[float] = [0.0, 0.04, 0.09]
var lance_time := 0.25
var rail_time := 1.0
## Seconds stage 3 can be held before it fires by itself.
var overcharge_hold := 1.2
var cancel_heat := 10.0
## The silence between letting go and the shot.
var prefire := 0.06
var beam_range := 90.0
## Trigger travel that counts as pressed, and as let go.
var trigger_press := 0.35
var trigger_release := 0.2

# -------------------------------------------------------------------- heat
var heat_max := 100.0
## Seconds after a shot before the cannon starts to cool.
var cool_delay := 0.8
## Heat lost per second while waiting.
var cool_rate := 12.0
var overheat_cool := 10.0
## Heat lost per second while venting, and after a mistimed tap.
var vent_rate := 35.0
var vent_slow_rate := 20.0
## A vent that starts above this heat shows the bright band.
var vent_band_from := 50.0
var vent_band_hi := 40.0
var vent_band_lo := 30.0
## Seconds to plant her feet before the radiators open.
var vent_plant := 0.12
var blast_radius := 2.5
## A perfect vent makes the next charge this much faster.
var blast_charge_bonus := 0.3
var dash_heat := 25.0
var dash_dist := 4.0
var dash_time := 0.35
var dash_cooldown := 1.2

# -------------------------------------------------------------------- feel
## Multipliers on recoil slide, camera shake and hit freeze.
var recoil := 1.0
var shake := 1.0
var freeze := 1.0

# ------------------------------------------------------------------ health
var health := 100.0
var regen_delay := 5.0
var regen_rate := 9.0
var restart_delay := 1.8

# ------------------------------------------------------------------ robots
var robot_speed := 1.6
var robot_crawl := 0.7
var robot_drag := 0.45
var robot_turn := 80.0
## Degrees per second it can still turn while winding up.
var robot_windup_turn := 38.0
var robot_reach := 2.2
var robot_crawl_reach := 1.6
var robot_windup := 1.2
var robot_slam_range := 3.0
var robot_slam_arc := 62.0
var robot_slam := 35.0
var robot_weak_slam := 20.0
var robot_ram := 25.0
var robot_ram_speed := 3.6
var robot_ram_windup := 0.9
var robot_bite := 12.0
var robot_recover := 1.0
var robot_stagger := 0.75
var robot_down := 2.2
var robot_armor := 3
var robot_radius := 0.8
## Off-screen wind-ups slow time to this share, for this long, this often.
var reflex_scale := 0.35
var reflex_time := 1.5
var reflex_cooldown := 20.0
var wave_sizes: Array[int] = [1, 2, 3]
var wave_gap := 2.6

# ------------------------------------------------------------- tuning page
## key, label, min, max, step
const SLIDERS: Array = [
	["walk_speed", "WALK SPEED", 1.2, 4.0, 0.1],
	["hull_turn", "HULL TURN", 50.0, 240.0, 5.0],
	["swing", "CANNON SWING", 60.0, 360.0, 10.0],
	["stick_speed", "STICK SPEED", 80.0, 360.0, 10.0],
	["charge_scale", "CHARGE TIME", 0.5, 1.6, 0.05],
	["cool_rate", "COOLING", 4.0, 30.0, 1.0],
	["vent_rate", "VENT SPEED", 15.0, 70.0, 2.5],
	["recoil", "RECOIL", 0.0, 2.0, 0.1],
	["shake", "SHAKE", 0.0, 2.0, 0.1],
	["freeze", "FREEZE", 0.0, 2.0, 0.1],
]
const SAVE_PATH := "user://tuning.json"

var _defaults := {}


func _init() -> void:
	for s: Array in SLIDERS:
		_defaults[s[0]] = get(s[0])


func default_of(key: String) -> float:
	return _defaults[key]


func is_changed(key: String) -> bool:
	return not is_equal_approx(float(get(key)), float(_defaults[key]))


func reset() -> void:
	for key: String in _defaults:
		set(key, _defaults[key])


## Moves one slider by a number of steps and returns its new value.
func nudge(index: int, steps: int) -> float:
	var s: Array = SLIDERS[index]
	var v: float = clampf(snappedf(float(get(s[0])) + float(s[4]) * steps, float(s[4])), s[2], s[3])
	set(s[0], v)
	return v


func load_saved() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if data is Dictionary:
		for s: Array in SLIDERS:
			if (data as Dictionary).has(s[0]):
				set(s[0], clampf(float(data[s[0]]), s[2], s[3]))


func save() -> void:
	var data := {}
	for s: Array in SLIDERS:
		if is_changed(s[0]):
			data[s[0]] = get(s[0])
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))


## The sliders as text to paste back into a message: changed ones are starred.
func export_text() -> String:
	var lines := PackedStringArray()
	for s: Array in SLIDERS:
		var v: float = get(s[0])
		lines.append("%s = %s%s" % [s[0], String.num(v, 2), "  *" if is_changed(s[0]) else ""])
	return "RailCannon tuning (* = changed)\n" + "\n".join(lines)


## A stage time with the charge scale applied (stage is 1, 2 or 3).
func time_to_stage(stage: int, bonus: bool) -> float:
	return stage_time[stage - 1] * charge_scale * ((1.0 - blast_charge_bonus) if bonus else 1.0)
