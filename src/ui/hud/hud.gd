class_name Hud
extends Control
## The in-game HUD (story 007; design/game-brief.md Features item 7, Controls): plain readable
## text over the fort. It reads the game systems and never writes them.
##   top bar     wave, gold, wall HP, enemies alive, kills, FPS
##   stats       climbers on the walls, climbed up, got inside, turrets standing of the build
##               spots (and smashed), soldiers (and lost)
##   phase       the build pause: the next wave, its sides, the seconds left and the start key;
##               a wave: its sides and how many have spawned
##   banner      wave start and wave clear (with the bonus); fades out
##   game over   once the wall fell, stays: the wave, the kills and the restart key
##   warning     the worst danger right now, ranked: climbers on one compass wall, a pile
##               climbing, the wall cracking, the wall under attack (thresholds in hud.json)
##   message     events: a smashed turret and its wall, a refused build, placement or rock
##               drop; fades out
##   selection   the armed turret or troop with its cost and hotkey, or what a click does
##   rocks       ready, or the seconds left of the cooldown
##   key help    every pick key with its name and cost, the start key and the camera keys
## The compass wall of a point is the side of the fort centre (the origin) it lies on:
## North -z, East +x, South +z, West -x, split on the diagonals.
##
## Counters are re-read every refresh_seconds; events set their text when they happen; the
## fades change only modulate each frame, and a faded banner or message is cleared. Every Control ignores the mouse and takes no focus
## (hud.tscn), so clicks, the wheel, mouse motion and keys reach the game's _unhandled_input.
## Words, timings and thresholds: assets/data/hud.json. Keeps updating while the tree is
## paused when its parent processes always (main.gd).
##
## Thread safety: main thread only.
##
## Example:
##   hud.setup(GameData.load_json("res://assets/data/hud.json"), fort, swarm, turrets, troops, rocks,
##           state, director, camera)

const _TEXT_KEYS := ["top_bar", "stats", "build_phase", "wave_phase", "wave_started", "wave_cleared", "game_over",
		"warn_on_wall", "warn_climbing", "warn_cracking", "warn_under_attack", "smashed", "selected_turret",
		"selected_troop", "selected_none", "rocks_ready", "rocks_cooling", "key_item", "key_separator",
		"start_help", "camera_help"]

var _fort: FortMap
var _swarm: Swarm
var _turrets: TurretSlots
var _troops: WallTroops
var _rocks: Rocks
var _state: GameState
var _director: WaveDirector
var _text := {}
var _sides := PackedStringArray()
var _bin_side := PackedInt32Array()   # compass side of each wall-walk bin
var _refresh_seconds := 0.0
var _message_seconds := 0.0
var _banner_seconds := 0.0
var _fade_seconds := 0.0
var _on_wall_climbers := 0
var _climbing_share := 0.0
var _cracking_share := 0.0
var _under_attack_at_wall := 0
var _refresh_left := 0.0
var _message_left := 0.0
var _banner_left := 0.0

@onready var _top_bar: Label = $Top/TopBar
@onready var _stats: Label = $Top/Stats
@onready var _phase: Label = $Top/Phase
@onready var _banner: Label = $Banner
@onready var _game_over: Label = $GameOver
@onready var _warning: Label = $Warning
@onready var _message: Label = $Bottom/Message
@onready var _selection: Label = $Bottom/Row/Selection
@onready var _rocks_label: Label = $Bottom/Row/Rocks
@onready var _help: Label = $Bottom/Help


func _ready() -> void:
	set_process(false)
	_banner.modulate.a = 0.0
	_message.modulate.a = 0.0
	_game_over.visible = false


