class_name FlowField
extends RefCounted
## A walk-to-the-wall flow field on a square grid, computed once.
##
## Whoever builds the map fills the grid with set_cell() (rock, wall) and then
## calls compute(). The field holds, per cell, the path length to the wall
## (Dijkstra, 8 neighbours, no corner cutting), a smoothed unit direction to walk,
## and for the wall foot cells (open cells touching a wall cell) the point on the
## wall face where an enemy stands and the wall tangent there.
## The Swarm reads the arrays below; it never writes them.
##
## Coordinates: x east, z south (the fort sits near the origin). Cell (cx, cz)
## covers [origin + cx * cell_size, origin + (cx + 1) * cell_size) on each axis.
##
## Thread safety: single-thread only; build it before the swarm starts.
##
## Example:
##   var flow := FlowField.new(-125.0, 2.0, 125)
##   flow.set_cell(60, 62, FlowField.WALL)
##   flow.set_cell(10, 10, FlowField.ROCK)
##   flow.compute(func(p: Vector2) -> Vector2: return nearest_wall_face_point(p), 0.45)

## Cell kinds for set_cell().
const OPEN := 0
const ROCK := 1
const WALL := 2

const _BIG := 1.0e9
const _NEIGHBOUR_DX := [1, -1, 0, 0, 1, 1, -1, -1]
const _NEIGHBOUR_DZ := [0, 0, 1, -1, 1, -1, 1, -1]
const _DIAGONAL_COST := 1.4142
const _EDGE_MARGIN := 0.05  # metres kept between a foot point and its cell's edge

## Minimum coordinate on both axes.
var origin := 0.0
## Cell edge length in metres.
var cell_size := 1.0
## Cells along each axis (the grid is square).
var cells_per_side := 0
## Number of wall foot cells found by compute().
var foot_count := 0
## Per cell: OPEN, ROCK or WALL. Written only through set_cell().
var cell_kind := PackedByteArray()
## Per cell: path length to the wall in metres, 0 on a foot cell, -1 blocked or unreachable.
var dist := PackedFloat32Array()
## Per cell: unit direction to walk (x and z parts).
var dir_x := PackedFloat32Array()
var dir_z := PackedFloat32Array()
## Foot cells only: the point on the wall face an enemy stands at (x and z parts).
var foot_x := PackedFloat32Array()
var foot_z := PackedFloat32Array()
## Foot cells only: unit tangent of the wall there (x and z parts).
var foot_tx := PackedFloat32Array()
var foot_tz := PackedFloat32Array()

var _heap_cell := PackedInt32Array()
var _heap_key := PackedFloat32Array()
var _heap_n := 0


## A field of [param cells] x [param cells] cells of [param cell] metres whose
## minimum corner is ([param field_min], [param field_min]); every cell starts OPEN.
func _init(field_min: float, cell: float, cells: int) -> void:
	origin = field_min
	cell_size = cell
	cells_per_side = cells
	var total := cells * cells
	cell_kind.resize(total)
	dist.resize(total)
	dir_x.resize(total)
	dir_z.resize(total)
	foot_x.resize(total)
	foot_z.resize(total)
	foot_tx.resize(total)
	foot_tz.resize(total)
	cell_kind.fill(OPEN)
	dist.fill(-1.0)


## Sets cell (cx, cz) to OPEN, ROCK or WALL. Call before compute().
func set_cell(cx: int, cz: int, kind: int) -> void:
	cell_kind[cz * cells_per_side + cx] = kind


## World position of the centre of cell (cx, cz) as (x, z).
func cell_center(cx: int, cz: int) -> Vector2:
	return Vector2(origin + (cx + 0.5) * cell_size, origin + (cz + 0.5) * cell_size)


## Index of the cell holding world point (x, z), clamped to the grid.
func cell_at(x: float, z: float) -> int:
	var inv := 1.0 / cell_size
	return clampi(int((x - origin) * inv), 0, cells_per_side - 1) \
			+ clampi(int((z - origin) * inv), 0, cells_per_side - 1) * cells_per_side


## True when world point (x, z) is inside rock or wall.
func is_blocked_at(x: float, z: float) -> bool:
	return cell_kind[cell_at(x, z)] != OPEN


## True when a unit can stand at world point (x, z): the cell is open and the wall can be reached from it.
func is_open_at(x: float, z: float) -> bool:
	var c := cell_at(x, z)
	return cell_kind[c] == OPEN and dist[c] >= 0.0


