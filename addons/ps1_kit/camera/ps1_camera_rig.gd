class_name Ps1CameraRig
extends RefCounted
## The overhead camera of a late-90s stealth game, plus the two views modern
## controls expect: an orbit camera and an over-the-shoulder aim. Drives one
## Camera3D; the game decides where to look and when to switch.
##
##   var rig := Ps1CameraRig.new(camera)
##   func _process(dt):
##       rig.follow(player_pos + lead, dt)                 # eased focus point
##       var sh := rig.top_down(1.10, 23.0, dt)            # pitch (rad), distance
##       rig.shoulder_k = move_toward(rig.shoulder_k, 1.0 if aiming else 0.0, dt * 4.5)
##       if rig.shoulder_k > 0.001:
##           rig.shoulder(camera.position, rig.focus, sh, ground_pos, aim_angle)
##       else:
##           rig.level(1.10)
##
## Ground positions are Vector2 (x, z); angles are around +Y with 0 along +X.

var cam: Camera3D
## Field of view and near plane of the overhead view and of the shoulder view.
var top_fov := 28.0
var top_near := 1.0
var shoulder_fov := 64.0
var shoulder_near := 0.15

## The eased point the overhead camera looks at.
var focus := Vector3.ZERO
## Screen shake, 0 none; decays by itself.
var shake := 0.0
## 0 overhead .. 1 over the shoulder. Ease it toward 0 or 1 each frame.
var shoulder_k := 0.0
## Orbit and free-fly state.
var yaw := 0.0
var pitch := 0.55
var dist := 8.0
var fly_pos := Vector3.ZERO

var _tilted := false


func _init(camera: Camera3D = null) -> void:
	cam = camera


## Eases the focus toward want (rate: higher is snappier). snap jumps there.
func follow(want: Vector3, dt: float, rate := 5.5, snap := false) -> void:
	if snap:
		focus = want
	else:
		focus = focus.lerp(want, 1.0 - exp(-dt * rate))


func add_shake(amount: float) -> void:
	shake = maxf(shake, amount)


## Places the camera above and behind the focus at this pitch and distance,
## with shake. Returns the shake offset (pass it on to shoulder()).
func top_down(cam_pitch: float, distance: float, dt: float) -> Vector3:
	var off := Vector3(0, sin(cam_pitch) * distance, cos(cam_pitch) * distance)
	var sh := Vector3.ZERO
	if shake > 0.0:
		shake = maxf(shake - dt * 1.6, 0.0)
		sh = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake * 0.45
	cam.position = focus + off + sh
	return sh


## Points the overhead camera straight down its pitch, restoring the lens
## after a shoulder or orbit view.
func level(cam_pitch: float) -> void:
	if _tilted:
		_tilted = false
		cam.fov = top_fov
		cam.near = top_near
	cam.rotation = Vector3(-cam_pitch, 0, 0)


## Over the shoulder: from wherever the camera is (from_pos, looking at
## from_look), swing in behind the figure at ground and look along aim_ang,
## by shoulder_k. back_room and side_room are how much clear space there is
## behind and to the right (cast a ray in the game); low eyes when crouched.
func shoulder(from_pos: Vector3, from_look: Vector3, sh: Vector3, ground: Vector2, aim_ang: float,
		crouched := false, back_room := 3.0, side_room := 1.0) -> void:
	var e := shoulder_k * shoulder_k * (3.0 - 2.0 * shoulder_k)
	var f2 := Vector2(cos(aim_ang), sin(aim_ang))
	var r2 := Vector2(-f2.y, f2.x)
	var back := minf(2.7, back_room - 0.35)
	var side := minf(0.55, side_room - 0.3)
	var eye_h := 1.45 if crouched else 2.0
	var p2 := ground - f2 * maxf(back, 0.2) + r2 * maxf(side, 0.0)
	var tp_pos := Vector3(p2.x, eye_h, p2.y) + sh * 0.3
	var ahead := ground + f2 * 9.0 + r2 * 0.35
	var tp_look := Vector3(ahead.x, 1.15 if not crouched else 0.8, ahead.y)
	cam.position = from_pos.lerp(tp_pos, e)
	cam.look_at(from_look.lerp(tp_look, e), Vector3.UP)
	cam.fov = lerpf(top_fov, shoulder_fov, e)
	cam.near = lerpf(top_near, shoulder_near, e)
	_tilted = true


## The orbit yaw that sits behind a figure aiming along aim_ang.
static func yaw_behind(aim_ang: float) -> float:
	return atan2(-cos(aim_ang), -sin(aim_ang))


## Orbit camera round center: look (right stick) turns it, zoom (+ in) moves
## it closer. min_pitch keeps it above the ground.
func orbit(center: Vector3, look: Vector2, zoom: float, dt: float, min_pitch := 0.04) -> void:
	yaw -= look.x * 2.4 * dt
	pitch = clampf(pitch + look.y * 1.8 * dt, min_pitch, 1.5)
	dist = clampf(dist + zoom * 9.0 * dt, 1.6, 30.0)
	cam.position = center + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.look_at(center)
	cam.near = 0.2
	cam.fov = top_fov
	_tilted = true


## Free-fly camera: move (left stick) flies along the view, look turns it,
## rise (+ down) changes height.
func fly(move: Vector2, look: Vector2, rise: float, dt: float) -> void:
	yaw -= look.x * 2.4 * dt
	pitch = clampf(pitch + look.y * 1.8 * dt, -0.1, 1.5)
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	fly_pos += (right * move.x - fwd * move.y) * 9.0 * dt + Vector3.UP * -rise * 6.0 * dt
	fly_pos.y = clampf(fly_pos.y, 0.4, 40.0)
	cam.position = fly_pos
	cam.rotation = Vector3(-pitch, yaw, 0)
	cam.near = 0.2
	cam.fov = top_fov
	_tilted = true
