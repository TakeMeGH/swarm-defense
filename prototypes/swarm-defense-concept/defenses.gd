# PROTOTYPE - NOT FOR PRODUCTION
# Question: Does holding a castle wall against a 1,000+ swarm with a mix of turrets and troops feel tense and powerful?
# Date: 2026-12-01
extends Node3D
## Wall turrets (a node per built turret) and their projectiles (packed arrays,
## one MultiMesh per projectile kind). Archer, Cannon and Ballista shoot the field;
## the Oil Cauldron and Wall Blades only reach the wall foot right below them.
## Climbers on the wall smash turrets through hurt(); a smashed turret leaves its
## spot empty. The player's dropped rocks are projectiles here too.

const C := preload("res://config.gd")
const Swarm := preload("res://swarm.gd")
const Fx := preload("res://fx.gd")

const PAD_COLOR := Color(0.5, 0.48, 0.44)
const WOOD := Color(0.45, 0.32, 0.2)
const ROCK := 6               # projectile type of the player's rocks
const TRACER := 7             # a crossbow bolt from the wall troops: drawn only, the hit is instant

var swarm: Swarm
var fx: Fx
var shake_request := 0.0    # main reads and clears this each frame
var shots_fired := 0
var destroyed := 0
var pours := 0              # oil poured (bench counters)
var blade_cuts := 0         # enemies cut by blades
var events: Array = []      # {"name", "pos"} per turret smashed; main reads and clears

var slot_pos: Array[Vector3] = []   # set by main (from the map) before _ready
var slot_foot: Array[Vector3] = []  # set by main: the wall foot right below each slot
var slot_type: Array[int] = []
var slot_cd: Array[float] = []
var slot_hp: Array[float] = []
var slot_anim: Array[float] = []    # oil: pour animation left; blades: fast swing left
var slot_phase: Array[float] = []   # blades: swing phase
var slot_head: Array = []     # Node3D or null: the part that aims
var slot_pivot: Array = []    # Node3D or null: the pot that tips or the blade that swings
var slot_root: Array = []     # Node3D or null
var pad_mat: Array[StandardMaterial3D] = []

# Burning oil on the ground.
var burn_pos: Array[Vector3] = []
var burn_t: Array[float] = []
var burn_total: Array[float] = []
var burn_r: Array[float] = []
var burn_dps: Array[float] = []
var burn_mat: Array[StandardMaterial3D] = []
var burn_node: Array[MeshInstance3D] = []

# Projectiles: ptype is the turret key (1 arrow, 2 cannonball, 3 bolt) or ROCK.
var pn := 0
var px := PackedFloat32Array()
var py := PackedFloat32Array()
var pz := PackedFloat32Array()
var pvx := PackedFloat32Array()
var pvy := PackedFloat32Array()
var pvz := PackedFloat32Array()
var plife := PackedFloat32Array()
var pdmg := PackedFloat32Array()
var ptype := PackedInt32Array()
var ppierce := PackedInt32Array()
var phit: Array = []          # Dictionary of enemy uids already pierced (bolts only)
var pmm: Array[MultiMesh] = []


func _ready() -> void:
	for i: int in slot_pos.size():
		var p := slot_pos[i]
		slot_type.append(0)
		slot_cd.append(0.0)
		slot_hp.append(0.0)
		slot_anim.append(0.0)
		slot_phase.append(randf() * TAU)
		slot_head.append(null)
		slot_pivot.append(null)
		slot_root.append(null)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = PAD_COLOR
		var box := BoxMesh.new()
		box.size = Vector3(2.2, 0.2, 2.2)
		box.material = mat
		var pad := MeshInstance3D.new()
		pad.mesh = box
		pad.position = p + Vector3(0, 0.1, 0)
		add_child(pad)
		pad_mat.append(mat)

	var m: int = C.MAX_PROJECTILES
	px.resize(m); py.resize(m); pz.resize(m); pvx.resize(m); pvy.resize(m); pvz.resize(m)
	plife.resize(m); pdmg.resize(m); ptype.resize(m); ppierce.resize(m)
	phit.resize(m)

	var arrow := BoxMesh.new()
	arrow.size = Vector3(0.08, 0.08, 1.1)
	arrow.material = _mat(Color(0.95, 0.85, 0.35))
	var ball := SphereMesh.new()
	ball.radius = 0.38
	ball.height = 0.76
	ball.material = _mat(Color(0.12, 0.12, 0.12))
	var bolt := BoxMesh.new()
	bolt.size = Vector3(0.18, 0.18, 2.6)
	bolt.material = _mat(Color(0.45, 0.3, 0.15))
	var rock := SphereMesh.new()
	rock.radius = 0.6
	rock.height = 1.1
	rock.radial_segments = 8
	rock.rings = 4
	rock.material = _mat(Color(0.52, 0.5, 0.46))
	for mesh: Mesh in [arrow, ball, bolt, rock]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = m
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3(-135, -5, -135), Vector3(270, 40, 270))
		add_child(mmi)
		pmm.append(mm)