## Reads [param data] (parsed hud.json), listens to the systems' events, writes the key help
## once and starts refreshing. Returns false after push_error when hud.json lacks a key.
## Call after every system's own setup.
func setup(data: Dictionary, fort: FortMap, swarm: Swarm, turrets: TurretSlots, troops: WallTroops, rocks: Rocks,
		state: GameState, director: WaveDirector, camera: OrbitCamera) -> bool:
	if not (GameData.require(data, ["refresh_seconds", "message_seconds", "banner_seconds", "fade_seconds",
			"warnings", "sides", "text"], "hud.json")
			and GameData.require(data["warnings"], ["on_wall_climbers", "climbing_share", "cracking_share",
			"under_attack_at_wall"], "hud.json warnings")
			and GameData.require(data["text"], _TEXT_KEYS, "hud.json text")):
		return false
	if float(data["refresh_seconds"]) <= 0.0 or float(data["fade_seconds"]) <= 0.0:
		push_error("Hud: hud.json refresh_seconds and fade_seconds must be above 0")
		return false
	if (data["sides"] as Array).size() != 4:
		push_error("Hud: hud.json sides needs 4 names (North, East, South, West)")
		return false
	_fort = fort
	_swarm = swarm
	_turrets = turrets
	_troops = troops
	_rocks = rocks
	_state = state
	_director = director
	_text = data["text"]
	_sides = PackedStringArray(data["sides"])
	_refresh_seconds = float(data["refresh_seconds"])
	_message_seconds = float(data["message_seconds"])
	_banner_seconds = float(data["banner_seconds"])
	_fade_seconds = float(data["fade_seconds"])
	var warnings: Dictionary = data["warnings"]
	_on_wall_climbers = int(warnings["on_wall_climbers"])
	_climbing_share = float(warnings["climbing_share"])
	_cracking_share = float(warnings["cracking_share"])
	_under_attack_at_wall = int(warnings["under_attack_at_wall"])
	_bin_side.resize(fort.bin_count)
	for b: int in fort.bin_count:
		var p := fort.walk_point((b + 0.5) * fort.bin_length, 0.0)
		_bin_side[b] = _side_of(p.x, p.y)
	var keys := PackedStringArray()
	for k: int in turrets.kind_count():
		keys.append(_text["key_item"] % [turrets.get_kind(k).key, turrets.kind_name(k), turrets.kind_cost(k)])
	for k: int in troops.kind_count():
		keys.append(_text["key_item"] % [troops.kind_key(k), troops.kind_name(k), troops.kind_cost(k)])
	var pan := ""
	for key: Key in camera.pan_keys:
		pan += OS.get_keycode_string(key)
	_help.text = String(_text["key_separator"]).join(keys) + "\n" + String(_text["key_separator"]).join([
			_text["start_help"] % OS.get_keycode_string(director.start_key),
			_text["camera_help"] % [pan, OS.get_keycode_string(camera.rotate_keys[0]),
					OS.get_keycode_string(camera.rotate_keys[1])]])
	turrets.turret_smashed.connect(_on_turret_smashed)
	turrets.build_refused.connect(_say)
	troops.placement_refused.connect(_say)
	rocks.drop_refused.connect(_say)
	state.wave_started.connect(_on_wave_started)
	state.wave_cleared.connect(_on_wave_cleared)
	state.wall_fell.connect(_on_wall_fell)
	_refresh()
	set_process(true)
	return true


func _process(delta: float) -> void:
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left += _refresh_seconds
		_refresh()
	if _message_left > 0.0:
		_message_left -= delta
		_message.modulate.a = clampf(_message_left / _fade_seconds, 0.0, 1.0)
		if _message_left <= 0.0:
			_message.text = ""
	if _banner_left > 0.0:
		_banner_left -= delta
		_banner.modulate.a = clampf(_banner_left / _fade_seconds, 0.0, 1.0)
		if _banner_left <= 0.0:
			_banner.text = ""


