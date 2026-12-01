extends Node3D
## The game scene (design/game-brief.md): the star fort (FortMap), the Swarm walking its
## flow field, the turrets and wall-foot tools on the build spots (TurretSlots) with their
## Projectiles and Debris, the player's Rocks (story 006), the GameState (gold, wall HP, wave, phase), the SideArrows and the WaveDirector
## that runs the waves (story 004), a BenchDriver, the OrbitCamera (assets/data/camera.json)
## and the Hud in the HUD CanvasLayer (assets/data/hud.json; story 007). Clicked build spots
## are printed as "SPOT_CLICKED <i>".
##
## Wiring: kills pay their kind's gold (Swarm.enemy_died -> GameState.add_gold) and the
## wall takes the swarm's damage each frame (Swarm.wall_damaged -> GameState.damage_wall).
## When the wall falls the WaveDirector pauses the tree: this node is PROCESS_MODE_ALWAYS
## (so the Hud, the OrbitCamera, the BenchDriver and the WaveDirector's restart key keep working) and the
## gameplay nodes are PROCESS_MODE_PAUSABLE.
##
## Tree order matters: FortMap, Swarm, WallTroops, then TurretSlots, Projectiles, Rocks, Debris,
## GameState, SideArrows, WaveDirector (systems that query or hurt the swarm run after it).
## Each frame the Swarm steps first (its climbers, landed on the FortMap's wall walk through
## Swarm.attach_wall, read the soldiers the WallTroops handed over at the end of the last
## frame and write their own damage arrays), then the WallTroops applies that damage, its
## soldiers act and it hands the fresh soldier bins over (story 005).
##
## Bench-only (with --bench):
##   --wave=N             the first wave played is wave N (default 1).
##   --wall=HP            start with the wall at HP (above its full HP it raises the full HP).
##   --side=1, --side=0,2 force the first wave's sides (0 North, 1 East, 2 South, 3 West).
##   --pause=S            the first build pause lasts S seconds (0 starts the wave at once).
##   --debug-wave         no wave director: the old debug wave from assets/data/debug_wave.json
##                        starts at once; --swarmers --brutes --giants --wave-time --sides
##                        override it (see bench_driver.gd).
##   --hover-spot=N       at --hover-at seconds (default 1) send a mouse move and a left
##                        click to build spot N's place on screen into the viewport
##                        (_input, GUI, _unhandled_input).
##   --build=all          build a turret on every spot, cycling the kinds in turrets.json
##                        order (Archer, Cannon, Ballista), ignoring gold.
##   --build=thin         the first kind (Archer) on every third spot, ignoring gold.
##   --tools=thin         per bastion Wall Blades (key 5) on the spot next to its tip on the
##                        lower-s side and an Oil Cauldron (key 4) on the other, ignoring gold
##                        (built before --build).
##   --rocks=auto         drop rocks on the highest pile whenever they are ready and the pile
##                        top is at least --rocks-min metres up (default 1.5).
##   --click-ground=x,z   like --click, at the screen place of ground point (x, 0, z): with
##                        nothing armed it drops rocks there or is refused. --click-repeat=S
##                        sends the same click again S seconds later (refused while cooling down).
##   --arm=K              arm the turret kind with hotkey K, as if K were pressed.
##   --gold=N             set the gold balance to N at the start.
##   --damage-spot=i,a    hurt the turret on spot i by a at --damage-at seconds (default 2).
##   --arm=K              also arms the troop kind with hotkey K (6, 7, 8) when K is no turret's.
##   --troops=thin        per bastion a Spearmen squad at the tip, Crossbowmen 9 m to one side
##                        and Swordsmen 14 m to the other, ignoring gold (80 soldiers).
##   --troops=full        per bastion Spearmen at the tip and 5 m past the middle of the next
##                        wall, Crossbowmen 9 m either side of the tip and Swordsmen in the
##                        middle of the next wall, ignoring gold (136 soldiers).
##   --click=x,z          like --hover-spot, at the screen place of world point (x, wall top, z).
## With --bench it also prints once a second
##   "WALL t=<s> on_walls=<climbers on the wall walk now> climbed=<n> inside=<n> soldiers=<n>
##    lost=<n> stabs=<n> blows=<n> bolts=<n> smashed=<n>"
## and "SQUAD_PLACED <kind> men=<n> s=<s> gold=<n> soldiers=<n>" when a click places a squad.
## --seed=N seeds the swarm and the side picks (with or without --bench). With --bench it
## prints once a second
##   "WAVE t=<s> wave=<n> phase=<BUILD|WAVE|GAME_OVER> wall=<hp> gold=<n> kills=<n> alive=<n>
##    spawned=<n of this wave> sides=<names>"
##   "TURRETS t=<s> built=<n> smashed=<n> in_flight=<n> fired=<n> debris=<n> gold=<n>
##    pile=<x>,<z>,<height of the highest pile top>"
##   "TOOLS t=<s> pours=<oil pours> blade_cuts=<enemies cut by blades> rocks=<rock drops>
##    rock_hits=<enemies hit by rocks> cooldown=<seconds until the rocks are ready>"
## and, as they happen, "ROCKS_DROPPED ...", "ROCKS_REFUSED <reason>", "WAVE_START ...", "WAVE_CLEAR ...", "REPAIR spot=<i> hp=<hp>" (the
## --damage-spot turret after a clear), "GAME_OVER ...", "TURRET_HURT ..." and
## "BUILD_REFUSED <reason>".
##
## Run: godot --path . --windowed --resolution 1280x720 res://src/main.tscn -- --bench --build=thin --pause=5 --quit-at=60

