class_name Debris
extends Node3D
## Small cubes thrown by deaths and blasts (story 003): rows in packed arrays, one
## MultiMesh with a colour per cube, no node per cube. Every enemy death pops a few
## cubes in its kind's colour (setup() connects Swarm.enemy_died); cannonball blasts
## and smashed turrets call burst(). A cube flies, falls, settles on the ground and
## shrinks away at the end of its life. When all max_instances are alive, new cubes
## are dropped. Values from assets/data/debris.json.
##
## Thread safety: main thread only.
##
## Example:
##   debris.setup(swarm, GameData.load_json("res://assets/data/debris.json"), bounds)
##   debris.burst(Vector3(x, 0.5, z), Color(1.0, 0.6, 0.15), 22, 9.0)   # a blast

const STRIDE := 16  # floats per MultiMesh instance: 12 transform + 4 colour
const _REQUIRED := ["max_instances", "size", "fade_time", "life_min", "life_max", "speed_min", "up_min",
		"up_max", "gravity", "rest_height", "ground_drag", "pop_count", "pop_power"]

## Cubes alive after the last frame.
var count := 0

var _swarm: Swarm
var _cap := 0
var _size := 0.0
var _fade_time := 0.0
var _life_min := 0.0
var _life_max := 0.0
var _speed_min := 0.0
var _up_min := 0.0
var _up_max := 0.0
var _gravity := 0.0
var _rest_height := 0.0
var _ground_drag := 0.0
var _pop_count := 0
var _pop_power := 0.0
var _rng := RandomNumberGenerator.new()

var _x := PackedFloat32Array()
var _y := PackedFloat32Array()
var _z := PackedFloat32Array()
var _vx := PackedFloat32Array()
var _vy := PackedFloat32Array()
var _vz := PackedFloat32Array()
var _life := PackedFloat32Array()
var _floor := PackedFloat32Array()   # height the cube settles at
var _color := PackedColorArray()
var _mm: MultiMesh
var _buf := PackedFloat32Array()


func _init() -> void:
	set_process(false)


## Reads [param data] (parsed debris.json), makes the MultiMesh (drawn within
## [param bounds], the field) and pops a burst on every death of [param swarm].
## Returns false after push_error when a key is missing. Call once.
func setup(swarm: Swarm, data: Dictionary, bounds: AABB) -> bool:
	if not GameData.require(data, _REQUIRED, "debris.json"):
		return false
	_swarm = swarm
	_cap = int(data["max_instances"])
	_size = float(data["size"])
	_fade_time = float(data["fade_time"])
	_life_min = float(data["life_min"])
	_life_max = float(data["life_max"])
	_speed_min = float(data["speed_min"])
	_up_min = float(data["up_min"])
	_up_max = float(data["up_max"])
	_gravity = float(data["gravity"])
	_rest_height = float(data["rest_height"])
	_ground_drag = float(data["ground_drag"])
	_pop_count = int(data["pop_count"])
	_pop_power = float(data["pop_power"])
	_x.resize(_cap)
	_y.resize(_cap)
	_z.resize(_cap)
	_vx.resize(_cap)
	_vy.resize(_cap)
	_vz.resize(_cap)
	_life.resize(_cap)
	_floor.resize(_cap)
	_color.resize(_cap)
	_buf.resize(_cap * STRIDE)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = mat
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = box
	_mm.instance_count = _cap
	_mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = bounds
	add_child(mmi)
	swarm.enemy_died.connect(_on_enemy_died)
	set_process(true)
	return true


## Throws [param amount] cubes of [param color] from [param at], sideways at up to
## [param power] m/s in random directions and upward at a fraction of it. They settle
## rest_height above [param ground] (the surface below: 0 for the field, the wall top
## for a smashed turret).
## Example: debris.burst(turret_pos, Color(0.55, 0.5, 0.45), 16, 5.0, fort.wall_height)
func burst(at: Vector3, color: Color, amount: int, power: float, ground: float = 0.0) -> void:
	for c: int in amount:
		if count >= _cap:
			return
		var i := count
		var a := _rng.randf() * TAU
		var sideways := _rng.randf_range(_speed_min, 1.0) * power
		_x[i] = at.x
		_y[i] = at.y
		_z[i] = at.z
		_vx[i] = cos(a) * sideways
		_vz[i] = sin(a) * sideways
		_vy[i] = _rng.randf_range(_up_min, _up_max) * power
		_life[i] = _rng.randf_range(_life_min, _life_max)
		_color[i] = color
		_floor[i] = ground + _rest_height
		count += 1


func _on_enemy_died(kind: int, _gold: int, pos: Vector3) -> void:
	burst(pos, _swarm.kind_color(kind), _pop_count, _pop_power)


func _process(delta: float) -> void:
	var before := count
	if before == 0:
		return
	var fall := _gravity * delta
	var drag := maxf(1.0 - _ground_drag * delta, 0.0)
	var inv_fade := 1.0 / maxf(_fade_time, 0.001)
	var n := before
	var i := 0
	while i < n:
		_life[i] -= delta
		if _life[i] <= 0.0:
			n -= 1
			_x[i] = _x[n]
			_y[i] = _y[n]
			_z[i] = _z[n]
			_vx[i] = _vx[n]
			_vy[i] = _vy[n]
			_vz[i] = _vz[n]
			_life[i] = _life[n]
			_color[i] = _color[n]
			_floor[i] = _floor[n]
			continue
		_vy[i] -= fall
		_x[i] += _vx[i] * delta
		_y[i] += _vy[i] * delta
		_z[i] += _vz[i] * delta
		if _y[i] < _floor[i]:
			_y[i] = _floor[i]
			_vy[i] = 0.0
			_vx[i] *= drag
			_vz[i] *= drag
		var s := minf(_life[i] * inv_fade, 1.0) * _size
		var o := i * STRIDE
		var c := _color[i]
		_buf[o] = s
		_buf[o + 3] = _x[i]
		_buf[o + 5] = s
		_buf[o + 7] = _y[i]
		_buf[o + 10] = s
		_buf[o + 11] = _z[i]
		_buf[o + 12] = c.r
		_buf[o + 13] = c.g
		_buf[o + 14] = c.b
		_buf[o + 15] = 1.0
		i += 1
	count = n
	_mm.buffer = _buf
	_mm.visible_instance_count = n
