class_name WallFootKind
extends TurretKind
## A turret kind that works the foot of the wall right below its spot (story 006;
## design/game-brief.md Hooks and Features item 5: wall-foot tools). It reaches only the
## ground within [member TurretKind.radius] of the spot's foot point (FortMap.spot_foot,
## just past the wall's outer face) and it hangs out over the wall's outer edge: its head
## stands mount_in metres short of the foot point, on the line from the pad to it (the
## same place on a wall spot and on a bastion point, whose platform reaches farther),
## turned outward by TurretSlots, and holds a pivot node pivot_height above it whose
## parts the kind tips or swings with a tween (OilCauldron's pot, WallBlades' arm).
## It never acts itself: OilCauldron and WallBlades extend it.
##
## turrets.json keys on top of TurretKind's common ones: radius and damage; in the model,
## mount_in, pivot_height and pivot (a list of parts like head's).
##
## Thread safety: main thread only.
##
## Example (in an extending kind):
##   func setup(index: int, hotkey: String, entry: Variant, _projectiles: Projectiles) -> bool:
##       return _read_wall_foot(index, hotkey, entry, ["min_height"])
##   ...
##   var pivot: Node3D = _pivots[spot]   # the node to tip or swing on that spot

## Model part group of the parts under the pivot.
const _PART_PIVOT := 2

## The pivot node of this kind's turret per spot (spot -> Node3D), set by build(). An
## entry outlives a smashed turret until the spot is built again; act() is only called
## for spots holding this kind, so it reads only live ones.
var _pivots := {}
var _mount_in := 0.0
var _pivot_height := 0.0


## Builds the model like TurretKind.build(), then moves the head out toward the foot point
## of [param spot] to mount_in metres short of it and hangs the pivot node with its parts
## pivot_height above the head. Returns the head.
func build(root: Node3D, slots: TurretSlots, spot: int) -> Node3D:
	var head := super.build(root, slots, spot)
	var to_foot := slots.fort.spot_foot(spot) - slots.fort.spot_position(spot)
	to_foot.y = 0.0
	var reach := to_foot.length()
	if reach > 0.0:
		head.position += to_foot / reach * maxf(reach - _mount_in, 0.0)
	var pivot := Node3D.new()
	pivot.position = Vector3(0.0, _pivot_height, 0.0)
	head.add_child(pivot)
	_add_meshes(pivot, _PART_PIVOT)
	_pivots[spot] = pivot
	return head


## Reads the common keys (TurretKind._read_common), radius and damage, and the model's
## mount_in, pivot_height and pivot parts, after checking that [param entry] also holds
## [param keys] (the extending kind's own). Returns false after push_error.
func _read_wall_foot(index: int, hotkey: String, entry: Variant, keys: Array) -> bool:
	if not _read_common(index, hotkey, entry, ["radius", "damage"] + keys):
		return false
	var context := "turrets.json kind " + hotkey
	var model: Dictionary = data["model"]
	if not GameData.require(model, ["mount_in", "pivot_height", "pivot"], context + " model"):
		return false
	radius = float(data["radius"])
	damage = float(data["damage"])
	_mount_in = float(model["mount_in"])
	_pivot_height = float(model["pivot_height"])
	for part: Variant in model["pivot"]:
		if not _add_part(part, _PART_PIVOT, context):
			return false
	return true
