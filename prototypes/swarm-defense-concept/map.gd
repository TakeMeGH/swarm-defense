# PROTOTYPE - NOT FOR PRODUCTION
# Question: Does holding a castle wall against a 1,000+ swarm with a mix of turrets and troops feel tense and powerful?
# Date: 2026-12-01
extends Node3D
## The map: a star fort (a square with a bastion on each corner) in the middle,
## a ring of rocks with passes around it, boulders, and a flow field that gives
## every grid cell the direction of the shortest path to the fort wall.
## Built once in _ready(); the swarm reads the arrays every frame.

const C := preload("res://config.gd")

var n := 0                          # cells per side
var cell := 2.0
var origin := -100.0
var poly := PackedVector2Array()    # fort outline in (x, z), counter-clockwise
var slots: Array[Vector3] = []      # turret slot positions on the wall top

var fblocked := PackedByteArray()   # 1 = rock or fort, enemies cannot enter
var ffort := PackedByteArray()      # 1 = fort
var frock := PackedByteArray()      # 1 = rock
var fdist := PackedFloat32Array()   # path length to the wall in metres; 0 at the wall; -1 blocked/unreachable
var fdx := PackedFloat32Array()     # unit direction to walk
var fdz := PackedFloat32Array()
var fcx := PackedFloat32Array()     # wall cells only: point on the wall face to stand at
var fcz := PackedFloat32Array()
var ftx := PackedFloat32Array()     # wall cells only: wall tangent there
var ftz := PackedFloat32Array()
var fs := PackedFloat32Array()      # wall cells only: wall-walk position (perimeter metres) of the contact

# The wall walk as one loop. A position s is metres along the outline from poly[0].
var plen := 0.0                     # perimeter length
var e_ax := PackedFloat32Array()    # per edge: start point, unit direction, outward normal
var e_az := PackedFloat32Array()
var e_dx := PackedFloat32Array()
var e_dz := PackedFloat32Array()
var e_ox := PackedFloat32Array()
var e_oz := PackedFloat32Array()
var e_cum := PackedFloat32Array()   # s at the start of each edge (one extra entry = plen)
var nbins := 0
var bin_len := 1.0
var bin_edge := PackedInt32Array()  # edge under the start of each bin
var slot_feet: Array[Vector3] = []  # per slot: the ground at the wall foot right below it
var slot_bins := PackedInt32Array() # per slot: wall-walk bin
var slot_s := PackedFloat32Array()  # per slot: wall-walk position (s, lat)
var slot_lat := PackedFloat32Array()
var tip_slots := PackedInt32Array() # per bastion: the spot on its point
var tip_near := PackedInt32Array()  # per bastion: the two spots either side of the point

# Binary heap for Dijkstra
var _hc := PackedInt32Array()
var _hk := PackedFloat32Array()
var _hn := 0


func _ready() -> void:
	cell = C.FLOW_CELL
	origin = C.FIELD_MIN
	n = int(ceil((C.FIELD_MAX - C.FIELD_MIN) / cell))
	poly = fort_polygon()
	_build_perimeter()
	_make_slots()
	_rasterize()
	_build_flow()
	_build_visuals()


static func fort_polygon() -> PackedVector2Array:
	var h: float = C.FORT_HALF
	var s: float = C.BASTION_SHOULDER
	var t: float = C.BASTION_TIP
	var corners := [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
	var arrive := [Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0)]
	var leave := [Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0), Vector2(0, 1)]
	var pts := PackedVector2Array()
	for k: int in 4:
		var sg: Vector2 = corners[k]
		var c := sg * h
		pts.append(c - (arrive[k] as Vector2) * s)
		pts.append(c + sg * t)
		pts.append(c + (leave[k] as Vector2) * s)
	return pts


func index_of(x: float, z: float) -> int:
	var cx := clampi(int((x - origin) / cell), 0, n - 1)
	var cz := clampi(int((z - origin) / cell), 0, n - 1)
	return cz * n + cx


func is_blocked(x: float, z: float) -> bool:
	return fblocked[index_of(x, z)] == 1


## Open ground an enemy can reach (troops may be deployed here).
func is_open(x: float, z: float) -> bool:
	var i := index_of(x, z)
	return fblocked[i] == 0 and fdist[i] >= 0.0


