# PROTOTYPE - NOT FOR PRODUCTION
# Question: Does holding a castle wall against a 1,000+ swarm with a mix of turrets and troops feel tense and powerful?
# Date: 2026-12-01
extends Node3D
## The enemy swarm, ECS-style: one row per enemy across packed arrays (no node per
## enemy), a counting-sort spatial grid rebuilt every frame, and one MultiMesh per
## enemy kind. Enemies walk the map's flow field to the fort wall, pile up against
## it, and climb up when the pile gets high enough. A climber that reaches the top
## becomes a raider on the wall walk (position s along the wall, lat across it):
## it goes for the nearest soldier or turret and fights it, or jumps into the fort
## if there is nothing to fight.
## Every hot loop over enemies
## lives in this file, so other scripts call methods here instead of touching the
## arrays (a write through another object's packed-array property can copy it).

const C := preload("res://config.gd")
const Fx := preload("res://fx.gd")
const Map := preload("res://map.gd")

const STRIDE := 16          # floats per MultiMesh instance: 12 transform + 4 color
const KINDS := 3            # swarmer, brute, giant

var fx: Fx
var map: Map
var count := 0
var kills := 0
var spilled := 0            # raiders that jumped into the fort (wall damage, no gold)
var climbed := 0            # enemies that reached the top of the wall
var raiders := 0            # enemies on the wall walk right now
var raiders_by_side := PackedInt32Array([0, 0, 0, 0])
var next_uid := 1
var engage_dps := 0.0       # set by engage(): damage per second the troop takes
var lanes := PackedFloat32Array([0.0])   # spawn angles (degrees) for this wave's packs
var side_angles := PackedFloat32Array([-90.0])
var climbing_by_side := PackedInt32Array([0, 0, 0, 0])   # N E S W: enemies 3+ layers up a pile
var attacking_by_side := PackedInt32Array([0, 0, 0, 0])

# Components (struct of arrays). Row i is one enemy.
var ex := PackedFloat32Array()
var ez := PackedFloat32Array()
var ey := PackedFloat32Array()       # height up a pile (0 on the ground)
var evx := PackedFloat32Array()
var evz := PackedFloat32Array()
var ehp := PackedFloat32Array()
var espeed := PackedFloat32Array()
var ephase := PackedFloat32Array()
var eflash := PackedFloat32Array()
var edist := PackedFloat32Array()    # flow distance to the wall at the enemy's cell
var ekind := PackedInt32Array()
var eblocked := PackedInt32Array()   # index of the troop holding this enemy, or -1
var eattack := PackedInt32Array()    # 1 at the wall, 2 jumped into the fort (remove, no gold), 3 fighting on the wall
var euid := PackedInt32Array()
var ewall := PackedInt32Array()      # 1 = a raider on the wall walk
var es := PackedFloat32Array()       # raiders: position along the wall walk (metres)
var elat := PackedFloat32Array()     # raiders: position across it (negative = outer edge)

# What the raiders did this frame; wall.gd reads these.
var rhead := PackedInt32Array()      # per wall bin: first raider standing there, or -1
var rnext := PackedInt32Array()      # per enemy: next raider in the same bin, or -1
var troop_dmg := PackedFloat32Array()  # per soldier on the wall: damage taken this frame
var slot_dmg := PackedFloat32Array()   # per build spot: damage its turret took this frame

# Per-kind values copied out of config once.
var k_hp := PackedFloat32Array()
var k_speed := PackedFloat32Array()
var k_wall_dps := PackedFloat32Array()
var k_troop_dps := PackedFloat32Array()
var k_spill := PackedFloat32Array()
var k_knock := PackedInt32Array()
var k_gold := PackedInt32Array()
var k_half_h := PackedFloat32Array()
var k_max := PackedInt32Array()
var k_color := PackedColorArray()

# Spatial grid (counting sort): enemies of cell c are sorted[cell_start[c] .. + cell_count[c]].
var nx := 0
var nz := 0
var cell_count := PackedInt32Array()
var cell_start := PackedInt32Array()
var cell_fill := PackedInt32Array()
var cell_of := PackedInt32Array()
var sorted := PackedInt32Array()
var pile_count := PackedInt32Array()  # per flow cell: enemies already placed in this wall pile

