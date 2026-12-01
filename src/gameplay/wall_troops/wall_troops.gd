class_name WallTroops
extends Node3D
## The soldiers on the wall walk (story 005; design/game-brief.md Features item 4, Hooks,
## and Avoid: troops only on the wall, and melee in the fight there): Spearmen, Swordsmen
## and Crossbowmen (assets/data/wall_troops.json), drawn with two MultiMeshes (bodies in
## their kind's colour, weapons), and their fight with the Swarm's climbers.
##
## A soldier stands at a wall-walk place (s along the wall, lat across it, negative toward
## the outer edge) and has a post, where its squad put it. Melee kinds look for the nearest
## climber within seek of themselves, fight it within reach, else walk to it while it is
## within leash of their post along the wall, else go back to the post; at the post a kind
## with stab_lat stabs from its outer rank down at the top of the pile below. Kinds with a
## range hold their post and shoot the nearest climber within range, else the top of the
## pile within pile_range of the wall foot; each bolt flies as a tracer (Projectiles).
## Soldiers have HP and die at 0 (a debris burst); on GameState.wave_cleared the survivors
## are healed and sent back to their posts.
##
## Placing: a kind's hotkey (6 Spearmen, 7 Swordsmen, 8 Crossbowmen; the key's physical
## place, no modifier held) arms it and disarms the turret kind, and arming a turret kind
## (TurretSlots.kind_armed) disarms it. With a kind armed, a left click on the wall top
## (the mouse ray cut with the wall-top plane, within the walkable width of the wall's
## centre line) places the squad in formation round the clicked point and spends its cost;
## a click anywhere else, short of gold or with the walls full (max_soldiers) is refused
## (placement_refused), so troops are never placed on the ground. Right-click or the disarm
## key (Esc) disarms. Clicks are read in _unhandled_input, which reaches this node before
## the FortMap (an earlier sibling), so a click on a build spot places troops while a
## kind is armed.
##
## Look-ups: soldiers are kept in per-bin linked lists along the wall walk (a head per
## FortMap bin, a next per soldier) and handed to the Swarm (Swarm.set_defenders), whose
## climbers are kept the same way; each side looks the other up by bin.
##
## Update order (tree order, each node's _process): the Swarm steps first (its climbers
## read the soldiers handed over at the end of the last frame and write their damage to the
## swarm's own soldier_damage() / turret_damage()); then this node applies that damage
## (turrets through TurretSlots.hurt), removes the dead, lets the soldiers act, rebuilds
## the bins and hands them over, and writes the MultiMeshes. deploy() and heal_all() hand
## the bins over at once. COW rule: this node never writes the swarm's arrays.
##
## Thread safety: main thread only.
##
## Example:
##   troops.setup(fort, swarm, turrets, projectiles, debris, state, GameData.load_json("res://assets/data/wall_troops.json"))
##   troops.placement_refused.connect(func(reason: String) -> void: label.text = reason)
##   troops.deploy(troops.kind_of_key("6"), fort.closest_wall(Vector2(31.0, 31.0)).z)  # no gold spent

## A click could not place the armed squad; [param reason] says why.
signal placement_refused(reason: String)
## A squad of [param kind] was placed by a click: [param count] soldiers, round wall-walk position [param s].
signal squad_placed(kind: int, count: int, s: float)

const _BODY_STRIDE := 16    # floats per body instance: 12 transform + 4 colour
const _WEAPON_STRIDE := 12  # floats per weapon instance: 12 transform
const _REQUIRED := ["max_soldiers", "disarm_key", "pile_foot_out", "retry", "approach_share", "arrive",
		"max_step", "muzzle_height", "tracer", "look", "kinds"]
const _REQUIRED_LOOK := ["weapon_color", "weapon_tilt", "weapon_hold", "jab_reach", "jab_time", "weapon_lift",
		"flash_time", "flash_chance", "death_burst"]
const _REQUIRED_KIND := ["name", "cost", "men", "hp", "damage", "cooldown", "speed", "reach", "seek", "leash",
		"size", "color", "weapon", "formation"]