func _build_perimeter() -> void:
	var m := poly.size()
	e_cum.resize(m + 1)
	e_cum[0] = 0.0
	for k: int in m:
		var a := poly[k]
		var b := poly[(k + 1) % m]
		var dir := (b - a).normalized()
		var out := Vector2(dir.y, -dir.x)
		if Geometry2D.is_point_in_polygon((a + b) * 0.5 + out, poly):
			out = -out
		e_ax.append(a.x)
		e_az.append(a.y)
		e_dx.append(dir.x)
		e_dz.append(dir.y)
		e_ox.append(out.x)
		e_oz.append(out.y)
		e_cum[k + 1] = e_cum[k] + a.distance_to(b)
	plen = e_cum[m]
	nbins = int(round(plen / C.WALL_BIN))
	bin_len = plen / nbins
	bin_edge.resize(nbins)
	var ek := 0
	for b: int in nbins:
		var s := b * bin_len
		while ek < m - 1 and s >= e_cum[ek + 1]:
			ek += 1
		bin_edge[b] = ek


## Closest point on the wall line to p, as (x, z, s) with s the wall-walk position.
func closest_wall(p: Vector2) -> Vector3:
	var best := Vector3.ZERO
	var best_d := INF
	for k: int in poly.size():
		var a := poly[k]
		var q := Geometry2D.get_closest_point_to_segment(p, a, poly[(k + 1) % poly.size()])
		var d := p.distance_squared_to(q)
		if d < best_d:
			best_d = d
			best = Vector3(q.x, q.y, e_cum[k] + a.distance_to(q))
	return best


func edge_at(s: float) -> int:
	var k := bin_edge[bin_of(s)]
	if s >= e_cum[k + 1]:
		k = (k + 1) % poly.size()
	return k


func bin_of(s: float) -> int:
	return clampi(int(fposmod(s, plen) / bin_len), 0, nbins - 1)


## A point on the wall walk: s along the outline, lat metres inward from the
## wall's centre line (negative = toward the outer edge). Near a corner the
## "across" direction turns smoothly, so a point at the outer edge goes round a
## bastion point instead of jumping across it.
func walk_point(s: float, lat: float) -> Vector2:
	s = fposmod(s, plen)
	var k := edge_at(s)
	var f := s - e_cum[k]
	var nrm := _normal_at(k, f)
	return Vector2(e_ax[k] + e_dx[k] * f - nrm.x * lat, e_az[k] + e_dz[k] * f - nrm.y * lat)


## Outward direction (away from the courtyard) at wall-walk position s.
func outward_at(s: float) -> Vector2:
	s = fposmod(s, plen)
	var k := edge_at(s)
	return _normal_at(k, s - e_cum[k])


## Along-the-wall direction (increasing s) at wall-walk position s.
func along_at(s: float) -> Vector2:
	var k := edge_at(fposmod(s, plen))
	return Vector2(e_dx[k], e_dz[k])


func _normal_at(k: int, f: float) -> Vector2:
	var m := poly.size()
	var cb: float = C.CORNER_BLEND
	var length := e_cum[k + 1] - e_cum[k]
	var nrm := Vector2(e_ox[k], e_oz[k])
	if f < cb:
		var p := (k - 1 + m) % m
		nrm = Vector2(e_ox[p], e_oz[p]).lerp(nrm, 0.5 + 0.5 * f / cb)
	elif length - f < cb:
		var q := (k + 1) % m
		nrm = nrm.lerp(Vector2(e_ox[q], e_oz[q]), 0.5 - 0.5 * (length - f) / cb)
	return nrm.normalized()