# Rendering: one MultiMesh and one buffer per kind (members, so writes never copy).
var mm0: MultiMesh
var mm1: MultiMesh
var mm2: MultiMesh
var buf0 := PackedFloat32Array()
var buf1 := PackedFloat32Array()
var buf2 := PackedFloat32Array()


func _ready() -> void:
	var n: int = C.MAX_ENEMIES
	ex.resize(n); ez.resize(n); ey.resize(n); evx.resize(n); evz.resize(n); ehp.resize(n)
	espeed.resize(n); ephase.resize(n); eflash.resize(n); edist.resize(n); ekind.resize(n)
	eblocked.resize(n); eattack.resize(n); euid.resize(n); cell_of.resize(n); sorted.resize(n)
	ewall.resize(n); es.resize(n); elat.resize(n); rnext.resize(n)
	eblocked.fill(-1)
	rhead.resize(map.nbins)
	rhead.fill(-1)
	troop_dmg.resize(C.MAX_WALL_TROOPS)
	troop_dmg.fill(0.0)
	slot_dmg.resize(map.slots.size())
	slot_dmg.fill(0.0)
	var ki := 0
	for d: Dictionary in C.ENEMIES:
		k_hp.append(d.hp)
		k_speed.append(d.speed)
		k_wall_dps.append(d.wall_dps)
		k_troop_dps.append(d.troop_dps)
		k_spill.append(d.spill)
		k_knock.append(1 if d.knockable else 0)
		k_gold.append(d.gold)
		var size: Vector3 = d.size
		k_half_h.append(size.y * 0.5)
		k_color.append(d.color)
		k_max.append(C.MAX_PER_KIND[ki])
		ki += 1
	nx = int(ceil((C.FIELD_MAX - C.FIELD_MIN) / C.CELL))
	nz = nx
	cell_count.resize(nx * nz)
	cell_start.resize(nx * nz)
	cell_fill.resize(nx * nz)
	cell_count.fill(0)
	pile_count.resize(map.n * map.n)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	mm0 = _make_mm(_box(C.ENEMIES[0].size, mat), k_max[0])
	mm1 = _make_mm(_box(C.ENEMIES[1].size, mat), k_max[1])
	mm2 = _make_mm(_box(C.ENEMIES[2].size, mat), k_max[2])
	buf0 = _identity_buffer(k_max[0])
	buf1 = _identity_buffer(k_max[1])
	buf2 = _identity_buffer(k_max[2])


## Sets which compass sides (angles in degrees) this wave comes from and picks pack lanes.
func set_sides(angles: PackedFloat32Array) -> void:
	side_angles = angles
	lanes = PackedFloat32Array()
	for a: float in angles:
		for l: int in C.LANES_PER_SIDE:
			lanes.append(a + randf_range(-C.SIDE_SPREAD_DEG, C.SIDE_SPREAD_DEG))


func spawn(k: int) -> void:
	if count >= C.MAX_ENEMIES:
		return
	var px := 0.0
	var pz := 0.0
	for attempt: int in 6:
		var ang: float
		if randf() < C.LANE_STRAY or k == 2:
			ang = side_angles[randi() % side_angles.size()] + randf_range(-C.SIDE_SPREAD_DEG, C.SIDE_SPREAD_DEG)
		else:
			ang = lanes[randi() % lanes.size()] + randf_range(-C.LANE_SPREAD_DEG, C.LANE_SPREAD_DEG)
		var r := randf_range(C.SPAWN_R_MIN, C.SPAWN_R_MAX)
		px = cos(deg_to_rad(ang)) * r
		pz = sin(deg_to_rad(ang)) * r
		if map.is_open(px, pz):
			break
	var i := count
	ex[i] = px
	ez[i] = pz
	ey[i] = 0.0
	evx[i] = 0.0
	evz[i] = 0.0
	ehp[i] = k_hp[k]
	espeed[i] = k_speed[k] * randf_range(1.0 - C.SPEED_JITTER, 1.0 + C.SPEED_JITTER)
	ephase[i] = randf() * TAU
	eflash[i] = 0.0
	edist[i] = 999.0
	ekind[i] = k
	eblocked[i] = -1
	eattack[i] = 0
	euid[i] = next_uid
	ewall[i] = 0
	es[i] = 0.0
	elat[i] = 0.0
	next_uid += 1
	count += 1


