# PROTOTYPE - NOT FOR PRODUCTION
# Question: Does holding a castle wall against a 1,000+ swarm with a mix of turrets and troops feel tense and powerful?
# Date: 2026-12-01
extends Node3D
## The soldiers on the wall walk and their fight with the climbers.
## A place on the wall top is (s, lat): s along the wall, lat across it (see map.gd).
## Spearmen hold a post: they fight climbers near them, and the outer rank stabs
## down at the top of the pile. Swordsmen run along the wall to climbers and come
## back. Crossbowmen stay put and shoot climbers on the wall, else the pile below.
##
## Each frame: refresh() lists the soldiers per wall bin (the swarm's raiders read
## that to pick a target), swarm.move() moves the raiders and logs the damage they
## deal, then step() applies that damage and lets the soldiers act.

const C := preload("res://config.gd")
const Swarm := preload("res://swarm.gd")
const Fx := preload("res://fx.gd")
const Map := preload("res://map.gd")
const Defenses := preload("res://defenses.gd")

const SPEAR := 6
const SWORD := 7
const CROSSBOW := 8

var swarm: Swarm
var fx: Fx
var map: Map
var defenses: Defenses

var thead := PackedInt32Array()       # per bin: first soldier standing there, or -1
var tnext := PackedInt32Array()       # per soldier: next soldier in the same bin, or -1
var occ_turret := PackedInt32Array()  # per bin: the spot of a built turret there, or -1

var n := 0
var tkind := PackedInt32Array()
var ts := PackedFloat32Array()     # position along the wall
var tlat := PackedFloat32Array()   # position across it
var hs := PackedFloat32Array()     # post (where the squad was placed)
var hlat := PackedFloat32Array()
var thp := PackedFloat32Array()
var tcd := PackedFloat32Array()
var tflash := PackedFloat32Array()
var tjab := PackedFloat32Array()   # weapon thrust animation left
var tfx := PackedFloat32Array()    # facing (world x, z)
var tfz := PackedFloat32Array()
var tdown := PackedInt32Array()    # 1 = aiming down over the edge at the pile

var lost := 0
var stabs := 0          # bench counters
var blows := 0
var bolts := 0

var mm_body: MultiMesh
var mm_weapon: MultiMesh
var _nd := 0.0          # distance to the raider _nearest_raider() found


func _ready() -> void:
	var nb := map.nbins
	thead.resize(nb)
	thead.fill(-1)
	occ_turret.resize(nb)
	occ_turret.fill(-1)
	var m: int = C.MAX_WALL_TROOPS
	tnext.resize(m)
	tkind.resize(m); ts.resize(m); tlat.resize(m); hs.resize(m); hlat.resize(m)
	thp.resize(m); tcd.resize(m); tflash.resize(m); tjab.resize(m); tfx.resize(m); tfz.resize(m)
	tdown.resize(m)
	var body := BoxMesh.new()
	body.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.7
	body.material = mat
	mm_body = _make_mm(body, m, true)
	var weapon := BoxMesh.new()
	weapon.size = Vector3.ONE
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.86, 0.84, 0.78)
	weapon.material = wmat
	mm_weapon = _make_mm(weapon, m, false)


## Places a squad of `kind` round wall-walk position s0. Returns how many were placed.
func deploy(kind: int, s0: float) -> int:
	var d: Dictionary = C.WALL_TROOPS[kind]
	var placed := 0
	for v: Vector2 in d.formation:
		if n >= C.MAX_WALL_TROOPS:
			break
		var s := fposmod(s0 + v.x, map.plen)
		tkind[n] = kind
		ts[n] = s
		tlat[n] = v.y
		hs[n] = s
		hlat[n] = v.y
		thp[n] = d.hp
		tcd[n] = randf() * 0.5
		tflash[n] = 0.0
		tjab[n] = 0.0
		var out := map.outward_at(s)
		tfx[n] = out.x
		tfz[n] = out.y
		tdown[n] = 0
		n += 1
		placed += 1
	return placed


## Lists the soldiers per bin and marks the bins with a built turret. Call before swarm.move().
func refresh() -> void:
	thead.fill(-1)
	for j: int in n:
		var b := map.bin_of(ts[j])
		tnext[j] = thead[b]
		thead[b] = j
	occ_turret.fill(-1)
	for s: int in defenses.slot_type.size():
		if defenses.slot_type[s] != 0:
			occ_turret[map.slot_bins[s]] = s