## Re-reads every counter into its line (a Label ignores text equal to what it shows).
func _refresh() -> void:
	var phase := _state.phase
	_top_bar.text = _text["top_bar"] % [_state.wave + (1 if phase == GameState.Phase.BUILD else 0), _state.gold,
			ceili(_state.wall_hp), roundi(_state.wall_hp_max), _swarm.alive, _swarm.kills,
			Engine.get_frames_per_second()]
	_stats.text = _text["stats"] % [_swarm.on_walls, _swarm.climbed, _swarm.got_inside,
			_turrets.built - _turrets.smashed, _fort.spot_count(), _turrets.smashed, _troops.alive, _troops.lost]
	if phase == GameState.Phase.BUILD and not _director.sides.is_empty():
		_phase.text = _text["build_phase"] % [_state.wave + 1, _director.sides_text(),
				ceili(_director.build_time_left), OS.get_keycode_string(_director.start_key)]
	elif phase == GameState.Phase.WAVE:
		_phase.text = _text["wave_phase"] % [_state.wave, _director.sides_text(), _director.spawned,
				_director.wave_total]
	else:
		_phase.text = ""
	_warning.text = _worst_danger() if phase != GameState.Phase.GAME_OVER else ""
	if _turrets.armed >= 0:
		_selection.text = _text["selected_turret"] % [_turrets.kind_name(_turrets.armed),
				_turrets.kind_cost(_turrets.armed), _turrets.get_kind(_turrets.armed).key]
	elif _troops.armed >= 0:
		_selection.text = _text["selected_troop"] % [_troops.kind_name(_troops.armed),
				_troops.kind_cost(_troops.armed), _troops.kind_key(_troops.armed)]
	else:
		_selection.text = _text["selected_none"]
	_rocks_label.text = _text["rocks_ready"] if _rocks.is_ready() else _text["rocks_cooling"] % ceili(
			_rocks.cooldown_left)


## The highest-ranked danger now, or "": climbers on one compass wall (the wall with most),
## the highest pile climbing, the wall cracking, the wall under attack (the highest pile's side).
func _worst_danger() -> String:
	if _swarm.on_walls >= _on_wall_climbers:
		var per_side := PackedInt32Array([0, 0, 0, 0])
		for b: int in _bin_side.size():
			per_side[_bin_side[b]] += _swarm.climbers_in_bin(b)
		var worst := 0
		for side: int in per_side.size():
			if per_side[side] > per_side[worst]:
				worst = side
		if per_side[worst] >= _on_wall_climbers:
			return _text["warn_on_wall"] % _sides[worst]
	var top := _swarm.highest()
	var top_side := -1
	if top >= 0:
		var pile := _swarm.position_of(top)
		top_side = _side_of(pile.x, pile.z)
		if _swarm.height_of(top) >= _climbing_share * _fort.wall_height:
			return _text["warn_climbing"] % _sides[top_side]
	if _state.wall_hp < _cracking_share * _state.wall_hp_max:
		return _text["warn_cracking"]
	if _swarm.at_wall >= _under_attack_at_wall and top_side >= 0:
		return _text["warn_under_attack"] % _sides[top_side]
	return ""


## Compass side (0 North, 1 East, 2 South, 3 West) of ground point (x, z) seen from the fort centre.
func _side_of(x: float, z: float) -> int:
	if absf(z) >= absf(x):
		return 0 if z < 0.0 else 2
	return 1 if x > 0.0 else 3


## Shows [param text] on the message line, fading out after message_seconds.
func _say(text: String) -> void:
	_message.text = text
	_message_left = _message_seconds
	_message.modulate.a = 1.0


func _show_banner(text: String) -> void:
	_banner.text = text
	_banner_left = _banner_seconds
	_banner.modulate.a = 1.0


func _on_turret_smashed(spot: int, kind: int) -> void:
	var at := _fort.spot_position(spot)
	_say(_text["smashed"] % [_turrets.kind_name(kind), _sides[_side_of(at.x, at.z)]])


func _on_wave_started(wave: int) -> void:
	_show_banner(_text["wave_started"] % [wave, _director.sides_text()])


func _on_wave_cleared(wave: int, bonus: int) -> void:
	_show_banner(_text["wave_cleared"] % [wave, bonus])


func _on_wall_fell() -> void:
	_banner_left = 0.0
	_banner.modulate.a = 0.0
	_banner.text = ""
	_game_over.text = _text["game_over"] % [_state.wave, _swarm.kills, OS.get_keycode_string(_director.restart_key)]
	_game_over.visible = true
	_refresh()
