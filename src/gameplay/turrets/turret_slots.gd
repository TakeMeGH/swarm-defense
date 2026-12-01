class_name TurretSlots
extends Node3D
## The turrets on the fort's build spots (story 003; design/game-brief.md Features:
## turrets with HP, and Controls): one slot per FortMap spot, each empty or holding one
## turret of a TurretKind (assets/data/turrets.json; kind index = order in "kinds").
## A turret is a small node tree, a base and a head that turns to its target, in its
## kind's colour; at most one per spot.
##
## Kinds: the shooting turrets (TurretKind) and, story 006, the wall-foot tools that work the
## pile right below their spot (OilCauldron, WallBlades), chosen by each entry's "type".
##
## Building: a kind's hotkey (1 Archer, 2 Cannon, 3 Ballista, 4 Oil Cauldron, 5 Wall Blades) arms it; a left click on
## an empty spot (FortMap.spot_clicked) spends its cost from the GameState and builds
## it, and the kind stays armed for the next spot. Short of gold the build is refused
## with build_refused(reason). Right-click or the disarm key (Esc) disarms. Keys are
## read in _unhandled_input, so HUD controls get them first; they match the key's
## physical place (physical_keycode, any keyboard layout) and only with no modifier
## (Shift, Ctrl, Alt, Meta) held. Arming a kind emits kind_armed, so whatever else can
## be armed (the WallTroops' squads) disarms: one thing is armed at a time.
##
## HP: hurt(spot, amount) damages a turret and marks its spot damaged on the FortMap
## (hovering it shows red); at 0 HP the turret is smashed (a debris burst,
## turret_smashed) and its spot is empty for a rebuild. repair_all() restores every
## damaged turret (story 004 calls it on a cleared wave; story 005's climbers call hurt()).
##
## Update order: after the Swarm in the tree (targets come from this frame's grid) and
## before Projectiles (a shot fired this frame moves this frame).
##
## Thread safety: main thread only.
##
## Example:
##   turrets.setup(fort, swarm, projectiles, debris, state, GameData.load_json("res://assets/data/turrets.json"))
##   turrets.build_refused.connect(func(reason: String) -> void: label.text = reason)
##   turrets.build(3, turrets.kind_of_key("2"))   # a cannon on spot 3, no gold spent
##   turrets.hurt(3, 100.0)

## The turret of [param kind] on [param spot] reached 0 HP and is gone; the spot is empty.
signal turret_smashed(spot: int, kind: int)
## A click on an empty spot could not build the armed kind; [param reason] says why.
signal build_refused(reason: String)
## Turret [param kind] was armed (anything else armed should disarm).
signal kind_armed(kind: int)

## Turrets built since the start, and smashed since the start.
var built := 0
var smashed := 0
## The armed kind (built by the next click on an empty spot), or -1.
var armed := -1
## The systems a kind's act() uses (set by setup()).
var fort: FortMap
var swarm: Swarm
var projectiles: Projectiles
var debris: Debris
## Height of a pad's top above the wall top (turrets stand on it).
var pad_lift := 0.0
## Enemies a shot's targeting looks at, and seconds before a turret with nothing in range looks again.
var samples := 0
var retry := 0.0

var _state: GameState
var _kinds: Array[TurretKind] = []
var _disarm_key: Key = KEY_NONE
var _smash_count := 0
var _smash_power := 0.0
var _dust_count := 0
var _dust_power := 0.0
var _dust_color := Color.WHITE
var _rng := RandomNumberGenerator.new()

# Per spot (index = FortMap spot).
var _kind := PackedInt32Array()      # kind index, -1 = empty
var _hp := PackedFloat32Array()
var _timer := PackedFloat32Array()   # seconds until the turret acts
var _roots: Array[Node3D] = []
var _heads: Array[Node3D] = []


func _init() -> void:
	set_process(false)


