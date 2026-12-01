class_name OilCauldron
extends WallFootKind
## The Oil Cauldron (story 006; design/game-brief.md Hooks, Features item 5; turrets.json
## type "oil", key 4): a pot hung in a frame at the wall's outer edge. Every retry seconds
## it counts the enemies piled at the wall foot within radius of its spot's foot point
## (Swarm.count_at_wall); at trigger or more it pours: damage to every enemy there at any
## pile height with knock-back knock (Swarm.hurt_radius), the pour's debris bursts, the pot
## tipping out over the edge and back (a tween on the pivot's x rotation), and burning
## ground: a flat translucent disc of radius on the foot that hurts everyone within radius
## burn dps a second for burn time seconds, fading out. Then it waits its cooldown.
## Burns are stepped in tick() and outlive a smashed cauldron. It is built, smashed and
## repaired like any turret (TurretSlots).
##
## Thread safety: main thread only.
##
## Example:
##   var oil := OilCauldron.new()
##   if oil.setup(3, "4", data["kinds"]["4"], projectiles):
##       print(oil.pours)

## Pours since the start.
var pours := 0
## Enemies at the wall foot within radius that make it pour.
var trigger := 0
## Seconds before it counts again when fewer than trigger are there.
var retry := 0.0
## Seconds the ground burns after a pour, and damage a second to everyone on it.
var burn_time := 0.0
var burn_dps := 0.0

var _burn_color := Color.WHITE
var _burn_lift := 0.0
var _burn_mesh: CylinderMesh
var _tilt := 0.0
var _tip_time := 0.0
var _back_time := 0.0
var _burst_lift := 0.0
var _bursts: Array[Array] = []  # [count, power, Color] per debris burst of a pour

# Burning ground, one row per burn (swap-removed when it goes out).
var _burn_at := PackedVector3Array()
var _burn_left := PackedFloat32Array()
var _burn_nodes: Array[MeshInstance3D] = []
var _burn_mats: Array[StandardMaterial3D] = []


## Reads kind number [param index] with hotkey [param hotkey] from [param entry] (its
## turrets.json object): the wall-foot keys, trigger, knock, retry, burn and pour. Returns
## false after push_error when a key is missing.
func setup(index: int, hotkey: String, entry: Variant, _projectiles: Projectiles) -> bool:
	if not _read_wall_foot(index, hotkey, entry, ["trigger", "knock", "retry", "burn", "pour"]):
		return false
	var context := "turrets.json kind " + hotkey
	if not (GameData.require(data["burn"], ["time", "dps", "color", "alpha", "thickness"], context + " burn")
			and GameData.require(data["pour"], ["tilt_deg", "tip_time", "back_time", "burst_lift", "bursts"],
				context + " pour")):
		return false
	trigger = int(data["trigger"])
	knock = float(data["knock"])
	retry = float(data["retry"])
	var burn: Dictionary = data["burn"]
	burn_time = float(burn["time"])
	burn_dps = float(burn["dps"])
	_burn_color = GameData.color_from(burn["color"])
	_burn_color.a = float(burn["alpha"])
	var thickness := float(burn["thickness"])
	_burn_lift = thickness * 0.5
	_burn_mesh = CylinderMesh.new()
	_burn_mesh.top_radius = radius
	_burn_mesh.bottom_radius = radius
	_burn_mesh.height = thickness
	var pour: Dictionary = data["pour"]
	_tilt = deg_to_rad(float(pour["tilt_deg"]))
	_tip_time = float(pour["tip_time"])
	_back_time = float(pour["back_time"])
	_burst_lift = float(pour["burst_lift"])
	for b: Array in pour["bursts"]:
		_bursts.append([int(b[0]), float(b[1]), GameData.color_from(b[2])])
	return true


## The cauldron on [param spot] of [param slots] pours when trigger or more enemies are piled
## at its wall foot (see the header). Returns its cooldown after a pour, else retry.
func act(slots: TurretSlots, spot: int) -> float:
	var foot := slots.fort.spot_foot(spot)
	if slots.swarm.count_at_wall(foot.x, foot.z, radius) < trigger:
		return retry
	slots.swarm.hurt_radius(foot.x, foot.z, radius, damage, knock)
	pours += 1
	var splash := foot + Vector3(0.0, _burst_lift, 0.0)
	for burst: Array in _bursts:
		slots.debris.burst(splash, burst[2], burst[0], burst[1])
	var pivot: Node3D = _pivots[spot]
	var tween := pivot.create_tween()
	tween.tween_property(pivot, "rotation:x", -_tilt, _tip_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(pivot, "rotation:x", 0.0, _back_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = _burn_color
	var disc := MeshInstance3D.new()
	disc.mesh = _burn_mesh
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.position = foot + Vector3(0.0, _burn_lift, 0.0)
	slots.add_child(disc)
	_burn_at.append(foot)
	_burn_left.append(burn_time)
	_burn_nodes.append(disc)
	_burn_mats.append(mat)
	return cooldown


## Burns the ground of every pour still burning for [param delta] seconds (never past its
## burn time), fades its disc and removes it when it goes out.
func tick(slots: TurretSlots, delta: float) -> void:
	var i := _burn_left.size() - 1
	while i >= 0:
		var dt := minf(delta, _burn_left[i])
		_burn_left[i] -= dt
		var at := _burn_at[i]
		slots.swarm.hurt_radius(at.x, at.z, radius, burn_dps * dt)
		if _burn_left[i] <= 0.0:
			_burn_nodes[i].queue_free()
			var last := _burn_left.size() - 1
			_burn_at[i] = _burn_at[last]
			_burn_left[i] = _burn_left[last]
			_burn_nodes[i] = _burn_nodes[last]
			_burn_mats[i] = _burn_mats[last]
			_burn_at.resize(last)
			_burn_left.resize(last)
			_burn_nodes.resize(last)
			_burn_mats.resize(last)
		else:
			_burn_mats[i].albedo_color.a = _burn_color.a * _burn_left[i] / burn_time
		i -= 1
