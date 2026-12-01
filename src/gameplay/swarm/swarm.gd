class_name Swarm
extends Node3D
## The enemy swarm: thousands of enemies as rows in packed arrays (no node per
## enemy), one MultiMeshInstance3D per enemy kind.
##
## Enemies spawn on a ring around the fort, walk the FlowField to the wall, slow
## down and drift sideways when their neighbourhood is crowded (a counting-sort
## SpatialGrid rebuilt every frame), take places in a pile at the wall foot
## (3 side by side, then stacking in layers) and, when they would take a layer
## above the top one, climb the wall face. A climber that reaches the top (story 005)
## lands on the wall walk at the outer edge (attach_wall()) and stays a row, left out
## of the ground grid, so turrets and their shots cannot hurt it, only the soldiers on
## the wall (damage(), nearest_climber()). It fights the nearest soldier or turret
## next to it, else walks along the wall to the nearest one within seek, else, after
## lingering, jumps into the fort (spill damage, no gold). Without attach_wall() a
## climber that reaches the top jumps in at once.
##
## Rows are grouped by kind: kind k owns rows [kind base, kind base + capacity),
## of which the first kind_count(k) are alive. A row index ("enemy id") is only
## valid until the next step(): dead rows are swap-removed at the start of a step,
## so do not keep ids across frames (use uid_of() to recognise an enemy later).
##
## COW rule: every hot loop over the rows lives in this script. Other systems call
## the methods below; they never read or write the row arrays directly.
##
## Update order: the Swarm steps itself in _process (remove dead, move, rebuild
## the grid, write the MultiMesh buffers). Systems that query or hurt the swarm
## should run after it (a later sibling in the tree, or a larger process_priority).
## Climbers read the soldiers and turrets last handed over by set_defenders() and write
## their damage to this script's own soldier_damage() / turret_damage(), which the
## WallTroops (the next sibling) applies in the same frame and never writes.
##
## Thread safety: single-thread only (main thread).
##
## Example:
##   var swarm: Swarm = $Swarm
##   swarm.setup(flow, 5.0, GameData.load_json("res://assets/data/enemies.json"),
##           GameData.load_json("res://assets/data/swarm.json"))
##   swarm.set_spawn_sides(PackedFloat32Array([-90.0, 180.0]))
##   swarm.spawn(swarm.kind_index("swarmer"))
##   swarm.enemy_died.connect(func(kind: int, gold: int, pos: Vector3) -> void: purse += gold)
##   swarm.wall_damaged.connect(func(foot: float, spill: float) -> void: wall_hp -= foot + spill)
##   var target := swarm.nearest(turret_x, turret_z, 32.0)
##   if target >= 0:
##       swarm.damage(target, 14.0)

## An enemy died (hp 0). [param gold] is its reward. Emitted from the next step() after the hit.
signal enemy_died(kind: int, gold: int, pos: Vector3)
## A climber jumped from the wall walk into the fort (it is removed, no gold).
## [param spill_damage] was already counted in wall_damaged.
signal enemy_got_inside(kind: int, spill_damage: float, pos: Vector3)
## Wall damage of this frame, emitted by step() when either part is above 0.
## [param foot_damage]: enemies standing at the wall foot (wall damage per second x delta).
## [param spill_damage]: climbers that jumped into the fort this frame.
signal wall_damaged(foot_damage: float, spill_damage: float)

const STRIDE := 16  # floats per MultiMesh instance: 12 transform + 4 colour
## Enemy states (see state_of()).
const STATE_FREE := 0
const STATE_AT_WALL := 1
## Jumped from the wall walk into the fort (hp 0, removed at the next step).
const STATE_CLIMBED := 2
## A climber on the wall walk (see climber_place()); not in the ground grid.
const STATE_ON_WALL := 3

const _REQUIRED_PARAMS := {
	"motion": ["max_step", "speed_jitter"],
	"grid": ["cell_size"],
	"crowd": ["cell_cap", "stop_cap_multiplier", "slow_factor", "side_shuffle", "spread_start",
			"spread_speed", "spread_clamp", "spread_jitter"],
	"spawn": ["radius_min", "radius_max", "side_spread_deg", "lanes_per_side", "lane_spread_deg",
			"lane_stray", "retries"],
	"pile": ["spots", "spot_spacing", "layer_height", "climb_layers", "inset_layers", "layer_inset",
			"climb_speed", "fall_speed", "settle_speed", "arrive_distance", "top_margin"],
	"render": ["hop_rate_walk", "hop_rate_pile", "shade_spread", "flash_time", "flash_color", "aabb_height"],
	"climbers": ["land_lat", "soldier_reach", "turret_reach", "seek", "speed_share", "linger", "approach_share",
			"lat_spread"],
}
const _REQUIRED_KIND_KEYS := ["name", "hp", "speed", "wall_dps", "troop_dps", "gold", "spill",
		"knockable", "climbs", "size", "color", "max_instances", "hop_height"]

## Enemies alive (including ones flagged dead this frame and not yet removed).
var alive := 0
## Enemies that climbed to the top of the wall since the start (landed on the wall walk).
var climbed := 0
## Climbers that jumped from the wall walk into the fort since the start.
var got_inside := 0
## Climbers on the wall walk at the last step.
var on_walls := 0
## Enemies killed since the start.
var kills := 0
## Enemies standing at the wall foot this frame (in a pile, on any layer).
var at_wall := 0
## Wall damage of the last step, split as in the wall_damaged signal.
var frame_foot_damage := 0.0
var frame_spill_damage := 0.0
## Wall damage since the start, by source.
var foot_damage_total := 0.0
var spill_damage_total := 0.0
## Milliseconds the last step() took (remove dead + move + grid), and the last buffer write.
var logic_ms := 0.0
var render_ms := 0.0

# Row components (struct of arrays). Row i is one enemy.
var _px := PackedFloat32Array()      # ground position x
var _pz := PackedFloat32Array()      # ground position z
var _py := PackedFloat32Array()      # height up a pile (0 on the ground)
var _vx := PackedFloat32Array()      # velocity, for aiming ahead
var _vz := PackedFloat32Array()
var _hp := PackedFloat32Array()
var _speed := PackedFloat32Array()   # kind speed with this enemy's jitter
var _phase := PackedFloat32Array()   # bobbing phase
var _shade := PackedFloat32Array()   # colour brightness factor
var _flash := PackedFloat32Array()   # seconds of hit flash left
var _dist := PackedFloat32Array()    # flow distance to the wall at its cell
var _state := PackedByteArray()      # STATE_*
var _uid := PackedInt32Array()
var _ws := PackedFloat32Array()      # climbers: place along the wall walk (s)
var _wl := PackedFloat32Array()      # climbers: place across it (lat, negative = outer edge)
var _idle := PackedFloat32Array()    # climbers: seconds with nothing to fight or walk to
var _rnext := PackedInt32Array()     # climbers: next climber in the same wall-walk bin, or -1
var _pile_count := PackedInt32Array()  # per flow cell: enemies already placed in this pile this frame