const _STAB_KEYS := ["stab_lat", "stab_radius", "stab_min_height"]
const _SHOOT_KEYS := ["range", "pile_range", "pile_min_height"]

## Soldiers on the walls now, and soldiers killed since the start.
var alive := 0
var lost := 0
## Since the start: spear stabs at the pile, melee blows at climbers, crossbow bolts shot.
var stabs := 0
var blows := 0
var bolts := 0
## The armed kind (placed by the next click on the wall top), or -1.
var armed := -1
## Most soldiers on the walls at once.
var max_soldiers := 0

var _fort: FortMap
var _swarm: Swarm
var _turrets: TurretSlots
var _projectiles: Projectiles
var _debris: Debris
var _state: GameState
var _rng := RandomNumberGenerator.new()
var _disarm_key: Key = KEY_NONE
var _foot_lat := 0.0
var _retry := 0.0
var _approach := 0.0
var _arrive := 0.0
var _max_step := 0.0
var _muzzle := 0.0
var _tracer := -1
var _tracer_speed := 0.0
var _tilt_level := 0.0
var _tilt_down := 0.0
var _weapon_hold := 0.0
var _jab_reach := 0.0
var _jab_time := 0.0
var _weapon_lift := 0.0
var _flash_time := 0.0
var _flash_chance := 0.0
var _burst_count := 0
var _burst_power := 0.0

# Per kind (index = order in wall_troops.json "kinds").
var _k_key := PackedStringArray()
var _k_keycode := PackedInt32Array()
var _k_name := PackedStringArray()
var _k_cost := PackedInt32Array()
var _k_hp := PackedFloat32Array()
var _k_damage := PackedFloat32Array()
var _k_cooldown := PackedFloat32Array()
var _k_speed := PackedFloat32Array()
var _k_reach := PackedFloat32Array()
var _k_seek := PackedFloat32Array()
var _k_leash := PackedFloat32Array()
var _k_stab_lat := PackedFloat32Array()
var _k_stab_radius := PackedFloat32Array()  # 0 = does not stab
var _k_stab_min := PackedFloat32Array()
var _k_range := PackedFloat32Array()        # 0 = melee
var _k_pile_range := PackedFloat32Array()
var _k_pile_min := PackedFloat32Array()
var _k_size := PackedVector3Array()
var _k_color := PackedColorArray()
var _k_weapon := PackedVector2Array()       # length, thickness
var _k_formation: Array[PackedVector2Array] = []

# Per soldier (struct of arrays; rows 0 .. alive - 1 are used).
var _kind := PackedInt32Array()
var _s := PackedFloat32Array()
var _lat := PackedFloat32Array()
var _post_s := PackedFloat32Array()
var _post_lat := PackedFloat32Array()
var _hp := PackedFloat32Array()
var _cooldown := PackedFloat32Array()
var _flash := PackedFloat32Array()
var _jab := PackedFloat32Array()
var _face_x := PackedFloat32Array()
var _face_z := PackedFloat32Array()
var _down := PackedByteArray()   # 1 = weapon aimed down over the edge at the pile
var _next := PackedInt32Array()  # next soldier in the same wall-walk bin, or -1

# Per wall-walk bin.
var _head := PackedInt32Array()        # first soldier in the bin, or -1
var _turret_bin := PackedInt32Array()  # build spot of a standing turret covering the bin, or -1

var _body_mm: MultiMesh
var _weapon_mm: MultiMesh
var _body_buf := PackedFloat32Array()
var _weapon_buf := PackedFloat32Array()


func _init() -> void:
	set_process(false)


