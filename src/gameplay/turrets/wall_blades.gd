class_name WallBlades
extends WallFootKind
## Wall Blades (story 006; design/game-brief.md Hooks, Features item 5; turrets.json type
## "blades", key 5): a blade arm hung from the wall's outer edge that swings down the wall
## face, side to side along it. Every cooldown seconds it cuts every enemy at least
## min_height metres up the pile within radius of its spot's foot point for damage
## (Swarm.hurt_radius with a minimum height: the upper pile and the enemies climbing the
## face, not the ground; climbers already on the wall top are out of the swarm's ground
## grid, so only soldiers reach them) and swings across to the other side over the
## cooldown: swing_deg when it cut something, idle_swing_deg when not. It is built,
## smashed and repaired like any turret (TurretSlots).
##
## Thread safety: main thread only.
##
## Example:
##   var blades := WallBlades.new()
##   if blades.setup(4, "5", data["kinds"]["5"], projectiles):
##       print(blades.cuts)

## Enemies cut since the start (each enemy once per cut).
var cuts := 0
## Metres up a pile an enemy must be to be cut.
var min_height := 0.0

var _swing := 0.0
var _idle_swing := 0.0


## Reads kind number [param index] with hotkey [param hotkey] from [param entry] (its
## turrets.json object): the wall-foot keys, min_height, swing_deg and idle_swing_deg.
## Returns false after push_error when a key is missing.
func setup(index: int, hotkey: String, entry: Variant, _projectiles: Projectiles) -> bool:
	if not _read_wall_foot(index, hotkey, entry, ["min_height", "swing_deg", "idle_swing_deg"]):
		return false
	min_height = float(data["min_height"])
	_swing = deg_to_rad(float(data["swing_deg"]))
	_idle_swing = deg_to_rad(float(data["idle_swing_deg"]))
	return true


## The blades on [param spot] of [param slots] cut the pile below and swing across (see the
## header). Returns the cooldown.
func act(slots: TurretSlots, spot: int) -> float:
	var foot := slots.fort.spot_foot(spot)
	var cut := slots.swarm.hurt_radius(foot.x, foot.z, radius, damage, 0.0, min_height)
	cuts += cut
	var pivot: Node3D = _pivots[spot]
	var angle := _swing if cut > 0 else _idle_swing
	if pivot.rotation.z > 0.0:
		angle = -angle
	pivot.create_tween().tween_property(pivot, "rotation:z", angle, cooldown).set_trans(
			Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	return cooldown
