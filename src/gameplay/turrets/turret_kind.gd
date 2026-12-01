class_name TurretKind
extends RefCounted
## One kind of turret from assets/data/turrets.json (story 003; design/game-brief.md
## Features: turrets with HP): its hotkey, cost, HP, cooldown, colour and model, and
## what it does when its timer runs out. TurretSlots keeps the per-spot state (HP,
## timer, nodes) and calls a kind to build() its model on a spot and to act() there.
##
## This class is the shooting turret (turrets.json type "shooter"), the same code for
## every kind with the numbers from data: Archer (fast arrows at one enemy), Cannon (a
## lobbed ball that splashes and knocks back), Ballista (a bolt that pierces a line).
## act() takes a target from Swarm.sample_target() (about `targeting.samples` enemies
## looked at per shot, the grid as the fall-back), aims ahead of it, fires through
## Projectiles and turns the head to face it.
##
## Kinds that act differently extend this class: they override setup() (reading the
## common keys with _read_common() and then their own), act() for their work and, when
## they keep effects of their own between acts, tick(). TurretSlots.setup() picks the
## class by the entry's "type" (story 006: WallFootKind's OilCauldron and WallBlades).
##
## Thread safety: main thread only.
##
## Example:
##   var kind := TurretKind.new()
##   if kind.setup(0, "1", data["kinds"]["1"], projectiles):
##       var head := kind.build(root, slots, 3)   # base and head under root, for spot 3
##       var wait := kind.act(slots, 3)            # fires if something is in range

## Model part groups: on the pad (not turned), on the head (turned to the target).
## Extending kinds add groups of their own (WallFootKind's pivot).
const _PART_BASE := 0
const _PART_HEAD := 1

## Index of this kind (its place in turrets.json "kinds").
var id := -1
## Build hotkey as written in turrets.json (its key in "kinds"), and the key it names.
var key := ""
var keycode: Key = KEY_NONE
## Display name.
var name := ""
## Gold it costs to build.
var cost := 0
## Hit points when whole.
var hp := 0.0
## Seconds between acts (shots).
var cooldown := 0.0
## Colour of the model; its parts are shades of it.
var color := Color.WHITE
## Height of the head (where shots leave) above the pad.
var head_height := 0.0
## The raw turrets.json entry, for kinds that extend this one.
var data := {}
## Shot (see the turrets.json _comment): ground range in metres, damage per hit,
## projectile kind index, speed in m/s or a fixed flight time in seconds (used when
## above 0), radius, knock-back, pierce count and line length. Kinds that extend this
## one use damage, radius and knock for their own hits.
var shot_range := 0.0
var damage := 0.0
var projectile := -1
var speed := 0.0
var flight := 0.0
var radius := 0.0
var knock := 0.0
var pierce := 0
var line_length := 0.0

var _part_mesh: Array[Mesh] = []
var _part_mat: Array[StandardMaterial3D] = []
var _part_at := PackedVector3Array()
var _part_group := PackedByteArray()  # _PART_BASE, _PART_HEAD or an extending kind's group


## Reads kind number [param index] with hotkey [param hotkey] from [param entry] (its
## turrets.json object) and makes its meshes; [param projectiles] resolves the shot's
## projectile name. Returns false after push_error when a key is missing or a value is
## unusable.
func setup(index: int, hotkey: String, entry: Variant, projectiles: Projectiles) -> bool:
	if not _read_common(index, hotkey, entry, ["range", "damage", "shot"]):
		return false
	var context := "turrets.json kind " + hotkey
	if not GameData.require(entry["shot"], ["projectile", "speed", "flight", "radius", "knock", "pierce",
			"line_length"], context + " shot"):
		return false
	shot_range = float(data["range"])
	damage = float(data["damage"])
	var shot: Dictionary = data["shot"]
	projectile = projectiles.kind_index(String(shot["projectile"]))
	if projectile < 0:
		push_error("TurretKind: %s: no projectile kind '%s' in projectiles.json" % [context, shot["projectile"]])
		return false
	speed = float(shot["speed"])
	flight = float(shot["flight"])
	radius = float(shot["radius"])
	knock = float(shot["knock"])
	pierce = int(shot["pierce"])
	line_length = float(shot["line_length"])
	if flight <= 0.0 and speed <= 0.0:
		push_error("TurretKind: %s: the shot needs a speed or a flight time above 0" % context)
		return false
	return true


