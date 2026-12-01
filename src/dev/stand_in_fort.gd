class_name StandInFort
extends Node3D
## Stand-in star fort for the swarm bench (story 001 only; story 002 replaces it).
##
## Builds a square fort with a bastion on each corner and a rocky ring with passes
## and boulders around it, all from assets/data/stand_in_fort.json: the wall and
## rock cells are rasterised into a FlowField (computed here) and a few boxes
## make the wall and the rocks visible. This is what a map builder hands the
## Swarm: build() returns the computed FlowField and wall_height says where a climber is over.
##
## Example:
##   var flow := $StandInFort.build(GameData.load_json("res://assets/data/stand_in_fort.json"))
##   swarm.setup(flow, $StandInFort.wall_height, enemies, params)

## Height of the wall top in metres (valid after build()).
var wall_height := 0.0
## The computed flow field (valid after build()).
var flow: FlowField

var _poly := PackedVector2Array()
var _half_thickness := 0.0
var _rocks := PackedVector2Array()


## Builds the fort from [param data] and returns its FlowField (null after push_error on bad data).
func build(data: Dictionary) -> FlowField:
	if not GameData.require(data, ["half", "bastion_shoulder", "bastion_tip", "wall_height", "wall_thickness",
			"wall_color", "foot_offset", "wall_margin", "keep_radius", "field_half", "flow_cell", "rock_ring", "boulders"],
			"stand_in_fort.json"):
		return null
	var ring: Dictionary = data["rock_ring"]
	if not GameData.require(ring, ["inner", "outer", "wobble", "pass_offsets_deg", "pass_half_width",
			"side_angles_deg", "color", "min_height", "max_height"], "stand_in_fort.json rock_ring"):
		return null
	wall_height = float(data["wall_height"])
	_half_thickness = float(data["wall_thickness"]) * 0.5
	_poly = _fort_polygon(float(data["half"]), float(data["bastion_shoulder"]), float(data["bastion_tip"]))
	var cell := float(data["flow_cell"])
	var field_half := float(data["field_half"])
	flow = FlowField.new(-field_half, cell, int(ceil(2.0 * field_half / cell)))
	var keep_r := float(data["keep_radius"])
	var margin := float(data["wall_margin"])
	for cz: int in flow.cells_per_side:
		for cx: int in flow.cells_per_side:
			var p := flow.cell_center(cx, cz)
			if p.length() < keep_r:
				if Geometry2D.is_point_in_polygon(p, _poly) or p.distance_to(_closest_on_poly(p)) < _half_thickness + margin:
					flow.set_cell(cx, cz, FlowField.WALL)
					continue
			if _is_rock(p, ring, data["boulders"]):
				flow.set_cell(cx, cz, FlowField.ROCK)
				_rocks.append(p)
	flow.compute(_wall_face_point, float(data["foot_offset"]))
	_build_visuals(GameData.color_from(data["wall_color"]), GameData.color_from(ring["color"]),
			cell, float(ring["min_height"]), float(ring["max_height"]))
	return flow


## Outline of the fort, counter-clockwise: per corner the shoulder before it, the point, the shoulder after it.
func _fort_polygon(half: float, shoulder: float, tip: float) -> PackedVector2Array:
	var corners := [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
	var arrive := [Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0)]
	var leave := [Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0), Vector2(0, 1)]
	var pts := PackedVector2Array()
	for k: int in 4:
		var sg: Vector2 = corners[k]
		var c := sg * half
		pts.append(c - (arrive[k] as Vector2) * shoulder)
		pts.append(c + sg * tip)
		pts.append(c + (leave[k] as Vector2) * shoulder)
	return pts


func _closest_on_poly(p: Vector2) -> Vector2:
	var best := Vector2.ZERO
	var best_d := INF
	for k: int in _poly.size():
		var q := Geometry2D.get_closest_point_to_segment(p, _poly[k], _poly[(k + 1) % _poly.size()])
		var d := p.distance_squared_to(q)
		if d < best_d:
			best_d = d
			best = q
	return best


## The point on the wall's outer face nearest to p (what FlowField.compute asks for).
func _wall_face_point(p: Vector2) -> Vector2:
	var q := _closest_on_poly(p)
	return q + (p - q).normalized() * _half_thickness


func _is_rock(p: Vector2, ring: Dictionary, boulders: Array) -> bool:
	var r := p.length()
	var a := atan2(p.y, p.x)
	var w := float(ring["wobble"])
	var inner := float(ring["inner"]) + w * sin(a * 5.0) + 0.5 * w * sin(a * 13.0 + 1.0)
	var outer := float(ring["outer"]) + w * sin(a * 7.0 + 2.0)
	if r >= inner and r <= outer:
		var in_pass := false
		for side_deg: float in ring["side_angles_deg"]:
			for off_deg: float in ring["pass_offsets_deg"]:
				var da := wrapf(a - deg_to_rad(side_deg + off_deg), -PI, PI)
				if absf(da) * r < float(ring["pass_half_width"]):
					in_pass = true
		if not in_pass:
			return true
	for b: Array in boulders:
		var ang := deg_to_rad(float(b[1]))
		if p.distance_to(Vector2(cos(ang), sin(ang)) * float(b[0])) < float(b[2]):
			return true
	return false


func _build_visuals(wall_color: Color, rock_color: Color, cell: float, min_h: float, max_h: float) -> void:
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = wall_color
	wall_mat.roughness = 0.9
	var thickness := _half_thickness * 2.0
	for k: int in _poly.size():
		var a := _poly[k]
		var b := _poly[(k + 1) % _poly.size()]
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(a.distance_to(b), wall_height, thickness)
		mesh.material = wall_mat
		box.mesh = mesh
		var mid := (a + b) * 0.5
		box.position = Vector3(mid.x, wall_height * 0.5, mid.y)
		box.rotation.y = -atan2(b.y - a.y, b.x - a.x)
		add_child(box)
		var joint := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = _half_thickness
		cyl.bottom_radius = _half_thickness
		cyl.height = wall_height
		cyl.material = wall_mat
		joint.mesh = cyl
		joint.position = Vector3(a.x, wall_height * 0.5, a.y)
		add_child(joint)
	var rock_mat := StandardMaterial3D.new()
	rock_mat.vertex_color_use_as_albedo = true
	rock_mat.roughness = 1.0
	var rock_mesh := BoxMesh.new()
	rock_mesh.size = Vector3(cell, 1.0, cell)
	rock_mesh.material = rock_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = rock_mesh
	mm.instance_count = _rocks.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	for i: int in _rocks.size():
		var h := rng.randf_range(min_h, max_h)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(1.0, h, 1.0)), Vector3(_rocks[i].x, h * 0.5, _rocks[i].y)))
		mm.set_instance_color(i, rock_color * rng.randf_range(0.8, 1.1))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