func build(s: int, ty: int) -> void:
	if slot_type[s] != 0:
		return
	var d: Dictionary = C.TURRETS[ty]
	slot_type[s] = ty
	slot_cd[s] = 0.4
	slot_hp[s] = d.hp
	slot_anim[s] = 0.0
	var col: Color = d.color
	var root := Node3D.new()
	root.position = slot_pos[s] + Vector3(0, 0.2, 0)
	add_child(root)
	var foot := slot_foot[s]
	var reach := Vector2(foot.x - slot_pos[s].x, foot.z - slot_pos[s].z).length()
	if ty >= 4:
		# Face the wall foot: local -Z points out over the edge.
		root.look_at(Vector3(foot.x, root.position.y, foot.z), Vector3.UP)
	var head := Node3D.new()
	var pivot: Node3D = null
	match ty:
		1:  # Archer: a slim tower with a small bow on top
			_part(root, _cyl(0.7, 0.8, 2.4), Vector3(0, 1.2, 0), col)
			head.position = Vector3(0, 2.7, 0)
			root.add_child(head)
			_part(head, _boxm(Vector3(1.4, 0.25, 0.3)), Vector3(0, 0, -0.2), col.lightened(0.3))
			_part(head, _boxm(Vector3(0.2, 0.2, 0.9)), Vector3(0, 0, -0.2), col.darkened(0.3))
		2:  # Cannon: squat base, ball and barrel
			_part(root, _boxm(Vector3(2.0, 1.0, 2.0)), Vector3(0, 0.5, 0), col.lightened(0.25))
			head.position = Vector3(0, 1.4, 0)
			root.add_child(head)
			_part(head, _sphere(0.75), Vector3.ZERO, col)
			var barrel := _part(head, _cyl(0.3, 0.35, 1.8), Vector3(0, 0, -0.9), col.darkened(0.2))
			barrel.rotation_degrees = Vector3(90, 0, 0)
		3:  # Ballista: base, long stock and bow arms
			_part(root, _boxm(Vector3(1.6, 0.8, 1.6)), Vector3(0, 0.4, 0), col.darkened(0.2))
			head.position = Vector3(0, 1.2, 0)
			root.add_child(head)
			_part(head, _boxm(Vector3(0.45, 0.35, 2.8)), Vector3.ZERO, col)
			_part(head, _boxm(Vector3(2.8, 0.2, 0.3)), Vector3(0, 0.1, -1.0), col.lightened(0.2))
		4:  # Oil cauldron: a wooden frame over the edge, a black pot that tips out
			var z := -maxf(reach - 1.9, 0.4)
			_part(root, _boxm(Vector3(0.25, 1.9, 0.25)), Vector3(-0.95, 0.95, z), WOOD)
			_part(root, _boxm(Vector3(0.25, 1.9, 0.25)), Vector3(0.95, 0.95, z), WOOD)
			_part(root, _boxm(Vector3(2.2, 0.2, 0.22)), Vector3(0, 1.9, z), WOOD)
			_part(root, _boxm(Vector3(0.8, 0.3, 0.8)), Vector3(0, 0.15, z), Color(1.0, 0.45, 0.08), true)
			pivot = Node3D.new()
			pivot.position = Vector3(0, 1.75, z)
			root.add_child(pivot)
			var pot := _part(pivot, _sphere(0.75), Vector3(0, -0.7, 0), col)
			pot.scale = Vector3(1.0, 0.85, 1.0)
			_part(pivot, _cyl(0.58, 0.58, 0.08), Vector3(0, -0.12, 0), Color(1.0, 0.55, 0.1), true)
		5:  # Wall blades: a housing on the edge and a long blade swinging down the wall face
			var z := -maxf(reach - 0.65, 1.6)
			_part(root, _boxm(Vector3(0.7, 1.0, 0.7)), Vector3(0, 0.5, z + 0.6), col.darkened(0.45))
			pivot = Node3D.new()
			pivot.position = Vector3(0, -0.4, z)
			root.add_child(pivot)
			_part(pivot, _sphere(0.32), Vector3.ZERO, col.darkened(0.3))
			_part(pivot, _boxm(Vector3(0.14, 3.8, 0.12)), Vector3(0, -1.9, 0), col.darkened(0.15))
			_part(pivot, _boxm(Vector3(1.8, 0.55, 0.1)), Vector3(0, -3.6, 0), col.lightened(0.1))
	if head.get_parent() == null:
		head.free()
		head = null
	slot_head[s] = head
	slot_pivot[s] = pivot
	slot_root[s] = root