## Computes dist, dir_x/dir_z and the foot arrays from the cells set so far.
## [param wall_face_point] is a Callable (Vector2) -> Vector2: the point on the
## wall's outer face nearest to the given world point (x, z). An enemy stands
## [param foot_offset] metres outside that point. Call once, after the last set_cell().
@warning_ignore("integer_division")
func compute(wall_face_point: Callable, foot_offset: float) -> void:
	var n := cells_per_side
	var total := n * n
	dist.fill(_BIG)
	_heap_cell.resize(total)
	_heap_key.resize(total)
	_heap_n = 0
	foot_count = 0
	# Sources: open cells touching a wall cell.
	for cz: int in range(1, n - 1):
		for cx: int in range(1, n - 1):
			var i := cz * n + cx
			if cell_kind[i] != OPEN:
				continue
			var touches := false
			for dz: int in range(-1, 2):
				for dx: int in range(-1, 2):
					if cell_kind[(cz + dz) * n + cx + dx] == WALL:
						touches = true
			if not touches:
				continue
			var p := cell_center(cx, cz)
			var q: Vector2 = wall_face_point.call(p)
			var outward := (p - q).normalized()
			var contact := q + outward * foot_offset
			# Keep the standing point inside this open foot cell: depending on how the grid
			# lines up with the wall face it could otherwise land in the wall cell next door,
			# where an enemy counts as unreachable and the pile logic never sees it again.
			var cell_x := origin + cx * cell_size
			var cell_z := origin + cz * cell_size
			contact.x = clampf(contact.x, cell_x + _EDGE_MARGIN, cell_x + cell_size - _EDGE_MARGIN)
			contact.y = clampf(contact.y, cell_z + _EDGE_MARGIN, cell_z + cell_size - _EDGE_MARGIN)
			foot_x[i] = contact.x
			foot_z[i] = contact.y
			foot_tx[i] = -outward.y
			foot_tz[i] = outward.x
			dist[i] = 0.0
			foot_count += 1
			_push(i, 0.0)
	# Dijkstra over 8 neighbours; a diagonal may not cut a blocked corner.
	while _heap_n > 0:
		var c := _heap_cell[0]
		var d := _heap_key[0]
		_pop()
		if d > dist[c]:
			continue
		var cx := c % n
		var cz := c / n
		for o: int in 8:
			var ox: int = _NEIGHBOUR_DX[o]
			var oz: int = _NEIGHBOUR_DZ[o]
			var mx := cx + ox
			var mz := cz + oz
			if mx < 0 or mz < 0 or mx >= n or mz >= n:
				continue
			var m := mz * n + mx
			if cell_kind[m] != OPEN:
				continue
			if ox != 0 and oz != 0 and (cell_kind[cz * n + mx] != OPEN or cell_kind[mz * n + cx] != OPEN):
				continue
			var nd := d + (_DIAGONAL_COST if ox != 0 and oz != 0 else 1.0) * cell_size
			if nd < dist[m]:
				dist[m] = nd
				_push(m, nd)
	# Raw directions: toward the lowest neighbour; foot cells toward their contact point.
	var raw_x := PackedFloat32Array()
	var raw_z := PackedFloat32Array()
	raw_x.resize(total)
	raw_z.resize(total)
	for cz: int in n:
		for cx: int in n:
			var i := cz * n + cx
			if cell_kind[i] != OPEN or dist[i] >= _BIG:
				dist[i] = -1.0
				continue
			if dist[i] == 0.0:
				var p := cell_center(cx, cz)
				var v := Vector2(foot_x[i] - p.x, foot_z[i] - p.y).normalized()
				raw_x[i] = v.x
				raw_z[i] = v.y
				continue
			var best := dist[i]
			var bx := 0
			var bz := 0
			for o: int in 8:
				var ox: int = _NEIGHBOUR_DX[o]
				var oz: int = _NEIGHBOUR_DZ[o]
				var mx := cx + ox
				var mz := cz + oz
				if mx < 0 or mz < 0 or mx >= n or mz >= n:
					continue
				var m := mz * n + mx
				if cell_kind[m] != OPEN:
					continue
				if ox != 0 and oz != 0 and (cell_kind[cz * n + mx] != OPEN or cell_kind[mz * n + cx] != OPEN):
					continue
				if dist[m] >= 0.0 and dist[m] < best:
					best = dist[m]
					bx = ox
					bz = oz
			var v := Vector2(bx, bz).normalized()
			raw_x[i] = v.x
			raw_z[i] = v.y
	# One smoothing pass so a column does not zig-zag between cells.
	for cz: int in range(1, n - 1):
		for cx: int in range(1, n - 1):
			var i := cz * n + cx
			if dist[i] <= 0.0:
				dir_x[i] = raw_x[i]
				dir_z[i] = raw_z[i]
				continue
			var sx := raw_x[i] * 2.0
			var sz := raw_z[i] * 2.0
			for dz: int in range(-1, 2):
				for dx: int in range(-1, 2):
					var j := (cz + dz) * n + cx + dx
					if dist[j] > 0.0:
						sx += raw_x[j]
						sz += raw_z[j]
			var v := Vector2(sx, sz)
			if v.length() < 0.01:
				v = Vector2(raw_x[i], raw_z[i])
			v = v.normalized()
			dir_x[i] = v.x
			dir_z[i] = v.y


@warning_ignore("integer_division")
func _push(cell: int, key: float) -> void:
	if _heap_n >= _heap_cell.size():
		_heap_cell.resize(_heap_cell.size() * 2)
		_heap_key.resize(_heap_key.size() * 2)
	var i := _heap_n
	_heap_n += 1
	_heap_cell[i] = cell
	_heap_key[i] = key
	while i > 0:
		var parent := (i - 1) / 2
		if _heap_key[parent] <= _heap_key[i]:
			break
		_swap(parent, i)
		i = parent


func _pop() -> void:
	_heap_n -= 1
	if _heap_n == 0:
		return
	_heap_cell[0] = _heap_cell[_heap_n]
	_heap_key[0] = _heap_key[_heap_n]
	var i := 0
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < _heap_n and _heap_key[l] < _heap_key[m]:
			m = l
		if r < _heap_n and _heap_key[r] < _heap_key[m]:
			m = r
		if m == i:
			break
		_swap(m, i)
		i = m


func _swap(a: int, b: int) -> void:
	var tc := _heap_cell[a]
	var tk := _heap_key[a]
	_heap_cell[a] = _heap_cell[b]
	_heap_key[a] = _heap_key[b]
	_heap_cell[b] = tc
	_heap_key[b] = tk
