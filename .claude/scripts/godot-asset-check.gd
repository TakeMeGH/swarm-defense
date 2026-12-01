extends SceneTree
## Prints what Godot built from an imported 3D model, for /blender-godot-asset.
##
## Usage, from the project root, after `godot --headless --path . --import`:
##
##   godot --headless --path . -s res://.claude/scripts/godot-asset-check.gd -- res://assets/art/models/x.glb [res://src/gameplay/fort/x.tscn]
##
## OBSERVATIONS, NEVER VERDICTS (CLAUDE.md, "Helpers in .claude/scripts/"). It
## prints what is there. Whether a size, count, shape or body is right for the
## asset stays with the skill, which knows the role and the budget.
##
## Output, tab-separated, per path given:
##   asset             <path>  root=<class>  nodes=<n>
##   inherits          <path>  base=<base scene path | ->          (.tscn only)
##   node              <path>  <node path>  <class>  [surfaces=<n> tris=<n> materials=<a,b>] [shape=<class> points=<n>]
##   bounds            <path>  size=<x>,<y>,<z>  min_y=<y>  centre_xz=<x>,<z>   (visible meshes only)
##   totals            <path>  meshes=<n>  surfaces=<n>  tris=<n>  bodies=<classes|->  shapes=<classes|->
##   multimesh_source  <path>  mesh=<class|->  surfaces=<n>  tris=<n>
##       The mesh a MultiMesh gets by instantiating the scene and taking the
##       first MeshInstance3D's mesh (asset-import.md § Getting a mesh for a MultiMesh).
##   NOT_LOADED        <path>  <reason>
## A path that cannot be loaded prints NOT_LOADED and nothing else, so it can
## never look like an asset with no meshes and no collision.
## Exit 0 when every path loaded, 1 when any did not, 2 when none was given.


func _initialize() -> void:
	var paths := OS.get_cmdline_user_args()
	if paths.is_empty():
		printerr("godot-asset-check: no paths given. Pass res:// paths after `--`.")
		quit(2)
		return
	var failed := 0
	for path in paths:
		if not _check(path):
			failed += 1
	quit(1 if failed > 0 else 0)


## Loads one scene or model and prints its rows. Returns false when it could not load.
func _check(path: String) -> bool:
	if not ResourceLoader.exists(path):
		print("NOT_LOADED\t%s\tno such resource (run `godot --headless --path . --import` first?)" % path)
		return false
	var packed := load(path) as PackedScene
	if packed == null:
		print("NOT_LOADED\t%s\tnot a PackedScene" % path)
		return false
	var inst := packed.instantiate()
	if inst == null:
		print("NOT_LOADED\t%s\tinstantiate() returned null" % path)
		return false

	var rows: Array[String] = []
	var stats := {
		"nodes": 0, "meshes": 0, "surfaces": 0, "tris": 0,
		"bodies": PackedStringArray(), "shapes": PackedStringArray(),
		"aabb": AABB(), "has_aabb": false, "first_mesh": null,
	}
	_walk(inst, inst, Transform3D.IDENTITY, path, rows, stats)

	print("asset\t%s\troot=%s\tnodes=%d" % [path, inst.get_class(), stats.nodes])
	if path.ends_with(".tscn"):
		print("inherits\t%s\tbase=%s" % [path, _base_of(packed)])
	for r in rows:
		print(r)
	if stats.has_aabb:
		var b: AABB = stats.aabb
		print("bounds\t%s\tsize=%.3f,%.3f,%.3f\tmin_y=%.3f\tcentre_xz=%.3f,%.3f" % [
			path, b.size.x, b.size.y, b.size.z, b.position.y, b.get_center().x, b.get_center().z])
	else:
		print("bounds\t%s\tsize=-\tmin_y=-\tcentre_xz=-" % path)
	print("totals\t%s\tmeshes=%d\tsurfaces=%d\ttris=%d\tbodies=%s\tshapes=%s" % [
		path, stats.meshes, stats.surfaces, stats.tris,
		_list(stats.bodies), _list(stats.shapes)])
	var fm: Mesh = stats.first_mesh
	if fm:
		print("multimesh_source\t%s\tmesh=%s\tsurfaces=%d\ttris=%d" % [
			path, fm.get_class(), fm.get_surface_count(), _tris(fm)])
	else:
		print("multimesh_source\t%s\tmesh=-\tsurfaces=0\ttris=0" % path)
	inst.free()
	return true


## Depth-first, in scene order, so the rows read like the scene tree. `parent_xf`
## is the transform from the scene root down to the parent: it is accumulated by
## hand because nodes are not inside the tree during `_initialize()`, where
## `global_transform` returns identity with an error.
func _walk(node: Node, top: Node, parent_xf: Transform3D, path: String, rows: Array[String], stats: Dictionary) -> void:
	stats.nodes += 1
	var xf := parent_xf
	if node is Node3D and node != top:
		xf = parent_xf * (node as Node3D).transform
	var line := "node\t%s\t%s\t%s" % [path, top.get_path_to(node), node.get_class()]
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		var mi := node as MeshInstance3D
		var m := mi.mesh
		var mats := PackedStringArray()
		for i in m.get_surface_count():
			var mat := mi.get_active_material(i)
			mats.append(mat.resource_name if mat and mat.resource_name != "" else ("unnamed" if mat else "-"))
		var t := _tris(m)
		line += "\tsurfaces=%d tris=%d materials=%s" % [m.get_surface_count(), t, ",".join(mats)]
		stats.meshes += 1
		stats.surfaces += m.get_surface_count()
		stats.tris += t
		var g := xf * mi.get_aabb()
		stats.aabb = g if not stats.has_aabb else (stats.aabb as AABB).merge(g)
		stats.has_aabb = true
		if stats.first_mesh == null:
			stats.first_mesh = m
	elif node is CollisionShape3D:
		var s := (node as CollisionShape3D).shape
		var cls := s.get_class() if s else "-"
		line += "\tshape=%s" % cls
		if s is ConvexPolygonShape3D:
			line += " points=%d" % (s as ConvexPolygonShape3D).points.size()
		elif s is ConcavePolygonShape3D:
			line += " points=%d" % (s as ConcavePolygonShape3D).get_faces().size()
		stats.shapes.append(cls)
	if node is CollisionObject3D:
		stats.bodies.append(node.get_class())
	rows.append(line)
	for c in node.get_children():
		_walk(c, top, xf, path, rows, stats)


func _tris(m: Mesh) -> int:
	return int(m.get_faces().size() / 3.0)


func _list(a: PackedStringArray) -> String:
	return ",".join(a) if a.size() > 0 else "-"


## The scene an inherited .tscn is built on, or "-".
func _base_of(packed: PackedScene) -> String:
	var state := packed.get_state()
	var base := state.get_base_scene_state()
	if base and base.get_path() != "":
		return base.get_path()
	if state.get_node_count() > 0:
		var ps := state.get_node_instance(0)
		if ps:
			return ps.resource_path
	return "-"