func step(dt: float) -> void:
	for s: int in slot_pos.size():
		var ty: int = slot_type[s]
		if ty == 0:
			continue
		_animate(s, ty, dt)
		slot_cd[s] -= dt
		if slot_cd[s] > 0.0:
			continue
		var d: Dictionary = C.TURRETS[ty]
		if ty == 4:
			var foot := slot_foot[s]
			var trigger: int = d.trigger
			if swarm.count_at_wall(foot.x, foot.z, d.radius) >= trigger:
				_pour(s, d)
				slot_cd[s] = d.cooldown
			else:
				slot_cd[s] = 0.3
			continue
		if ty == 5:
			var foot := slot_foot[s]
			var cut := swarm.hurt_climbers(foot.x, foot.z, d.radius, d.damage, d.min_y)
			if cut > 0:
				slot_anim[s] = 0.7
				blade_cuts += cut
			slot_cd[s] = d.cooldown
			continue
		var rng: float = d.range
		var muzzle: Vector3 = slot_pos[s] + Vector3(0, 2.0, 0)
		if ty == 2:
			var target := swarm.densest_point(muzzle.x, muzzle.z, rng)
			if target.y < 0.0:
				slot_cd[s] = 0.3   # nothing in range: look again shortly, not every frame
				continue
			_fire_cannon(muzzle, target, d)
			_aim(s, target)
		else:
			var i := swarm.front_target(muzzle.x, muzzle.z, rng)
			if i < 0:
				slot_cd[s] = 0.25   # nothing in range: look again shortly, not every frame
				continue
			var spd: float = d.speed
			var flight := muzzle.distance_to(swarm.pos_of(i)) / spd
			var target := swarm.lead_pos(i, flight)
			_fire_straight(ty, muzzle, target, d)
			_aim(s, target)
		var cd: float = d.cooldown
		slot_cd[s] = cd * randf_range(0.85, 1.15)
	_step_burns(dt)
	_step_projectiles(dt)


func _animate(s: int, ty: int, dt: float) -> void:
	var pivot: Node3D = slot_pivot[s]
	if pivot == null:
		return
	if ty == 4:
		# Tip the pot out over the edge and back.
		slot_anim[s] = maxf(slot_anim[s] - dt, 0.0)
		pivot.rotation.x = -1.4 * sin(PI * slot_anim[s] / 0.9)
	elif ty == 5:
		slot_anim[s] = maxf(slot_anim[s] - dt, 0.0)
		slot_phase[s] += dt * (11.0 if slot_anim[s] > 0.0 else 2.0)
		pivot.rotation.z = sin(slot_phase[s]) * (1.15 if slot_anim[s] > 0.0 else 0.35)


func _pour(s: int, d: Dictionary) -> void:
	var foot := slot_foot[s]
	var r: float = d.radius
	swarm.damage_radius(foot.x, foot.z, r, d.damage, d.knock)
	var lip := slot_pos[s].lerp(foot, 0.6) + Vector3(0, 0.5, 0)
	fx.burst(lip, Color(1.0, 0.6, 0.12), 12, 2.5)
	fx.burst(foot + Vector3(0, 0.4, 0), Color(1.0, 0.55, 0.1), 40, 7.0)
	fx.burst(foot + Vector3(0, 0.4, 0), Color(0.12, 0.1, 0.08), 16, 5.0)
	slot_anim[s] = 0.9
	shake_request += 0.06
	pours += 1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.42, 0.06, 0.75)
	var disc := CylinderMesh.new()
	disc.top_radius = r
	disc.bottom_radius = r
	disc.height = 0.06
	disc.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = disc
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = foot + Vector3(0, 0.06, 0)
	add_child(mi)
	burn_pos.append(foot)
	burn_t.append(d.burn_time)
	burn_total.append(d.burn_time)
	burn_r.append(r)
	burn_dps.append(d.burn_dps)
	burn_mat.append(mat)
	burn_node.append(mi)


