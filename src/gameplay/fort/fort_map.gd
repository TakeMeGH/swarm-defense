class_name FortMap
extends Node3D
## The map the game is fought on: a square star fort (a bastion on each corner, a
## round platform on each bastion point), a rock ring with passes and boulders
## around it, on sand ground. build() makes all of it from
## assets/data/fort_layout.json and hands back the computed FlowField the Swarm
## walks (wall and rock cells rasterised; enemies path to the wall's outer face).
##
## The wall walk. A place on the wall top is (s, lat): s = metres along the wall's
## centre line, one closed loop of [member perimeter_length] metres that starts on
## the east wall at the south-east bastion's shoulder and runs clockwise seen from
## above with north up (south-east point, south wall, west, north, east);
## lat = metres across the wall, 0 on the centre line, negative toward the outer
## edge, positive toward the courtyard, walkable while |lat| <= [member walk_half].
## Within corner_blend metres of a corner the "across" direction turns smoothly, so
## a point at the outer edge goes round a bastion point instead of jumping across
## it. Look-ups use [member bin_count] bins of [member bin_length] metres along s.
##
## Build spots: one every few metres along the outer side of the wall tops and one
## on each bastion point. Each has a world position on the wall top, its (s, lat),
## the ground point just past the wall foot below it and the wall-walk bins it
## covers. Each shows as a flat pad; hovering an empty one highlights it (one whose
## turret is marked damaged with set_spot_damaged() shows damaged_color) and a left
## click on any spot emits [signal spot_clicked]. What stands on a spot is the
## caller's business: it reports it with set_spot_occupied().
##
## Thread safety: main thread only. The queries only read and are valid after build().
##
## Example:
##   var flow := $FortMap.build(GameData.load_json("res://assets/data/fort_layout.json"))
##   swarm.setup(flow, $FortMap.wall_height, enemies, params)
##   $FortMap.spot_clicked.connect(func(i: int) -> void: $FortMap.set_spot_occupied(i, true))
##   var on_wall: Vector2 = $FortMap.walk_point(12.0, -2.0)   # 12 m along, 2 m toward the outer edge

## Emitted when the player left-clicks a build spot, empty or not (see is_spot_occupied()).
signal spot_clicked(index: int)

