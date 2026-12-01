class_name BenchDriver
extends Node
## Reusable bench harness: measures a running game and takes screenshots, driven
## by launch arguments. Add it to any scene, set [member swarm] (and [member camera]
## if the debug camera args are wanted) and launch with the user args after `--`.
## Without --bench it does nothing at all.
##
## Arguments (after `--`; every one is --name=value except the flags):
##   --bench            enable the driver (flag). Also switches vsync off so FPS is not capped.
##   --shots=8,16       seconds since start at which to save a screenshot
##   --shot-dir=<dir>   absolute folder for the screenshots (default: user://bench_shots)
##   --quit-at=<s>      quit after this many seconds (default: never)
##   --focus=x,z        camera: ground point to look at
##   --yaw=<deg>        camera: 0 = camera south of the focus looking north, 90 = camera east of it
##   --dist=<m>         camera: distance from the focus (default 60)
##   --pitch=<deg>      camera: angle above the ground (default 45)
##   (an OrbitCamera takes them as its orbit state through OrbitCamera.frame(), unclamped)
## Debug wave options read by the bench scene through arg_int / arg_float:
##   --swarmers=N --brutes=N --giants=N   enemies per kind (one arg per kind name + "s")
##   --wave-time=<s>                      seconds over which the wave spawns
##   --sides=N                            how many sides it comes from (1 to 4)
##   --seed=N                             seed of the swarm's random generator
##
## With --bench it prints one line per second:
##   PERF t=<s> fps=<n> alive=<n> climbed=<n> logic_ms=<avg> logic_max=<max> render_ms=<avg>
##        at_wall=<n> foot_dmg=<total> spill_dmg=<total>
## and "SHOT <path>" per screenshot and "BENCH_DONE" before quitting.
##
## Thread safety: main thread only.
##
## Example (in a scene script):
##   $BenchDriver.swarm = $Swarm
##   $BenchDriver.camera = $Camera3D
##   var swarmers: int = $BenchDriver.arg_int("swarmers", 3000)

## The swarm to report on (set by the owner scene).
var swarm: Swarm
## The camera the --focus/--yaw/--dist/--pitch args move (default: the viewport's current camera).
var camera: Camera3D
## True when --bench was given.
var enabled := false

var _args := {}
var _start_ms := 0
var _frames := 0
var _report_at := 1
var _last_report_ms := 0
var _logic_sum := 0.0
var _logic_max := 0.0
var _render_sum := 0.0
var _shots := PackedFloat32Array()
var _next_shot := 0
var _shot_dir := ""
var _shot_busy := false
var _quit_at := -1.0
var _camera_done := false


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var parts := arg.substr(2).split("=", true, 1)
			_args[parts[0]] = parts[1] if parts.size() > 1 else "true"
	enabled = _args.has("bench")
	set_process(enabled)
	if not enabled:
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for s: String in String(_args.get("shots", "")).split(",", false):
		_shots.append(s.to_float())
	_shot_dir = String(_args.get("shot-dir", ProjectSettings.globalize_path("user://bench_shots")))
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	_quit_at = arg_float("quit-at", -1.0)
	_start_ms = Time.get_ticks_msec()
	_last_report_ms = _start_ms


## True when --[param name] was given.
func has_arg(name: String) -> bool:
	return _args.has(name)


## Integer value of --[param name]=N, or [param fallback].
func arg_int(name: String, fallback: int) -> int:
	return String(_args[name]).to_int() if _args.has(name) else fallback


## Float value of --[param name]=X, or [param fallback].
func arg_float(name: String, fallback: float) -> float:
	return String(_args[name]).to_float() if _args.has(name) else fallback


## Text value of --[param name]=text, or [param fallback].
## Example: if driver.arg_string("build", "") == "all": build_everywhere()
func arg_string(name: String, fallback: String) -> String:
	return String(_args[name]) if _args.has(name) else fallback


func _process(_delta: float) -> void:
	if not _camera_done:
		_camera_done = true
		_place_camera()
	var now := Time.get_ticks_msec()
	var elapsed := (now - _start_ms) / 1000.0
	_frames += 1
	if swarm != null:
		_logic_sum += swarm.logic_ms
		_logic_max = maxf(_logic_max, swarm.logic_ms)
		_render_sum += swarm.render_ms
	if elapsed >= _report_at:
		_report(_report_at, now)
		_report_at += 1
	if _next_shot < _shots.size() and elapsed >= _shots[_next_shot] and not _shot_busy:
		_next_shot += 1
		_take_shot(elapsed)
	if _quit_at >= 0.0 and elapsed >= _quit_at and not _shot_busy:
		print("BENCH_DONE t=%.1f" % elapsed)
		get_tree().quit()


func _report(t: int, now: int) -> void:
	var seconds := maxf((now - _last_report_ms) / 1000.0, 0.001)
	var fps := _frames / seconds
	var frames := maxi(_frames, 1)
	if swarm != null:
		print("PERF t=%d fps=%d alive=%d climbed=%d logic_ms=%.2f logic_max=%.2f render_ms=%.2f at_wall=%d foot_dmg=%.0f spill_dmg=%.0f" % [
				t, roundi(fps), swarm.alive, swarm.climbed, _logic_sum / frames, _logic_max,
				_render_sum / frames, swarm.at_wall, swarm.foot_damage_total, swarm.spill_damage_total])
	else:
		print("PERF t=%d fps=%d" % [t, roundi(fps)])
	_frames = 0
	_logic_sum = 0.0
	_logic_max = 0.0
	_render_sum = 0.0
	_last_report_ms = now


func _take_shot(elapsed: float) -> void:
	_shot_busy = true
	await RenderingServer.frame_post_draw
	var path := "%s/shot_%02d.png" % [_shot_dir, roundi(elapsed)]
	var err := get_viewport().get_texture().get_image().save_png(path)
	if err == OK:
		print("SHOT %s" % path)
	else:
		printerr("SHOT FAILED %s error %d" % [path, err])
	_shot_busy = false


func _place_camera() -> void:
	if not (_args.has("focus") or _args.has("yaw") or _args.has("dist") or _args.has("pitch")):
		return
	var cam := camera if camera != null else get_viewport().get_camera_3d()
	if cam == null:
		return
	var focus_xz := String(_args.get("focus", "0,0")).split(",", false)
	var focus := Vector3(focus_xz[0].to_float(), 0.0, focus_xz[1].to_float() if focus_xz.size() > 1 else 0.0)
	var yaw := arg_float("yaw", 0.0)
	var pitch := arg_float("pitch", 45.0)
	var dist := arg_float("dist", 60.0)
	if cam is OrbitCamera:
		(cam as OrbitCamera).frame(Vector2(focus.x, focus.z), yaw, pitch, dist)
		return
	var y := deg_to_rad(yaw)
	var p := deg_to_rad(pitch)
	var offset := Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p)) * dist
	cam.global_position = focus + offset
	cam.look_at(focus)