## Reads [param data] (parsed turrets.json), makes the kinds and one empty slot per spot
## of [param fort_map], and connects its spot clicks. [param state] pays for builds.
## Returns false after push_error when the data is incomplete. Call once, after
## FortMap.build() and Projectiles.setup().
func setup(fort_map: FortMap, the_swarm: Swarm, the_projectiles: Projectiles, the_debris: Debris,
		state: GameState, data: Dictionary) -> bool:
	if not (GameData.require(data, ["pad_lift", "disarm_key", "targeting", "smash", "kinds"], "turrets.json")
			and GameData.require(data["targeting"], ["samples", "retry"], "turrets.json targeting")
			and GameData.require(data["smash"], ["count", "power", "dust_count", "dust_power", "dust_color"],
				"turrets.json smash")):
		return false
	_disarm_key = OS.find_keycode_from_string(String(data["disarm_key"]))
	if _disarm_key == KEY_NONE:
		push_error("TurretSlots: turrets.json disarm_key '%s' is not a key name" % data["disarm_key"])
		return false
	var kinds: Dictionary = data["kinds"]
	for hotkey: String in kinds:
		if not GameData.require(kinds[hotkey], ["type"], "turrets.json kind " + hotkey):
			return false
		var kind: TurretKind
		match String(kinds[hotkey]["type"]):
			"shooter":
				kind = TurretKind.new()
			"oil":
				kind = OilCauldron.new()
			"blades":
				kind = WallBlades.new()
			_:
				push_error("TurretSlots: turrets.json kind %s: type must be shooter, oil or blades" % hotkey)
				return false
		if not kind.setup(_kinds.size(), hotkey, kinds[hotkey], the_projectiles):
			return false
		_kinds.append(kind)
	if _kinds.is_empty():
		push_error("TurretSlots: turrets.json has no kinds")
		return false
	fort = fort_map
	swarm = the_swarm
	projectiles = the_projectiles
	debris = the_debris
	_state = state
	pad_lift = float(data["pad_lift"])
	var targeting: Dictionary = data["targeting"]
	samples = int(targeting["samples"])
	retry = float(targeting["retry"])
	var smash: Dictionary = data["smash"]
	_smash_count = int(smash["count"])
	_smash_power = float(smash["power"])
	_dust_count = int(smash["dust_count"])
	_dust_power = float(smash["dust_power"])
	_dust_color = GameData.color_from(smash["dust_color"])
	var n := fort.spot_count()
	_kind.resize(n)
	_kind.fill(-1)
	_hp.resize(n)
	_timer.resize(n)
	_roots.resize(n)
	_heads.resize(n)
	fort.spot_clicked.connect(_on_spot_clicked)
	set_process(true)
	return true


## Number of turret kinds.
func kind_count() -> int:
	return _kinds.size()


## The kind whose hotkey is [param hotkey] (as written in turrets.json), or -1.
## Example: turrets.arm(turrets.kind_of_key("1"))
func kind_of_key(hotkey: String) -> int:
	for k: int in _kinds.size():
		if _kinds[k].key == hotkey:
			return k
	return -1


## Display name of [param kind].
func kind_name(kind: int) -> String:
	return _kinds[kind].name


## Gold cost of [param kind].
func kind_cost(kind: int) -> int:
	return _kinds[kind].cost


## The TurretKind object of [param kind] (for its own counters, e.g. OilCauldron.pours).
func get_kind(kind: int) -> TurretKind:
	return _kinds[kind]


## Arms [param kind] (the next click on an empty spot builds it); -1 or an unknown kind disarms.
func arm(kind: int) -> void:
	armed = kind if kind >= 0 and kind < _kinds.size() else -1
	if armed >= 0:
		kind_armed.emit(armed)


## Disarms: clicks on spots build nothing.
func disarm() -> void:
	armed = -1


