# Story 004: Waves, gold, wall HP and repair

> **Epic**: Hold the Wall
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: 2026-12-01

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 6` — Waves from 1-3 telegraphed sides, a build pause, gold, repair between waves

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH (4.7 row of `docs/engine-reference/godot/VERSION.md`)
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (Core loop, Goal & fail state, Challenge, First minute), scoped to this story:*

- [ ] The first build pause is 30 s, later pauses 15 s; Space starts the next wave now
- [ ] Waves come from data as [swarmers, brutes, giants, spawn seconds, sides]: 300 / 0 / 0 / 8 s / 1; 700 / 16 / 0 / 10 s / 1; 1,300 / 50 / 1 / 12 s / 2; 2,000 / 100 / 3 / 14 s / 2; 3,000 / 180 / 6 / 16 s / 3; after wave 5 each wave is 1.35 times the last (endless, there is no last wave)
- [ ] Each wave attacks from 1-3 compass sides; during the build pause red ground arrows point in from those sides, and enemies spawn only there, in packs
- [ ] Kills pay gold by kind (swarmer 2, brute 15, giant 150, from the enemy data); a cleared wave pays a bonus of 100 plus 50 per wave (data)
- [ ] Wall HP starts at 6,000 and takes the damage story 001 reports each frame; at 0 the run ends with a game-over message and R restarts everything
- [ ] A wave is cleared when all its enemies are dead or gone; on a clear the bonus is paid, `repair_all()` repairs the turrets, soldiers are healed once story 005 exists, and the next pause starts
- [ ] Launched and observed: retained screenshots of the side arrows in a build pause and of game over are in `production/qa/evidence/story-004-waves-gold-wall-hp/`

---

## Implementation Notes

- Prototype values to start from (`prototypes/swarm-defense-concept/config.gd`, `main.gd`; first guesses): start gold 1,200, wall HP 6,000, 2 lanes per side, a side's packs spawn within ±24° of it, lane half-width 5°, 15% of enemies ignore the lanes, speed jitter ±8%
- Sides: North, East, South, West at -90, 0, 90, 180 degrees (0 = east, +z = south)
- The game-state object from story 003 holds gold; this story adds earning, wall HP and the wave/phase state machine (build pause, wave running, cleared, game over)
- A cleared wave: the swarm has no live enemies and the spawner has finished
- Check `docs/engine-reference/godot/` before using any API; values data-driven; doc comments on public APIs

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 005: soldiers (this story only calls their heal hook once it exists)
- Story 006: rocks cooldown
- Story 007: the HUD that shows wave, gold and wall HP (a plain debug label is enough here)

---

## Files

- `src/gameplay/state/game_state.gd` (wall HP, wave, phase, signals)
- `src/gameplay/waves/wave_director.gd` (WaveDirector)
- `src/gameplay/waves/side_arrows.gd` (SideArrows)
- `src/main.gd`, `src/main.tscn` (wiring, process modes, bench args, two-line label)
- `assets/data/waves.json`, `assets/data/economy.json`
- the `.gd.uid` files Godot wrote beside each new script
- tests waived at `qa.level: minimal`

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**:
- Test: waived at qa.level minimal
- Retained screenshots in `production/qa/evidence/story-004-waves-gold-wall-hp/` (run and observe, `.claude/docs/run-and-observe.md`; not waived)

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/hold-the-wall/story-001-swarm-at-scale.md`, `production/epics/hold-the-wall/story-002-star-fort-and-build-spots.md`, `production/epics/hold-the-wall/story-003-turrets-with-hp.md`
- Unlocks: `production/epics/hold-the-wall/story-005-soldiers-on-the-wall.md`, story-006, story-007

## Completion Notes
**Completed**: 2026-12-01
**Criteria**: 7/7 passing or deferred (deferred: Space starting a wave and R restarting were checked by the programmer's throwaway key script, not a retained run; endless scaling past wave 5 was not run; soldier healing on a clear waits for story 005, which connects `GameState.wave_cleared`)
**Deviations**: advisory: a wave stays open while enemies stand out of every turret's range (with thin archers, wave 1 kept 27-57 alive and the wall kept bleeding; rocks in story 006 reach such piles); Space and R are read in `_unhandled_input`, so a focused HUD control could take them first (story 007); the debug label rebuilds its text every frame; `SideArrows._process` runs while the arrows are hidden; in bench mode `--wall=0` fires `wall_fell` before the director listens; keys compare `keycode`, not `physical_keycode`
**Test Evidence**: waived at qa.level minimal; run observed: `production/qa/evidence/story-004-waves-gold-wall-hp/` (01-side-arrows-build-pause.png, 02-after-wave1-clear-bonus.png, 03-game-over.png, three logs, stamp.txt)
**Reviewed by**: self, no independent review (QL-TEST-COVERAGE and LP-CODE-REVIEW skipped — Solo mode); engine check by godot-gdscript-specialist found nothing that breaks a criterion

## Calls beyond the design
- Wave-clear bonus is 100 + 50 × the wave number, so wave 1 pays 150 (`game_state.gd` `clear_wave`, `economy.json`) · kept 2026-12-01 (decided for you)
- Endless waves: wave 5's counts × 1.35^(n−5), spawn time +4 s per extra wave, sides stay at 3 (`waves.json` `endless`, `wave_director.gd` `wave_def`) · kept 2026-12-01 (decided for you)
- Each kind spawns in step with the wave's elapsed time, so a wave's giant comes at its start; a spawn refused because its kind is full is retried, and the wave cannot clear until all have spawned (`wave_director.gd` `_spawn`) · kept 2026-12-01 (decided for you)
- Game over pauses the whole game (swarm, turrets, arrows freeze); only the label, the director and the bench keep running · kept 2026-12-01 (decided for you)
- Space works only in the build pause and R only at game over; both keys are data (`waves.json`) · kept 2026-12-01 (decided for you)
- Sides are picked at random (seeded by `--seed`) and listed in compass order · kept 2026-12-01 (decided for you)
- Arrows: flat red shaft and head, unshaded, centred 84 m out, 20 m long, pulsing ±12% (`waves.json` `arrows`) · kept 2026-12-01 (decided for you)
- Normal play runs the wave director; the old debug wave runs only with `--bench --debug-wave` · kept 2026-12-01 (decided for you)
- Wall HP is fractional and only goes down; the debug label shows a second line with the countdown, wave or game-over text · kept 2026-12-01 (decided for you)