# Per kind (index = kind).
var _kind_count := 0
var _kind_names := PackedStringArray()
var _k_hp := PackedFloat32Array()
var _k_speed := PackedFloat32Array()
var _k_wall_dps := PackedFloat32Array()
var _k_troop_dps := PackedFloat32Array()
var _k_spill := PackedFloat32Array()
var _k_gold := PackedInt32Array()
var _k_knock := PackedByteArray()
var _k_climbs := PackedByteArray()
var _k_half_h := PackedFloat32Array()
var _k_off_y := PackedFloat32Array()   # render height offset from the mesh centre to the ground
var _k_hop := PackedFloat32Array()
var _k_radius := PackedFloat32Array()
var _k_color := PackedColorArray()
var _k_base := PackedInt32Array()      # first row of each kind
var _k_cap := PackedInt32Array()       # rows reserved for each kind
var _k_n := PackedInt32Array()         # rows alive of each kind

# Rendering: one MultiMesh and one buffer per kind.
var _mms: Array[MultiMesh] = []
var _bufs: Array[PackedFloat32Array] = []

var _flow: FlowField
var _grid: SpatialGrid
var _wall_h := 0.0
var _next_uid := 1
var _time := 0.0
var _rng := RandomNumberGenerator.new()
var _lanes := PackedFloat32Array()
var _side_angles := PackedFloat32Array([-90.0])
var _target_rng := RandomNumberGenerator.new()  # sample_target's start rows (apart from _rng, so seeded runs keep their sequence)
var _found := PackedInt32Array()       # rows found by _query (reused: a query allocates nothing)
var _line_hits := PackedInt32Array()   # rows on hurt_line's line and how far along it (reused)
var _line_along := PackedFloat32Array()

# The wall walk (attach_wall()) and what the WallTroops handed over (set_defenders(); read only).
var _fort: FortMap
var _rhead := PackedInt32Array()          # per wall-walk bin: first climber in it, or -1
var _d_head := PackedInt32Array()         # per bin: first soldier in it, or -1
var _d_next := PackedInt32Array()         # per soldier: next soldier in its bin, or -1
var _d_s := PackedFloat32Array()          # per soldier: place on the wall walk
var _d_lat := PackedFloat32Array()
var _d_turret := PackedInt32Array()       # per bin: the build spot of a standing turret, or -1
var _spot_s := PackedFloat32Array()       # per build spot: place on the wall walk
var _spot_lat := PackedFloat32Array()
var _soldier_dmg := PackedFloat32Array()  # this step's climber damage per soldier (written only here)
var _turret_dmg := PackedFloat32Array()   # this step's climber damage per build spot (written only here)

# Tuning, copied out of the data once.
var _max_step := 0.05
var _speed_jitter := 0.0
var _cell_cap := 0
var _stop_cap_multiplier := 0
var _slow_factor := 0.0
var _side_shuffle := 0.0
var _spread_start := 0
var _spread_speed := 0.0
var _spread_clamp := 0.0
var _spread_jitter := 0.0
var _radius_min := 0.0
var _radius_max := 0.0
var _side_spread_deg := 0.0
var _lanes_per_side := 0
var _lane_spread_deg := 0.0
var _lane_stray := 0.0
var _retries := 0
var _spots := 0
var _spot_spacing := 0.0
var _layer_height := 0.0
var _climb_layers := 0
var _inset_layers := 0
var _layer_inset := 0.0
var _climb_speed := 0.0
var _fall_speed := 0.0
var _settle_speed := 0.0
var _arrive_distance := 0.0
var _top_margin := 0.0
var _hop_walk := 0.0
var _hop_pile := 0.0
var _shade_spread := 0.0
var _flash_time := 0.0
var _flash_color := Color.WHITE
var _aabb_height := 0.0
var _land_lat := 0.0
var _c_reach := 0.0
var _c_turret_reach := 0.0
var _c_seek := 0.0
var _c_speed_share := 0.0
var _c_linger := 0.0
var _c_approach := 0.0
var _c_lat_spread := 0.0


func _init() -> void:
	set_process(false)


## Builds the swarm. Returns false (after push_error) if a data file is incomplete.
## [param flow_field]: the computed flow field of the map (this is the whole
## fort-facing surface: wall cells, foot cells, rocks). [param wall_height]: height
## of the wall top in metres, where a climber is over. [param enemy_data]: parsed
## enemies.json. [param params]: parsed swarm.json. Call once, before the first frame.
func setup(flow_field: FlowField, wall_height: float, enemy_data: Dictionary, params: Dictionary) -> bool:
	if not GameData.require(params, _REQUIRED_PARAMS.keys(), "swarm.json"):
		return false
	for section: String in _REQUIRED_PARAMS:
		if not GameData.require(params[section], _REQUIRED_PARAMS[section], "swarm.json section " + section):
			return false
	if not GameData.require(enemy_data, ["kinds"], "enemies.json"):
		return false
	var kinds: Array = enemy_data["kinds"]
	if kinds.is_empty():
		push_error("Swarm: enemies.json has no kinds")
		return false
	for kd: Variant in kinds:
		if not GameData.require(kd, _REQUIRED_KIND_KEYS, "enemies.json kind"):
			return false
	_flow = flow_field
	_wall_h = wall_height
	_read_params(params)

	_kind_count = kinds.size()
	var total := 0
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.85
	for kd: Dictionary in kinds:
		var size := GameData.vector3_from(kd["size"])
		_kind_names.append(String(kd["name"]))
		_k_hp.append(float(kd["hp"]))
		_k_speed.append(float(kd["speed"]))
		_k_wall_dps.append(float(kd["wall_dps"]))
		_k_troop_dps.append(float(kd["troop_dps"]))
		_k_spill.append(float(kd["spill"]))
		_k_gold.append(int(kd["gold"]))
		_k_knock.append(1 if bool(kd["knockable"]) else 0)
		_k_climbs.append(1 if bool(kd["climbs"]) else 0)
		_k_half_h.append(size.y * 0.5)
		_k_hop.append(float(kd["hop_height"]))
		_k_radius.append(maxf(size.x, size.z) * 0.5)
		_k_color.append(GameData.color_from(kd["color"]))
		var cap := int(kd["max_instances"])
		_k_base.append(total)
		_k_cap.append(cap)
		_k_n.append(0)
		total += cap
		var mesh := _make_mesh(kd, size)
		var bounds := mesh.get_aabb()
		var fit := Vector3(size.x / maxf(bounds.size.x, 0.001), size.y / maxf(bounds.size.y, 0.001), size.z / maxf(bounds.size.z, 0.001))
		_k_off_y.append(size.y * 0.5 - (bounds.position.y + bounds.size.y * 0.5) * fit.y)
		_mms.append(_make_multimesh(mesh, material, cap))
		_bufs.append(_identity_buffer(cap, fit))

	_px.resize(total)
	_pz.resize(total)
	_py.resize(total)
	_vx.resize(total)
	_vz.resize(total)
	_hp.resize(total)
	_speed.resize(total)
	_phase.resize(total)
	_shade.resize(total)
	_flash.resize(total)
	_dist.resize(total)
	_state.resize(total)
	_uid.resize(total)
	_ws.resize(total)
	_wl.resize(total)
	_idle.resize(total)
	_rnext.resize(total)
	_found.resize(total)
	_line_hits.resize(total)
	_line_along.resize(total)
	_pile_count.resize(flow_field.cells_per_side * flow_field.cells_per_side)
	_grid = SpatialGrid.new(flow_field.origin, flow_field.origin + flow_field.cells_per_side * flow_field.cell_size,
			float((params["grid"] as Dictionary)["cell_size"]), total)
	_rebuild_lanes()
	set_process(true)
	return true


