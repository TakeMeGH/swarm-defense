class_name SpatialGrid
extends RefCounted
## A uniform grid over the ground rebuilt every frame with a counting sort.
##
## After rebuild(), the rows (enemy indices) in cell c are
## sorted[cell_start[c] .. cell_start[c] + cell_count[c]]. Cells hold no
## entries when cell_count[c] is 0; cell_start is only valid for occupied cells.
## Only the cells that hold something are visited when assigning ranges, so a
## rebuild costs O(rows + occupied cells), not O(all cells).
## The Swarm reads the public arrays through local variables (reading never
## copies) and never writes them; only rebuild() writes.
##
## Thread safety: single-thread only.
##
## Example:
##   var grid := SpatialGrid.new(-125.0, 125.0, 2.5, 8000)
##   grid.rebuild(xs, zs, PackedInt32Array([0, 4000]), PackedInt32Array([120, 30]))
##   var crowd_here := grid.cell_count[grid.cell_index(x, z)]

## Minimum coordinate on both axes, and cell edge length in metres.
var origin := 0.0
var cell_size := 1.0
## Cells along x and along z.
var cells_x := 0
var cells_z := 0
## Rows in each cell (rebuilt every frame).
var cell_count := PackedInt32Array()
## First position in sorted for each occupied cell.
var cell_start := PackedInt32Array()
## Row indices grouped by cell.
var sorted := PackedInt32Array()

var _cell_of := PackedInt32Array()
var _cursor := PackedInt32Array()
var _occupied := PackedInt32Array()


## A grid covering [param field_min]..[param field_max] on both axes with
## [param cell] metre cells, for row indices below [param capacity].
func _init(field_min: float, field_max: float, cell: float, capacity: int) -> void:
	origin = field_min
	cell_size = cell
	cells_x = int(ceil((field_max - field_min) / cell))
	cells_z = cells_x
	var total := cells_x * cells_z
	cell_count.resize(total)
	cell_start.resize(total)
	_cursor.resize(total)
	_occupied.resize(total)
	_cell_of.resize(capacity)
	sorted.resize(capacity)


## Index of the cell holding world point (x, z), clamped to the grid.
func cell_index(x: float, z: float) -> int:
	var inv := 1.0 / cell_size
	return clampi(int((x - origin) * inv), 0, cells_x - 1) + clampi(int((z - origin) * inv), 0, cells_z - 1) * cells_x


## Sorts the rows into cells. Rows are given as segments: segment s is the rows
## seg_start[s] .. seg_start[s] + seg_count[s] of [param xs] / [param zs]. When
## [param skip] is given, a row i with skip[i] == [param skip_value] is left out of
## the grid (the Swarm leaves out its climbers on the wall walk).
func rebuild(xs: PackedFloat32Array, zs: PackedFloat32Array, seg_start: PackedInt32Array, seg_count: PackedInt32Array,
		skip := PackedByteArray(), skip_value := -1) -> void:
	cell_count.fill(0)
	var inv := 1.0 / cell_size
	var g0 := origin
	var nx := cells_x
	var nz := cells_z
	var occupied_n := 0
	var segments := seg_start.size()
	var use_skip := not skip.is_empty()
	for s: int in segments:
		var a := seg_start[s]
		for i: int in range(a, a + seg_count[s]):
			if use_skip and skip[i] == skip_value:
				_cell_of[i] = -1
				continue
			var c := clampi(int((xs[i] - g0) * inv), 0, nx - 1) + clampi(int((zs[i] - g0) * inv), 0, nz - 1) * nx
			_cell_of[i] = c
			var n := cell_count[c]
			if n == 0:
				_occupied[occupied_n] = c
				occupied_n += 1
			cell_count[c] = n + 1
	var run := 0
	for k: int in occupied_n:
		var c := _occupied[k]
		cell_start[c] = run
		_cursor[c] = run
		run += cell_count[c]
	for s: int in segments:
		var a := seg_start[s]
		for i: int in range(a, a + seg_count[s]):
			var c := _cell_of[i]
			if c < 0:
				continue
			sorted[_cursor[c]] = i
			_cursor[c] += 1