@onready var _fort: FortMap = $FortMap
@onready var _swarm: Swarm = $Swarm
@onready var _troops: WallTroops = $WallTroops
@onready var _turrets: TurretSlots = $TurretSlots
@onready var _projectiles: Projectiles = $Projectiles
@onready var _rocks: Rocks = $Rocks
@onready var _debris: Debris = $Debris
@onready var _state: GameState = $GameState
@onready var _arrows: SideArrows = $SideArrows
@onready var _director: WaveDirector = $WaveDirector
@onready var _driver: BenchDriver = $BenchDriver
@onready var _camera: OrbitCamera = $OrbitCamera
@onready var _hud: Hud = $HUD/Hud

var _debug_wave := false
var _wave_time := 0.0
var _kinds: Array[int] = []
var _totals: Array[int] = []
var _spawned: Array[int] = []
var _elapsed := 0.0
var _poke_point := Vector3.ZERO
var _poke_pending := false
var _poke_at := 0.0
var _poke_again := 0.0
var _rocks_auto := false
var _rocks_min := 0.0
var _rocks_try_at := 0.0
var _last_clicked := -1
var _damage_spot := -1
var _hurt_spot := -1
var _damage_amount := 0.0
var _damage_at := 0.0
var _report_at := 1.0


func _ready() -> void:
	var layout := GameData.load_json("res://assets/data/fort_layout.json")
	var enemies := GameData.load_json("res://assets/data/enemies.json")
	var params := GameData.load_json("res://assets/data/swarm.json")
	var wave := GameData.load_json("res://assets/data/debug_wave.json")
	var turret_data := GameData.load_json("res://assets/data/turrets.json")
	var shot_data := GameData.load_json("res://assets/data/projectiles.json")
	var debris_data := GameData.load_json("res://assets/data/debris.json")
	var economy := GameData.load_json("res://assets/data/economy.json")
	var waves := GameData.load_json("res://assets/data/waves.json")
	var troop_data := GameData.load_json("res://assets/data/wall_troops.json")
	var rock_data := GameData.load_json("res://assets/data/rocks.json")
	var camera_data := GameData.load_json("res://assets/data/camera.json")
	var hud_data := GameData.load_json("res://assets/data/hud.json")
	for data: Dictionary in [layout, enemies, params, wave, turret_data, shot_data, debris_data, economy, waves,
			troop_data, rock_data, camera_data, hud_data]:
		if data.is_empty():
			return
	if not GameData.require(wave, ["counts", "duration", "sides", "side_angles_deg"], "debug_wave.json"):
		return
	var flow := _fort.build(layout)
	if flow == null or not _swarm.setup(flow, _fort.wall_height, enemies, params):
		return
	_swarm.attach_wall(_fort)
	# Shots and debris are drawn within the field, as high as the swarm's bounds.
	var extent := flow.cells_per_side * flow.cell_size
	var bounds := AABB(Vector3(flow.origin, 0.0, flow.origin),
			Vector3(extent, float((params["render"] as Dictionary)["aabb_height"]), extent))
	if not (_state.setup(economy) and _debris.setup(_swarm, debris_data, bounds)
			and _projectiles.setup(_swarm, _debris, shot_data, bounds)
			and _turrets.setup(_fort, _swarm, _projectiles, _debris, _state, turret_data)
			and _troops.setup(_fort, _swarm, _turrets, _projectiles, _debris, _state, troop_data)
			and _rocks.setup(_fort, _turrets, _troops, _projectiles, rock_data)
			and _director.setup(waves, _swarm, _turrets, _state, _arrows)
			and _camera.setup(camera_data)
			and _hud.setup(hud_data, _fort, _swarm, _turrets, _troops, _rocks, _state, _director, _camera)):
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	for node: Node in [_fort, _swarm, _troops, _turrets, _projectiles, _rocks, _debris, _arrows]:
		node.process_mode = Node.PROCESS_MODE_PAUSABLE
	_driver.swarm = _swarm
	_driver.camera = _camera
	_fort.spot_clicked.connect(_on_spot_clicked)
	_turrets.build_refused.connect(_on_build_refused)
	_troops.placement_refused.connect(_on_build_refused)
	_troops.squad_placed.connect(_on_squad_placed)
	_rocks.rocks_dropped.connect(_on_rocks_dropped)
	_rocks.drop_refused.connect(_on_rocks_refused)
	_swarm.enemy_died.connect(_on_enemy_died)
	_swarm.wall_damaged.connect(_on_wall_damaged)
	_state.wave_started.connect(_on_wave_started)
	_state.wave_cleared.connect(_on_wave_cleared)
	_state.wall_fell.connect(_on_wall_fell)
	if _driver.has_arg("seed"):
		_swarm.seed_rng(_driver.arg_int("seed", 0))
		_director.seed_rng(_driver.arg_int("seed", 0))
		_rocks.seed_rng(_driver.arg_int("seed", 0))
	if not _driver.enabled:
		_director.begin()
		return
	var poke_spot := _driver.arg_int("hover-spot", -1)
	var poke_xz := _driver.arg_string("click", "").split(",", false)
	var ground_xz := _driver.arg_string("click-ground", "").split(",", false)
	if poke_spot >= 0 and poke_spot < _fort.spot_count():
		_poke_point = _fort.spot_position(poke_spot)
		_poke_pending = true
	elif poke_xz.size() == 2:
		_poke_point = Vector3(poke_xz[0].to_float(), _fort.wall_height, poke_xz[1].to_float())
		_poke_pending = true
	elif ground_xz.size() == 2:
		_poke_point = Vector3(ground_xz[0].to_float(), 0.0, ground_xz[1].to_float())
		_poke_pending = true
	_poke_at = _driver.arg_float("hover-at", 1.0)
	_poke_again = _driver.arg_float("click-repeat", 0.0)
	_rocks_auto = _driver.arg_string("rocks", "") == "auto"
	_rocks_min = _driver.arg_float("rocks-min", 1.5)
	_bench_setup()
	if _driver.has_arg("debug-wave"):
		_start_debug_wave(wave)
		return
	var first_sides := PackedInt32Array()
	for side: String in _driver.arg_string("side", "").split(",", false):
		first_sides.append(side.to_int())
	_director.begin(_driver.arg_int("wave", 1), _driver.arg_float("pause", -1.0), first_sides)