## Seeds the random generator (spawn positions, jitter, crowd shuffling) for repeatable runs.
func seed_rng(value: int) -> void:
	_rng.seed = value


## Index of the kind called [param kind_name] in enemies.json, or -1.
## Example: swarm.spawn(swarm.kind_index("giant"))
func kind_index(kind_name: String) -> int:
	return _kind_names.find(kind_name)


## Number of enemy kinds.
func kind_total() -> int:
	return _kind_count


## Name of kind [param kind].
func kind_name(kind: int) -> String:
	return _kind_names[kind]


## Colour of kind [param kind] (its [r, g, b] in enemies.json).
## Example: debris.burst(pos, swarm.kind_color(kind), 5, 4.0)
func kind_color(kind: int) -> Color:
	return _k_color[kind]


## Rows alive of kind [param kind].
func kind_alive(kind: int) -> int:
	return _k_n[kind]


## Sets the compass sides (angles in degrees: 0 east, 90 south, -90 north) the
## debug wave's packs come from, and picks the pack lanes for them.
func set_spawn_sides(angles_deg: PackedFloat32Array) -> void:
	_side_angles = angles_deg
	_rebuild_lanes()


## Spawns one enemy of [param kind] on the spawn ring, in one of the packs of the
## current sides (a few ignore the packs). Returns false if that kind is full.
func spawn(kind: int) -> bool:
	var px := 0.0
	var pz := 0.0
	for attempt: int in _retries:
		var angle: float
		if _lanes.is_empty() or _rng.randf() < _lane_stray:
			angle = _side_angles[_rng.randi() % _side_angles.size()] + _rng.randf_range(-_side_spread_deg, _side_spread_deg)
		else:
			angle = _lanes[_rng.randi() % _lanes.size()] + _rng.randf_range(-_lane_spread_deg, _lane_spread_deg)
		var radius := _rng.randf_range(_radius_min, _radius_max)
		px = cos(deg_to_rad(angle)) * radius
		pz = sin(deg_to_rad(angle)) * radius
		if _flow.is_open_at(px, pz):
			break
	return spawn_at(kind, px, pz)


## Spawns one enemy of [param kind] at ground position (x, z). Returns false if that kind is full.
func spawn_at(kind: int, x: float, z: float) -> bool:
	var n := _k_n[kind]
	if n >= _k_cap[kind]:
		return false
	var i := _k_base[kind] + n
	_px[i] = x
	_pz[i] = z
	_py[i] = 0.0
	_vx[i] = 0.0
	_vz[i] = 0.0
	_hp[i] = _k_hp[kind]
	_speed[i] = _k_speed[kind] * _rng.randf_range(1.0 - _speed_jitter, 1.0 + _speed_jitter)
	_phase[i] = _rng.randf() * TAU
	_shade[i] = 1.0 - _shade_spread * (0.5 + 0.5 * sin(_phase[i] * 3.0))
	_flash[i] = 0.0
	_dist[i] = 999.0
	_state[i] = STATE_FREE
	_uid[i] = _next_uid
	_next_uid += 1
	_k_n[kind] = n + 1
	alive += 1
	return true


func _process(delta: float) -> void:
	_time += delta
	step(minf(delta, _max_step))
	_write_buffers(_time)