## Reads [param data] (parsed wall_troops.json) and makes the soldier rows and their
## MultiMeshes. [param fort_map] is the wall walk; [param swarm] holds the climbers
## (Swarm.attach_wall() called); [param turrets] take the climbers' damage and share the
## arming; [param projectiles] fly the bolt tracers; [param debris] shows deaths;
## [param state] pays for squads and heals them on a cleared wave. Returns false after
## push_error when the data is incomplete. Call once, after TurretSlots.setup().
func setup(fort_map: FortMap, swarm: Swarm, turrets: TurretSlots, projectiles: Projectiles, debris: Debris,
		state: GameState, data: Dictionary) -> bool:
	if not (GameData.require(data, _REQUIRED, "wall_troops.json")
			and GameData.require(data["tracer"], ["projectile", "speed"], "wall_troops.json tracer")
			and GameData.require(data["look"], _REQUIRED_LOOK, "wall_troops.json look")):
		return false
	_disarm_key = OS.find_keycode_from_string(String(data["disarm_key"]))
	if _disarm_key == KEY_NONE:
		push_error("WallTroops: wall_troops.json disarm_key '%s' is not a key name" % data["disarm_key"])
		return false
	var tracer: Dictionary = data["tracer"]
	_tracer = projectiles.kind_index(String(tracer["projectile"]))
	if _tracer < 0:
		push_error("WallTroops: wall_troops.json tracer projectile '%s' is not in projectiles.json" % tracer["projectile"])
		return false
	var kinds: Dictionary = data["kinds"]
	for hotkey: String in kinds:
		var context := "wall_troops.json kind " + hotkey
		if not GameData.require(kinds[hotkey], _REQUIRED_KIND, context):
			return false
		var kd: Dictionary = kinds[hotkey]
		var stabs_down := kd.has(_STAB_KEYS[0])
		var shoots := kd.has(_SHOOT_KEYS[0])
		if (stabs_down and not GameData.require(kd, _STAB_KEYS, context)) or (shoots and not GameData.require(kd, _SHOOT_KEYS, context)):
			return false
		var keycode := OS.find_keycode_from_string(hotkey)
		if keycode == KEY_NONE:
			push_error("WallTroops: %s: hotkey '%s' is not a key name" % [context, hotkey])
			return false
		var formation := PackedVector2Array()
		for place: Array in kd["formation"]:
			formation.append(Vector2(float(place[0]), float(place[1])))
		if formation.size() != int(kd["men"]) or formation.is_empty():
			push_error("WallTroops: %s: men is %d but the formation has %d places" % [context, int(kd["men"]), formation.size()])
			return false
		var weapon: Array = kd["weapon"]
		_k_key.append(hotkey)
		_k_keycode.append(keycode)
		_k_name.append(String(kd["name"]))
		_k_cost.append(int(kd["cost"]))
		_k_hp.append(float(kd["hp"]))
		_k_damage.append(float(kd["damage"]))
		_k_cooldown.append(float(kd["cooldown"]))
		_k_speed.append(float(kd["speed"]))
		_k_reach.append(float(kd["reach"]))
		_k_seek.append(float(kd["seek"]))
		_k_leash.append(float(kd["leash"]))
		_k_stab_lat.append(float(kd["stab_lat"]) if stabs_down else 0.0)
		_k_stab_radius.append(float(kd["stab_radius"]) if stabs_down else 0.0)
		_k_stab_min.append(float(kd["stab_min_height"]) if stabs_down else 0.0)
		_k_range.append(float(kd["range"]) if shoots else 0.0)
		_k_pile_range.append(float(kd["pile_range"]) if shoots else 0.0)
		_k_pile_min.append(float(kd["pile_min_height"]) if shoots else 0.0)
		_k_size.append(GameData.vector3_from(kd["size"]))
		_k_color.append(GameData.color_from(kd["color"]))
		_k_weapon.append(Vector2(float(weapon[0]), float(weapon[1])))
		_k_formation.append(formation)
	if _k_name.is_empty():
		push_error("WallTroops: wall_troops.json has no kinds")
		return false
	_fort = fort_map
	_swarm = swarm
	_turrets = turrets
	_projectiles = projectiles
	_debris = debris
	_state = state
	max_soldiers = int(data["max_soldiers"])
	_foot_lat = -(fort_map.wall_thickness * 0.5 + float(data["pile_foot_out"]))
	_retry = float(data["retry"])
	_approach = float(data["approach_share"])
	_arrive = float(data["arrive"])
	_max_step = float(data["max_step"])
	_muzzle = float(data["muzzle_height"])
	_tracer_speed = float(tracer["speed"])
	var look: Dictionary = data["look"]
	var tilt: Array = look["weapon_tilt"]
	_tilt_level = float(tilt[0])
	_tilt_down = float(tilt[1])
	_weapon_hold = float(look["weapon_hold"])
	_jab_reach = float(look["jab_reach"])
	_jab_time = float(look["jab_time"])
	_weapon_lift = float(look["weapon_lift"])
	_flash_time = float(look["flash_time"])
	_flash_chance = float(look["flash_chance"])
	var burst: Array = look["death_burst"]
	_burst_count = int(burst[0])
	_burst_power = float(burst[1])

	_kind.resize(max_soldiers)
	_s.resize(max_soldiers)
	_lat.resize(max_soldiers)
	_post_s.resize(max_soldiers)
	_post_lat.resize(max_soldiers)
	_hp.resize(max_soldiers)
	_cooldown.resize(max_soldiers)
	_flash.resize(max_soldiers)
	_jab.resize(max_soldiers)
	_face_x.resize(max_soldiers)
	_face_z.resize(max_soldiers)
	_down.resize(max_soldiers)
	_next.resize(max_soldiers)
	_head.resize(fort_map.bin_count)
	_turret_bin.resize(fort_map.bin_count)
	_body_buf.resize(max_soldiers * _BODY_STRIDE)
	_weapon_buf.resize(max_soldiers * _WEAPON_STRIDE)

	var box := BoxMesh.new()  # a unit box, scaled per instance
	var body_mat := StandardMaterial3D.new()
	body_mat.vertex_color_use_as_albedo = true
	body_mat.roughness = 0.7
	var weapon_mat := StandardMaterial3D.new()
	weapon_mat.albedo_color = GameData.color_from(look["weapon_color"])
	_body_mm = _make_multimesh(box, body_mat, true)
	_weapon_mm = _make_multimesh(box, weapon_mat, false)

	turrets.kind_armed.connect(func(_turret_kind: int) -> void: disarm())
	state.wave_cleared.connect(func(_wave: int, _bonus: int) -> void: heal_all())
	_rebuild_bins()
	set_process(true)
	return true


