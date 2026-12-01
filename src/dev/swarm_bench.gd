extends Node3D
## Bench scene for story 001: the stand-in fort, a Swarm, a BenchDriver, a fixed
## debug camera and a debug wave. No turrets exist yet, so enemies pile up at the
## wall, climb over (counted as climbed, their spill damage is reported) and wear
## the wall down. Wave defaults come from assets/data/debug_wave.json; the bench
## args (see bench_driver.gd) override them: --swarmers --brutes --giants
## --wave-time --sides --seed.
##
## Run: godot --path . --windowed --resolution 1280x720 res://src/dev/swarm_bench.tscn -- --bench --quit-at=30

@onready var _fort: StandInFort = $StandInFort
@onready var _swarm: Swarm = $Swarm
@onready var _driver: BenchDriver = $BenchDriver
@onready var _camera: Camera3D = $Camera3D
@onready var _light: DirectionalLight3D = $DirectionalLight3D
@onready var _label: Label = $HUD/Label

var _wave_time := 0.0
var _kinds: Array[int] = []
var _totals: Array[int] = []
var _spawned: Array[int] = []
var _elapsed := 0.0
var _wall_hp_lost := 0.0


func _ready() -> void:
	var enemies := GameData.load_json("res://assets/data/enemies.json")
	var params := GameData.load_json("res://assets/data/swarm.json")
	var wave := GameData.load_json("res://assets/data/debug_wave.json")
	var fort_data := GameData.load_json("res://assets/data/stand_in_fort.json")
	if enemies.is_empty() or params.is_empty() or wave.is_empty() or fort_data.is_empty():
		return
	if not GameData.require(wave, ["counts", "duration", "sides", "side_angles_deg"], "debug_wave.json"):
		return
	var flow := _fort.build(fort_data)
	if flow == null or not _swarm.setup(flow, _fort.wall_height, enemies, params):
		return
	_driver.swarm = _swarm
	_driver.camera = _camera
	if _driver.has_arg("seed"):
		_swarm.seed_rng(_driver.arg_int("seed", 0))
	_swarm.wall_damaged.connect(_on_wall_damaged)

	_wave_time = _driver.arg_float("wave-time", float(wave["duration"]))
	var counts: Dictionary = wave["counts"]
	for k: int in _swarm.kind_total():
		var kind_name := _swarm.kind_name(k)
		_kinds.append(k)
		_totals.append(_driver.arg_int(kind_name + "s", int(counts.get(kind_name, 0))))
		_spawned.append(0)
	var angles: Array = wave["side_angles_deg"]
	var sides := clampi(_driver.arg_int("sides", int(wave["sides"])), 1, angles.size())
	var chosen := PackedFloat32Array()
	for s: int in sides:
		chosen.append(float(angles[s]))
	_swarm.set_spawn_sides(chosen)

	_camera.position = Vector3(0.0, 85.0, 95.0)
	_camera.look_at(Vector3(0.0, 0.0, 10.0))
	_light.rotation_degrees = Vector3(-55.0, -35.0, 0.0)


func _process(delta: float) -> void:
	_elapsed += delta
	var progress := minf(_elapsed / maxf(_wave_time, 0.001), 1.0)
	for n: int in _kinds.size():
		var due := int(_totals[n] * progress)
		while _spawned[n] < due:
			_spawned[n] += 1
			_swarm.spawn(_kinds[n])
	_label.text = "FPS %d    alive %d    climbed %d    wall damage taken %d" % [
			Engine.get_frames_per_second(), _swarm.alive, _swarm.climbed, roundi(_wall_hp_lost)]


func _on_wall_damaged(foot_damage: float, spill_damage: float) -> void:
	_wall_hp_lost += foot_damage + spill_damage
