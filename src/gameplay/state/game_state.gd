class_name GameState
extends Node
## The run's game state (design/game-brief.md: Core loop, Goal & fail state). The one
## game-state object: the gold balance (story 003), the wall HP, the wave number and the
## phase (story 004). Gold starts at economy.json's start_gold; building spends it, kills
## and the wave-clear bonus earn it. The WaveDirector drives the phases through
## begin_wave() and clear_wave(); damage_wall() ends the run when the wall HP reaches 0.
##
## Phase transitions (_TRANSITIONS; anything else is refused with push_error):
##   BUILD     -> WAVE       begin_wave(): the build pause ran out or the player started the wave
##   BUILD     -> GAME_OVER  damage_wall() took the wall to 0
##   WAVE      -> BUILD      clear_wave(): every enemy of the wave is dead or gone
##   WAVE      -> GAME_OVER  damage_wall() took the wall to 0
##   GAME_OVER -> (none)     the run is over; reloading the scene starts a new one
##
## Thread safety: main thread only.
##
## Example:
##   $GameState.setup(GameData.load_json("res://assets/data/economy.json"))
##   $GameState.gold_changed.connect(func(gold: int) -> void: label.text = str(gold))
##   swarm.wall_damaged.connect(func(foot: float, spill: float) -> void: $GameState.damage_wall(foot + spill))
##   if $GameState.spend(40):
##       build_archer()

## The phases of a run (see the transition table above).
enum Phase { BUILD, WAVE, GAME_OVER }

## The gold balance changed (a spend or an earning); [param gold] is the new balance.
signal gold_changed(gold: int)
## The wall took damage: [param hp] left of [param max_hp].
signal wall_hp_changed(hp: float, max_hp: float)
## The wall HP reached 0; the phase is now GAME_OVER (the run is lost).
signal wall_fell()
## The phase changed to [param phase]. On begin_wave() it comes before wave_started (and
## before [member wave] counts up); on clear_wave() before the bonus and wave_cleared.
signal phase_changed(phase: Phase)
## Wave [param wave] started (the phase is WAVE).
signal wave_started(wave: int)
## Wave [param wave] was cleared and paid [param bonus] gold (already in [member gold]).
signal wave_cleared(wave: int, bonus: int)

const _TRANSITIONS := {
	Phase.BUILD: [Phase.WAVE, Phase.GAME_OVER],
	Phase.WAVE: [Phase.BUILD, Phase.GAME_OVER],
	Phase.GAME_OVER: [],
}

## Gold in hand. Change it through spend() and add_gold(), which emit gold_changed.
var gold := 0
## Wall hit points left, and at the start. Change them through damage_wall().
var wall_hp := 0.0
var wall_hp_max := 0.0
## The last wave started (0 before the first). Set it before the first wave to start later.
var wave := 0
## The current phase. Change it through begin_wave(), clear_wave() and damage_wall().
var phase := Phase.BUILD

var _clear_bonus := 0
var _clear_bonus_per_wave := 0


## Reads the starting balance, the wall HP and the wave-clear bonus from [param economy]
## (parsed economy.json). Returns false after push_error when a key is missing. Call once,
## before the first build.
func setup(economy: Dictionary) -> bool:
	if not GameData.require(economy, ["start_gold", "wall_hp", "wave_clear_bonus", "wave_clear_bonus_per_wave"],
			"economy.json"):
		return false
	gold = int(economy["start_gold"])
	wall_hp_max = float(economy["wall_hp"])
	wall_hp = wall_hp_max
	_clear_bonus = int(economy["wave_clear_bonus"])
	_clear_bonus_per_wave = int(economy["wave_clear_bonus_per_wave"])
	gold_changed.emit(gold)
	wall_hp_changed.emit(wall_hp, wall_hp_max)
	return true


## Takes [param amount] gold. Returns false and changes nothing when the balance is short.
## Example: if not state.spend(kind.cost): show("Not enough gold")
func spend(amount: int) -> bool:
	if amount > gold:
		return false
	gold -= amount
	gold_changed.emit(gold)
	return true


## Adds [param amount] gold (a negative amount takes gold away; the balance stops at 0).
## Example: state.add_gold(reward)
func add_gold(amount: int) -> void:
	gold = maxi(gold + amount, 0)
	gold_changed.emit(gold)


## Takes [param amount] hit points off the wall (amounts of 0 or less do nothing). At 0 the
## phase becomes GAME_OVER and wall_fell is emitted, once; later damage is ignored.
## Example: state.damage_wall(foot_damage + spill_damage)
func damage_wall(amount: float) -> void:
	if amount <= 0.0 or wall_hp <= 0.0:
		return
	wall_hp = maxf(wall_hp - amount, 0.0)
	wall_hp_changed.emit(wall_hp, wall_hp_max)
	if wall_hp <= 0.0 and _enter(Phase.GAME_OVER):
		wall_fell.emit()


## BUILD -> WAVE: the next wave starts ([member wave] counts up). Emits phase_changed, then
## wave_started. Refused (push_error) outside BUILD.
func begin_wave() -> void:
	if _enter(Phase.WAVE):
		wave += 1
		wave_started.emit(wave)


## WAVE -> BUILD: the running wave is cleared. Pays wave_clear_bonus + wave_clear_bonus_per_wave
## x [member wave] (economy.json) and emits phase_changed, gold_changed and wave_cleared.
## Returns the bonus, or 0 when refused (push_error) outside WAVE.
func clear_wave() -> int:
	if not _enter(Phase.BUILD):
		return 0
	var bonus := _clear_bonus + _clear_bonus_per_wave * wave
	add_gold(bonus)
	wave_cleared.emit(wave, bonus)
	return bonus


## Moves to [param next] when _TRANSITIONS allows it and emits phase_changed; otherwise
## push_error and false.
func _enter(next: Phase) -> bool:
	if not (_TRANSITIONS[phase] as Array).has(next):
		push_error("GameState: no transition from %s to %s" % [Phase.keys()[phase], Phase.keys()[next]])
		return false
	phase = next
	phase_changed.emit(phase)
	return true