## Number of troop kinds.
func kind_count() -> int:
	return _k_name.size()


## The kind whose hotkey is [param hotkey] (as written in wall_troops.json), or -1.
## Example: troops.arm(troops.kind_of_key("6"))
func kind_of_key(hotkey: String) -> int:
	return _k_key.find(hotkey)


## Display name of [param kind].
func kind_name(kind: int) -> String:
	return _k_name[kind]


## Hotkey of [param kind] (as written in wall_troops.json).
func kind_key(kind: int) -> String:
	return _k_key[kind]


## Gold cost of a squad of [param kind].
func kind_cost(kind: int) -> int:
	return _k_cost[kind]


## Arms [param kind] (the next click on the wall top places its squad) and disarms the
## turret kind; -1 or an unknown kind disarms.
func arm(kind: int) -> void:
	armed = kind if kind >= 0 and kind < _k_name.size() else -1
	if armed >= 0:
		_turrets.disarm()


## Disarms: clicks place nothing.
func disarm() -> void:
	armed = -1


## Places a squad of [param kind] in its formation round wall-walk position [param s],
## without spending gold (the click path spends first). Places as many as fit under
## max_soldiers and returns how many. Example: troops.deploy(troops.kind_of_key("8"), 120.0)
func deploy(kind: int, s: float) -> int:
	if kind < 0 or kind >= _k_name.size():
		return 0
	var walk := _fort.walk_half
	var placed := 0
	for place: Vector2 in _k_formation[kind]:
		if alive >= max_soldiers:
			break
		var j := alive
		var ps := fposmod(s + place.x, _fort.perimeter_length)
		var pl := clampf(place.y, -walk, walk)
		var out := _fort.outward_at(ps)
		_kind[j] = kind
		_s[j] = ps
		_lat[j] = pl
		_post_s[j] = ps
		_post_lat[j] = pl
		_hp[j] = _k_hp[kind]
		_cooldown[j] = _rng.randf() * _k_cooldown[kind]  # stagger so a squad does not strike in step
		_flash[j] = 0.0
		_jab[j] = 0.0
		_face_x[j] = out.x
		_face_z[j] = out.y
		_down[j] = 0
		alive += 1
		placed += 1
	if placed > 0:
		_rebuild_bins()
	return placed