func _step_burns(dt: float) -> void:
	var i := burn_t.size() - 1
	while i >= 0:
		burn_t[i] -= dt
		var p := burn_pos[i]
		swarm.hurt_radius(p.x, p.z, burn_r[i], burn_dps[i] * dt)
		if randf() < 0.3:
			fx.burst(p + Vector3(randf_range(-2, 2), 0.2, randf_range(-2, 2)), Color(1.0, 0.5, 0.08), 1, 2.5)
		var a := clampf(burn_t[i] / burn_total[i], 0.0, 1.0)
		burn_mat[i].albedo_color = Color(1.0, 0.42, 0.06, 0.75 * a)
		if burn_t[i] <= 0.0:
			burn_node[i].queue_free()
			burn_pos.remove_at(i)
			burn_t.remove_at(i)
			burn_total.remove_at(i)
			burn_r.remove_at(i)
			burn_dps.remove_at(i)
			burn_mat.remove_at(i)
			burn_node.remove_at(i)
		i -= 1


## Damage from climbers on the wall. A turret at 0 hp is smashed and its spot is empty.
func hurt(s: int, amount: float) -> void:
	if slot_type[s] == 0:
		return
	slot_hp[s] -= amount
	if slot_hp[s] <= 0.0:
		_destroy(s)


func _destroy(s: int) -> void:
	var d: Dictionary = C.TURRETS[slot_type[s]]
	var p := slot_pos[s] + Vector3(0, 1.2, 0)
	fx.burst(p, d.color, 26, 6.0)
	fx.burst(p, Color(0.55, 0.5, 0.45), 16, 5.0)
	var root: Node3D = slot_root[s]
	if root:
		root.queue_free()
	slot_root[s] = null
	slot_head[s] = null
	slot_pivot[s] = null
	slot_type[s] = 0
	slot_hp[s] = 0.0
	destroyed += 1
	events.append({"name": d.name, "pos": slot_pos[s]})
	shake_request += 0.1


## Called when a wave is held.
func repair_all() -> void:
	for s: int in slot_pos.size():
		if slot_type[s] != 0:
			var d: Dictionary = C.TURRETS[slot_type[s]]
			slot_hp[s] = d.hp


## The player's power: rocks fall from the wall top at `from` onto the ground round `to`.
func drop_rocks(from: Vector3, to: Vector3) -> void:
	var g: float = C.GRAVITY
	for k: int in C.ROCKS_COUNT:
		var a := randf() * TAU
		var r := sqrt(randf()) * C.ROCKS_SPREAD
		var tgt := to + Vector3(cos(a) * r, 0.0, sin(a) * r)
		var start := from + Vector3(randf_range(-1.5, 1.5), randf_range(0.0, 1.2), randf_range(-1.5, 1.5))
		var flight := randf_range(0.45, 0.8)
		var v := (tgt - start) / flight
		v.y += 0.5 * g * flight
		_add(ROCK, start, v, flight + 0.5, C.ROCKS_DAMAGE, 0)


## A bolt that flies from `from` to `to` for show (the wall troops deal the damage at once).
func tracer(from: Vector3, to: Vector3) -> void:
	var spd := 70.0
	_add(TRACER, from, (to - from).normalized() * spd, from.distance_to(to) / spd, 0.0, 0)


func _fire_straight(ty: int, from: Vector3, to: Vector3, d: Dictionary) -> void:
	var spd: float = d.speed
	var dir := (to - from).normalized()
	var life := from.distance_to(to) / spd + (1.2 if ty == 3 else 0.4)
	var pierce: int = d.get("pierce", 1)
	_add(ty, from, dir * spd, life, d.damage, pierce)


func _fire_cannon(from: Vector3, to: Vector3, d: Dictionary) -> void:
	var flight: float = d.flight
	var v := (to - from) / flight
	v.y += 0.5 * C.GRAVITY * flight
	_add(2, from, v, flight + 0.5, d.damage, 0)


func _add(ty: int, p: Vector3, v: Vector3, life: float, dmg: float, pierce: int) -> void:
	if pn >= C.MAX_PROJECTILES:
		return
	px[pn] = p.x; py[pn] = p.y; pz[pn] = p.z
	pvx[pn] = v.x; pvy[pn] = v.y; pvz[pn] = v.z
	plife[pn] = life
	pdmg[pn] = dmg
	ptype[pn] = ty
	ppierce[pn] = pierce
	phit[pn] = {} if ty == 3 else null
	pn += 1
	shots_fired += 1