func _process(delta: float) -> void:
	_elapsed += delta
	if _debug_wave:
		var progress := minf(_elapsed / maxf(_wave_time, 0.001), 1.0)
		for n: int in _kinds.size():
			var due := int(_totals[n] * progress)
			while _spawned[n] < due:
				_spawned[n] += 1
				_swarm.spawn(_kinds[n])
	if _poke_pending and _elapsed >= _poke_at:
		var at := _camera.unproject_position(_poke_point)
		var move := InputEventMouseMotion.new()
		move.position = at
		move.global_position = at
		get_viewport().push_input(move, true)
		for pressed: bool in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = pressed
			click.position = at
			click.global_position = at
			get_viewport().push_input(click, true)
		_poke_pending = _poke_again > 0.0
		_poke_at += _poke_again
		_poke_again = 0.0
	if _rocks_auto and _rocks.is_ready() and _elapsed >= _rocks_try_at:
		var top := _swarm.highest()
		var pile_top := _swarm.position_of(top) if top >= 0 else Vector3.ZERO
		if top < 0 or pile_top.y < _rocks_min or not _rocks.drop(Vector3(pile_top.x, 0.0, pile_top.z)):
			_rocks_try_at = _elapsed + 0.25
	if _damage_spot >= 0 and _elapsed >= _damage_at:
		_turrets.hurt(_damage_spot, _damage_amount)
		print("TURRET_HURT spot=%d amount=%.0f hp=%.0f kind=%d smashed=%d" % [_damage_spot, _damage_amount,
				_turrets.hp_at(_damage_spot), _turrets.kind_at(_damage_spot), _turrets.smashed])
		_damage_spot = -1
	if _driver.enabled and _elapsed >= _report_at:
		print("WAVE t=%d wave=%d phase=%s wall=%.0f gold=%d kills=%d alive=%d spawned=%d sides=%s" % [
				roundi(_report_at), _state.wave, GameState.Phase.keys()[_state.phase], _state.wall_hp,
				_state.gold, _swarm.kills, _swarm.alive, _director.spawned, _director.sides_text()])
		var top := _swarm.highest()
		var pile := _swarm.position_of(top) if top >= 0 else Vector3.ZERO
		print("TURRETS t=%d built=%d smashed=%d in_flight=%d fired=%d debris=%d gold=%d pile=%.0f,%.0f,%.1f" % [
				roundi(_report_at), _turrets.built, _turrets.smashed, _projectiles.in_flight, _projectiles.fired,
				_debris.count, _state.gold, pile.x, pile.z, pile.y])
		print("WALL t=%d on_walls=%d climbed=%d inside=%d soldiers=%d lost=%d stabs=%d blows=%d bolts=%d smashed=%d" % [
				roundi(_report_at), _swarm.on_walls, _swarm.climbed, _swarm.got_inside, _troops.alive, _troops.lost,
				_troops.stabs, _troops.blows, _troops.bolts, _turrets.smashed])
		var pours := 0
		var cuts := 0
		for k: int in _turrets.kind_count():
			var kind := _turrets.get_kind(k)
			if kind is OilCauldron:
				pours += (kind as OilCauldron).pours
			elif kind is WallBlades:
				cuts += (kind as WallBlades).cuts
		print("TOOLS t=%d pours=%d blade_cuts=%d rocks=%d rock_hits=%d cooldown=%.1f" % [roundi(_report_at), pours,
				cuts, _rocks.dropped, _rocks.hits, _rocks.cooldown_left])
		_report_at += 1.0


