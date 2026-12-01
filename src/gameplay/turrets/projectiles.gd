class_name Projectiles
extends Node3D
## Every shot in flight (story 003; design/game-brief.md Features: turrets): arrows,
## cannonballs and ballista bolts as rows in packed arrays, one MultiMeshInstance3D per
## projectile kind (assets/data/projectiles.json), no node per shot.
##
## A shot flies from its muzzle to an aim point in a given flight time: straight at a
## constant velocity, or, for an "arc" kind, lobbed under gravity so that it lands on
## the aim point at that time. On reaching it the kind's impact happens once:
##   hit     the nearest living enemy within the shot's radius of the aim point takes the damage
##   splash  every enemy within the radius takes it and knockable ones are pushed
##           (Swarm.hurt_radius, any pile height)
##   pierce  enemies along a line from the aim point on for line_length metres, up to the
##           shot's pierce count, nearest first (Swarm.hurt_line); the shot flies on along it
## and the kind's debris blast (if any) bursts there. A new kind (story 006's rock: arc +
## splash) is one more entry in projectiles.json.
##
## Rows are grouped by kind like the Swarm's: kind k owns rows [base, base + max_instances),
## the first n of them in flight; a finished shot is swap-removed. A shot fired into a
## full kind is dropped (fire() returns false).
##
## Update order: after the Swarm and TurretSlots in the tree, so a shot fired this frame
## moves this frame and impacts read the swarm's grid of this frame.
##
## Thread safety: main thread only.
##
## Example:
##   projectiles.setup(swarm, debris, GameData.load_json("res://assets/data/projectiles.json"), bounds)
##   var ball := projectiles.kind_index("ball")
##   projectiles.fire(ball, muzzle, aim, 1.0, 70.0, 4.0, 2.0)   # a cannon shell, 1 s in the air

const STRIDE := 12  # floats per MultiMesh instance: a 3x4 transform, row by row
## Impacts (see the header).
const IMPACT_HIT := 0
const IMPACT_SPLASH := 1
const IMPACT_PIERCE := 2
## No effect on impact: a tracer whose shooter already dealt the damage (story 005's crossbow bolts).
const IMPACT_NONE := 3
const _IMPACTS := {"hit": IMPACT_HIT, "splash": IMPACT_SPLASH, "pierce": IMPACT_PIERCE, "none": IMPACT_NONE}
const _REQUIRED_KIND_KEYS := ["shape", "size", "color", "arc", "impact", "max_instances", "blast"]

## Shots in flight after the last frame.
var in_flight := 0
## Shots fired since the start.
var fired := 0

var _swarm: Swarm
var _debris: Debris
var _gravity := 0.0

# Per kind (index = kind).
var _kind_count := 0
var _kind_names := PackedStringArray()
var _k_arc := PackedByteArray()
var _k_impact := PackedInt32Array()
var _k_blasts: Array[Array] = []    # per kind: [count, power, Color] per burst
var _k_hits := PackedInt32Array()   # enemies hit since the start
var _k_base := PackedInt32Array()
var _k_cap := PackedInt32Array()
var _k_n := PackedInt32Array()
var _mms: Array[MultiMesh] = []
var _bufs: Array[PackedFloat32Array] = []

# Rows (struct of arrays). Row i is one shot.
var _x := PackedFloat32Array()
var _y := PackedFloat32Array()
var _z := PackedFloat32Array()
var _vx := PackedFloat32Array()
var _vy := PackedFloat32Array()
var _vz := PackedFloat32Array()
var _left := PackedFloat32Array()     # seconds to the aim point (negative after it)
var _linger := PackedFloat32Array()   # seconds it flies on after the impact
var _dmg := PackedFloat32Array()
var _radius := PackedFloat32Array()
var _knock := PackedFloat32Array()
var _line := PackedFloat32Array()     # pierce line length in metres
var _pierce := PackedInt32Array()
var _done := PackedByteArray()        # 1 = the impact happened


func _init() -> void:
	set_process(false)


