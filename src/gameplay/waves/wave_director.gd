class_name WaveDirector
extends Node
## The wave loop (design/game-brief.md: Core loop, Goal & fail state, Challenge, First
## minute; story 004): a build pause, a wave from 1-3 telegraphed compass sides, and once
## it is cleared the bonus, the turret repair and the next pause; endless, until the wall
## falls. It drives GameState's phases (game_state.gd holds the transition table):
##
##   BUILD      the pause counts down (first_build_time before the first wave, build_time
##              later; start_key ends it at once). SideArrows show the next wave's sides.
##              At 0: the arrows hide, GameState.begin_wave(), the wave's spawner starts.
##   WAVE       the spawner spawns each count column's enemies spread evenly over the wave's
##              spawn seconds (the first of a kind at once), in packs from its sides
##              (Swarm.set_spawn_sides + Swarm.spawn; a spawn refused because the kind is full
##              is retried next frame). The wave is cleared when everything is spawned and
##              Swarm.alive is 0 (killed, or climbed over and gone): TurretSlots.repair_all(),
##              GameState.clear_wave() (pays the bonus, emits wave_cleared), the next wave's
##              sides are picked (seeded random) and the next pause starts.
##   GAME_OVER  on GameState.wall_fell: spawning stops, the arrows hide and the scene tree is
##              paused (the run ends); restart_key unpauses and reloads the scene. This node
##              must keep processing while paused (PROCESS_MODE_ALWAYS here or on a parent)
##              and the gameplay nodes must be PROCESS_MODE_PAUSABLE.
##
## Wave n is row n of waves.json; past the last row it is the last row's counts x
## endless.scale^(n - rows), rounded, its spawn seconds + endless.spawn_seconds_per_wave x
## (n - rows), and its sides.
##
## Runs after the Swarm (a later sibling) so the clear check sees this frame's alive count.
##
## Thread safety: main thread only.
##
## Example:
##   director.setup(GameData.load_json("res://assets/data/waves.json"), swarm, turrets, state, arrows)
##   director.begin()                                   # 30 s of building before wave 1
##   director.begin(3, 0.0, PackedInt32Array([0, 2]))   # bench: wave 3 now, from North and South

## Seconds left of the build pause (BUILD).
var build_time_left := 0.0
## Enemies of the running wave spawned so far, and the wave's total.
var spawned := 0
var wave_total := 0
## The next wave's sides during BUILD, the running wave's during WAVE (indices into the
## compass sides of waves.json: 0 North, 1 East, 2 South, 3 West).
var sides := PackedInt32Array()
## The key that starts the next wave during the build pause, and the one that restarts the
## game after the wall fell (waves.json start_key, restart_key).
var start_key: Key = KEY_NONE
var restart_key: Key = KEY_NONE

var _swarm: Swarm
var _turrets: TurretSlots
var _state: GameState
var _arrows: SideArrows
var _rng := RandomNumberGenerator.new()
var _first_build_time := 0.0
var _build_time := 0.0
var _rows: Array = []
var _kinds := PackedInt32Array()
var _endless_scale := 1.0
var _endless_seconds := 0.0
var _side_names := PackedStringArray()
var _side_angles := PackedFloat32Array()
var _totals := PackedInt32Array()
var _done := PackedInt32Array()
var _spawn_seconds := 0.0
var _spawn_elapsed := 0.0


func _ready() -> void:
	_rng.randomize()
	set_process(false)
	set_process_unhandled_input(false)


## Reads [param data] (parsed waves.json), builds the [param arrows] and takes the systems it
## drives. Returns false after push_error when the data is incomplete, a row is malformed or
## count_kinds names an unknown enemy kind. Call once, after the swarm's setup, then begin().
func setup(data: Dictionary, swarm: Swarm, turrets: TurretSlots, state: GameState, arrows: SideArrows) -> bool:
	if not (GameData.require(data, ["first_build_time", "build_time", "start_key", "restart_key", "count_kinds",
			"waves", "endless", "sides", "arrows"], "waves.json")
			and GameData.require(data["endless"], ["scale", "spawn_seconds_per_wave"], "waves.json endless")):
		return false
	for kind_name: String in data["count_kinds"]:
		var kind := swarm.kind_index(kind_name)
		if kind < 0:
			push_error("WaveDirector: waves.json count_kinds names an unknown enemy kind '%s'" % kind_name)
			return false
		_kinds.append(kind)
	for side: Array in data["sides"]:
		_side_names.append(String(side[0]))
		_side_angles.append(float(side[1]))
	var columns := _kinds.size() + 2
	for row: Array in data["waves"]:
		if row.size() != columns or int(row[columns - 1]) < 1 or int(row[columns - 1]) > _side_angles.size():
			push_error("WaveDirector: waves.json row %s needs %d counts, spawn seconds and 1-%d sides" % [
					row, _kinds.size(), _side_angles.size()])
			return false
	_rows = data["waves"]
	if _rows.is_empty():
		push_error("WaveDirector: waves.json has no waves")
		return false
	start_key = OS.find_keycode_from_string(String(data["start_key"]))
	restart_key = OS.find_keycode_from_string(String(data["restart_key"]))
	if start_key == KEY_NONE or restart_key == KEY_NONE:
		push_error("WaveDirector: waves.json start_key '%s' or restart_key '%s' is not a key name" % [
				data["start_key"], data["restart_key"]])
		return false
	_first_build_time = float(data["first_build_time"])
	_build_time = float(data["build_time"])
	_endless_scale = float(data["endless"]["scale"])
	_endless_seconds = float(data["endless"]["spawn_seconds_per_wave"])
	_swarm = swarm
	_turrets = turrets
	_state = state
	_arrows = arrows
	return arrows.setup(_side_angles, data["arrows"])