## Builds a turret of [param kind] on [param spot] without spending gold (the click path
## spends first). Returns false when the spot is taken or either index is out of range.
## Example: turrets.build(0, turrets.kind_of_key("1"))
func build(spot: int, kind: int) -> bool:
	if spot < 0 or spot >= _kind.size() or kind < 0 or kind >= _kinds.size():
		return false
	if _kind[spot] >= 0 or fort.is_spot_occupied(spot):
		return false
	var tk := _kinds[kind]
	var root := Node3D.new()
	root.position = fort.spot_position(spot) + Vector3(0.0, pad_lift, 0.0)
	add_child(root)
	var head := tk.build(root, self, spot)
	var out := fort.outward_at(fort.spot_s(spot))
	head.rotation.y = atan2(-out.x, -out.y)
	_roots[spot] = root
	_heads[spot] = head
	_kind[spot] = kind
	_hp[spot] = tk.hp
	_timer[spot] = _rng.randf() * tk.cooldown  # stagger first shots so a row does not volley in step
	fort.set_spot_occupied(spot, true)
	built += 1
	return true


## Damages the turret on [param spot] by [param amount]. At 0 HP it is smashed and the
## spot is empty; otherwise the spot is marked damaged (red on hover). An empty spot or a
## spot index out of range ignores it.
func hurt(spot: int, amount: float) -> void:
	if spot < 0 or spot >= _kind.size() or _kind[spot] < 0:
		return
	_hp[spot] -= amount
	if _hp[spot] <= 0.0:
		_smash(spot)
	else:
		fort.set_spot_damaged(spot, true)


## Restores every damaged turret to its kind's full HP.
func repair_all() -> void:
	for spot: int in _kind.size():
		var k := _kind[spot]
		if k >= 0 and _hp[spot] < _kinds[k].hp:
			_hp[spot] = _kinds[k].hp
			fort.set_spot_damaged(spot, false)


## Kind of the turret on [param spot], or -1 when the spot is empty.
func kind_at(spot: int) -> int:
	return _kind[spot]


## HP of the turret on [param spot] (0 when the spot is empty).
func hp_at(spot: int) -> float:
	return _hp[spot]


## Turns the head of the turret on [param spot] to face [param point] (about the vertical axis).
## Called by a kind's act() when it shoots.
func aim(spot: int, point: Vector3) -> void:
	var head := _heads[spot]
	if head == null:
		return
	var p := fort.spot_position(spot)
	var dx := point.x - p.x
	var dz := point.z - p.z
	if dx * dx + dz * dz > 0.0001:
		head.rotation.y = atan2(-dx, -dz)


func _process(delta: float) -> void:
	for spot: int in _kind.size():
		var k := _kind[spot]
		if k < 0:
			continue
		_timer[spot] -= delta
		if _timer[spot] <= 0.0:
			_timer[spot] = _kinds[k].act(self, spot)
	for kind: TurretKind in _kinds:
		kind.tick(self, delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo or key.shift_pressed or key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
			return
		if key.physical_keycode == _disarm_key and armed >= 0:
			disarm()
			get_viewport().set_input_as_handled()
			return
		for k: int in _kinds.size():
			if _kinds[k].keycode == key.physical_keycode:
				arm(k)
				get_viewport().set_input_as_handled()
				return
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.pressed and button.button_index == MOUSE_BUTTON_RIGHT and armed >= 0:
			disarm()
			get_viewport().set_input_as_handled()


func _on_spot_clicked(spot: int) -> void:
	if armed < 0 or _kind[spot] >= 0 or fort.is_spot_occupied(spot):
		return
	var tk := _kinds[armed]
	if not _state.spend(tk.cost):
		build_refused.emit("Not enough gold for %s (%d g)" % [tk.name, tk.cost])
		return
	build(spot, armed)


func _smash(spot: int) -> void:
	var k := _kind[spot]
	var tk := _kinds[k]
	var root := _roots[spot]
	var at := root.position + Vector3(0.0, tk.head_height * 0.5, 0.0)
	debris.burst(at, tk.color, _smash_count, _smash_power, fort.wall_height)
	debris.burst(at, _dust_color, _dust_count, _dust_power, fort.wall_height)
	root.queue_free()
	_roots[spot] = null
	_heads[spot] = null
	_kind[spot] = -1
	_hp[spot] = 0.0
	fort.set_spot_damaged(spot, false)
	fort.set_spot_occupied(spot, false)
	smashed += 1
	turret_smashed.emit(spot, k)