## Reads [param data] (parsed projectiles.json) and makes one MultiMesh per kind, drawn
## within [param bounds] (the field). Impacts hurt [param swarm] and burst [param debris].
## Returns false after push_error when the data is incomplete. Call once.
func setup(swarm: Swarm, debris: Debris, data: Dictionary, bounds: AABB) -> bool:
	if not GameData.require(data, ["gravity", "kinds"], "projectiles.json"):
		return false
	var kinds: Dictionary = data["kinds"]
	for kind_name: String in kinds:
		if not GameData.require(kinds[kind_name], _REQUIRED_KIND_KEYS, "projectiles.json kind " + kind_name):
			return false
		if not _IMPACTS.has(kinds[kind_name]["impact"]):
			push_error("Projectiles: projectiles.json kind %s: impact must be hit, splash, pierce or none" % kind_name)
			return false
	_swarm = swarm
	_debris = debris
	_gravity = float(data["gravity"])
	var total := 0
	for kind_name: String in kinds:
		var kd: Dictionary = kinds[kind_name]
		var mesh := GameData.mesh_from(String(kd["shape"]), GameData.vector3_from(kd["size"]))
		if mesh == null:
			return false
		var mat := StandardMaterial3D.new()
		mat.albedo_color = GameData.color_from(kd["color"])
		mat.roughness = 0.8
		mesh.material = mat
		_kind_names.append(kind_name)
		_k_arc.append(1 if bool(kd["arc"]) else 0)
		_k_impact.append(int(_IMPACTS[kd["impact"]]))
		var blasts: Array = []
		for b: Array in kd["blast"]:
			blasts.append([int(b[0]), float(b[1]), GameData.color_from(b[2])])
		_k_blasts.append(blasts)
		var cap := int(kd["max_instances"])
		_k_base.append(total)
		_k_cap.append(cap)
		_k_n.append(0)
		_k_hits.append(0)
		total += cap
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = cap
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = bounds
		add_child(mmi)
		_mms.append(mm)
		var buf := PackedFloat32Array()
		buf.resize(cap * STRIDE)
		_bufs.append(buf)
	_kind_count = kinds.size()
	_x.resize(total)
	_y.resize(total)
	_z.resize(total)
	_vx.resize(total)
	_vy.resize(total)
	_vz.resize(total)
	_left.resize(total)
	_linger.resize(total)
	_dmg.resize(total)
	_radius.resize(total)
	_knock.resize(total)
	_line.resize(total)
	_pierce.resize(total)
	_done.resize(total)
	set_process(true)
	return true


## Index of the projectile kind called [param kind_name] in projectiles.json, or -1.
func kind_index(kind_name: String) -> int:
	return _kind_names.find(kind_name)


## Enemies hurt by shots of [param kind] since the start (each enemy once per impact).
## Example: print(projectiles.kind_hits(projectiles.kind_index("rock")))
func kind_hits(kind: int) -> int:
	return _k_hits[kind]


## Fires a shot of [param kind] from [param from] to land on [param to] after [param flight]
## seconds, dealing [param damage] with [param radius] (hit radius, splash radius or line
## half-width, by the kind's impact), [param knock] (splash push), [param pierce] (most
## enemies a pierce line hits, 0 = all) and [param line_length] (metres the line runs past
## the aim point). Returns false when the kind is full or the flight time is not above 0.
## Example: projectiles.fire(arrow, muzzle, aim, muzzle.distance_to(aim) / 75.0, 14.0, 0.9)
func fire(kind: int, from: Vector3, to: Vector3, flight: float, damage: float, radius: float,
		knock: float = 0.0, pierce: int = 0, line_length: float = 0.0) -> bool:
	var n := _k_n[kind]
	if n >= _k_cap[kind] or flight <= 0.0:
		return false
	var i := _k_base[kind] + n
	var v := (to - from) / flight
	if _k_arc[kind] == 1:
		v.y += 0.5 * _gravity * flight
	var flat := sqrt(v.x * v.x + v.z * v.z)
	_x[i] = from.x
	_y[i] = from.y
	_z[i] = from.z
	_vx[i] = v.x
	_vy[i] = v.y
	_vz[i] = v.z
	_left[i] = flight
	_linger[i] = line_length / flat if flat > 0.0 else 0.0
	_dmg[i] = damage
	_radius[i] = radius
	_knock[i] = knock
	_line[i] = line_length
	_pierce[i] = pierce
	_done[i] = 0
	_k_n[kind] = n + 1
	fired += 1
	return true