## Advances the swarm by [param dt] seconds: removes the dead (emitting enemy_died /
## enemy_climbed), moves everyone, rebuilds the grid and emits wall_damaged.
## Called by _process; call it directly from a test with a fixed dt.
func step(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_remove_dead()
	var wall_damage := _move(dt)
	_grid.rebuild(_px, _pz, _k_base, _k_n, _state, STATE_ON_WALL)
	frame_foot_damage = wall_damage.x
	frame_spill_damage = wall_damage.y
	foot_damage_total += wall_damage.x
	spill_damage_total += wall_damage.y
	logic_ms = (Time.get_ticks_usec() - t0) / 1000.0
	if wall_damage.x > 0.0 or wall_damage.y > 0.0:
		wall_damaged.emit(wall_damage.x, wall_damage.y)


# --- Queries and damage ---------------------------------------------------------

## The nearest living enemy within [param radius] of ground point (px, pz), or -1.
## Uses the grid of the last step. Example: var t := swarm.nearest(x, z, 32.0)
func nearest(px: float, pz: float, radius: float) -> int:
	var g := _grid
	var cc := g.cell_count
	var cs := g.cell_start
	var sorted := g.sorted
	var inv := 1.0 / g.cell_size
	var x0 := clampi(int((px - radius - g.origin) * inv), 0, g.cells_x - 1)
	var x1 := clampi(int((px + radius - g.origin) * inv), 0, g.cells_x - 1)
	var z0 := clampi(int((pz - radius - g.origin) * inv), 0, g.cells_z - 1)
	var z1 := clampi(int((pz + radius - g.origin) * inv), 0, g.cells_z - 1)
	var best := -1
	var best_d := radius * radius
	for cz: int in range(z0, z1 + 1):
		for cx: int in range(x0, x1 + 1):
			var c := cz * g.cells_x + cx
			var n := cc[c]
			if n == 0:
				continue
			var s := cs[c]
			for k: int in range(s, s + n):
				var i := sorted[k]
				if _hp[i] <= 0.0:
					continue
				var dx := _px[i] - px
				var dz := _pz[i] - pz
				var d := dx * dx + dz * dz
				if d <= best_d:
					best_d = d
					best = i
	return best


## A target for a shot from ground point (px, pz): the nearest living enemy within
## [param radius] among about [param samples] rows spread over every kind (a fixed
## stride from a random start), or, when none of those is in range and not every row
## was looked at, nearest() on the grid. Far cheaper than nearest() at long range with
## thousands alive; the pick is the nearest of the sample, not always the nearest of all.
## Returns -1 when no living enemy is in range. Uses its own random generator.
## Example: var t := swarm.sample_target(x, z, 32.0, 300)
@warning_ignore("integer_division")
func sample_target(px: float, pz: float, radius: float, samples: int) -> int:
	if alive <= 0:
		return -1
	var best := -1
	var best_d := radius * radius
	var saw_all := true
	for k: int in _kind_count:
		var n := _k_n[k]
		if n == 0:
			continue
		var take := mini(n, maxi(1, ceili(float(samples) * n / alive)))
		if take < n:
			saw_all = false
		var stride := maxi(1, n / take)
		var base := _k_base[k]
		var j := _target_rng.randi() % n
		for m: int in take:
			var i := base + j
			j += stride
			if j >= n:
				j -= n
			if _hp[i] <= 0.0 or _state[i] == STATE_ON_WALL:
				continue
			var dx := _px[i] - px
			var dz := _pz[i] - pz
			var d := dx * dx + dz * dz
			if d <= best_d:
				best_d = d
				best = i
	if best >= 0 or saw_all:
		return best
	return nearest(px, pz, radius)


## Hurts one enemy (a shot that hit). Example: swarm.damage(swarm.nearest(x, z, 30.0), 14.0)
func damage(i: int, amount: float) -> void:
	if i < 0:
		return
	_hp[i] -= amount
	_flash[i] = _flash_time


## Hurts every living enemy within [param radius] of (px, pz) that is at least
## [param min_height] up a pile (0 = all). [param knock] > 0 pushes knockable
## enemies away from the centre, strongest at the centre, by up to that many metres
## (a push into rock or wall is skipped). Returns how many were hit.
## Example: swarm.hurt_radius(x, z, 4.0, 70.0, 2.0) is a cannon shell;
## swarm.hurt_radius(x, z, 3.5, 24.0, 0.0, 0.5) is wall blades (only the climbers).
func hurt_radius(px: float, pz: float, radius: float, amount: float, knock: float = 0.0, min_height: float = 0.0) -> int:
	var hit := 0
	for f: int in _query(px, pz, radius):
		var i := _found[f]
		if _py[i] < min_height:
			continue
		_hp[i] -= amount
		_flash[i] = _flash_time
		hit += 1
		if knock > 0.0 and _k_knock[kind_of(i)] == 1:
			var dx := _px[i] - px
			var dz := _pz[i] - pz
			var d := sqrt(dx * dx + dz * dz) + 0.001
			var push := knock * (1.0 - minf(d / radius, 1.0)) / d
			var nx := _px[i] + dx * push
			var nz := _pz[i] + dz * push
			if not _flow.is_blocked_at(nx, nz):
				_px[i] = nx
				_pz[i] = nz
	return hit


## Hurts living enemies along the line from (ax, az) to (bx, bz): those whose
## centre is within [param half_width] (plus their body radius) of it. With
## [param max_hits] > 0 only that many are hit, nearest to the start first (a
## pierce limit); 0 hits all. Returns how many were hit.
## Example: swarm.hurt_line(bx, bz, tx, tz, 0.6, 55.0, 14) is a ballista bolt.
func hurt_line(ax: float, az: float, bx: float, bz: float, half_width: float, amount: float, max_hits: int = 0) -> int:
	var abx := bx - ax
	var abz := bz - az
	var len2 := maxf(abx * abx + abz * abz, 0.0001)
	var mid_x := (ax + bx) * 0.5
	var mid_z := (az + bz) * 0.5
	var reach := sqrt(len2) * 0.5 + half_width + _max_radius()
	var found := 0
	for f: int in _query(mid_x, mid_z, reach):
		var i := _found[f]
		var t := clampf(((_px[i] - ax) * abx + (_pz[i] - az) * abz) / len2, 0.0, 1.0)
		var dx := _px[i] - (ax + abx * t)
		var dz := _pz[i] - (az + abz * t)
		var r := half_width + _k_radius[kind_of(i)]
		if dx * dx + dz * dz <= r * r:
			_line_hits[found] = i
			_line_along[found] = t
			found += 1
	var count := found
	if max_hits > 0 and count > max_hits:
		count = max_hits
	for n: int in count:
		var pick := n
		for m: int in range(n + 1, found):
			if _line_along[m] < _line_along[pick]:
				pick = m
		var i := _line_hits[pick]
		_line_hits[pick] = _line_hits[n]
		_line_along[pick] = _line_along[n]
		_hp[i] -= amount
		_flash[i] = _flash_time
	return count


## The enemy highest up a pile within [param radius] of (px, pz) and at least
## [param min_height] up, or -1. Its position_of() is where the top of that pile is.
func pile_top(px: float, pz: float, radius: float, min_height: float = 0.0) -> int:
	var best := -1
	var best_y := min_height
	for f: int in _query(px, pz, radius):
		var i := _found[f]
		if _py[i] >= best_y:
			best_y = _py[i]
			best = i
	return best


## How many living enemies stand in a pile at the wall foot (STATE_AT_WALL, any layer)
## within [param radius] of ground point (px, pz). Uses the grid of the last step;
## allocates nothing. Example: if swarm.count_at_wall(foot.x, foot.z, 4.5) >= 8: pour()
func count_at_wall(px: float, pz: float, radius: float) -> int:
	var count := 0
	for f: int in _query(px, pz, radius):
		if _state[_found[f]] == STATE_AT_WALL:
			count += 1
	return count


## The enemy highest up any pile on the field (the highest pile), or -1 if all are on the ground.
func highest() -> int:
	var best := -1
	var best_y := 0.0
	for k: int in _kind_count:
		var base := _k_base[k]
		for i: int in range(base, base + _k_n[k]):
			if _py[i] > best_y and _hp[i] > 0.0 and _state[i] != STATE_ON_WALL:
				best_y = _py[i]
				best = i
	return best


## Kind of enemy [param i], or -1 for a row outside every kind.
func kind_of(i: int) -> int:
	for k: int in _kind_count:
		if i < _k_base[k] + _k_cap[k]:
			return k
	return -1


## True when row [param i] holds a living enemy.
func is_alive(i: int) -> bool:
	var k := kind_of(i)
	return k >= 0 and i >= _k_base[k] and i < _k_base[k] + _k_n[k] and _hp[i] > 0.0


## Unique id of the enemy in row i; unlike i it never changes or repeats.
func uid_of(i: int) -> int:
	return _uid[i]


## Remaining hit points of the enemy in row i.
func hp_of(i: int) -> float:
	return _hp[i]


## STATE_FREE (walking), STATE_AT_WALL (in a pile), STATE_ON_WALL (a climber on the wall walk)
## or STATE_CLIMBED (jumped into the fort, about to be removed).
func state_of(i: int) -> int:
	return _state[i]


## Height of the enemy up its pile (0 on the ground).
func height_of(i: int) -> float:
	return _py[i]


## Flow distance (metres of walking left to the wall) of the enemy in row i at its last step.
func flow_distance_of(i: int) -> float:
	return _dist[i]


## World position of the enemy's centre.
func position_of(i: int) -> Vector3:
	return Vector3(_px[i], _k_half_h[kind_of(i)] + _py[i], _pz[i])


## Where the enemy's centre will be in [param secs] seconds if it keeps walking (for aiming ahead).
func lead_position(i: int, secs: float) -> Vector3:
	return Vector3(_px[i] + _vx[i] * secs, _k_half_h[kind_of(i)] + _py[i], _pz[i] + _vz[i] * secs)


## Wall damage per second of kind k (the sum over a pile is what step() reports).
func wall_dps_of(kind: int) -> float:
	return _k_wall_dps[kind]


## Damage per second kind k does to a soldier or a turret when it fights on the wall walk.
func troop_dps_of(kind: int) -> float:
	return _k_troop_dps[kind]


# --- The wall walk (story 005) -------------------------------------------------------

## Lands climbers on [param fort]'s wall walk: from now on an enemy that climbs to the top
## steps onto it at the outer edge and fights there (see the class doc). Call once, after
## setup() and FortMap.build().
## Example: swarm.attach_wall(fort)
func attach_wall(fort: FortMap) -> void:
	_fort = fort
	var spots := fort.spot_count()
	_rhead.resize(fort.bin_count)
	_rhead.fill(-1)
	_d_head.resize(fort.bin_count)
	_d_head.fill(-1)
	_d_turret.resize(fort.bin_count)
	_d_turret.fill(-1)
	_spot_s.resize(spots)
	_spot_lat.resize(spots)
	for i: int in spots:
		_spot_s[i] = fort.spot_s(i)
		_spot_lat[i] = fort.spot_lat(i)
	_turret_dmg.resize(spots)
	_turret_dmg.fill(0.0)


## Hands over the soldiers and turrets the climbers fight, as they stand now; the swarm
## keeps these (read only) until the next call. Per wall-walk bin the first soldier in
## it ([param head], -1 for none); per soldier the next soldier in its bin ([param next],
## -1 at the end) and its place ([param s], [param lat]); per bin the build spot of a
## standing turret ([param turret_bin], -1 for none). soldier_damage() reports by these
## soldier indices. Example: swarm.set_defenders(head, next, s, lat, turret_bin)
func set_defenders(head: PackedInt32Array, next: PackedInt32Array, s: PackedFloat32Array,
		lat: PackedFloat32Array, turret_bin: PackedInt32Array) -> void:
	_d_head = head
	_d_next = next
	_d_s = s
	_d_lat = lat
	_d_turret = turret_bin
	if _soldier_dmg.size() != s.size():
		_soldier_dmg.resize(s.size())
		_soldier_dmg.fill(0.0)


## Damage each soldier took from climbers in the last step, by the soldier indices of the
## last set_defenders() call. Read only: the swarm clears and refills it every step.
## Example: var hurt := swarm.soldier_damage(); hp[j] -= hurt[j]
func soldier_damage() -> PackedFloat32Array:
	return _soldier_dmg


## Damage each build spot's turret took from climbers in the last step (index = FortMap
## spot). Read only: the swarm clears and refills it every step.
## Example: turrets.hurt(spot, swarm.turret_damage()[spot])
func turret_damage() -> PackedFloat32Array:
	return _turret_dmg


## The nearest living climber within [param radius] metres of wall-walk place
## ([param s], [param lat]), measured along and across the walk, or -1. Looks only at the
## wall-walk bins within reach, in the last step's per-bin climber lists.
## Example: var r := swarm.nearest_climber(s, lat, 14.0)
@warning_ignore("integer_division")
func nearest_climber(s: float, lat: float, radius: float) -> int:
	if on_walls == 0:
		return -1
	var nb := _rhead.size()
	var half_l := _fort.perimeter_length * 0.5
	var b := _fort.bin_of(s)
	var k := mini(ceili(radius / _fort.bin_length), nb / 2)
	var best := -1
	var best_d := radius * radius
	for o: int in range(-k, k + 1):
		var i := _rhead[posmod(b + o, nb)]
		while i >= 0:
			if _hp[i] > 0.0:
				var ds := wrapf(_ws[i] - s, -half_l, half_l)
				var dl := _wl[i] - lat
				var d := ds * ds + dl * dl
				if d <= best_d:
					best_d = d
					best = i
			i = _rnext[i]
	return best


## Wall-walk place (s, lat) of climber [param i] (meaningful while state_of(i) is STATE_ON_WALL).
func climber_place(i: int) -> Vector2:
	return Vector2(_ws[i], _wl[i])


## Living climbers on the wall walk in wall-walk bin [param bin] (FortMap.bin_of) at the last
## step, from that bin's climber list; 0 before attach_wall() or for a bin out of range.
## Read only (story 007's HUD counts climbers per compass wall with it).
## Example: for b: int in fort.bin_count: on_bin[b] = swarm.climbers_in_bin(b)
func climbers_in_bin(bin: int) -> int:
	if bin < 0 or bin >= _rhead.size():
		return 0
	var count := 0
	var i := _rhead[bin]
	while i >= 0:
		if _hp[i] > 0.0:
			count += 1
		i = _rnext[i]
	return count


# --- Internals --------------------------------------------------------------------

func _read_params(params: Dictionary) -> void:
	var motion: Dictionary = params["motion"]
	var crowd: Dictionary = params["crowd"]
	var spawn_p: Dictionary = params["spawn"]
	var pile: Dictionary = params["pile"]
	var render: Dictionary = params["render"]
	_max_step = float(motion["max_step"])
	_speed_jitter = float(motion["speed_jitter"])
	_cell_cap = int(crowd["cell_cap"])
	_stop_cap_multiplier = int(crowd["stop_cap_multiplier"])
	_slow_factor = float(crowd["slow_factor"])
	_side_shuffle = float(crowd["side_shuffle"])
	_spread_start = int(crowd["spread_start"])
	_spread_speed = float(crowd["spread_speed"])
	_spread_clamp = float(crowd["spread_clamp"])
	_spread_jitter = float(crowd["spread_jitter"])
	_radius_min = float(spawn_p["radius_min"])
	_radius_max = float(spawn_p["radius_max"])
	_side_spread_deg = float(spawn_p["side_spread_deg"])
	_lanes_per_side = int(spawn_p["lanes_per_side"])
	_lane_spread_deg = float(spawn_p["lane_spread_deg"])
	_lane_stray = float(spawn_p["lane_stray"])
	_retries = int(spawn_p["retries"])
	_spots = int(pile["spots"])
	_spot_spacing = float(pile["spot_spacing"])
	_layer_height = float(pile["layer_height"])
	_climb_layers = int(pile["climb_layers"])
	_inset_layers = int(pile["inset_layers"])
	_layer_inset = float(pile["layer_inset"])
	_climb_speed = float(pile["climb_speed"])
	_fall_speed = float(pile["fall_speed"])
	_settle_speed = float(pile["settle_speed"])
	_arrive_distance = float(pile["arrive_distance"])
	_top_margin = float(pile["top_margin"])
	_hop_walk = float(render["hop_rate_walk"])
	_hop_pile = float(render["hop_rate_pile"])
	_shade_spread = float(render["shade_spread"])
	_flash_time = float(render["flash_time"])
	_flash_color = GameData.color_from(render["flash_color"])
	_aabb_height = float(render["aabb_height"])
	var climb: Dictionary = params["climbers"]
	_land_lat = float(climb["land_lat"])
	_c_reach = float(climb["soldier_reach"])
	_c_turret_reach = float(climb["turret_reach"])
	_c_seek = float(climb["seek"])
	_c_speed_share = float(climb["speed_share"])
	_c_linger = float(climb["linger"])
	_c_approach = float(climb["approach_share"])
	_c_lat_spread = float(climb["lat_spread"])


func _rebuild_lanes() -> void:
	_lanes = PackedFloat32Array()
	for angle: float in _side_angles:
		for lane: int in _lanes_per_side:
			_lanes.append(angle + _rng.randf_range(-_side_spread_deg, _side_spread_deg))


func _max_radius() -> float:
	var r := 0.0
	for k: int in _kind_count:
		r = maxf(r, _k_radius[k])
	return r


## Writes the living enemy rows within radius of (px, pz), from the grid of the last
## step, to the start of _found (reused, so a query allocates nothing); returns how many.
func _query(px: float, pz: float, radius: float) -> int:
	var count := 0
	var g := _grid
	var cc := g.cell_count
	var cs := g.cell_start
	var sorted := g.sorted
	var inv := 1.0 / g.cell_size
	var x0 := clampi(int((px - radius - g.origin) * inv), 0, g.cells_x - 1)
	var x1 := clampi(int((px + radius - g.origin) * inv), 0, g.cells_x - 1)
	var z0 := clampi(int((pz - radius - g.origin) * inv), 0, g.cells_z - 1)
	var z1 := clampi(int((pz + radius - g.origin) * inv), 0, g.cells_z - 1)
	var r2 := radius * radius
	for cz: int in range(z0, z1 + 1):
		for cx: int in range(x0, x1 + 1):
			var c := cz * g.cells_x + cx
			var n := cc[c]
			if n == 0:
				continue
			var s := cs[c]
			for k: int in range(s, s + n):
				var i := sorted[k]
				if _hp[i] <= 0.0:
					continue
				var dx := _px[i] - px
				var dz := _pz[i] - pz
				if dx * dx + dz * dz <= r2:
					_found[count] = i
					count += 1
	return count


## Removes rows with hp <= 0 (swap with the last row of the kind) and reports them.
func _remove_dead() -> void:
	for k: int in _kind_count:
		var base := _k_base[k]
		var end := base + _k_n[k]
		var i := base
		while i < end:
			if _hp[i] > 0.0:
				i += 1
				continue
			var pos := Vector3(_px[i], _k_half_h[k] + _py[i], _pz[i])
			var climbed_over := _state[i] == STATE_CLIMBED
			var last := end - 1
			_px[i] = _px[last]
			_pz[i] = _pz[last]
			_py[i] = _py[last]
			_vx[i] = _vx[last]
			_vz[i] = _vz[last]
			_hp[i] = _hp[last]
			_speed[i] = _speed[last]
			_phase[i] = _phase[last]
			_shade[i] = _shade[last]
			_flash[i] = _flash[last]
			_dist[i] = _dist[last]
			_state[i] = _state[last]
			_uid[i] = _uid[last]
			_ws[i] = _ws[last]
			_wl[i] = _wl[last]
			_idle[i] = _idle[last]
			end -= 1
			_k_n[k] -= 1
			alive -= 1
			if climbed_over:
				enemy_got_inside.emit(k, _k_spill[k], pos)
			else:
				kills += 1
				enemy_died.emit(k, _k_gold[k], pos)


## Moves every enemy. Returns Vector2(foot damage, spill damage) of this frame.
@warning_ignore("integer_division")
func _move(dt: float) -> Vector2:
	# Read-only views (reading through a local never copies). Arrays written in the
	# loop (_px, _pz, ...) are used as members, so writes happen in place.
	var fl := _flow
	var fn := fl.cells_per_side
	var fo := fl.origin
	var finv := 1.0 / fl.cell_size
	var f_kind := fl.cell_kind
	var f_dist := fl.dist
	var f_dx := fl.dir_x
	var f_dz := fl.dir_z
	var f_cx := fl.foot_x
	var f_cz := fl.foot_z
	var f_tx := fl.foot_tx
	var f_tz := fl.foot_tz
	var open := FlowField.OPEN
	var cc := _grid.cell_count
	var g0 := _grid.origin
	var ginv := 1.0 / _grid.cell_size
	var gnx := _grid.cells_x
	var gnz := _grid.cells_z
	var ahead_dist := _grid.cell_size
	var cap := _cell_cap
	var stop_cap := _cell_cap * _stop_cap_multiplier
	var slow := _slow_factor
	var shuffle := _side_shuffle
	var spread_start := _spread_start
	var spread_speed := _spread_speed
	var spread_clamp := _spread_clamp
	var spread_jitter := _spread_jitter
	var spots := _spots
	var spot_spacing := _spot_spacing
	var layer_h := _layer_height
	var climb_layers := _climb_layers
	var inset_layers := _inset_layers
	var layer_inset := _layer_inset
	var arrive := _arrive_distance
	var wall_h := _wall_h
	var top_y := _wall_h + _top_margin
	var fall := _fall_speed * dt
	var climb_step := _climb_speed * dt
	var settle := _settle_speed * dt
	var flash_dt := dt
	var rng := _rng
	var foot_damage := 0.0
	var spill_damage := 0.0
	var wall_count := 0
	# The wall walk: the climbers on it and the soldiers and turrets they fight (read-only
	# views of the arrays set_defenders() handed over).
	var fort := _fort
	var walled := fort != null
	var nb := _rhead.size()
	var plen := fort.perimeter_length if walled else 1.0
	var half_l := plen * 0.5
	var inv_bl := 1.0 / fort.bin_length if walled else 1.0
	var walk := fort.walk_half if walled else 0.0
	var d_head := _d_head
	var d_next := _d_next
	var d_s := _d_s
	var d_lat := _d_lat
	var d_turret := _d_turret
	var spot_s := _spot_s
	var spot_lat := _spot_lat
	var land_lat := _land_lat
	var reach2 := _c_reach * _c_reach
	var turret_reach2 := _c_turret_reach * _c_turret_reach
	var reach_bins := ceili(_c_reach * inv_bl)
	var turret_bins := ceili(_c_turret_reach * inv_bl)
	var seek_bins := mini(int(_c_seek * inv_bl), nb / 2)
	var soldier_stop := _c_reach * _c_approach
	var turret_stop := _c_turret_reach * _c_approach
	var lat_spread := _c_lat_spread
	var linger := _c_linger
	var wall_speed := _c_speed_share
	var on_wall := 0
	var got_in := 0
	_rhead.fill(-1)
	_soldier_dmg.fill(0.0)
	_turret_dmg.fill(0.0)
	_pile_count.fill(0)
	for k: int in _kind_count:
		var base := _k_base[k]
		var end := base + _k_n[k]
		var wall_dmg := _k_wall_dps[k] * dt
		var fight_dmg := _k_troop_dps[k] * dt
		var climbs := _k_climbs[k] == 1
		var spill := _k_spill[k]
		for i: int in range(base, end):
			if _flash[i] > 0.0:
				_flash[i] -= flash_dt
			if _state[i] == STATE_ON_WALL:
				# A climber on the wall walk: fight the nearest soldier within reach, else a
				# turret within reach, else walk to the nearest soldier or turret within seek,
				# else after lingering jump into the fort.
				var rs := _ws[i]
				var rl := _wl[i]
				var rb := clampi(int(rs * inv_bl), 0, nb - 1)
				var foe := -1
				var foe_d := reach2
				for o: int in range(-reach_bins, reach_bins + 1):
					var j := d_head[posmod(rb + o, nb)]
					while j >= 0:
						var fs := wrapf(d_s[j] - rs, -half_l, half_l)
						var fl2 := d_lat[j] - rl
						var fd := fs * fs + fl2 * fl2
						if fd <= foe_d:
							foe_d = fd
							foe = j
						j = d_next[j]
				var fighting := foe >= 0
				if fighting:
					_soldier_dmg[foe] += fight_dmg
				else:
					for o: int in range(-turret_bins, turret_bins + 1):
						var spot_i := d_turret[posmod(rb + o, nb)]
						if spot_i < 0:
							continue
						var ts := wrapf(spot_s[spot_i] - rs, -half_l, half_l)
						var tl := spot_lat[spot_i] - rl
						if ts * ts + tl * tl <= turret_reach2:
							_turret_dmg[spot_i] += fight_dmg
							fighting = true
							break
				if fighting:
					_idle[i] = 0.0
				else:
					var gs := rs
					var gl := walk  # nothing in sight: drift to the inner edge, where it jumps down
					var stop := 0.0
					var found := false
					for o: int in seek_bins + 1:
						for dir_i: int in 2:
							var bb := posmod(rb + (o if dir_i == 0 else -o), nb)
							var j := d_head[bb]
							if j >= 0:
								gs = d_s[j]
								gl = d_lat[j]
								stop = soldier_stop
								found = true
								break
							var spot_i := d_turret[bb]
							if spot_i >= 0:
								gs = spot_s[spot_i]
								gl = spot_lat[spot_i]
								stop = turret_stop
								found = true
								break
						if found:
							break
					if found:
						_idle[i] = 0.0
						gl = clampf(gl + sin(_phase[i] * 2.0) * lat_spread, -walk, walk)
					else:
						_idle[i] += dt
						if _idle[i] >= linger:
							# Nothing to fight: it jumps into the fort (spill damage, no gold).
							got_in += 1
							spill_damage += spill
							_hp[i] = 0.0
							_state[i] = STATE_CLIMBED
							continue
					var ms := wrapf(gs - rs, -half_l, half_l)
					var ml := gl - rl
					var md := sqrt(ms * ms + ml * ml)
					if md > stop:
						var st := minf(_speed[i] * wall_speed * dt, md - stop)
						rs = fposmod(rs + ms / md * st, plen)
						rl = clampf(rl + ml / md * st, -walk, walk)
						_ws[i] = rs
						_wl[i] = rl
						rb = clampi(int(rs * inv_bl), 0, nb - 1)
						var wp := fort.walk_point(rs, rl)
						_px[i] = wp.x
						_pz[i] = wp.y
				_rnext[i] = _rhead[rb]
				_rhead[rb] = i
				on_wall += 1
				continue
			var x := _px[i]
			var z := _pz[i]
			var fc := clampi(int((x - fo) * finv), 0, fn - 1) + clampi(int((z - fo) * finv), 0, fn - 1) * fn
			var d := f_dist[fc]
			_dist[i] = d
			_state[i] = STATE_FREE
			var s := _speed[i]
			var vx := 0.0
			var vz := 0.0
			var side := 0.0
			if d == 0.0:
				var cxp := f_cx[fc]
				var czp := f_cz[fc]
				var dxc := cxp - x
				var dzc := czp - z
				var dc := sqrt(dxc * dxc + dzc * dzc)
				if dc < arrive:
					# At the wall: take a place in this cell's pile.
					var tx := cxp
					var tz := czp
					var target_y := 0.0
					var layer := 0
					if climbs:
						var rank := _pile_count[fc]
						_pile_count[fc] = rank + 1
						layer = rank / spots
						var spot := float(rank % spots) - (spots - 1) * 0.5
						var inset := float(inset_layers - mini(layer, inset_layers)) * layer_inset
						tx = cxp + f_tx[fc] * spot * spot_spacing + f_tz[fc] * inset
						tz = czp + f_tz[fc] * spot * spot_spacing - f_tx[fc] * inset
						target_y = layer * layer_h
						if layer >= climb_layers:
							# Top of the pile: climb straight up the wall face.
							target_y = top_y
							tx = cxp
							tz = czp
					var y := _py[i]
					y = move_toward(y, target_y, climb_step) if y < target_y else maxf(y - fall, target_y)
					_py[i] = y
					var mvx := tx - x
					var mvz := tz - z
					var ml := sqrt(mvx * mvx + mvz * mvz)
					if ml > 0.01:
						var st := minf(ml, settle)
						x += mvx / ml * st
						z += mvz / ml * st
					_px[i] = x
					_pz[i] = z
					_vx[i] = 0.0
					_vz[i] = 0.0
					_state[i] = STATE_AT_WALL
					wall_count += 1
					foot_damage += wall_dmg
					if layer >= climb_layers and y >= wall_h:
						# Over the top: it steps onto the wall walk at the outer edge, out of the pile
						# and the ground grid; with no wall walk attached it jumps straight in.
						climbed += 1
						if walled:
							var top := fort.closest_wall(Vector2(x, z))
							var lb := clampi(int(top.z * inv_bl), 0, nb - 1)
							var wp := fort.walk_point(top.z, land_lat)
							_ws[i] = top.z
							_wl[i] = land_lat
							_idle[i] = 0.0
							_px[i] = wp.x
							_pz[i] = wp.y
							_py[i] = wall_h
							_state[i] = STATE_ON_WALL
							_rnext[i] = _rhead[lb]
							_rhead[lb] = i
							on_wall += 1
						else:
							got_in += 1
							spill_damage += spill
							_hp[i] = 0.0
							_state[i] = STATE_CLIMBED
					continue
				vx = dxc / dc
				vz = dzc / dc
			elif d < 0.0:
				# Pushed somewhere unreachable: drift toward the fort.
				var l := sqrt(x * x + z * z) + 0.001
				vx = -x / l
				vz = -z / l
			else:
				vx = f_dx[fc]
				vz = f_dz[fc]
				# Crowding: a full cell ahead slows the enemy and shuffles it sideways.
				# Next to the wall the crowd keeps creeping in, which is what builds the piles.
				var axp := x + vx * ahead_dist
				var azp := z + vz * ahead_dist
				var ahead := cc[clampi(int((azp - g0) * ginv), 0, gnz - 1) * gnx + clampi(int((axp - g0) * ginv), 0, gnx - 1)]
				if ahead >= cap:
					var near_wall := f_dist[clampi(int((axp - fo) * finv), 0, fn - 1) + clampi(int((azp - fo) * finv), 0, fn - 1) * fn] == 0.0
					s *= 0.0 if ahead >= stop_cap and not near_wall else slow
					side = rng.randf_range(-shuffle, shuffle)
				# Spread: in a crowded cell drift toward the emptier side, so a column fans out into a front.
				var own := cc[clampi(int((z - g0) * ginv), 0, gnz - 1) * gnx + clampi(int((x - g0) * ginv), 0, gnx - 1)]
				if own >= spread_start:
					var left := cc[clampi(int((z + vx * ahead_dist - g0) * ginv), 0, gnz - 1) * gnx + clampi(int((x - vz * ahead_dist - g0) * ginv), 0, gnx - 1)]
					var right := cc[clampi(int((z - vx * ahead_dist - g0) * ginv), 0, gnz - 1) * gnx + clampi(int((x + vz * ahead_dist - g0) * ginv), 0, gnx - 1)]
					# side > 0 moves along (-vz, vx), the "left" probe direction.
					side += clampf(float(right - left), -spread_clamp, spread_clamp) * spread_speed \
							+ rng.randf_range(-spread_jitter, spread_jitter) * spread_speed
			if _py[i] > 0.0:
				_py[i] = maxf(_py[i] - fall, 0.0)
			var nxp := x + (vx * s - vz * side) * dt
			var nzp := z + (vz * s + vx * side) * dt
			var nfc := clampi(int((nxp - fo) * finv), 0, fn - 1) + clampi(int((nzp - fo) * finv), 0, fn - 1) * fn
			if f_kind[nfc] == open:
				x = nxp
				z = nzp
			else:
				# The step ran into rock or wall: try the forward part alone, then slide
				# along one axis, so a lone enemy (no crowd to shuffle it) never sticks on a corner.
				nxp = x + vx * s * dt
				nzp = z + vz * s * dt
				if f_kind[clampi(int((nxp - fo) * finv), 0, fn - 1) + clampi(int((nzp - fo) * finv), 0, fn - 1) * fn] == open:
					x = nxp
					z = nzp
				elif f_kind[clampi(int((nxp - fo) * finv), 0, fn - 1) + clampi(int((z - fo) * finv), 0, fn - 1) * fn] == open:
					x = nxp
				elif f_kind[clampi(int((x - fo) * finv), 0, fn - 1) + clampi(int((nzp - fo) * finv), 0, fn - 1) * fn] == open:
					z = nzp
			_px[i] = x
			_pz[i] = z
			_vx[i] = vx * s
			_vz[i] = vz * s
	at_wall = wall_count
	on_walls = on_wall
	got_inside += got_in
	return Vector2(foot_damage, spill_damage)


## Writes every enemy into its kind's MultiMesh buffer (position and colour; the
## basis was written once in setup).
func _write_buffers(t: float) -> void:
	var t0 := Time.get_ticks_usec()
	var hop_walk := _hop_walk
	var hop_pile := _hop_pile
	var fr := _flash_color.r
	var fg := _flash_color.g
	var fb := _flash_color.b
	for k: int in _kind_count:
		# Take the buffer out of the array so this function is its only owner and
		# the writes below are in place.
		var buf: PackedFloat32Array = _bufs[k]
		_bufs[k] = PackedFloat32Array()
		var base := _k_base[k]
		var n := _k_n[k]
		var col := _k_color[k]
		var cr := col.r
		var cg := col.g
		var cb := col.b
		var off_y := _k_off_y[k]
		var hop_h := _k_hop[k]
		for j: int in n:
			var i := base + j
			var o := j * STRIDE
			var rate := hop_walk if _state[i] == STATE_FREE else hop_pile
			buf[o + 3] = _px[i]
			buf[o + 7] = off_y + _py[i] + absf(sin(t * rate + _phase[i])) * hop_h
			buf[o + 11] = _pz[i]
			if _flash[i] > 0.0:
				buf[o + 12] = fr
				buf[o + 13] = fg
				buf[o + 14] = fb
			else:
				var sh := _shade[i]
				buf[o + 12] = cr * sh
				buf[o + 13] = cg * sh
				buf[o + 14] = cb * sh
		var mm := _mms[k]
		mm.buffer = buf
		mm.visible_instance_count = n
		_bufs[k] = buf
	render_ms = (Time.get_ticks_usec() - t0) / 1000.0


## The mesh of a kind: the first mesh of the .glb named by its optional "mesh" key, else a box of its size.
func _make_mesh(kd: Dictionary, size: Vector3) -> Mesh:
	if kd.has("mesh"):
		var scene := load(String(kd["mesh"])) as PackedScene
		if scene != null:
			var root := scene.instantiate()
			var found := _first_mesh(root)
			root.free()
			if found != null:
				return found
		push_error("Swarm: could not take a mesh from %s, using a box" % kd["mesh"])
	var box := BoxMesh.new()
	box.size = size
	return box


func _first_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return (node as MeshInstance3D).mesh
	for child: Node in node.get_children():
		var found := _first_mesh(child)
		if found != null:
			return found
	return null


func _make_multimesh(mesh: Mesh, material: Material, capacity: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	var extent := _flow.cells_per_side * _flow.cell_size
	mmi.custom_aabb = AABB(Vector3(_flow.origin, -5.0, _flow.origin), Vector3(extent, _aabb_height, extent))
	add_child(mmi)
	return mm


## A MultiMesh buffer of identical diagonal transforms (the basis scales the mesh to the
## kind's size) and opaque white. Per instance: basis row 0 + origin.x, row 1 + origin.y,
## row 2 + origin.z, then rgba.
func _identity_buffer(capacity: int, fit: Vector3) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(capacity * STRIDE)
	for i: int in capacity:
		var o := i * STRIDE
		b[o] = fit.x
		b[o + 5] = fit.y
		b[o + 10] = fit.z
		b[o + 12] = 1.0
		b[o + 13] = 1.0
		b[o + 14] = 1.0
		b[o + 15] = 1.0
	return b