## Applies the raiders' damage, then the soldiers act. Call after swarm.move()
## and before anything removes dead enemies (it walks the swarm's raider lists).
func step(dt: float) -> void:
	var td := swarm.troop_dmg
	for j: int in n:
		if td[j] > 0.0:
			thp[j] -= td[j]
			if randf() < 0.25:
				tflash[j] = 0.06
	var sd := swarm.slot_dmg
	for s: int in sd.size():
		if sd[s] > 0.0:
			defenses.hurt(s, sd[s])

	var any_raiders := swarm.raiders > 0
	var half_l := map.plen * 0.5
	var walk: float = C.WALK_HALF
	var foot_lat: float = -(C.WALL_THICKNESS * 0.5 + 0.45)
	for j: int in n:
		if tflash[j] > 0.0:
			tflash[j] -= dt
		tjab[j] = maxf(tjab[j] - dt, 0.0)
		tcd[j] -= dt
		var kind := tkind[j]
		var d: Dictionary = C.WALL_TROOPS[kind]
		var dmg: float = d.damage
		var cd: float = d.cooldown
		tdown[j] = 0
		if kind == CROSSBOW:
			if tcd[j] > 0.0:
				continue
			var rng: float = d.range
			var cr := _nearest_raider(ts[j], tlat[j], rng) if any_raiders else -1
			var from := _pos(j) + Vector3(0, 0.9, 0)
			if cr >= 0:
				var rp := swarm.pos_of(cr)
				swarm.damage(cr, dmg)
				defenses.tracer(from, rp)
				_face(j, rp)
				tcd[j] = cd
				tjab[j] = 0.12
				bolts += 1
				continue
			var cfoot := map.walk_point(ts[j], foot_lat)
			var ce := swarm.pile_top(cfoot.x, cfoot.y, d.pile_range, d.pile_min_y)
			if ce >= 0:
				var ep := swarm.pos_of(ce)
				swarm.damage(ce, dmg)
				defenses.tracer(from, ep)
				_face(j, ep)
				tdown[j] = 1
				tcd[j] = cd
				tjab[j] = 0.12
				bolts += 1
			else:
				tcd[j] = 0.25
			continue

		var reach: float = d.reach
		var seek: float = d.seek
		var r := _nearest_raider(ts[j], tlat[j], seek) if any_raiders else -1
		if r >= 0 and _nd <= reach:
			_face(j, swarm.pos_of(r))
			if tcd[j] <= 0.0:
				swarm.damage(r, dmg)
				tcd[j] = cd
				tjab[j] = 0.15
				blows += 1
			continue
		# Go to a climber near my post, else back to the post.
		var gs := hs[j]
		var gl := hlat[j]
		var stop := 0.0
		if r >= 0:
			var leash: float = d.leash
			if absf(wrapf(swarm.es[r] - hs[j], -half_l, half_l)) <= leash:
				gs = swarm.es[r]
				gl = swarm.elat[r]
				stop = reach * 0.8
		var dsv := wrapf(gs - ts[j], -half_l, half_l)
		var dlv := gl - tlat[j]
		var dd := sqrt(dsv * dsv + dlv * dlv)
		if dd > stop + 0.1:
			var spd: float = d.speed
			var st := minf(spd * dt, dd - stop)
			ts[j] = fposmod(ts[j] + dsv / dd * st, map.plen)
			tlat[j] = clampf(tlat[j] + dlv / dd * st, -walk, walk)
			var along := map.along_at(ts[j]) * (dsv / dd)
			var across := map.outward_at(ts[j]) * (-dlv / dd)
			var fdir := along + across
			if fdir.length() > 0.01:
				fdir = fdir.normalized()
				tfx[j] = fdir.x
				tfz[j] = fdir.y
			continue
		# At the post. The spearmen's outer rank stabs down at the pile below.
		var out := map.outward_at(ts[j])
		tfx[j] = out.x
		tfz[j] = out.y
		if kind == SPEAR and hlat[j] <= float(d.stab_lat):
			tdown[j] = 1
			if tcd[j] <= 0.0:
				var foot := map.walk_point(ts[j], foot_lat)
				var e := swarm.pile_top(foot.x, foot.y, d.stab_radius, d.stab_min_y)
				if e >= 0:
					swarm.damage(e, dmg)
					tcd[j] = cd
					tjab[j] = 0.15
					stabs += 1
				else:
					tcd[j] = 0.2