func _step_projectiles(dt: float) -> void:
	var g: float = C.GRAVITY
	var cannon: Dictionary = C.TURRETS[2]
	var splash: float = cannon.splash
	var knock: float = cannon.knock
	var i := 0
	while i < pn:
		var ty := ptype[i]
		plife[i] -= dt
		if ty == 2 or ty == ROCK:
			pvy[i] -= g * dt
		px[i] += pvx[i] * dt
		py[i] += pvy[i] * dt
		pz[i] += pvz[i] * dt
		var dead := plife[i] <= 0.0
		if ty == TRACER:
			pass
		elif ty == 1:
			if py[i] < 2.2:
				var hit := swarm.first_near(px[i], pz[i], 0.9)
				if hit >= 0:
					swarm.damage(hit, pdmg[i])
					dead = true
			if py[i] < 0.0:
				dead = true
		elif ty == 2:
			if py[i] <= 0.3:
				swarm.damage_radius(px[i], pz[i], splash, pdmg[i], knock)
				fx.burst(Vector3(px[i], 0.4, pz[i]), Color(1.0, 0.6, 0.15), 22, 9.0)
				fx.burst(Vector3(px[i], 0.4, pz[i]), Color(0.35, 0.3, 0.25), 10, 6.0)
				shake_request += 0.12
				dead = true
		elif ty == ROCK:
			if py[i] <= 0.5:
				swarm.damage_radius(px[i], pz[i], C.ROCKS_RADIUS, pdmg[i], C.ROCKS_KNOCK)
				fx.burst(Vector3(px[i], 0.5, pz[i]), Color(0.55, 0.52, 0.48), 12, 6.0)
				fx.burst(Vector3(px[i], 0.5, pz[i]), Color(0.75, 0.68, 0.5), 6, 4.0)
				shake_request += 0.07
				dead = true
		else:
			if py[i] <= 0.9:
				py[i] = 0.9
				pvy[i] = 0.0
			if py[i] < 2.4:
				var near := swarm.query(px[i], pz[i], 1.1)
				var seen: Dictionary = phit[i]
				for e: int in near:
					var u := swarm.uid_of(e)
					if seen.has(u):
						continue
					seen[u] = true
					swarm.damage(e, pdmg[i])
					ppierce[i] -= 1
					if ppierce[i] <= 0:
						dead = true
						break
		if dead:
			var last := pn - 1
			px[i] = px[last]; py[i] = py[last]; pz[i] = pz[last]
			pvx[i] = pvx[last]; pvy[i] = pvy[last]; pvz[i] = pvz[last]
			plife[i] = plife[last]; pdmg[i] = pdmg[last]; ptype[i] = ptype[last]
			ppierce[i] = ppierce[last]; phit[i] = phit[last]
			phit[last] = null
			pn -= 1
		else:
			i += 1


func render() -> void:
	var counts := [0, 0, 0, 0]
	for i: int in pn:
		var ty := ptype[i]
		var pos := Vector3(px[i], py[i], pz[i])
		var xf := Transform3D(Basis(), pos)
		if ty == 1 or ty == 3 or ty == TRACER:
			xf = Transform3D(Basis.looking_at(Vector3(pvx[i], pvy[i], pvz[i])), pos)
		var k := 3 if ty == ROCK else (0 if ty == TRACER else ty - 1)
		pmm[k].set_instance_transform(counts[k], xf)
		counts[k] += 1
	for k: int in 4:
		pmm[k].visible_instance_count = counts[k]


func built_count() -> int:
	var c := 0
	for ty: int in slot_type:
		if ty != 0:
			c += 1
	return c


## Pads: green = free while building, yellow = under the mouse, red = a damaged turret.
func set_highlight(hover: int, building: bool) -> void:
	for s: int in slot_pos.size():
		var c := PAD_COLOR
		var ty := slot_type[s]
		if ty != 0:
			var d: Dictionary = C.TURRETS[ty]
			var frac := clampf(slot_hp[s] / float(d.hp), 0.0, 1.0)
			if frac < 1.0:
				c = Color(0.95, 0.1, 0.05).lerp(PAD_COLOR, frac)
		elif building:
			c = Color(0.55, 0.66, 0.42)
		if s == hover:
			c = Color(0.98, 0.86, 0.3)
		pad_mat[s].albedo_color = c


func _aim(s: int, target: Vector3) -> void:
	var head: Node3D = slot_head[s]
	if head == null:
		return
	var flat := Vector3(target.x, head.global_position.y, target.z)
	if flat.distance_to(head.global_position) > 0.5:
		head.look_at(flat, Vector3.UP)


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color, hot := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := _mat(col)
	if hot:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi


func _mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.8
	return m


func _boxm(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	return c


func _sphere(r: float) -> SphereMesh:
	var sp := SphereMesh.new()
	sp.radius = r
	sp.height = r * 2.0
	return sp