func _process(delta: float) -> void:
	var fall := _gravity * delta
	var total := 0
	for k: int in _kind_count:
		var before := _k_n[k]
		if before == 0:
			continue
		# Take the buffer out of the array so this function is its only owner and the
		# writes below are in place.
		var buf: PackedFloat32Array = _bufs[k]
		_bufs[k] = PackedFloat32Array()
		var base := _k_base[k]
		var end := base + before
		var arc := _k_arc[k] == 1
		var i := base
		while i < end:
			_left[i] -= delta
			if arc:
				_vy[i] -= fall
			_x[i] += _vx[i] * delta
			_y[i] += _vy[i] * delta
			_z[i] += _vz[i] * delta
			if _done[i] == 0 and _left[i] <= 0.0:
				_done[i] = 1
				_impact(k, i)
				_vy[i] = 0.0  # a shot that flies on (a bolt) goes on level
			if _left[i] <= -_linger[i]:
				end -= 1
				_x[i] = _x[end]
				_y[i] = _y[end]
				_z[i] = _z[end]
				_vx[i] = _vx[end]
				_vy[i] = _vy[end]
				_vz[i] = _vz[end]
				_left[i] = _left[end]
				_linger[i] = _linger[end]
				_dmg[i] = _dmg[end]
				_radius[i] = _radius[end]
				_knock[i] = _knock[end]
				_line[i] = _line[end]
				_pierce[i] = _pierce[end]
				_done[i] = _done[end]
				continue
			# Basis with z along the velocity (x level, y = z cross x), written row by row.
			var vx := _vx[i]
			var vy := _vy[i]
			var vz := _vz[i]
			var l := sqrt(vx * vx + vy * vy + vz * vz)
			var zx := 0.0
			var zy := 0.0
			var zz := 1.0
			if l > 0.0001:
				zx = vx / l
				zy = vy / l
				zz = vz / l
			var h := sqrt(zx * zx + zz * zz)
			var xx := 1.0
			var xz := 0.0
			if h > 0.0001:
				xx = zz / h
				xz = -zx / h
			var o := (i - base) * STRIDE
			buf[o] = xx
			buf[o + 1] = zy * xz
			buf[o + 2] = zx
			buf[o + 3] = _x[i]
			buf[o + 4] = 0.0
			buf[o + 5] = zz * xx - zx * xz
			buf[o + 6] = zy
			buf[o + 7] = _y[i]
			buf[o + 8] = xz
			buf[o + 9] = -zy * xx
			buf[o + 10] = zz
			buf[o + 11] = _z[i]
			i += 1
		var n := end - base
		_k_n[k] = n
		total += n
		var mm := _mms[k]
		mm.buffer = buf
		mm.visible_instance_count = n
		_bufs[k] = buf
	in_flight = total


## The impact of shot [param i] of kind [param k], at its aim point (backed up from this
## frame's overshoot along its velocity).
func _impact(k: int, i: int) -> void:
	var back := _left[i]
	var ix := _x[i] + _vx[i] * back
	var iz := _z[i] + _vz[i] * back
	match _k_impact[k]:
		IMPACT_HIT:
			var target := _swarm.nearest(ix, iz, _radius[i])
			if target >= 0:
				_swarm.damage(target, _dmg[i])
				_k_hits[k] += 1
		IMPACT_SPLASH:
			_k_hits[k] += _swarm.hurt_radius(ix, iz, _radius[i], _dmg[i], _knock[i])
		IMPACT_PIERCE:
			var flat := sqrt(_vx[i] * _vx[i] + _vz[i] * _vz[i])
			if flat > 0.0:
				var reach := _line[i] / flat
				_k_hits[k] += _swarm.hurt_line(ix, iz, ix + _vx[i] * reach, iz + _vz[i] * reach, _radius[i], _dmg[i], _pierce[i])
	var blasts: Array = _k_blasts[k]
	if blasts.is_empty():
		return
	var at := Vector3(ix, maxf(_y[i] + _vy[i] * back, 0.0), iz)
	for blast: Array in blasts:
		_debris.burst(at, blast[2], blast[0], blast[1])