func _bench_setup() -> void:
	if _driver.arg_string("tools", "") == "thin":
		# Per bastion: the nearest spot on each side of the tip's own spot along the wall.
		var half := _fort.perimeter_length * 0.5
		var blades := _turrets.kind_of_key("5")
		var oil := _turrets.kind_of_key("4")
		for tip: float in _bastion_tips():
			var before := -1
			var after := -1
			var before_d := half
			var after_d := half
			for spot: int in _fort.spot_count():
				var ds := wrapf(_fort.spot_s(spot) - tip, -half, half)
				if ds > 0.5 and ds < after_d:
					after_d = ds
					after = spot
				elif ds < -0.5 and -ds < before_d:
					before_d = -ds
					before = spot
			_turrets.build(before, blades)
			_turrets.build(after, oil)
	match _driver.arg_string("build", ""):
		"all":
			for spot: int in _fort.spot_count():
				_turrets.build(spot, spot % _turrets.kind_count())
		"thin":
			for spot: int in range(0, _fort.spot_count(), 3):
				_turrets.build(spot, 0)
	if _driver.has_arg("gold"):
		_state.add_gold(_driver.arg_int("gold", 0) - _state.gold)
	if _driver.has_arg("wall"):
		var wall_hp := _driver.arg_float("wall", _state.wall_hp)
		if wall_hp > _state.wall_hp_max:
			# Bench only: a wall that outlasts the wave, to watch the fight on the wall top.
			_state.wall_hp_max = wall_hp
			_state.wall_hp = wall_hp
		else:
			_state.damage_wall(_state.wall_hp - wall_hp)
	if _driver.has_arg("arm"):
		var key := _driver.arg_string("arm", "")
		if _turrets.kind_of_key(key) >= 0:
			_turrets.arm(_turrets.kind_of_key(key))
		else:
			_troops.arm(_troops.kind_of_key(key))
	var troops := _driver.arg_string("troops", "")
	if troops == "thin" or troops == "full":
		var tips := _bastion_tips()
		var spear := _troops.kind_of_key("6")
		var sword := _troops.kind_of_key("7")
		var cross := _troops.kind_of_key("8")
		for t: int in tips.size():
			var tip := tips[t]
			var next_tip := tips[(t + 1) % tips.size()] + (_fort.perimeter_length if t == tips.size() - 1 else 0.0)
			var mid := (tip + next_tip) * 0.5
			_troops.deploy(spear, tip)
			if troops == "thin":
				_troops.deploy(cross, tip + 9.0)
				_troops.deploy(sword, tip - 14.0)
			else:
				_troops.deploy(spear, mid + 5.0)
				_troops.deploy(cross, tip - 9.0)
				_troops.deploy(cross, tip + 9.0)
				_troops.deploy(sword, mid)
	var hurt := _driver.arg_string("damage-spot", "").split(",", false)
	if hurt.size() == 2:
		_damage_spot = hurt[0].to_int()
		_hurt_spot = _damage_spot
		_damage_amount = hurt[1].to_float()
		_damage_at = _driver.arg_float("damage-at", 2.0)


