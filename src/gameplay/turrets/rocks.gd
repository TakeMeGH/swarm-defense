class_name Rocks
extends Node
## The player's own rocks (story 006; design/game-brief.md Hooks "Rocks you drop yourself",
## Controls "click with nothing picked to drop rocks", Features item 5). With no turret kind
## (TurretSlots.armed) and no squad (WallTroops.armed) armed, a left click on the ground
## outside the fort, past the outer face of a wall or a bastion platform and at most reach
## metres from it, drops count rocks round the clicked point, each landing within spread
## metres of it. They are thrown from the outer edge of the nearest wall (FortMap.walk_point
## at lat -walk_half, launch_height above the wall top, each start jittered) on a ballistic
## path: a Projectiles shot of the rocks.json projectile kind (arc + splash) whose flight
## time is drawn from flight, so it lands on its point; on landing each rock hurts every
## enemy within radius at any pile height, pushing knockable ones up to knock metres.
## Free; a drop starts the cooldown. drop() refuses (drop_refused with the reason) while
## cooling down (saying the seconds left), inside the fort or on the wall, or farther than
## reach from the wall. A click that lands on a build spot is left to the FortMap.
## Values from assets/data/rocks.json.
##
## Clicks are read in _unhandled_input, so HUD controls get them first.
##
## Thread safety: main thread only.
##
## Example:
##   rocks.setup(fort, turrets, troops, projectiles, GameData.load_json("res://assets/data/rocks.json"))
##   rocks.drop_refused.connect(func(reason: String) -> void: label.text = reason)
##   if rocks.is_ready():
##       rocks.drop(Vector3(40.0, 0.0, 12.0))

## Rocks were dropped round [param target] (on the ground): [param count] of them.
signal rocks_dropped(target: Vector3, count: int)
## A click or drop() could not drop rocks; [param reason] says why.
signal drop_refused(reason: String)

## Drops (volleys) since the start.
var dropped := 0
## Seconds until the rocks can be dropped again (0 = ready).
var cooldown_left := 0.0
## Enemies hurt by rocks since the start (each enemy once per rock that lands on it).
var hits: int:
	get:
		return _projectiles.kind_hits(_kind) if _projectiles != null else 0

var _fort: FortMap
var _turrets: TurretSlots
var _troops: WallTroops
var _projectiles: Projectiles
var _kind := -1
var _count := 0
var _spread := 0.0
var _reach := 0.0
var _damage := 0.0
var _radius := 0.0
var _knock := 0.0
var _cooldown := 0.0
var _launch_height := 0.0
var _jitter := Vector2.ZERO   # x along the ground, y up
var _flight := Vector2.ZERO   # min, max seconds
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	set_process(false)
	set_process_unhandled_input(false)


## Reads [param data] (parsed rocks.json). [param fort_map] gives the wall, [param turrets]
## and [param troops] what is armed, [param projectiles] flies the rocks. Returns false after
## push_error when the data is incomplete. Call once, after Projectiles.setup().
func setup(fort_map: FortMap, turrets: TurretSlots, troops: WallTroops, projectiles: Projectiles,
		data: Dictionary) -> bool:
	if not GameData.require(data, ["projectile", "count", "spread", "reach", "damage", "radius", "knock",
			"cooldown", "launch_height", "jitter", "flight"], "rocks.json"):
		return false
	_kind = projectiles.kind_index(String(data["projectile"]))
	if _kind < 0:
		push_error("Rocks: rocks.json projectile '%s' is not a kind in projectiles.json" % data["projectile"])
		return false
	_fort = fort_map
	_turrets = turrets
	_troops = troops
	_projectiles = projectiles
	_count = int(data["count"])
	_spread = float(data["spread"])
	_reach = float(data["reach"])
	_damage = float(data["damage"])
	_radius = float(data["radius"])
	_knock = float(data["knock"])
	_cooldown = float(data["cooldown"])
	_launch_height = float(data["launch_height"])
	var jitter: Array = data["jitter"]
	_jitter = Vector2(float(jitter[0]), float(jitter[1]))
	var flight: Array = data["flight"]
	_flight = Vector2(float(flight[0]), float(flight[1]))
	set_process(true)
	set_process_unhandled_input(true)
	return true


## Seeds the random generator (landing points, starts, flight times) for repeatable runs.
func seed_rng(value: int) -> void:
	_rng.seed = value


## True when the rocks can be dropped (the cooldown is over).
func is_ready() -> bool:
	return cooldown_left <= 0.0


## Drops the rocks round ground point [param target] (its y is ignored) from the outer edge
## of the nearest wall and starts the cooldown. Returns false and emits drop_refused when
## cooling down, when the point is inside the fort or under the wall, or when it is farther
## than reach from the wall's outer face.
## Example: rocks.drop(Vector3(pile.x, 0.0, pile.z))
func drop(target: Vector3) -> bool:
	if cooldown_left > 0.0:
		drop_refused.emit("Rocks ready in %d s" % ceili(cooldown_left))
		return false
	var flat := Vector2(target.x, target.z)
	var gap := _fort.face_gap(flat)
	if _fort.is_inside_fort(flat) or gap < 0.0:
		drop_refused.emit("Drop rocks on the ground outside the walls")
		return false
	if gap > _reach:
		drop_refused.emit("Too far from the wall for rocks (%d m at most)" % roundi(_reach))
		return false
	var wall := _fort.closest_wall(flat)
	var edge := _fort.walk_point(wall.z, -_fort.walk_half)
	var from := Vector3(edge.x, _fort.wall_height + _launch_height, edge.y)
	for r: int in _count:
		var angle := _rng.randf() * TAU
		var d := sqrt(_rng.randf()) * _spread
		var to := Vector3(target.x + cos(angle) * d, 0.0, target.z + sin(angle) * d)
		var start := from + Vector3(_rng.randf_range(-_jitter.x, _jitter.x), _rng.randf_range(0.0, _jitter.y),
				_rng.randf_range(-_jitter.x, _jitter.x))
		_projectiles.fire(_kind, start, to, _rng.randf_range(_flight.x, _flight.y), _damage, _radius, _knock)
	cooldown_left = _cooldown
	dropped += 1
	rocks_dropped.emit(Vector3(target.x, 0.0, target.z), _count)
	return true


func _process(delta: float) -> void:
	cooldown_left = maxf(cooldown_left - delta, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed or button.button_index != MOUSE_BUTTON_LEFT:
		return
	if _turrets.armed >= 0 or _troops.armed >= 0:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null or _fort.spot_at_screen(camera, button.position) >= 0:
		return
	get_viewport().set_input_as_handled()
	var origin := camera.project_ray_origin(button.position)
	var ray := camera.project_ray_normal(button.position)
	if ray.y >= 0.0 or origin.y <= 0.0:
		drop_refused.emit("Drop rocks on the ground outside the walls")
		return
	drop(origin + ray * (-origin.y / ray.y))