## Seeds the random side picks, for repeatable runs.
func seed_rng(value: int) -> void:
	_rng.seed = value


## Starts the run: the build pause before wave [param first_wave], lasting [param first_pause]
## seconds (below 0: first_build_time; 0 starts the wave on the next frame), with the wave
## coming from [param first_sides] (indices into the compass sides; empty: picked at random).
## Call once, after setup().
func begin(first_wave: int = 1, first_pause: float = -1.0, first_sides := PackedInt32Array()) -> void:
	_state.wall_fell.connect(_on_wall_fell)
	_state.wave = maxi(first_wave, 1) - 1
	var chosen := PackedInt32Array()
	for side: int in first_sides:
		if side >= 0 and side < _side_angles.size() and not chosen.has(side):
			chosen.append(side)
	_start_pause(first_pause if first_pause >= 0.0 else _first_build_time, chosen)
	set_process(true)
	set_process_unhandled_input(true)


## Wave [param n] (1 = the first) as {"counts": PackedInt32Array, one per count_kinds entry;
## "seconds": its spawn seconds; "sides": how many compass sides it comes from}.
## Example: var giants: int = director.wave_def(3)["counts"][2]
func wave_def(n: int) -> Dictionary:
	var row: Array = _rows[mini(maxi(n, 1), _rows.size()) - 1]
	var extra := maxi(n - _rows.size(), 0)
	var grow := pow(_endless_scale, extra)
	var counts := PackedInt32Array()
	for column: int in _kinds.size():
		counts.append(roundi(float(row[column]) * grow))
	return {"counts": counts, "seconds": float(row[_kinds.size()]) + _endless_seconds * extra,
			"sides": int(row[_kinds.size() + 1])}


## The names of [member sides] joined by "+", e.g. "North+West".
func sides_text() -> String:
	var names := PackedStringArray()
	for side: int in sides:
		names.append(_side_names[side])
	return "+".join(names)


func _process(delta: float) -> void:
	if _state.phase == GameState.Phase.BUILD:
		build_time_left -= delta
		if build_time_left <= 0.0:
			_start_wave()
	elif _state.phase == GameState.Phase.WAVE:
		_spawn(delta)
		if spawned >= wave_total and _swarm.alive == 0:
			_turrets.repair_all()
			_state.clear_wave()
			_start_pause(_build_time, PackedInt32Array())


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == start_key and _state.phase == GameState.Phase.BUILD:
		get_viewport().set_input_as_handled()
		_start_wave()
	elif key.keycode == restart_key and _state.phase == GameState.Phase.GAME_OVER:
		get_viewport().set_input_as_handled()
		get_tree().paused = false
		get_tree().reload_current_scene()


## Begins the build pause of [param seconds] before the next wave, from [param chosen] sides
## (empty: picked at random) and shows their arrows.
func _start_pause(seconds: float, chosen: PackedInt32Array) -> void:
	build_time_left = seconds
	sides = chosen if not chosen.is_empty() else _pick_sides(int(wave_def(_state.wave + 1)["sides"]))
	_arrows.show_sides(sides)


## [param count] different compass sides at random (a partial shuffle), in compass order.
func _pick_sides(count: int) -> PackedInt32Array:
	var pool := PackedInt32Array(range(_side_angles.size()))
	var picked := PackedInt32Array()
	for i: int in mini(count, pool.size()):
		var j := _rng.randi_range(i, pool.size() - 1)
		var swap := pool[i]
		pool[i] = pool[j]
		pool[j] = swap
		picked.append(pool[i])
	picked.sort()
	return picked


## Ends the pause: the next wave's spawner starts from its sides.
func _start_wave() -> void:
	var def := wave_def(_state.wave + 1)
	_totals = def["counts"]
	_done.resize(_totals.size())
	_done.fill(0)
	wave_total = 0
	for total: int in _totals:
		wave_total += total
	spawned = 0
	_spawn_seconds = def["seconds"]
	_spawn_elapsed = 0.0
	var angles := PackedFloat32Array()
	for side: int in sides:
		angles.append(_side_angles[side])
	_swarm.set_spawn_sides(angles)
	_arrows.hide_all()
	_state.begin_wave()


## Spawns what is due by now: ceil(total x elapsed / spawn seconds) of each kind.
func _spawn(delta: float) -> void:
	_spawn_elapsed += delta
	var progress := 1.0 if _spawn_seconds <= 0.0 else minf(_spawn_elapsed / _spawn_seconds, 1.0)
	for column: int in _kinds.size():
		var due := ceili(_totals[column] * progress)
		while _done[column] < due and _swarm.spawn(_kinds[column]):
			_done[column] += 1
			spawned += 1


func _on_wall_fell() -> void:
	_arrows.hide_all()
	get_tree().paused = true