## Wall-walk positions s of the four bastion tips (the centre-line points farthest out on
## the four diagonals), sorted.
func _bastion_tips() -> PackedFloat32Array:
	var tips := PackedFloat32Array()
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
		tips.append(_fort.closest_wall(corner * _fort.perimeter_length).z)
	tips.sort()
	return tips


## The old debug wave (bench --debug-wave): debug_wave.json's counts over its duration from
## its first `sides` angles, overridable per kind; no build pause, no clear.
func _start_debug_wave(wave: Dictionary) -> void:
	_debug_wave = true
	_wave_time = _driver.arg_float("wave-time", float(wave["duration"]))
	var counts: Dictionary = wave["counts"]
	for k: int in _swarm.kind_total():
		var kind_name := _swarm.kind_name(k)
		_kinds.append(k)
		_totals.append(_driver.arg_int(kind_name + "s", int(counts.get(kind_name, 0))))
		_spawned.append(0)
	var angles: Array = wave["side_angles_deg"]
	var side_count := clampi(_driver.arg_int("sides", int(wave["sides"])), 1, angles.size())
	var chosen := PackedFloat32Array()
	for s: int in side_count:
		chosen.append(float(angles[s]))
	_swarm.set_spawn_sides(chosen)


func _on_spot_clicked(index: int) -> void:
	_last_clicked = index
	print("SPOT_CLICKED %d s=%.1f lat=%.1f" % [index, _fort.spot_s(index), _fort.spot_lat(index)])


func _on_build_refused(reason: String) -> void:
	print("BUILD_REFUSED %s" % reason)


func _on_squad_placed(kind: int, count: int, s: float) -> void:
	print("SQUAD_PLACED %s men=%d s=%.1f gold=%d soldiers=%d" % [_troops.kind_name(kind), count, s, _state.gold,
			_troops.alive])


func _on_rocks_dropped(target: Vector3, count: int) -> void:
	print("ROCKS_DROPPED t=%.1f at=%.1f,%.1f rocks=%d drops=%d" % [_elapsed, target.x, target.z, count,
			_rocks.dropped])


func _on_rocks_refused(reason: String) -> void:
	print("ROCKS_REFUSED t=%.1f %s" % [_elapsed, reason])


func _on_enemy_died(_kind: int, gold: int, _pos: Vector3) -> void:
	_state.add_gold(gold)


func _on_wall_damaged(foot_damage: float, spill_damage: float) -> void:
	_state.damage_wall(foot_damage + spill_damage)


func _on_wave_started(wave: int) -> void:
	var def := _director.wave_def(wave)
	print("WAVE_START wave=%d t=%.1f counts=%s seconds=%.1f sides=%s gold=%d wall=%.0f" % [wave, _elapsed,
			def["counts"], def["seconds"], _director.sides_text(), _state.gold, _state.wall_hp])


func _on_wave_cleared(wave: int, bonus: int) -> void:
	print("WAVE_CLEAR wave=%d t=%.1f bonus=%d gold=%d wall=%.0f kills=%d climbed=%d inside=%d smashed=%d soldiers=%d lost=%d" % [
			wave, _elapsed, bonus, _state.gold, _state.wall_hp, _swarm.kills, _swarm.climbed, _swarm.got_inside,
			_turrets.smashed, _troops.alive, _troops.lost])
	if _hurt_spot >= 0:
		print("REPAIR spot=%d hp=%.0f" % [_hurt_spot, _turrets.hp_at(_hurt_spot)])


func _on_wall_fell() -> void:
	print("GAME_OVER wave=%d t=%.1f gold=%d kills=%d alive=%d climbed=%d" % [_state.wave, _elapsed, _state.gold,
			_swarm.kills, _swarm.alive, _swarm.climbed])