## The nearest living raider within radius of (s, lat), or -1. Sets _nd.
func _nearest_raider(s: float, lat: float, radius: float) -> int:
	var nb := map.nbins
	var half_l := map.plen * 0.5
	var rh := swarm.rhead
	var rn := swarm.rnext
	var res := swarm.es
	var rel := swarm.elat
	var hp := swarm.ehp
	var b := map.bin_of(s)
	var k := int(ceil(radius / map.bin_len))
	var best := -1
	var best_d2 := radius * radius
	for o: int in range(-k, k + 1):
		var i := rh[(b + o + nb * 4) % nb]
		while i >= 0:
			if hp[i] > 0.0:
				var dsv := wrapf(res[i] - s, -half_l, half_l)
				var dlv := rel[i] - lat
				var d2 := dsv * dsv + dlv * dlv
				if d2 < best_d2:
					best_d2 = d2
					best = i
			i = rn[i]
	_nd = sqrt(best_d2)
	return best


func _pos(j: int) -> Vector3:
	var p := map.walk_point(ts[j], tlat[j])
	return Vector3(p.x, C.WALL_HEIGHT, p.y)


func _face(j: int, target: Vector3) -> void:
	var p := map.walk_point(ts[j], tlat[j])
	var v := Vector2(target.x - p.x, target.z - p.y)
	if v.length() > 0.01:
		v = v.normalized()
		tfx[j] = v.x
		tfz[j] = v.y


func remove_dead() -> void:
	var i := 0
	while i < n:
		if thp[i] <= 0.0:
			var d: Dictionary = C.WALL_TROOPS[tkind[i]]
			fx.burst(_pos(i) + Vector3(0, 0.7, 0), d.color, 8, 4.0)
			lost += 1
			var last := n - 1
			tkind[i] = tkind[last]; ts[i] = ts[last]; tlat[i] = tlat[last]
			hs[i] = hs[last]; hlat[i] = hlat[last]; thp[i] = thp[last]; tcd[i] = tcd[last]
			tflash[i] = tflash[last]; tjab[i] = tjab[last]; tfx[i] = tfx[last]; tfz[i] = tfz[last]
			tdown[i] = tdown[last]
			n -= 1
		else:
			i += 1


## Called when a wave is held: everyone is healed and goes back to their post.
func heal_all() -> void:
	for j: int in n:
		var d: Dictionary = C.WALL_TROOPS[tkind[j]]
		thp[j] = d.hp
		ts[j] = hs[j]
		tlat[j] = hlat[j]


func count_of(kind: int) -> int:
	var c := 0
	for j: int in n:
		if tkind[j] == kind:
			c += 1
	return c


func render(_t: float) -> void:
	for j: int in n:
		var d: Dictionary = C.WALL_TROOPS[tkind[j]]
		var size: Vector3 = d.size
		var p := map.walk_point(ts[j], tlat[j])
		var pos := Vector3(p.x, C.WALL_HEIGHT + size.y * 0.5, p.y)
		mm_body.set_instance_transform(j, Transform3D(Basis.from_scale(size), pos))
		var col: Color = d.color
		mm_body.set_instance_color(j, Color.WHITE if tflash[j] > 0.0 else col)
		# Weapon: a stick along the facing, tilted down over the edge when aiming at the pile.
		var dir := Vector3(tfx[j], -0.7 if tdown[j] == 1 else -0.1, tfz[j]).normalized()
		var length: float = d.weapon
		var thick := 0.12 if tkind[j] == CROSSBOW else 0.07
		var xax := dir.cross(Vector3.UP).normalized()
		var zax := xax.cross(dir)
		var thrust := length * 0.4 + (0.6 if tjab[j] > 0.0 else 0.0)
		var at := pos + Vector3(0, 0.15, 0) + dir * thrust
		mm_weapon.set_instance_transform(j, Transform3D(Basis(xax * thick, dir * length, zax * thick), at))
	mm_body.visible_instance_count = n
	mm_weapon.visible_instance_count = n


func _make_mm(mesh: Mesh, count: int, colors: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.custom_aabb = AABB(Vector3(-135, -5, -135), Vector3(270, 40, 270))
	add_child(mmi)
	return mm
