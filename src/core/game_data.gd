class_name GameData
extends RefCounted
## Reads gameplay data files (JSON under res://assets/data/) and converts their
## number lists to engine types. Fails loudly: a missing or malformed file or a
## missing key calls push_error and returns an empty result, so a bad data file
## is seen at load, not as a wrong number in the middle of a fight.
##
## Thread safety: static and stateless, safe to call from any thread.
##
## Example:
##   var enemies := GameData.load_json("res://assets/data/enemies.json")
##   if enemies.is_empty():
##       return
##   var size := GameData.vector3_from(enemies["kinds"][0]["size"])


## Parses the JSON file at [param path] into a Dictionary. Returns an empty
## Dictionary (after push_error) if the file is missing or is not a JSON object.
static func load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("GameData: data file not found: %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		push_error("GameData: %s is not valid JSON or its top level is not an object" % path)
		return {}
	return parsed as Dictionary


## True when [param data] is a Dictionary holding every key in [param keys].
## Otherwise calls push_error naming [param context] and the missing keys.
## Example: GameData.require(kind, ["hp", "speed"], "enemies.json kind")
static func require(data: Variant, keys: Array, context: String) -> bool:
	if not data is Dictionary:
		push_error("GameData: %s is not an object" % context)
		return false
	var missing: Array[String] = []
	for key: String in keys:
		if not (data as Dictionary).has(key):
			missing.append(key)
	if not missing.is_empty():
		push_error("GameData: %s is missing %s" % [context, ", ".join(missing)])
		return false
	return true


## [x, y, z] number list to Vector3.
static func vector3_from(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


## [r, g, b] number list to an opaque Color.
static func color_from(values: Array) -> Color:
	return Color(float(values[0]), float(values[1]), float(values[2]))


## A primitive mesh of [param shape] ("box", "cylinder" or "sphere") fitting [param size]
## in metres (a cylinder's or sphere's diameter is size.x, its height size.y). Returns
## null after push_error for any other shape.
## Example: var barrel := GameData.mesh_from("cylinder", Vector3(0.6, 1.8, 0.6))
static func mesh_from(shape: String, size: Vector3) -> PrimitiveMesh:
	match shape:
		"box":
			var box := BoxMesh.new()
			box.size = size
			return box
		"cylinder":
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = size.x * 0.5
			cylinder.bottom_radius = size.x * 0.5
			cylinder.height = size.y
			return cylinder
		"sphere":
			var sphere := SphereMesh.new()
			sphere.radius = size.x * 0.5
			sphere.height = size.y
			return sphere
	push_error("GameData: unknown mesh shape '%s' (box, cylinder or sphere)" % shape)
	return null