## Heals every soldier to its kind's full HP and puts it back on its post (called on
## GameState.wave_cleared).
func heal_all() -> void:
	for j: int in alive:
		_hp[j] = _k_hp[_kind[j]]
		_s[j] = _post_s[j]
		_lat[j] = _post_lat[j]
		_flash[j] = 0.0
	_rebuild_bins()


func _process(delta: float) -> void:
	var dt := minf(delta, _max_step)
	var wall_h := _fort.wall_height
	# 1. The climbers' damage of this frame (the swarm's own arrays, read only).
	var hurt := _swarm.soldier_damage()
	for j: int in mini(alive, hurt.size()):
		if hurt[j] > 0.0:
			_hp[j] -= hurt[j]
			if _rng.randf() < _flash_chance:
				_flash[j] = _flash_time
	var smash := _swarm.turret_damage()
	for spot: int in smash.size():
		if smash[spot] > 0.0:
			_turrets.hurt(spot, smash[spot])
	# 2. The dead are swap-removed (indices change only here, after the damage is applied).
	var d := 0
	while d < alive:
		if _hp[d] > 0.0:
			d += 1
			continue
		var dk := _kind[d]
		var dp := _fort.walk_point(_s[d], _lat[d])
		_debris.burst(Vector3(dp.x, wall_h + _k_size[dk].y * 0.5, dp.y), _k_color[dk], _burst_count, _burst_power, wall_h)
		var last := alive - 1
		_kind[d] = _kind[last]
		_s[d] = _s[last]
		_lat[d] = _lat[last]
		_post_s[d] = _post_s[last]
		_post_lat[d] = _post_lat[last]
		_hp[d] = _hp[last]
		_cooldown[d] = _cooldown[last]
		_flash[d] = _flash[last]
		_jab[d] = _jab[last]
		_face_x[d] = _face_x[last]
		_face_z[d] = _face_z[last]
		_down[d] = _down[last]
		alive -= 1
		lost += 1
	# 3. The soldiers act.
	var plen := _fort.perimeter_length
	var half_l := plen * 0.5
	var walk := _fort.walk_half
	for j: int in alive:
		if _flash[j] > 0.0:
			_flash[j] -= dt
		_jab[j] = maxf(_jab[j] - dt, 0.0)
		_cooldown[j] -= dt
		var k := _kind[j]
		var s := _s[j]
		var lat := _lat[j]
		if _k_range[k] > 0.0:
			# Shooter: hold the parapet; the nearest climber within range, else the top of the pile.
			if _cooldown[j] > 0.0:
				continue
			var shot := _swarm.nearest_climber(s, lat, _k_range[k])
			_down[j] = 0
			if shot < 0:
				var foot := _fort.walk_point(s, _foot_lat)
				shot = _swarm.pile_top(foot.x, foot.y, _k_pile_range[k], _k_pile_min[k])
				_down[j] = 1
			if shot < 0:
				_cooldown[j] = _retry
				continue
			var at := _swarm.position_of(shot)
			_swarm.damage(shot, _k_damage[k])
			var p := _fort.walk_point(s, lat)
			var from := Vector3(p.x, wall_h + _muzzle, p.y)
			_projectiles.fire(_tracer, from, at, from.distance_to(at) / _tracer_speed, 0.0, 0.0)
			_face(j, p, at)
			_cooldown[j] = _k_cooldown[k]
			_jab[j] = _jab_time
			bolts += 1
			continue
		# Melee: fight a climber within reach, else go to one within seek while it is within
		# leash of the post along the wall, else go back to the post.
		_down[j] = 0
		var reach := _k_reach[k]
		var foe := _swarm.nearest_climber(s, lat, _k_seek[k])
		var goal_s := _post_s[j]
		var goal_lat := _post_lat[j]
		var stop := 0.0
		if foe >= 0:
			var place := _swarm.climber_place(foe)
			var fs := wrapf(place.x - s, -half_l, half_l)
			var fl := place.y - lat
			if fs * fs + fl * fl <= reach * reach:
				_face(j, _fort.walk_point(s, lat), _swarm.position_of(foe))
				if _cooldown[j] <= 0.0:
					_swarm.damage(foe, _k_damage[k])
					_cooldown[j] = _k_cooldown[k]
					_jab[j] = _jab_time
					blows += 1
				continue
			if absf(wrapf(place.x - _post_s[j], -half_l, half_l)) <= _k_leash[k]:
				goal_s = place.x
				goal_lat = place.y
				stop = reach * _approach
		var ms := wrapf(goal_s - s, -half_l, half_l)
		var ml := goal_lat - lat
		var md := sqrt(ms * ms + ml * ml)
		if md > stop + _arrive and _k_speed[k] > 0.0:
			var st := minf(_k_speed[k] * dt, md - stop)
			s = fposmod(s + ms / md * st, plen)
			lat = clampf(lat + ml / md * st, -walk, walk)
			_s[j] = s
			_lat[j] = lat
			# +lat runs inward, against the outward normal.
			var heading := _fort.along_at(s) * (ms / md) - _fort.outward_at(s) * (ml / md)
			if heading.length_squared() > 0.0:
				heading = heading.normalized()
				_face_x[j] = heading.x
				_face_z[j] = heading.y
			continue
		# At the post: face out; the outer rank of a stabbing kind stabs down at the pile top.
		var out := _fort.outward_at(s)
		_face_x[j] = out.x
		_face_z[j] = out.y
		if _k_stab_radius[k] > 0.0 and _post_lat[j] <= _k_stab_lat[k]:
			_down[j] = 1
			if _cooldown[j] <= 0.0:
				var foot := _fort.walk_point(s, _foot_lat)
				var top := _swarm.pile_top(foot.x, foot.y, _k_stab_radius[k], _k_stab_min[k])
				if top >= 0:
					_swarm.damage(top, _k_damage[k])
					_cooldown[j] = _k_cooldown[k]
					_jab[j] = _jab_time
					stabs += 1
				else:
					_cooldown[j] = _retry
	# 4. Fresh bins for the climbers of the next frame.
	_rebuild_bins()
	# 5. Bodies (turned to their facing) and weapons (a stick along the facing, tilted down
	#    when aimed at the pile, pushed out during a thrust).
	for j: int in alive:
		var k := _kind[j]
		var size := _k_size[k]
		var p := _fort.walk_point(_s[j], _lat[j])
		var fx := _face_x[j]
		var fz := _face_z[j]
		var cy := wall_h + size.y * 0.5
		var o := j * _BODY_STRIDE
		_body_buf[o] = fz * size.x
		_body_buf[o + 1] = 0.0
		_body_buf[o + 2] = fx * size.z
		_body_buf[o + 3] = p.x
		_body_buf[o + 4] = 0.0
		_body_buf[o + 5] = size.y
		_body_buf[o + 6] = 0.0
		_body_buf[o + 7] = cy
		_body_buf[o + 8] = -fx * size.x
		_body_buf[o + 9] = 0.0
		_body_buf[o + 10] = fz * size.z
		_body_buf[o + 11] = p.y
		var col := Color.WHITE if _flash[j] > 0.0 else _k_color[k]
		_body_buf[o + 12] = col.r
		_body_buf[o + 13] = col.g
		_body_buf[o + 14] = col.b
		_body_buf[o + 15] = 1.0
		var weapon := _k_weapon[k]
		var dir := Vector3(fx, -(_tilt_down if _down[j] == 1 else _tilt_level), fz).normalized()
		var xax := dir.cross(Vector3.UP).normalized() * weapon.y
		var zax := xax.cross(dir).normalized() * weapon.y
		var yax := dir * weapon.x
		var at := Vector3(p.x, cy + _weapon_lift, p.y) + dir * (weapon.x * _weapon_hold + (_jab_reach if _jab[j] > 0.0 else 0.0))
		var w := j * _WEAPON_STRIDE
		_weapon_buf[w] = xax.x
		_weapon_buf[w + 1] = yax.x
		_weapon_buf[w + 2] = zax.x
		_weapon_buf[w + 3] = at.x
		_weapon_buf[w + 4] = xax.y
		_weapon_buf[w + 5] = yax.y
		_weapon_buf[w + 6] = zax.y
		_weapon_buf[w + 7] = at.y
		_weapon_buf[w + 8] = xax.z
		_weapon_buf[w + 9] = yax.z
		_weapon_buf[w + 10] = zax.z
		_weapon_buf[w + 11] = at.z
	_body_mm.buffer = _body_buf
	_body_mm.visible_instance_count = alive
	_weapon_mm.buffer = _weapon_buf
	_weapon_mm.visible_instance_count = alive


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo or key.shift_pressed or key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
			return
		if key.physical_keycode == _disarm_key and armed >= 0:
			disarm()
			get_viewport().set_input_as_handled()
			return
		var k := _k_keycode.find(key.physical_keycode)
		if k >= 0:
			arm(k)
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton or armed < 0:
		return
	var button := event as InputEventMouseButton
	if not button.pressed:
		return
	if button.button_index == MOUSE_BUTTON_RIGHT:
		disarm()
		get_viewport().set_input_as_handled()
		return
	if button.button_index != MOUSE_BUTTON_LEFT:
		return
	get_viewport().set_input_as_handled()
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	# The wall top: the mouse ray cut with the wall-top plane, within the walkable width.
	var origin := camera.project_ray_origin(button.position)
	var ray := camera.project_ray_normal(button.position)
	var wall := Vector3.ZERO
	var on_top := false
	if ray.y < 0.0 and origin.y > _fort.wall_height:
		var hit := origin + ray * ((_fort.wall_height - origin.y) / ray.y)
		wall = _fort.closest_wall(Vector2(hit.x, hit.z))
		on_top = Vector2(hit.x - wall.x, hit.z - wall.y).length() <= _fort.walk_half
	var kind := armed
	if not on_top:
		placement_refused.emit("Click the top of a wall to place %s (troops go only on the wall)" % _k_name[kind])
		return
	if alive + _k_formation[kind].size() > max_soldiers:
		placement_refused.emit("The walls are full (%d soldiers)" % max_soldiers)
		return
	if not _state.spend(_k_cost[kind]):
		placement_refused.emit("Not enough gold for %s (%d g)" % [_k_name[kind], _k_cost[kind]])
		return
	squad_placed.emit(kind, deploy(kind, wall.z), wall.z)


## Lists the soldiers per wall-walk bin and the bins under standing turrets, and hands
## both to the Swarm's climbers.
func _rebuild_bins() -> void:
	_head.fill(-1)
	for j: int in alive:
		var b := _fort.bin_of(_s[j])
		_next[j] = _head[b]
		_head[b] = j
	_turret_bin.fill(-1)
	for spot: int in _fort.spot_count():
		if _turrets.kind_at(spot) >= 0:
			for b: int in _fort.spot_bins(spot):
				_turret_bin[b] = spot
	_swarm.set_defenders(_head, _next, _s, _lat, _turret_bin)


## Turns soldier [param j] standing at [param from] (x, z) to face [param target].
func _face(j: int, from: Vector2, target: Vector3) -> void:
	var dx := target.x - from.x
	var dz := target.z - from.y
	var l := sqrt(dx * dx + dz * dz)
	if l > 0.0:
		_face_x[j] = dx / l
		_face_z[j] = dz / l


func _make_multimesh(mesh: Mesh, material: Material, colors: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.mesh = mesh
	mm.instance_count = max_soldiers
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	add_child(mmi)
	return mm