func is_inside_fort(p: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(p, poly)


## Build spots along the outer side of the wall top. Edges come 3 per bastion:
## shoulder -> point, point -> shoulder, then the straight wall to the next bastion.
func _make_slots() -> void:
	var m: float = C.SLOT_MARGIN
	var tm: float = C.SLOT_TIP_MARGIN
	for k: int in 4:
		tip_slots.append(slots.size())
		_add_slot(e_cum[k * 3 + 1], C.SLOT_TIP_LAT)
		_slots_along(k * 3, m, tm)
		tip_near.append(slots.size() - 1)
		tip_near.append(slots.size())
		_slots_along(k * 3 + 1, tm, m)
		_slots_along(k * 3 + 2, m, m)


func _slots_along(k: int, m0: float, m1: float) -> void:
	var length := e_cum[k + 1] - e_cum[k]
	var usable := length - m0 - m1
	if usable < 0.0:
		return
	var cnt := int(floor(usable / C.SLOT_SPACING)) + 1
	var gap := usable / maxf(cnt - 1, 1)
	for i: int in cnt:
		var d := m0 + (gap * i if cnt > 1 else usable * 0.5)
		_add_slot(e_cum[k] + d, C.SLOT_LAT)


func _add_slot(s: float, lat: float) -> void:
	var p := walk_point(s, lat)
	slots.append(Vector3(p.x, C.WALL_HEIGHT, p.y))
	slot_s.append(s)
	slot_lat.append(lat)
	var foot := walk_point(s, -(C.WALL_THICKNESS * 0.5 + 0.9))
	slot_feet.append(Vector3(foot.x, 0.0, foot.y))
	slot_bins.append(bin_of(s))


func _closest_on_poly(p: Vector2) -> Vector2:
	var best := Vector2.ZERO
	var best_d := INF
	for k: int in poly.size():
		var q := Geometry2D.get_closest_point_to_segment(p, poly[k], poly[(k + 1) % poly.size()])
		var d := p.distance_squared_to(q)
		if d < best_d:
			best_d = d
			best = q
	return best


func _ring_edges(a_deg: float) -> Vector2:
	var a := deg_to_rad(a_deg)
	var w: float = C.ROCK_RING_WOBBLE
	var inner: float = C.ROCK_RING_INNER + w * sin(a * 5.0) + 0.5 * w * sin(a * 13.0 + 1.0)
	var outer: float = C.ROCK_RING_OUTER + w * sin(a * 7.0 + 2.0)
	return Vector2(inner, outer)


func _is_rock(p: Vector2) -> bool:
	var r := p.length()
	var a := rad_to_deg(atan2(p.y, p.x))
	var edges := _ring_edges(a)
	if r >= edges.x and r <= edges.y:
		var in_pass := false
		for side_a: float in C.SIDES.values():
			for off: float in C.PASS_OFFSETS_DEG:
				var da := deg_to_rad(wrapf(a - (side_a + off), -180.0, 180.0))
				if absf(da) * r < C.PASS_HALF_WIDTH:
					in_pass = true
		if not in_pass:
			return true
	for b: Array in C.BOULDERS:
		var ang := deg_to_rad(b[1])
		var bp := Vector2(cos(ang), sin(ang)) * float(b[0])
		if p.distance_to(bp) < float(b[2]):
			return true
	return false


func _rasterize() -> void:
	var total := n * n
	fblocked.resize(total); ffort.resize(total); frock.resize(total)
	fdist.resize(total); fdx.resize(total); fdz.resize(total)
	fcx.resize(total); fcz.resize(total); ftx.resize(total); ftz.resize(total); fs.resize(total)
	fblocked.fill(0); ffort.fill(0); frock.fill(0)
	var half_t: float = C.WALL_THICKNESS * 0.5
	for cz: int in n:
		for cx: int in n:
			var i := cz * n + cx
			var p := Vector2(origin + (cx + 0.5) * cell, origin + (cz + 0.5) * cell)
			if p.length() < 60.0:
				var inside := Geometry2D.is_point_in_polygon(p, poly)
				if inside or p.distance_to(_closest_on_poly(p)) < half_t + 0.4:
					ffort[i] = 1
					fblocked[i] = 1
					continue
			if _is_rock(p):
				frock[i] = 1
				fblocked[i] = 1


func _build_flow() -> void:
	var total := n * n
	var big := 1.0e9
	var dist := PackedFloat32Array()
	dist.resize(total)
	dist.fill(big)
	_hc.resize(total * 4)
	_hk.resize(total * 4)
	_hn = 0
	var half_t: float = C.WALL_THICKNESS * 0.5
	# Sources: open cells touching the fort. Each gets a spot on the wall face.
	for cz: int in range(1, n - 1):
		for cx: int in range(1, n - 1):
			var i := cz * n + cx
			if fblocked[i] == 1:
				continue
			var touches := false
			for dz: int in range(-1, 2):
				for dx: int in range(-1, 2):
					if ffort[(cz + dz) * n + cx + dx] == 1:
						touches = true
			if not touches:
				continue
			var p := Vector2(origin + (cx + 0.5) * cell, origin + (cz + 0.5) * cell)
			var qs := closest_wall(p)
			var q := Vector2(qs.x, qs.y)
			var nrm := (p - q).normalized()
			var contact := q + nrm * (half_t + 0.45)
			fcx[i] = contact.x
			fcz[i] = contact.y
			fs[i] = qs.z
			ftx[i] = -nrm.y
			ftz[i] = nrm.x
			dist[i] = 0.0
			_push(i, 0.0)
	# Dijkstra over 8 neighbours; diagonals may not cut a blocked corner.
	var offs := [[1, 0, 1.0], [-1, 0, 1.0], [0, 1, 1.0], [0, -1, 1.0],
		[1, 1, 1.4142], [1, -1, 1.4142], [-1, 1, 1.4142], [-1, -1, 1.4142]]
	while _hn > 0:
		var c := _hc[0]
		var d := _hk[0]
		_pop()
		if d > dist[c]:
			continue
		var cx := c % n
		var cz := c / n
		for o: Array in offs:
			var ox: int = o[0]
			var oz: int = o[1]
			var nx_ := cx + ox
			var nz_ := cz + oz
			if nx_ < 0 or nz_ < 0 or nx_ >= n or nz_ >= n:
				continue
			var nc := nz_ * n + nx_
			if fblocked[nc] == 1:
				continue
			if ox != 0 and oz != 0 and (fblocked[cz * n + nx_] == 1 or fblocked[nz_ * n + cx] == 1):
				continue
			var nd := d + float(o[2]) * cell
			if nd < dist[nc]:
				dist[nc] = nd
				_push(nc, nd)
	# Directions: toward the lowest neighbour, then one smoothing pass.
	var rawx := PackedFloat32Array()
	var rawz := PackedFloat32Array()
	rawx.resize(total)
	rawz.resize(total)
	rawx.fill(0.0)
	rawz.fill(0.0)
	for cz: int in n:
		for cx: int in n:
			var i := cz * n + cx
			if fblocked[i] == 1 or dist[i] >= big:
				fdist[i] = -1.0
				continue
			fdist[i] = dist[i]
			if dist[i] == 0.0:
				var p := Vector2(origin + (cx + 0.5) * cell, origin + (cz + 0.5) * cell)
				var v := Vector2(fcx[i] - p.x, fcz[i] - p.y).normalized()
				rawx[i] = v.x
				rawz[i] = v.y
				continue
			var best := dist[i]
			var bx := 0
			var bz := 0
			for o: Array in offs:
				var ox: int = o[0]
				var oz: int = o[1]
				var nx_ := cx + ox
				var nz_ := cz + oz
				if nx_ < 0 or nz_ < 0 or nx_ >= n or nz_ >= n:
					continue
				var nc := nz_ * n + nx_
				if fblocked[nc] == 1:
					continue
				if ox != 0 and oz != 0 and (fblocked[cz * n + nx_] == 1 or fblocked[nz_ * n + cx] == 1):
					continue
				if dist[nc] < best:
					best = dist[nc]
					bx = ox
					bz = oz
			var v := Vector2(bx, bz).normalized()
			rawx[i] = v.x
			rawz[i] = v.y
	for cz: int in range(1, n - 1):
		for cx: int in range(1, n - 1):
			var i := cz * n + cx
			if fdist[i] <= 0.0:
				fdx[i] = rawx[i]
				fdz[i] = rawz[i]
				continue
			var sx := rawx[i] * 2.0
			var sz := rawz[i] * 2.0
			for dz: int in range(-1, 2):
				for dx: int in range(-1, 2):
					var j := (cz + dz) * n + cx + dx
					if fdist[j] > 0.0:
						sx += rawx[j]
						sz += rawz[j]
			var v := Vector2(sx, sz)
			if v.length() < 0.01:
				v = Vector2(rawx[i], rawz[i])
			v = v.normalized()
			fdx[i] = v.x
			fdz[i] = v.y


func _push(c: int, k: float) -> void:
	var i := _hn
	_hn += 1
	_hc[i] = c
	_hk[i] = k
	while i > 0:
		var p := (i - 1) / 2
		if _hk[p] <= _hk[i]:
			break
		var tc := _hc[p]
		var tk := _hk[p]
		_hc[p] = _hc[i]
		_hk[p] = _hk[i]
		_hc[i] = tc
		_hk[i] = tk
		i = p


func _pop() -> void:
	_hn -= 1
	if _hn == 0:
		return
	_hc[0] = _hc[_hn]
	_hk[0] = _hk[_hn]
	var i := 0
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < _hn and _hk[l] < _hk[m]:
			m = l
		if r < _hn and _hk[r] < _hk[m]:
			m = r
		if m == i:
			break
		var tc := _hc[m]
		var tk := _hk[m]
		_hc[m] = _hc[i]
		_hk[m] = _hk[i]
		_hc[i] = tc
		_hk[i] = tk
		i = m


# --- Visuals -----------------------------------------------------------------

func _build_visuals() -> void:
	var wall_col := Color(0.72, 0.68, 0.6)
	var h: float = C.WALL_HEIGHT
	var th: float = C.WALL_THICKNESS
	# Courtyard and keep
	_box(Vector3(0, 0.3, 0), Vector3(C.FORT_HALF * 2.0, 0.6, C.FORT_HALF * 2.0), Color(0.6, 0.56, 0.5))
	_box(Vector3(0, 5.5, 0), Vector3(11, 11, 11), Color(0.62, 0.58, 0.52))
	_box(Vector3(0, 12.0, 0), Vector3(6, 2, 6), Color(0.55, 0.5, 0.46))
	# Walls along each edge, with a pillar at each vertex to close the joints
	var merlons := MultiMesh.new()
	merlons.transform_format = MultiMesh.TRANSFORM_3D
	var mbox := BoxMesh.new()
	mbox.size = Vector3(1.0, 0.8, 0.6)
	mbox.material = _mat(Color(0.66, 0.62, 0.55))
	merlons.mesh = mbox
	var mxf: Array[Transform3D] = []
	for k: int in poly.size():
		var a := poly[k]
		var b := poly[(k + 1) % poly.size()]
		var d := b - a
		var length := d.length()
		var dir := d / length
		var ang := atan2(-dir.y, dir.x)
		var mid := (a + b) * 0.5
		var mi := _box(Vector3(mid.x, h * 0.5, mid.y), Vector3(length, h, th), wall_col)
		mi.rotation.y = ang
		_cyl(Vector3(a.x, h * 0.5, a.y), th * 0.5, h, wall_col)
		var outward := Vector2(dir.y, -dir.x)
		if Geometry2D.is_point_in_polygon(mid + outward, poly):
			outward = -outward
		var steps := int(length / 2.0)
		for s: int in steps:
			var p := a + dir * (1.0 + s * 2.0) + outward * (th * 0.5 - 0.3)
			mxf.append(Transform3D(Basis(Vector3.UP, ang), Vector3(p.x, h + 0.4, p.y)))
	merlons.instance_count = mxf.size()
	for i: int in mxf.size():
		merlons.set_instance_transform(i, mxf[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = merlons
	add_child(mmi)
	# A round platform on each bastion point
	for k: int in 4:
		var tip := poly[k * 3 + 1]
		_cyl(Vector3(tip.x, h * 0.5 + 0.02, tip.y), C.TIP_TOWER_RADIUS, h, wall_col.darkened(0.05))
	# Rocks: one box per rock cell, heights varied
	var rocks := MultiMesh.new()
	rocks.transform_format = MultiMesh.TRANSFORM_3D
	rocks.use_colors = true
	var rbox := BoxMesh.new()
	rbox.size = Vector3.ONE
	var rmat := StandardMaterial3D.new()
	rmat.vertex_color_use_as_albedo = true
	rmat.roughness = 1.0
	rbox.material = rmat
	rocks.mesh = rbox
	var cells := PackedInt32Array()
	for i: int in n * n:
		if frock[i] == 1:
			cells.append(i)
	rocks.instance_count = cells.size()
	for k: int in cells.size():
		var i := cells[k]
		var cx := i % n
		var cz := i / n
		var x := origin + (cx + 0.5) * cell
		var z := origin + (cz + 0.5) * cell
		var hv := absf(sin(x * 12.9898 + z * 78.233) * 43758.5453)
		var fr := hv - floorf(hv)
		var rh := 1.6 + fr * 3.2
		var xf := Transform3D(Basis().scaled(Vector3(cell * 1.08, rh, cell * 1.08)), Vector3(x, rh * 0.5, z))
		rocks.set_instance_transform(k, xf)
		var g := 0.42 + fr * 0.14
		rocks.set_instance_color(k, Color(g + 0.04, g, g - 0.05))
	var rmi := MultiMeshInstance3D.new()
	rmi.multimesh = rocks
	add_child(rmi)


func _mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.9
	return m


func _box(pos: Vector3, size: Vector3, col: Color) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	m.material = _mat(col)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	add_child(mi)
	return mi


func _cyl(pos: Vector3, r: float, h: float, col: Color) -> void:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.material = _mat(col)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	add_child(mi)