## Moves every free enemy along the flow field, builds the wall piles, lets the
## top of a pile climb onto the wall, and moves the raiders already up there.
## The soldiers on the wall come in as read-only arrays from wall.gd: per bin the
## first soldier (thead), per soldier the next in its bin (tnext), and positions
## (tsv, tlv). occ_turret: per bin, the spot of a built turret there (-1 none).
## Returns wall damage dealt this frame.
func move(dt: float, thead: PackedInt32Array, tnext: PackedInt32Array, tsv: PackedFloat32Array,
		tlv: PackedFloat32Array, occ_turret: PackedInt32Array) -> float:
	var wall_damage := 0.0
	# The wall walk (read-only views of the map's arrays).
	var nb := map.nbins
	var bl := map.bin_len
	var plen := map.plen
	var half_l := plen * 0.5
	var fsv := map.fs
	var sss := map.slot_s
	var sll := map.slot_lat
	var walk: float = C.WALK_HALF
	var land_lat: float = C.RAIDER_LAND_LAT
	var reach2: float = C.RAIDER_REACH * C.RAIDER_REACH
	var treach2: float = C.RAIDER_TURRET_REACH * C.RAIDER_TURRET_REACH
	var seek_bins := int(C.RAIDER_SEEK / bl)
	var raider_speed: float = C.RAIDER_SPEED
	var linger: float = C.RAIDER_LINGER
	var adj := PackedInt32Array([0, -1, 1])
	rhead.fill(-1)
	troop_dmg.fill(0.0)
	slot_dmg.fill(0.0)
	raiders = 0
	raiders_by_side.fill(0)
	var inv: float = 1.0 / C.CELL
	var cap: int = C.CELL_CAP
	var g0: float = C.FIELD_MIN
	var ahead_dist: float = C.CELL
	var spread_start: int = C.SPREAD_START
	var spread_speed: float = C.SPREAD_SPEED
	var spots: int = C.PILE_SPOTS
	var layer_h: float = C.PILE_LAYER_HEIGHT
	var climb_layers: int = C.CLIMB_LAYERS
	var climb_speed: float = C.CLIMB_SPEED
	var fall: float = C.FALL_SPEED * dt
	var wall_h: float = C.WALL_HEIGHT
	# Read-only views of the flow field (reading through a local never copies).
	var fn := map.n
	var fo := map.origin
	var finv := 1.0 / map.cell
	var fb := map.fblocked
	var fd := map.fdist
	var fdx := map.fdx
	var fdz := map.fdz
	var fcx := map.fcx
	var fcz := map.fcz
	var ftx := map.ftx
	var ftz := map.ftz
	pile_count.fill(0)
	climbing_by_side.fill(0)
	attacking_by_side.fill(0)
	for i: int in count:
		if eflash[i] > 0.0:
			eflash[i] -= dt
		eattack[i] = 0
		if ewall[i] == 1:
			# Raider on the wall walk: fight a soldier or turret next to it, else
			# go for the nearest one, else jump into the fort after a moment.
			var rs := es[i]
			var rl := elat[i]
			var rb := clampi(int(rs / bl), 0, nb - 1)
			var rk := ekind[i]
			var dps := k_troop_dps[rk]
			# Nearest soldier within two bins.
			var bt := -1
			var bd2 := INF
			for o: int in range(-2, 3):
				var j := thead[(rb + o + nb) % nb]
				while j >= 0:
					var dsv := wrapf(tsv[j] - rs, -half_l, half_l)
					var dlv := tlv[j] - rl
					var d2 := dsv * dsv + dlv * dlv
					if d2 < bd2:
						bd2 = d2
						bt = j
					j = tnext[j]
			var fighting := false
			if bt >= 0 and bd2 <= reach2:
				troop_dmg[bt] += dps * dt
				fighting = true
			elif bt < 0:
				for o: int in adj:
					var sl := occ_turret[(rb + o + nb) % nb]
					if sl < 0:
						continue
					var dsv := wrapf(sss[sl] - rs, -half_l, half_l)
					var dlv := sll[sl] - rl
					if dsv * dsv + dlv * dlv <= treach2:
						slot_dmg[sl] += dps * dt
						fighting = true
						break
			if fighting:
				eattack[i] = 3
				edist[i] = 0.0
			else:
				# Pick a goal: the soldier seen above, else the nearest soldier or
				# turret along the wall within reach of its seek.
				var gs := 0.0
				var gl := 0.0
				var stop := 0.9
				var has_goal := false
				if bt >= 0:
					gs = tsv[bt]
					gl = tlv[bt]
					has_goal = true
				else:
					for o: int in range(0, seek_bins + 1):
						for sgn: int in adj:
							if sgn == 0:
								continue
							var bb := (rb + o * sgn + nb) % nb
							var j := thead[bb]
							if j >= 0:
								gs = tsv[j]
								gl = tlv[j]
								has_goal = true
								break
							var sl := occ_turret[bb]
							if sl >= 0:
								gs = sss[sl]
								gl = sll[sl]
								stop = 1.4
								has_goal = true
								break
						if has_goal:
							break
				if has_goal:
					edist[i] = 0.0
					gl = clampf(gl + sin(ephase[i] * 2.0) * 0.8, -walk, walk)
				else:
					edist[i] += dt
					if edist[i] > linger:
						wall_damage += k_spill[rk]
						ehp[i] = -1.0
						eattack[i] = 2
						continue
					gs = rs + (5.0 if sin(ephase[i]) > 0.0 else -5.0)
					gl = rl
					stop = 0.0
				var dsv := wrapf(gs - rs, -half_l, half_l)
				var dlv := gl - rl
				var dd := sqrt(dsv * dsv + dlv * dlv)
				if dd > stop + 0.05:
					var st := minf(espeed[i] * raider_speed * dt, dd - stop)
					rs = fposmod(rs + dsv / dd * st, plen)
					rl = clampf(rl + dlv / dd * st, -walk, walk)
					es[i] = rs
					elat[i] = rl
					rb = clampi(int(rs / bl), 0, nb - 1)
			rnext[i] = rhead[rb]
			rhead[rb] = i
			var wp := map.walk_point(rs, rl)
			ex[i] = wp.x
			ez[i] = wp.y
			ey[i] = wall_h
			raiders += 1
			raiders_by_side[(0 if wp.y < 0.0 else 2) if absf(wp.y) >= absf(wp.x) else (1 if wp.x > 0.0 else 3)] += 1
			continue
		if eblocked[i] >= 0:
			evx[i] = 0.0
			evz[i] = 0.0
			ey[i] = maxf(ey[i] - fall, 0.0)
			continue
		var x := ex[i]
		var z := ez[i]
		var k := ekind[i]
		var fc := clampi(int((x - fo) * finv), 0, fn - 1) + clampi(int((z - fo) * finv), 0, fn - 1) * fn
		var d := fd[fc]
		edist[i] = d
		var s := espeed[i]
		var vx := 0.0
		var vz := 0.0
		var side := 0.0
		if d == 0.0:
			var cxp := fcx[fc]
			var czp := fcz[fc]
			var dxc := cxp - x
			var dzc := czp - z
			var dc := sqrt(dxc * dxc + dzc * dzc)
			if dc < 1.3:
				# At the wall: take a place in this cell's pile.
				var tx := cxp
				var tz := czp
				var target_y := 0.0
				var layer := 0
				if k != 2:
					var rank := pile_count[fc]
					pile_count[fc] = rank + 1
					layer = rank / spots
					var spot := float(rank % spots) - (spots - 1) * 0.5
					var nrx := ftz[fc]
					var nrz := -ftx[fc]
					var out_off := float(3 - mini(layer, 3)) * 0.25
					tx = cxp + ftx[fc] * spot * 0.75 + nrx * out_off
					tz = czp + ftz[fc] * spot * 0.75 + nrz * out_off
					target_y = layer * layer_h
					if layer >= climb_layers:
						# Top of the pile: climb straight up the face and over the top.
						target_y = wall_h + 0.2
						tx = cxp
						tz = czp
				ey[i] = move_toward(ey[i], target_y, climb_speed * dt) if ey[i] < target_y else maxf(ey[i] - fall, target_y)
				var mvx := tx - x
				var mvz := tz - z
				var ml := sqrt(mvx * mvx + mvz * mvz)
				if ml > 0.01:
					var st := minf(ml, 3.0 * dt)
					x += mvx / ml * st
					z += mvz / ml * st
				ex[i] = x
				ez[i] = z
				evx[i] = 0.0
				evz[i] = 0.0
				eattack[i] = 1
				wall_damage += k_wall_dps[k] * dt
				var sd := (0 if z < 0.0 else 2) if absf(z) >= absf(x) else (1 if x > 0.0 else 3)
				attacking_by_side[sd] += 1
				if layer >= 3:
					climbing_by_side[sd] += 1
				if layer >= climb_layers and ey[i] >= wall_h:
					# Over the top: it is on the wall walk now.
					ewall[i] = 1
					es[i] = fsv[fc]
					elat[i] = land_lat
					edist[i] = 0.0
					ey[i] = wall_h
					eattack[i] = 0
					climbed += 1
				continue
			vx = dxc / dc
			vz = dzc / dc
		elif d < 0.0:
			# Pushed somewhere unreachable: drift toward the fort.
			var l := sqrt(x * x + z * z) + 0.001
			vx = -x / l
			vz = -z / l
		else:
			vx = fdx[fc]
			vz = fdz[fc]
			# Crowding: if the cell ahead is full, slow down and shuffle sideways.
			# Next to the wall the crowd keeps creeping in, which is what builds the piles.
			var axp := x + vx * ahead_dist
			var azp := z + vz * ahead_dist
			var cx := clampi(int((axp - g0) * inv), 0, nx - 1)
			var cz := clampi(int((azp - g0) * inv), 0, nz - 1)
			var ahead := cell_count[cz * nx + cx]
			if ahead >= cap:
				var near_wall := fd[clampi(int((axp - fo) * finv), 0, fn - 1) + clampi(int((azp - fo) * finv), 0, fn - 1) * fn] == 0.0
				s *= 0.0 if ahead >= cap * 2 and not near_wall else 0.15
				side = randf_range(-3.0, 3.0)
			# Spread: in a crowded cell, drift toward the emptier side so a column
			# fans out into a front instead of walking single file.
			var own := cell_count[clampi(int((z - g0) * inv), 0, nz - 1) * nx + clampi(int((x - g0) * inv), 0, nx - 1)]
			if own >= spread_start:
				var lx := clampi(int((x - vz * ahead_dist - g0) * inv), 0, nx - 1)
				var lz := clampi(int((z + vx * ahead_dist - g0) * inv), 0, nz - 1)
				var rx := clampi(int((x + vz * ahead_dist - g0) * inv), 0, nx - 1)
				var rz := clampi(int((z - vx * ahead_dist - g0) * inv), 0, nz - 1)
				var left := cell_count[lz * nx + lx]
				var right := cell_count[rz * nx + rx]
				# side > 0 moves along (-vz, vx), the "left" probe direction.
				side += clampf(float(right - left), -3.0, 3.0) * spread_speed + randf_range(-0.6, 0.6) * spread_speed
		if ey[i] > 0.0:
			ey[i] = maxf(ey[i] - fall, 0.0)
		var nxp := x + (vx * s - vz * side) * dt
		var nzp := z + (vz * s + vx * side) * dt
		var nfc := clampi(int((nxp - fo) * finv), 0, fn - 1) + clampi(int((nzp - fo) * finv), 0, fn - 1) * fn
		if fb[nfc] == 0:
			x = nxp
			z = nzp
		elif side != 0.0:
			# Sideways step ran into rock or wall: keep only the forward part.
			nxp = x + vx * s * dt
			nzp = z + vz * s * dt
			nfc = clampi(int((nxp - fo) * finv), 0, fn - 1) + clampi(int((nzp - fo) * finv), 0, fn - 1) * fn
			if fb[nfc] == 0:
				x = nxp
				z = nzp
		ex[i] = x
		ez[i] = z
		evx[i] = vx * s
		evz[i] = vz * s
	return wall_damage


