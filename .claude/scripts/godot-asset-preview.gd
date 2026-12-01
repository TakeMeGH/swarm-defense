extends SceneTree
## Renders one imported 3D model and saves one PNG, for /blender-godot-asset.
##
## Usage, from the project root, windowed (never --headless, which skips rendering):
##
##   godot --path . --windowed --resolution 1280x720 -s res://.claude/scripts/godot-asset-preview.gd -- res://assets/art/models/x.glb --role=structure --view=front --out=production/qa/evidence/asset-x/02-godot-front.png
##
## Options after `--`:
##   <model>            res:// path to a .glb or .tscn (required)
##   --out=<png>        where to save, relative to the project root or absolute (required)
##   --view=front|three_quarter   default front; front looks at Vector3.MODEL_FRONT (+Z)
##   --role=<role>      printed back only; the skill decides what the image must show
##   --crowd=<n>        also draw n copies of the model's first mesh through a MultiMesh,
##                      in a grid behind it (the swarm path)
##   --frames=<n>       frames to render before capturing, default 30
##
## The scene: a sky-coloured background, a sun with shadows, a sand ground at
## y = 0, and a 1 m grey reference cube 0.5 m beyond the asset's left side (+X,
## Vector3.MODEL_LEFT), set behind the asset's rear plane.
##
## OBSERVATIONS, NEVER VERDICTS (CLAUDE.md, "Helpers in .claude/scripts/").
## Prints `saved <path> <w>x<h> distinct_colours=<n of 64 samples>` (one colour
## means a blank frame), plus `multimesh instances=<n>` with --crowd, or
## `NOT_SAVED <reason>`. Exit 0 saved, 1 not saved, 2 bad arguments.

var _model := ""
var _out := ""
var _view := "front"
var _role := "-"
var _crowd := 0
var _frames := 30


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): _out = a.substr(6)
		elif a.begins_with("--view="): _view = a.substr(7)
		elif a.begins_with("--role="): _role = a.substr(7)
		elif a.begins_with("--crowd="): _crowd = a.substr(8).to_int()
		elif a.begins_with("--frames="): _frames = maxi(1, a.substr(9).to_int())
		elif not a.begins_with("--"): _model = a
	if _model == "" or _out == "":
		printerr("godot-asset-preview: need <model> and --out=<png> after `--`.")
		quit(2)
		return
	if not _out.is_absolute_path():
		_out = ProjectSettings.globalize_path("res://" + _out)
	var packed := load(_model) as PackedScene
	if packed == null:
		print("NOT_SAVED\t%s\tcannot load as PackedScene (imported?)" % _model)
		quit(1)
		return
	# Deferred: during _initialize() the root is not inside the tree yet, so
	# global transforms and look_at_from_position() would fail.
	_start.call_deferred(packed)


func _start(packed: PackedScene) -> void:
	if not _build(packed):
		return
	await _capture()


## Builds the preview world. Returns false (after quitting) when it cannot.
func _build(packed: PackedScene) -> bool:
	var world := Node3D.new()
	root.add_child(world)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.76, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-55, 35, 0)
	world.add_child(sun)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200, 200)
	ground.mesh = plane
	ground.material_override = _flat(Color(0.84, 0.74, 0.52))
	world.add_child(ground)

	var inst := packed.instantiate()
	world.add_child(inst)
	var box := _bounds(inst)
	var first_mesh := _first_mesh(inst)

	var ref := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	ref.mesh = cube
	ref.material_override = _flat(Color(0.55, 0.55, 0.58))
	# Beside the asset's left (+X) and behind its rear plane, so it never stands
	# between the camera and the asset in the three-quarter view.
	ref.position = Vector3(box.end.x + 0.5 + 0.5, 0.5, box.position.z - 0.5)
	world.add_child(ref)
	var frame := box.merge(AABB(ref.position - Vector3(0.5, 0.5, 0.5), Vector3.ONE))

	if _crowd > 0:
		if first_mesh == null:
			print("NOT_SAVED\t%s\t--crowd given but the model has no MeshInstance3D" % _model)
			quit(1)
			return false
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = first_mesh
		mm.instance_count = _crowd
		var cols := int(ceil(sqrt(float(_crowd))))
		var step := maxf(box.size.x, box.size.z) * 1.6
		for i in _crowd:
			var x := (float(i % cols) - (cols - 1) * 0.5) * step
			var z := box.position.z - step * (1.0 + float(i / cols))
			mm.set_instance_transform(i, Transform3D(Basis(), Vector3(x, 0, z)))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		world.add_child(mmi)
		frame = frame.merge(mmi.get_aabb())
		print("multimesh\tinstances=%d\tmesh=%s\tsurfaces=%d" % [_crowd, first_mesh.get_class(), first_mesh.get_surface_count()])

	var cam := Camera3D.new()
	cam.fov = 40.0
	world.add_child(cam)
	var dir := Vector3(0, 0.25, 1) if _view == "front" else Vector3(0.7, 0.45, 0.7)
	var centre := frame.get_center()
	var radius := frame.size.length() * 0.5
	var dist := radius / sin(deg_to_rad(cam.fov * 0.5)) * 1.1
	cam.look_at_from_position(centre + dir.normalized() * dist, centre, Vector3.UP)
	cam.current = true
	print("preview\tmodel=%s\trole=%s\tview=%s\tasset_size=%.3f,%.3f,%.3f" % [_model, _role, _view, box.size.x, box.size.y, box.size.z])
	return true


func _capture() -> void:
	for i in _frames:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		print("NOT_SAVED\t%s\tviewport image is empty (headless?)" % _out)
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out.get_base_dir())
	var err := img.save_png(_out)
	if err != OK:
		print("NOT_SAVED\t%s\tsave_png error %d" % [_out, err])
		quit(1)
		return
	print("saved\t%s\t%dx%d\tdistinct_colours=%d" % [_out, img.get_width(), img.get_height(), _distinct(img)])
	quit(0)


## Distinct colours among an 8 x 8 grid of samples: 1 means a blank frame.
func _distinct(img: Image) -> int:
	var seen := {}
	for gy in 8:
		for gx in 8:
			var c := img.get_pixel(int((gx + 0.5) * img.get_width() / 8.0), int((gy + 0.5) * img.get_height() / 8.0))
			seen[c.to_html(false)] = true
	return seen.size()


## World-space bounds of every visible mesh under `node`.
func _bounds(node: Node) -> AABB:
	var out := AABB()
	var has := false
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var mi := n as MeshInstance3D
			var g := mi.global_transform * mi.get_aabb()
			out = g if not has else out.merge(g)
			has = true
		stack.append_array(n.get_children())
	return out if has else AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)


func _first_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		return (node as MeshInstance3D).mesh
	for c in node.get_children():
		var m := _first_mesh(c)
		if m:
			return m
	return null


func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m