## Builds the model under [param root] (a node on the pad of [param spot] of [param slots],
## not rotated): the base parts, and a head node head_height up holding the parts that
## turn. Returns the head; its -Z is the front (TurretSlots turns it outward).
func build(root: Node3D, _slots: TurretSlots, _spot: int) -> Node3D:
	var head := Node3D.new()
	head.position = Vector3(0.0, head_height, 0.0)
	root.add_child(head)
	_add_meshes(root, _PART_BASE)
	_add_meshes(head, _PART_HEAD)
	return head


## The turret on [param spot] of [param slots] acts: it shoots the sampled target in range
## (aiming where it will be when the shot lands) and faces it. Returns the seconds until it
## acts again: the cooldown after a shot, the targeting retry when nothing is in range.
func act(slots: TurretSlots, spot: int) -> float:
	var muzzle := slots.fort.spot_position(spot) + Vector3(0.0, slots.pad_lift + head_height, 0.0)
	var swarm := slots.swarm
	var target := swarm.sample_target(muzzle.x, muzzle.z, shot_range, slots.samples)
	if target < 0:
		return slots.retry
	var time := flight
	if time <= 0.0:
		time = muzzle.distance_to(swarm.position_of(target)) / speed
	var aim := swarm.lead_position(target, time)
	if flight <= 0.0:
		time = muzzle.distance_to(aim) / speed
	slots.projectiles.fire(projectile, muzzle, aim, time, damage, radius, knock, pierce, line_length)
	slots.aim(spot, aim)
	return cooldown


## Per-frame work the kind keeps of its own between acts, for every spot at once (story
## 006: the oil's burning ground). Called by TurretSlots once a frame per kind, after the
## spots acted. The shooting turret has none.
func tick(_slots: TurretSlots, _delta: float) -> void:
	pass


## Reads what every kind has from [param entry]: name, cost, hp, cooldown, color and a model
## with head_height, base and head parts (making their meshes), after checking that the
## entry also holds [param keys] (the extending kind's own). Sets [member data]. Returns
## false after push_error when a key is missing or a value is unusable.
func _read_common(index: int, hotkey: String, entry: Variant, keys: Array) -> bool:
	var context := "turrets.json kind " + hotkey
	if not (GameData.require(entry, ["type", "name", "cost", "hp", "cooldown", "color", "model"] + keys, context)
			and GameData.require(entry["model"], ["head_height", "base", "head"], context + " model")):
		return false
	data = entry
	id = index
	key = hotkey
	keycode = OS.find_keycode_from_string(hotkey)
	if keycode == KEY_NONE:
		push_error("TurretKind: %s: hotkey '%s' is not a key name" % [context, hotkey])
		return false
	name = String(data["name"])
	cost = int(data["cost"])
	hp = float(data["hp"])
	cooldown = float(data["cooldown"])
	color = GameData.color_from(data["color"])
	var model: Dictionary = data["model"]
	head_height = float(model["head_height"])
	for part: Variant in model["base"]:
		if not _add_part(part, _PART_BASE, context):
			return false
	for part: Variant in model["head"]:
		if not _add_part(part, _PART_HEAD, context):
			return false
	return true


## Makes the mesh and material of model [param part] (a turrets.json part object) in
## [param group]. Returns false after push_error when it is incomplete.
func _add_part(part: Variant, group: int, context: String) -> bool:
	if not GameData.require(part, ["shape", "size", "at", "shade"], context + " model part"):
		return false
	var mesh := GameData.mesh_from(String(part["shape"]), GameData.vector3_from(part["size"]))
	if mesh == null:
		return false
	var shade := float(part["shade"])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color.lightened(shade) if shade >= 0.0 else color.darkened(-shade)
	mat.roughness = 0.8
	_part_mesh.append(mesh)
	_part_mat.append(mat)
	_part_at.append(GameData.vector3_from(part["at"]))
	_part_group.append(group)
	return true


## Adds a MeshInstance3D under [param parent] for every model part of [param group].
func _add_meshes(parent: Node3D, group: int) -> void:
	for p: int in _part_mesh.size():
		if _part_group[p] != group:
			continue
		var part := MeshInstance3D.new()
		part.mesh = _part_mesh[p]
		part.material_override = _part_mat[p]
		part.position = _part_at[p]
		parent.add_child(part)