## Raiders on the wall walk are left out of the grid: ground weapons and field
## troops never see them, only the wall guards do.
func build_grid() -> void:
	cell_count.fill(0)
	var inv: float = 1.0 / C.CELL
	var g0: float = C.FIELD_MIN
	for i: int in count:
		if ewall[i] == 1:
			cell_of[i] = -1
			continue
		var c := clampi(int((ex[i] - g0) * inv), 0, nx - 1) + clampi(int((ez[i] - g0) * inv), 0, nz - 1) * nx
		cell_of[i] = c
		cell_count[c] += 1
	var run := 0
	for c: int in nx * nz:
		cell_start[c] = run
		cell_fill[c] = run
		run += cell_count[c]
	for i: int in count:
		var c := cell_of[i]
		if c < 0:
			continue
		sorted[cell_fill[c]] = i
		cell_fill[c] += 1


## Indices of living enemies within r of (px, pz). Uses the grid from build_grid().
func query(px: float, pz: float, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var inv: float = 1.0 / C.CELL
	var g0: float = C.FIELD_MIN
	var x0 := clampi(int((px - r - g0) * inv), 0, nx - 1)
	var x1 := clampi(int((px + r - g0) * inv), 0, nx - 1)
	var z0 := clampi(int((pz - r - g0) * inv), 0, nz - 1)
	var z1 := clampi(int((pz + r - g0) * inv), 0, nz - 1)
	var r2 := r * r
	for cz: int in range(z0, z1 + 1):
		for cx: int in range(x0, x1 + 1):
			var c := cz * nx + cx
			var s := cell_start[c]
			for k: int in range(s, s + cell_count[c]):
				var i := sorted[k]
				if i >= count or ehp[i] <= 0.0:
					continue
				var dx := ex[i] - px
				var dz := ez[i] - pz
				if dx * dx + dz * dz <= r2:
					out.append(i)
	return out


func first_near(px: float, pz: float, r: float) -> int:
	var near := query(px, pz, r)
	return near[0] if near.size() > 0 else -1


func nearest(px: float, pz: float, r: float) -> int:
	var near := query(px, pz, r)
	var best := -1
	var best_d := INF
	for i: int in near:
		var dx := ex[i] - px
		var dz := ez[i] - pz
		var d := dx * dx + dz * dz
		if d < best_d:
			best_d = d
			best = i
	return best


## The enemy a single-target turret should shoot: one in range close to the wall
## along its path. Checks a spread-out sample of the swarm (cheap with thousands
## of enemies and dozens of turrets) and falls back to the grid when the sample
## finds nobody in range.
func front_target(px: float, pz: float, rng: float) -> int:
	if count == 0:
		return -1
	var r2 := rng * rng
	var best := -1
	var best_s := INF
	var samples := mini(count, 300)
	var stride := maxi(1, count / samples)
	var i := randi() % count
	for k: int in samples:
		i += stride
		if i >= count:
			i -= count
		if ehp[i] <= 0.0 or ewall[i] == 1:
			continue
		var dx := ex[i] - px
		var dz := ez[i] - pz
		if dx * dx + dz * dz > r2:
			continue
		var s := edist[i] + randf() * 6.0 - ey[i] * 4.0
		if s < best_s:
			best_s = s
			best = i
	if best >= 0 or samples == count:
		return best
	for j: int in query(px, pz, rng):
		var s := edist[j] + randf() * 6.0 - ey[j] * 4.0
		if s < best_s:
			best_s = s
			best = j
	return best


## Centre of the most crowded grid cell in range (y = -1 when nothing is in range).
func densest_point(px: float, pz: float, rng: float) -> Vector3:
	var r2 := rng * rng
	var inv: float = 1.0 / C.CELL
	var g0: float = C.FIELD_MIN
	var cx0 := clampi(int((px - rng - g0) * inv), 0, nx - 1)
	var cx1 := clampi(int((px + rng - g0) * inv), 0, nx - 1)
	var cz0 := clampi(int((pz - rng - g0) * inv), 0, nz - 1)
	var cz1 := clampi(int((pz + rng - g0) * inv), 0, nz - 1)
	var best := 0.5
	var bx := 0.0
	var bz := 0.0
	for cz: int in range(cz0, cz1 + 1):
		var wz: float = g0 + (cz + 0.5) * C.CELL
		var dz := wz - pz
		for cx: int in range(cx0, cx1 + 1):
			var c := cell_count[cz * nx + cx]
			if c == 0:
				continue
			var wx: float = g0 + (cx + 0.5) * C.CELL
			var dx := wx - px
			if dx * dx + dz * dz > r2:
				continue
			var score := c + randf() * 3.0
			if score > best:
				best = score
				bx = wx
				bz = wz
	if best <= 0.5:
		return Vector3(0, -1, 0)
	return Vector3(bx, 0.0, bz)


func lead_pos(i: int, secs: float) -> Vector3:
	return Vector3(ex[i] + evx[i] * secs * 0.8, k_half_h[ekind[i]] + ey[i], ez[i] + evz[i] * secs * 0.8)


func pos_of(i: int) -> Vector3:
	return Vector3(ex[i], k_half_h[ekind[i]] + ey[i], ez[i])


func uid_of(i: int) -> int:
	return euid[i]


func damage(i: int, amount: float) -> void:
	ehp[i] -= amount
	eflash[i] = 0.07


## Splash damage with a knock-back away from the blast. Returns enemies hit.
func damage_radius(px: float, pz: float, r: float, amount: float, knock: float) -> int:
	var near := query(px, pz, r)
	for i: int in near:
		ehp[i] -= amount
		eflash[i] = 0.1
		if knock > 0.0 and k_knock[ekind[i]] == 1:
			var dx := ex[i] - px
			var dz := ez[i] - pz
			var d := sqrt(dx * dx + dz * dz) + 0.001
			var push := knock * (1.0 - d / r) / d
			var nxp := ex[i] + dx * push
			var nzp := ez[i] + dz * push
			if not map.is_blocked(nxp, nzp):
				ex[i] = nxp
				ez[i] = nzp
	return near.size()


## Damage with no flash and no knock-back (burning ground).
func hurt_radius(px: float, pz: float, r: float, amount: float) -> void:
	for i: int in query(px, pz, r):
		ehp[i] -= amount


## The enemy highest up a pile within r of (px, pz), at least min_y up (-1 if none).
func pile_top(px: float, pz: float, r: float, min_y: float) -> int:
	var best := -1
	var best_y := min_y
	for i: int in query(px, pz, r):
		if ey[i] >= best_y:
			best_y = ey[i]
			best = i
	return best


## Hits every enemy within r that is at least min_y up a pile. Returns how many.
func hurt_climbers(px: float, pz: float, r: float, amount: float, min_y: float) -> int:
	var hit := 0
	for i: int in query(px, pz, r):
		if ey[i] >= min_y:
			ehp[i] -= amount
			eflash[i] = 0.08
			hit += 1
	return hit


## How many enemies within r are attacking the wall (standing in a pile).
func count_at_wall(px: float, pz: float, r: float) -> int:
	var c := 0
	for i: int in query(px, pz, r):
		if eattack[i] == 1:
			c += 1
	return c


## The enemy highest up any pile (bench mode aims the rocks with this).
func highest() -> int:
	var best := -1
	var best_y := 0.0
	for i: int in count:
		if ewall[i] == 0 and ey[i] > best_y:
			best_y = ey[i]
			best = i
	return best


func clear_blocked() -> void:
	eblocked.fill(-1)


## Troop j at (px, pz) holds every free enemy within r. Returns one enemy for the
## troop to strike (-1 if none) and leaves the incoming damage rate in engage_dps.
func engage(j: int, px: float, pz: float, r: float) -> int:
	engage_dps = 0.0
	var near := query(px, pz, r)
	for i: int in near:
		if eblocked[i] < 0 and ey[i] < 0.5:
			eblocked[i] = j
			engage_dps += k_troop_dps[ekind[i]]
	return near[0] if near.size() > 0 else -1


## Removes dead rows (swap with the last row). Returns the gold they were worth.
## Raiders that jumped into the fort give no gold.
func remove_dead() -> int:
	var gold := 0
	var i := 0
	var wall_h: float = C.WALL_HEIGHT
	while i < count:
		if ehp[i] <= 0.0:
			var k := ekind[i]
			if eattack[i] == 2:
				spilled += 1
				if fx:
					fx.burst(Vector3(ex[i], wall_h + 0.6, ez[i]), k_color[k], 5, 3.0)
			else:
				gold += k_gold[k]
				kills += 1
				if fx:
					var pieces := 3 if k == 0 else (14 if k == 1 else 60)
					fx.burst(Vector3(ex[i], 0.5 + ey[i], ez[i]), k_color[k], pieces, 5.0 if k == 0 else 8.0)
			var last := count - 1
			ex[i] = ex[last]
			ez[i] = ez[last]
			ey[i] = ey[last]
			evx[i] = evx[last]
			evz[i] = evz[last]
			ehp[i] = ehp[last]
			espeed[i] = espeed[last]
			ephase[i] = ephase[last]
			eflash[i] = eflash[last]
			edist[i] = edist[last]
			ekind[i] = ekind[last]
			eblocked[i] = eblocked[last]
			eattack[i] = eattack[last]
			euid[i] = euid[last]
			ewall[i] = ewall[last]
			es[i] = es[last]
			elat[i] = elat[last]
			count -= 1
		else:
			i += 1
	return gold


func render(t: float) -> void:
	var n0 := 0
	var n1 := 0
	var n2 := 0
	var m0 := k_max[0]
	var m1 := k_max[1]
	var m2 := k_max[2]
	var c0 := k_color[0]
	var c1 := k_color[1]
	var c2 := k_color[2]
	var h0 := k_half_h[0]
	var h1 := k_half_h[1]
	var h2 := k_half_h[2]
	for i: int in count:
		var ph := ephase[i]
		var hop := absf(sin(t * (10.0 if eattack[i] == 0 else 16.0) + ph))
		var shade := 0.82 + 0.18 * sin(ph * 3.0)
		var lit := eflash[i] > 0.0
		var k := ekind[i]
		if k == 0:
			if n0 >= m0:
				continue
			var o := n0 * STRIDE
			buf0[o + 3] = ex[i]
			buf0[o + 7] = h0 + ey[i] + hop * 0.25
			buf0[o + 11] = ez[i]
			if lit:
				buf0[o + 12] = 1.0; buf0[o + 13] = 1.0; buf0[o + 14] = 1.0
			else:
				buf0[o + 12] = c0.r * shade; buf0[o + 13] = c0.g * shade; buf0[o + 14] = c0.b * shade
			n0 += 1
		elif k == 1:
			if n1 >= m1:
				continue
			var o := n1 * STRIDE
			buf1[o + 3] = ex[i]
			buf1[o + 7] = h1 + ey[i] + hop * 0.12
			buf1[o + 11] = ez[i]
			if lit:
				buf1[o + 12] = 1.0; buf1[o + 13] = 1.0; buf1[o + 14] = 1.0
			else:
				buf1[o + 12] = c1.r * shade; buf1[o + 13] = c1.g * shade; buf1[o + 14] = c1.b * shade
			n1 += 1
		else:
			if n2 >= m2:
				continue
			var o := n2 * STRIDE
			buf2[o + 3] = ex[i]
			buf2[o + 7] = h2 + hop * 0.15
			buf2[o + 11] = ez[i]
			if lit:
				buf2[o + 12] = 0.9; buf2[o + 13] = 0.9; buf2[o + 14] = 0.9
			else:
				buf2[o + 12] = c2.r; buf2[o + 13] = c2.g; buf2[o + 14] = c2.b
			n2 += 1
	mm0.buffer = buf0
	mm0.visible_instance_count = n0
	mm1.buffer = buf1
	mm1.visible_instance_count = n1
	mm2.buffer = buf2
	mm2.visible_instance_count = n2


func _box(size: Vector3, mat: Material) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	m.material = mat
	return m


func _make_mm(mesh: Mesh, n: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = n
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.custom_aabb = AABB(Vector3(-135, -5, -135), Vector3(270, 40, 270))
	add_child(mmi)
	return mm


## A MultiMesh buffer of n identity transforms with opaque white colour.
## Layout per instance: basis row 0 + origin.x, row 1 + origin.y, row 2 + origin.z, rgba.
func _identity_buffer(n: int) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(n * STRIDE)
	b.fill(0.0)
	for i: int in n:
		var o := i * STRIDE
		b[o] = 1.0
		b[o + 5] = 1.0
		b[o + 10] = 1.0
		b[o + 12] = 1.0
		b[o + 13] = 1.0
		b[o + 14] = 1.0
		b[o + 15] = 1.0
	return b
