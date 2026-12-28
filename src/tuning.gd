class_name Tuning
extends RefCounted
## Every number that shapes how RailCannon feels, in one place. The defaults
## follow the Heavy Rail gunplay brief.
##
## The pause menu's Tuning page edits the entries listed in SLIDERS while the
## game runs. Changed values are saved on the device and can be copied out as
## text, so numbers found by feel on a phone can be pasted back here as the
## new defaults.

# ---------------------------------------------------------------- movement
## Metres per second at full stick.
var walk_speed := 2.2
var sprint_speed := 3.7
## Share of walk speed she strafes at with the cannon ready, and in precision.
var ready_strafe := 0.65
var precision_strafe := 0.45
## Seconds to reach top speed, and to slide to a stop, walking free.
var accel_time := 0.45
var stop_time := 0.3
## The same with the cannon ready: she has to be able to stop in a firing lane.
var aim_accel_time := 0.16
var aim_stop_time := 0.11
## Degrees per second the legs turn: walking, sprinting, and following the
## cannon round while it is ready.
var hull_turn := 130.0
var sprint_turn := 170.0
var aim_hull_turn := 250.0
## How far the torso twists away from the legs before the legs follow, and
## the furthest it can twist at all.
var twist_limit := 40.0
var twist_max := 85.0
var player_radius := 0.45
## Metres between footsteps.
var stride := 0.7
## Seconds a hit leaves her unable to fire or reload.
var stun_time := 0.35

# ------------------------------------------------------------------ camera
## The camera turns about a point in her upper chest, 0.12 m above the line
## of her shoulders.
var cam_pivot := 1.59
## Metres behind that point: walking free, cannon ready, precision.
var cam_dist := 3.0
var ready_dist := 1.85
var precision_dist := 1.55
## Metres to the side.
var free_side := 0.35
var ready_side := 0.58
var precision_side := 0.48
## Vertical field of view, degrees.
var cam_fov := 60.0
var ready_fov := 48.0
var precision_fov := 32.0
## Seconds to blend the framing: raising, lowering, changing shoulder.
var aim_blend := 0.16
var lower_blend := 0.14
var swap_blend := 0.19
## The camera keeps this far from scenery. It pulls in at once and eases back
## out over probe_extend seconds.
var probe_radius := 0.16
var probe_margin := 0.04
var probe_extend := 0.12
## With her back to a wall the camera cannot drop behind her, so it climbs
## this far and looks over her helmet.
var cam_lift := 0.75
## Right stick: the dead zone, the response exponent (1 is linear, higher is
## finer near the centre) and degrees per second at full push.
var stick_deadzone := 0.12
var stick_curve := 1.65
var stick_h := 240.0
var stick_v := 165.0
## Share of that speed with the cannon ready, and in precision.
var ready_look := 0.72
var precision_look := 0.45
var pitch_min := -50.0
var pitch_max := 55.0
var mouse_sens := 0.12

# -------------------------------------------------------------- assistance
## Raising the cannon may turn the view once toward a torso that is within
## this range and this many degrees of the centre.
var assist_range := 35.0
var assist_angle := 6.0
## Degrees of that one correction at most, and the seconds it takes.
var assist_cap := 2.5
var assist_time := 0.09
## Seconds the cannon must be down before raising it may correct again.
var assist_rearm := 0.18
## Share of stick speed lost while crossing a robot's outline, and in precision.
var assist_slow := 0.2
var precision_slow := 0.1
## Degrees outside the outline over which that slowdown fades in.
var assist_margin := 1.0
## A stick pushed past this is a deliberate flick: no slowdown, and it breaks a lock.
var flick := 0.85
## Degrees per second the body lock turns the view.
var lock_rate := 220.0

# ------------------------------------------------------------------ cannon
## Metres a shot reaches.
var shot_range := 80.0
## Seconds from one shot to the next round being ready.
var cycle := 0.85
var mag_size := 4
var reserve := 12
## Seconds after raising before a shot is allowed.
var min_raise := 0.1
## The cannon must point within this many degrees of the mark to fire.
var align := 3.0
## A press this long before the cannon is ready still fires when it is.
var buffer := 0.08
## Seconds to reload with rounds left in the magazine, and from empty. The
## rounds change hands this far through.
var reload_partial := 1.65
var reload_empty := 2.05
var reload_transfer := 0.7
## Soft targets a shot goes on through.
var pierce := 1
## The view kicks up this many degrees over recoil_rise seconds and is back
## by recoil_settle. The cannon itself kicks further and its stock drives back.
var recoil := 0.9
var recoil_rise := 0.055
var recoil_settle := 0.26
var kick := 4.0
var stock_travel := 0.045
## Degrees per second her upper body swings the cannon onto the mark.
var swing := 420.0
## Trigger travel that counts as pressed, and as let go.
var trigger_press := 0.35
var trigger_release := 0.2
## Where the hand holds the cannon: metres to her right, and its height
## carried and ready.
var cannon_side := 0.47
var carry_height := 0.99
var ready_height := 1.1
## With the room on and nothing left to fire, the suit makes a few rounds
## after this many seconds.
var dry_resupply := 6.0
var dry_rounds := 4

# -------------------------------------------------------------------- feel
## Multiplier on camera shake.
var shake := 1.0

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
var robot_radius := 0.8
## The shield carrier. It walks slower, keeps its distance and fires a bolt
## after a wind-up during which it cannot turn.
var carrier_speed := 1.15
var carrier_turn := 42.0
var carrier_range := 17.0
var carrier_hold := 8.0
var carrier_windup := 1.4
## How long before it fires the carrier stops tracking her.
var carrier_commit := 0.45
var carrier_recover := 1.0
var carrier_cooldown := 2.6
var carrier_bolt := 25.0
var carrier_bolt_speed := 22.0
## A hit on its shield stops what it was doing for this long and knocks the
## shield aside; the third breaks it.
var shield_stagger := 1.1
var shield_hits := 3
## Which robots come out in each wave: s is a scout, c a carrier.
var waves: Array[String] = ["ss", "css", "ccss"]
var wave_gap := 2.6

# ------------------------------------------------------------- tuning page
## key, label, min, max, step
const SLIDERS: Array = [
	["ready_fov", "READY FOV", 36.0, 60.0, 1.0],
	["ready_side", "SHOULDER OFFSET", 0.3, 0.9, 0.02],
	["aim_blend", "AIM BLEND", 0.04, 0.4, 0.01],
	["min_raise", "MINIMUM RAISE", 0.0, 0.3, 0.01],
	["stick_curve", "STICK RESPONSE", 1.0, 2.6, 0.05],
	["assist_cap", "CORRECTION CAP", 0.0, 6.0, 0.25],
	["assist_slow", "SLOWDOWN", 0.0, 0.5, 0.02],
	["recoil", "RECOIL", 0.0, 2.5, 0.1],
	["cycle", "CYCLE", 0.4, 1.6, 0.05],
	["buffer", "BUFFER", 0.0, 0.25, 0.01],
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