## Corners of the square as unit signs, in loop order: south-east, south-west, north-west, north-east.
const _CORNER_SIGNS: Array[Vector2] = [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
## Metres a visual is lifted above the surface it rests on so the two do not z-fight.
const _Z_LIFT := 0.02

## Height of the wall top in metres (valid after build()).
var wall_height := 0.0
## Wall thickness in metres: the wall top is this wide, centred on the centre line.
var wall_thickness := 0.0
## Walkable half-width of the wall top: |lat| up to this.
var walk_half := 0.0
## Radius of the round platform on each bastion point.
var tip_radius := 0.0
## Length of the centre-line loop in metres; s runs from 0 to this.
var perimeter_length := 0.0
## Number of wall-walk bins along s.
var bin_count := 0
## Length of one bin in metres (perimeter_length / bin_count, close to the data's bin_size).
var bin_length := 1.0
## The computed flow field (valid after build()).
var flow: FlowField

var _poly := PackedVector2Array()        # centre line, loop order
var _vertex_is_tip := PackedByteArray()  # per vertex: 1 on a bastion point
var _tips := PackedVector2Array()
var _edge_start := PackedVector2Array()  # per edge: start point, unit direction, outward normal
var _edge_dir := PackedVector2Array()
var _edge_out := PackedVector2Array()
var _edge_s := PackedFloat32Array()      # s at the start of each edge, one extra entry = perimeter_length
var _bin_edge := PackedInt32Array()      # per bin: the edge under the start of the bin
var _half_thickness := 0.0
var _corner_blend := 0.0

var _spot_pos := PackedVector3Array()
var _spot_foot := PackedVector3Array()
var _spot_s := PackedFloat32Array()
var _spot_lat := PackedFloat32Array()
var _spot_bins: Array[PackedInt32Array] = []
var _spot_occupied := PackedByteArray()
var _spot_damaged := PackedByteArray()   # 1 = what stands on it is damaged (hover shows damaged_color)
var _pick_radius := 0.0
var _pad_color := Color.WHITE
var _hover_color := Color.WHITE
var _occupied_color := Color.WHITE
var _damaged_color := Color.WHITE
var _pads: MultiMesh
var _hovered := -1
var _mouse := Vector2.ZERO
var _has_mouse := false


## Builds the fort, the rock ring, the build spots and their visuals from
## [param data] (the contents of fort_layout.json) and returns the computed
## FlowField, or null after push_error when a key is missing. Call once.
func build(data: Dictionary) -> FlowField:
	if not (GameData.require(data, ["fort", "walk", "spots", "field", "rock_ring", "boulders"], "fort_layout.json")
			and GameData.require(data["fort"], ["half", "bastion_shoulder", "bastion_tip", "wall_height",
				"wall_thickness", "tip_platform_radius", "courtyard_height", "merlon_size", "merlon_spacing",
				"wall_color", "tip_color", "merlon_color", "courtyard_color"], "fort_layout.json fort")
			and GameData.require(data["walk"], ["half_width", "corner_blend", "bin_size"], "fort_layout.json walk")
			and GameData.require(data["spots"], ["spacing", "corner_margin", "tip_margin", "lat", "tip_lat",
				"foot_out", "pad_size", "pick_radius", "color", "hover_color", "occupied_color",
				"damaged_color"], "fort_layout.json spots")
			and GameData.require(data["field"], ["half", "flow_cell", "wall_margin", "foot_offset", "sand_color"],
				"fort_layout.json field")
			and GameData.require(data["rock_ring"], ["inner", "outer", "wobble", "inner_waves", "outer_waves",
				"pass_offsets_deg", "pass_half_width", "side_angles_deg", "color", "min_height", "max_height",
				"shade_range", "seed"], "fort_layout.json rock_ring")):
		return null
	var fort: Dictionary = data["fort"]
	var walk: Dictionary = data["walk"]
	var spots: Dictionary = data["spots"]
	var field: Dictionary = data["field"]
	var ring: Dictionary = data["rock_ring"]
	wall_height = float(fort["wall_height"])
	wall_thickness = float(fort["wall_thickness"])
	_half_thickness = wall_thickness * 0.5
	tip_radius = float(fort["tip_platform_radius"])
	walk_half = float(walk["half_width"])
	_corner_blend = float(walk["corner_blend"])
	_make_outline(float(fort["half"]), float(fort["bastion_shoulder"]), float(fort["bastion_tip"]))
	_make_loop(float(walk["bin_size"]))
	_make_spots(spots)
	var rocks := _rasterise(field, ring, data["boulders"])
	_build_visuals(fort, spots, field, ring, rocks)
	return flow


# --- Wall walk ---------------------------------------------------------------

## The world point (x, z) of wall-walk place ([param s], [param lat]). s wraps round the loop.
## Example: walk_point(fort.spot_s(0), -walk_half) is the outer edge next to spot 0.
func walk_point(s: float, lat: float) -> Vector2:
	s = fposmod(s, perimeter_length)
	var k := edge_at(s)
	var f := s - _edge_s[k]
	return _edge_start[k] + _edge_dir[k] * f - _normal_at(k, f) * lat


## Unit direction away from the courtyard at wall-walk position [param s] (turns smoothly at corners).
## Example: a turret at s faces outward_at(s).
func outward_at(s: float) -> Vector2:
	s = fposmod(s, perimeter_length)
	var k := edge_at(s)
	return _normal_at(k, s - _edge_s[k])


## Unit direction of increasing s at wall-walk position [param s] (the edge's direction, no blending).
## Example: a soldier walking toward higher s moves along along_at(s) * speed.
func along_at(s: float) -> Vector2:
	return _edge_dir[edge_at(s)]


## Closest point on the wall's centre line to world point [param p] as (x, z, s).
## Example: var c := fort.closest_wall(Vector2(enemy.x, enemy.z)); var bin := fort.bin_of(c.z)
func closest_wall(p: Vector2) -> Vector3:
	var best := Vector3.ZERO
	var best_d := INF
	for k: int in _poly.size():
		var q := Geometry2D.get_closest_point_to_segment(p, _poly[k], _poly[(k + 1) % _poly.size()])
		var d := p.distance_squared_to(q)
		if d < best_d:
			best_d = d
			best = Vector3(q.x, q.y, _edge_s[k] + _poly[k].distance_to(q))
	return best


## The wall-walk bin (0 to bin_count - 1) holding position [param s]; s wraps round the loop.
## Example: troops_in_bin[fort.bin_of(s)].append(id)
func bin_of(s: float) -> int:
	return clampi(int(fposmod(s, perimeter_length) / bin_length), 0, bin_count - 1)


## Index of the centre-line edge holding position [param s] (edge k runs from vertex k to k + 1).
## Example: fort.edge_at(fort.spot_s(i))
func edge_at(s: float) -> int:
	s = fposmod(s, perimeter_length)
	var k := _bin_edge[bin_of(s)]
	while k < _poly.size() - 1 and s >= _edge_s[k + 1]:
		k += 1
	return k


## True when world point [param p] (x, z) is inside the wall's centre-line outline.
## Example: a climber that lands at p with is_inside_fort(p) is in the courtyard.
func is_inside_fort(p: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(p, _poly)


## How far ground point [param p] (x, z) is outside the nearest outer face of the wall or
## of a bastion-point platform, in metres; negative under the wall or a platform.
## Example: rocks may land where 0 <= face_gap(p) <= 12 and not is_inside_fort(p).
func face_gap(p: Vector2) -> float:
	return _nearest_face(p).z


# --- Build spots -------------------------------------------------------------

## Number of build spots (valid after build()).
func spot_count() -> int:
	return _spot_pos.size()


## World position of spot [param i] on the wall top (y = wall_height).
func spot_position(i: int) -> Vector3:
	return _spot_pos[i]


## The ground point (y = 0) just past the wall's outer face below spot [param i].
## Example: oil poured from spot i lands round spot_foot(i).
func spot_foot(i: int) -> Vector3:
	return _spot_foot[i]


## Wall-walk position s of spot [param i].
func spot_s(i: int) -> float:
	return _spot_s[i]


## Wall-walk lat of spot [param i] (negative: toward the outer edge).
func spot_lat(i: int) -> float:
	return _spot_lat[i]


## The wall-walk bins spot [param i]'s pad covers along s.
## Example: for b: int in fort.spot_bins(i): turrets_in_bin[b].append(i)
func spot_bins(i: int) -> PackedInt32Array:
	return _spot_bins[i]


## True when something stands on spot [param i] (as reported through set_spot_occupied()).
func is_spot_occupied(i: int) -> bool:
	return _spot_occupied[i] == 1


## Marks spot [param i] as taken or free. A taken spot is not highlighted on hover.
## Example: fort.set_spot_occupied(i, true) after building a turret on it.
func set_spot_occupied(i: int, occupied: bool) -> void:
	_spot_occupied[i] = 1 if occupied else 0
	if occupied and _hovered == i:
		_hovered = -1
	_pads.set_instance_color(i, _spot_color(i))


## Marks what stands on spot [param i] as damaged or whole. Hovering a taken spot whose
## turret is damaged shows it in the damaged colour; a whole one is not highlighted.
## Example: fort.set_spot_damaged(i, hp < max_hp)
func set_spot_damaged(i: int, damaged: bool) -> void:
	_spot_damaged[i] = 1 if damaged else 0
	if not damaged and _hovered == i and _spot_occupied[i] == 1:
		_hovered = -1
	_pads.set_instance_color(i, _spot_color(i))


## The spot under screen point [param screen_pos] seen through [param camera]:
## the ray is cut with the wall-top plane and the nearest spot within pick_radius
## wins. Returns -1 when there is none. Walls in front of a spot do not hide it.
## Example: var i := fort.spot_at_screen(get_viewport().get_camera_3d(), get_viewport().get_mouse_position())
func spot_at_screen(camera: Camera3D, screen_pos: Vector2) -> int:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if dir.y >= 0.0:
		return -1
	var t := (wall_height - origin.y) / dir.y
	if t < 0.0:
		return -1
	var hit := origin + dir * t
	var best := -1
	var best_d := _pick_radius * _pick_radius
	for i: int in _spot_pos.size():
		var d := Vector2(hit.x - _spot_pos[i].x, hit.z - _spot_pos[i].z).length_squared()
		if d < best_d:
			best_d = d
			best = i
	return best


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse = (event as InputEventMouseMotion).position
		_has_mouse = true
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed or _pads == null:
			return
		var camera := get_viewport().get_camera_3d()
		if camera == null:
			return
		var i := spot_at_screen(camera, button.position)
		if i >= 0:
			get_viewport().set_input_as_handled()
			spot_clicked.emit(i)


func _process(_delta: float) -> void:
	if not _has_mouse or _pads == null:
		return
	var camera := get_viewport().get_camera_3d()
	var i := -1
	if camera != null:
		i = spot_at_screen(camera, _mouse)
	if i >= 0 and _spot_occupied[i] == 1 and _spot_damaged[i] == 0:
		i = -1
	if i == _hovered:
		return
	var old := _hovered
	_hovered = i
	if old >= 0:
		_pads.set_instance_color(old, _spot_color(old))
	if i >= 0:
		_pads.set_instance_color(i, _spot_color(i))


func _spot_color(i: int) -> Color:
	if i == _hovered:
		return _damaged_color if _spot_damaged[i] == 1 else _hover_color
	return _occupied_color if _spot_occupied[i] == 1 else _pad_color


# --- Building ----------------------------------------------------------------

## Centre line of the fort: per corner the shoulder before it, the bastion point, the shoulder after it.
func _make_outline(half: float, shoulder: float, tip: float) -> void:
	for k: int in 4:
		var corner := _CORNER_SIGNS[k] * half
		var arrive := (corner - _CORNER_SIGNS[(k + 3) % 4] * half).normalized()
		var leave := (_CORNER_SIGNS[(k + 1) % 4] * half - corner).normalized()
		var point := corner + _CORNER_SIGNS[k] * tip
		_poly.append(corner - arrive * shoulder)
		_poly.append(point)
		_poly.append(corner + leave * shoulder)
		_vertex_is_tip.append_array(PackedByteArray([0, 1, 0]))
		_tips.append(point)


## Edges, their s ranges and outward normals, and the bin -> edge table.
func _make_loop(bin_size: float) -> void:
	var m := _poly.size()
	var area := 0.0
	for k: int in m:
		area += _poly[k].cross(_poly[(k + 1) % m])
	var turn := signf(area)  # the interior is left of travel when area > 0 (x right, z up)
	_edge_s.resize(m + 1)
	_edge_s[0] = 0.0
	for k: int in m:
		var a := _poly[k]
		var b := _poly[(k + 1) % m]
		var dir := (b - a).normalized()
		_edge_start.append(a)
		_edge_dir.append(dir)
		_edge_out.append(Vector2(dir.y, -dir.x) * turn)
		_edge_s[k + 1] = _edge_s[k] + a.distance_to(b)
	perimeter_length = _edge_s[m]
	bin_count = maxi(roundi(perimeter_length / bin_size), 1)
	bin_length = perimeter_length / bin_count
	_bin_edge.resize(bin_count)
	var edge := 0
	for b: int in bin_count:
		while edge < m - 1 and b * bin_length >= _edge_s[edge + 1]:
			edge += 1
		_bin_edge[b] = edge


## Outward normal at f metres along edge k, blended with the neighbouring edge within corner_blend of a vertex.
func _normal_at(k: int, f: float) -> Vector2:
	var m := _poly.size()
	var length := _edge_s[k + 1] - _edge_s[k]
	var nrm := _edge_out[k]
	if f < _corner_blend:
		nrm = _edge_out[(k - 1 + m) % m].lerp(nrm, 0.5 + 0.5 * f / _corner_blend)
	elif length - f < _corner_blend:
		nrm = nrm.lerp(_edge_out[(k + 1) % m], 0.5 - 0.5 * (length - f) / _corner_blend)
	return nrm.normalized()


## Spots in increasing s: per edge evenly spaced at least `spacing` apart, kept
## tip_margin from a bastion point and corner_margin from any other corner, and
## one on each bastion point.
func _make_spots(spots: Dictionary) -> void:
	var spacing := float(spots["spacing"])
	var corner_margin := float(spots["corner_margin"])
	var tip_margin := float(spots["tip_margin"])
	var lat := float(spots["lat"])
	var foot_out := float(spots["foot_out"])
	var half_pad := float((spots["pad_size"] as Array)[0]) * 0.5
	var m := _poly.size()
	for k: int in m:
		if _vertex_is_tip[k] == 1:
			_add_spot(_edge_s[k], float(spots["tip_lat"]), foot_out, half_pad)
		var m0 := tip_margin if _vertex_is_tip[k] == 1 else corner_margin
		var m1 := tip_margin if _vertex_is_tip[(k + 1) % m] == 1 else corner_margin
		var usable := _edge_s[k + 1] - _edge_s[k] - m0 - m1
		if usable < 0.0:
			continue
		var count := floori(usable / spacing) + 1
		for i: int in count:
			var d := m0 + (usable * i / (count - 1) if count > 1 else usable * 0.5)
			_add_spot(_edge_s[k] + d, lat, foot_out, half_pad)


func _add_spot(s: float, lat: float, foot_out: float, half_pad: float) -> void:
	var p := walk_point(s, lat)
	_spot_pos.append(Vector3(p.x, wall_height, p.y))
	# The foot: foot_out past the nearest outer face (the wall, or the platform round a point).
	var probe := walk_point(s, -(_half_thickness + foot_out))
	var face := _wall_face_point(probe)
	var foot := face + (probe - face).normalized() * foot_out
	_spot_foot.append(Vector3(foot.x, 0.0, foot.y))
	_spot_s.append(s)
	_spot_lat.append(lat)
	var bins := PackedInt32Array()
	for b: int in range(floori((s - half_pad) / bin_length), floori((s + half_pad) / bin_length) + 1):
		bins.append(posmod(b, bin_count))
	_spot_bins.append(bins)
	_spot_occupied.append(0)
	_spot_damaged.append(0)


## Nearest point on the outer face of the wall (band of wall_thickness round the
## centre line) or of a bastion-point platform, as (x, z, gap); gap is the distance
## outside that face, negative inside it.
func _nearest_face(p: Vector2) -> Vector3:
	var c := closest_wall(p)
	var q := Vector2(c.x, c.y)
	var gap := p.distance_to(q) - _half_thickness
	var face := q + (p - q).normalized() * _half_thickness
	for t: Vector2 in _tips:
		var g := p.distance_to(t) - tip_radius
		if g < gap:
			gap = g
			face = t + (p - t).normalized() * tip_radius
	return Vector3(face.x, face.y, gap)


## What FlowField.compute asks for: the outer-face point nearest to p.
func _wall_face_point(p: Vector2) -> Vector2:
	var f := _nearest_face(p)
	return Vector2(f.x, f.y)


## Fills and computes [member flow]; returns the centres of the rock cells (for the visuals).
func _rasterise(field: Dictionary, ring: Dictionary, boulders: Array) -> PackedVector2Array:
	var cell := float(field["flow_cell"])
	var half := float(field["half"])
	var margin := float(field["wall_margin"])
	flow = FlowField.new(-half, cell, ceili(2.0 * half / cell))
	var reach := 0.0  # no wall cell lies farther than this from the centre
	for v: Vector2 in _poly:
		reach = maxf(reach, v.length())
	reach += maxf(_half_thickness, tip_radius) + margin + cell
	var rocks := PackedVector2Array()
	for cz: int in flow.cells_per_side:
		for cx: int in flow.cells_per_side:
			var p := flow.cell_center(cx, cz)
			if p.length() < reach and (is_inside_fort(p) or _nearest_face(p).z < margin):
				flow.set_cell(cx, cz, FlowField.WALL)
			elif _is_rock(p, ring, boulders):
				flow.set_cell(cx, cz, FlowField.ROCK)
				rocks.append(p)
	flow.compute(_wall_face_point, float(field["foot_offset"]))
	return rocks


func _is_rock(p: Vector2, ring: Dictionary, boulders: Array) -> bool:
	var r := p.length()
	var a := atan2(p.y, p.x)
	var wobble := float(ring["wobble"])
	var inner := float(ring["inner"]) + wobble * _waves(ring["inner_waves"], a)
	var outer := float(ring["outer"]) + wobble * _waves(ring["outer_waves"], a)
	if r >= inner and r <= outer:
		var in_pass := false
		for side_deg: float in ring["side_angles_deg"]:
			for off_deg: float in ring["pass_offsets_deg"]:
				if absf(wrapf(a - deg_to_rad(side_deg + off_deg), -PI, PI)) * r < float(ring["pass_half_width"]):
					in_pass = true
		if not in_pass:
			return true
	for b: Array in boulders:
		var ang := deg_to_rad(float(b[1]))
		if p.distance_to(Vector2(cos(ang), sin(ang)) * float(b[0])) < float(b[2]):
			return true
	return false


## Sum of amplitude * sin(frequency * a + phase) over [frequency, amplitude, phase] rows.
func _waves(rows: Array, a: float) -> float:
	var sum := 0.0
	for row: Array in rows:
		sum += float(row[1]) * sin(float(row[0]) * a + float(row[2]))
	return sum


# --- Visuals -----------------------------------------------------------------

func _build_visuals(fort: Dictionary, spots: Dictionary, field: Dictionary, ring: Dictionary,
		rocks: PackedVector2Array) -> void:
	var ground := PlaneMesh.new()
	ground.size = Vector2.ONE * 2.0 * float(field["half"])
	_add_mesh(ground, _material(GameData.color_from(field["sand_color"]), false), Transform3D.IDENTITY)

	var half := float(fort["half"])
	var court_h := float(fort["courtyard_height"])
	var court := BoxMesh.new()
	court.size = Vector3(2.0 * half, court_h, 2.0 * half)
	_add_mesh(court, _material(GameData.color_from(fort["courtyard_color"]), false),
			Transform3D(Basis(), Vector3(0.0, court_h * 0.5, 0.0)))

	# Walls: a box per edge and a round joint at each shoulder; a taller round platform on each point.
	var wall_mat := _material(GameData.color_from(fort["wall_color"]), false)
	var tip_mat := _material(GameData.color_from(fort["tip_color"]), false)
	var joint := CylinderMesh.new()
	joint.top_radius = _half_thickness
	joint.bottom_radius = _half_thickness
	joint.height = wall_height
	var platform := CylinderMesh.new()
	platform.top_radius = tip_radius
	platform.bottom_radius = tip_radius
	platform.height = wall_height + _Z_LIFT
	for k: int in _poly.size():
		var a := _poly[k]
		var length := _edge_s[k + 1] - _edge_s[k]
		var box := BoxMesh.new()
		box.size = Vector3(length, wall_height, wall_thickness)
		var mid := a + _edge_dir[k] * length * 0.5
		_add_mesh(box, wall_mat, Transform3D(Basis(Vector3.UP, -_edge_dir[k].angle()),
				Vector3(mid.x, wall_height * 0.5, mid.y)))
		if _vertex_is_tip[k] == 1:
			_add_mesh(platform, tip_mat, Transform3D(Basis(), Vector3(a.x, (wall_height + _Z_LIFT) * 0.5, a.y)))
		else:
			_add_mesh(joint, wall_mat, Transform3D(Basis(), Vector3(a.x, wall_height * 0.5, a.y)))

	# Merlons along the outer edge, following the wall walk round the corners.
	var merlon_size := GameData.vector3_from(fort["merlon_size"])
	var merlon := BoxMesh.new()
	merlon.size = merlon_size
	var count := floori(perimeter_length / float(fort["merlon_spacing"]))
	var merlons := _multimesh(merlon, _material(GameData.color_from(fort["merlon_color"]), false), count, false)
	var merlon_lat := -(_half_thickness - merlon_size.z * 0.5)
	for i: int in count:
		var s := (i + 0.5) * perimeter_length / count
		var p := walk_point(s, merlon_lat)
		merlons.set_instance_transform(i, Transform3D(_facing(outward_at(s)),
				Vector3(p.x, wall_height + _Z_LIFT + merlon_size.y * 0.5, p.y)))

	# Spot pads, coloured per instance (pad, hover, occupied).
	_pick_radius = float(spots["pick_radius"])
	_pad_color = GameData.color_from(spots["color"])
	_hover_color = GameData.color_from(spots["hover_color"])
	_occupied_color = GameData.color_from(spots["occupied_color"])
	_damaged_color = GameData.color_from(spots["damaged_color"])
	var pad_size := GameData.vector3_from(spots["pad_size"])
	var pad := BoxMesh.new()
	pad.size = pad_size
	_pads = _multimesh(pad, _material(Color.WHITE, true), spot_count(), true)
	for i: int in spot_count():
		var p := _spot_pos[i]
		_pads.set_instance_transform(i, Transform3D(_facing(outward_at(_spot_s[i])),
				Vector3(p.x, wall_height + 2.0 * _Z_LIFT + pad_size.y * 0.5, p.z)))
		_pads.set_instance_color(i, _pad_color)

	# Rocks: one box per rock cell, heights and shades from the ring's seed.
	var rock := BoxMesh.new()
	rock.size = Vector3(flow.cell_size, 1.0, flow.cell_size)
	var rock_mm := _multimesh(rock, _material(Color.WHITE, true), rocks.size(), true)
	var rock_color := GameData.color_from(ring["color"])
	var shades: Array = ring["shade_range"]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(ring["seed"])
	for i: int in rocks.size():
		var h := rng.randf_range(float(ring["min_height"]), float(ring["max_height"]))
		rock_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(1.0, h, 1.0)),
				Vector3(rocks[i].x, h * 0.5, rocks[i].y)))
		var shade := rng.randf_range(float(shades[0]), float(shades[1]))
		rock_mm.set_instance_color(i, Color(rock_color.r * shade, rock_color.g * shade, rock_color.b * shade))


## Basis turning local +Z toward [param out] (x, z) about the vertical axis.
func _facing(out: Vector2) -> Basis:
	return Basis(Vector3.UP, atan2(out.x, out.y))


func _material(color: Color, per_instance_color: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	mat.vertex_color_use_as_albedo = per_instance_color
	mat.vertex_color_is_srgb = per_instance_color
	return mat


func _add_mesh(mesh: Mesh, material: Material, xform: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.transform = xform
	add_child(mi)


func _multimesh(mesh: Mesh, material: Material, count: int, colors: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.mesh = mesh
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	add_child(mmi)
	return mm
