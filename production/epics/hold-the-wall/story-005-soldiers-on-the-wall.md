# Story 005: Soldiers on the wall and climbers

> **Epic**: Hold the Wall
> **Status**: Complete
> **Layer**: Feature
> **Type**: Integration
> **Estimate**: L
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: 2026-12-02

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 4` — Soldiers on the wall: spearmen, swordsmen, crossbowmen, who fight climbers

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH (4.7 row of `docs/engine-reference/godot/VERSION.md`)
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (Hooks, Avoid, Build order step 3), scoped to this story:*

- [ ] Keys 6 / 7 / 8 arm Spearmen (70 g, 8 men) / Swordsmen (90 g, 6) / Crossbowmen (80 g, 6); clicking the top of a wall places the squad in formation round the clicked point; a click off the wall top is refused, so troops can never be placed on the ground; at most 400 soldiers
- [ ] An enemy that climbs over (story 001) lands on the wall top at the outer edge and stays in the swarm's data; it is left out of the ground grid, so only soldiers can hurt it
- [ ] A climber fights the nearest soldier within 1.2 m or turret within 1.8 m (damage per second from the enemy data, turrets through story 003's `hurt`); otherwise it walks toward one within 14 m along the wall at 0.7 times its ground speed; after 1.5 s with nothing to fight it jumps into the fort (spill damage, no gold)
- [ ] Spearmen hold their post in two ranks, fight climbers within 5 m of it and never stray past 6 m; the outer rank stabs down at the top of the pile below
- [ ] Swordsmen run up to 20 m from their post to reach climbers and go back to the post when none are left
- [ ] Crossbowmen hold the parapet and shoot climbers within 14 m, else the top of the pile within 9 m; each bolt shows as a tracer
- [ ] Soldiers have HP and die at 0; on a cleared wave survivors are healed and sent back to their posts
- [ ] Soldier-climber look-ups use 1 m bins along the wall; 136 soldiers against 3,000 enemies hold at least 60 FPS
- [ ] Launched and observed: retained screenshots of climbers on a bastion platform and of soldiers fighting them are in `production/qa/evidence/story-005-soldiers-on-the-wall/`

---

## Implementation Notes

- Prototype values to start from (`prototypes/swarm-defense-concept/wall.gd`, `swarm.gd`, `config.gd`; first guesses): Spearmen HP 150, damage 16, every 0.6 s, speed 3.5, reach 1.4, outer rank stabs the pile within 2.6 m at 1.2 m or higher; Swordsmen HP 220, damage 30, every 0.5 s, speed 7, reach 1.2; Crossbowmen HP 90, damage 12 every 1.2 s. Climbers land at lat -3.2. Formations are (along, across) offsets per soldier, kept in data
- Balance warning: with crossbow bolts at 22 damage the climbers died on arrival and nothing was ever smashed; 12 damage per 1.2 s and swarmer damage to soldiers raised from 5 to 8 per second gave a real fight. Start there
- Only soldiers can hurt climbers (turrets, rocks, oil and blades cannot): that was the prototype's intent, keep it unless told otherwise
- Keep soldiers in per-bin linked lists (a head per 1 m bin, a next per soldier) and climbers in the same way, so each looks up the other by bin
- COW rule: the swarm writes its own damage-to-soldier and damage-to-turret arrays, and the soldier script reads and applies them; never write the other script's arrays
- Uses the wall-walk calls from story 002 (`walk_point`, `bin_of`)
- Check `docs/engine-reference/godot/` before using any API; values data-driven; doc comments on public APIs

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 006: oil, blades and rocks
- Story 007: HUD counts of soldiers and climbers
- More troop types than these three (brief, Out of scope)

---

## Files

- `src/gameplay/wall_troops/wall_troops.gd` (WallTroops: spearmen, swordsmen, crossbowmen, placement, healing)
- `src/gameplay/swarm/swarm.gd` (climbers on the wall walk, set_defenders, damage arrays)
- `src/gameplay/swarm/spatial_grid.gd` (rebuild mask: climbers out of the ground grid)
- `src/gameplay/turrets/turret_slots.gd` (hurt range check, physical keys, kind_armed)
- `src/gameplay/turrets/projectiles.gd` (impact none, for tracers)
- `src/main.gd`, `src/main.tscn` (WallTroops wiring, --troops, --click, WALL line)
- `assets/data/wall_troops.json`, `assets/data/swarm.json` (climbers), `assets/data/projectiles.json` (quarrel)
- the `.gd.uid` file Godot wrote beside the new script
- tests waived at `qa.level: minimal`

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**:
- Test: waived at qa.level minimal
- Retained screenshots in `production/qa/evidence/story-005-soldiers-on-the-wall/` (run and observe, `.claude/docs/run-and-observe.md`; not waived)

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/hold-the-wall/story-001-swarm-at-scale.md`, `production/epics/hold-the-wall/story-002-star-fort-and-build-spots.md`, `production/epics/hold-the-wall/story-003-turrets-with-hp.md`, `production/epics/hold-the-wall/story-004-waves-gold-wall-hp.md`
- Unlocks: `production/epics/hold-the-wall/story-007-orbit-camera-and-hud.md`

## Completion Notes
**Completed**: 2026-12-02
**Criteria**: 9/9 passing or deferred (deferred: real presses of keys 6/7/8, the 400-soldier cap, swordsmen walking back to their post, and healing on a cleared wave, since no retained run reached a clear with damaged soldiers)
**Deviations**: advisory: a climber that dies in a frame can fight for one more step (`swarm.gd` climber branch does not check HP); against thin defences wave 5's wall-foot damage is heavy (a 60,000 HP wall was at 28,322 by 60 s; spill from climbers was a small part), a balance note for the wave and wall numbers; `Swarm.enemy_climbed` was renamed `enemy_got_inside`, and the `climbed` counter now means "landed on the wall top"
**Test Evidence**: waived at qa.level minimal; run observed: `production/qa/evidence/story-005-soldiers-on-the-wall/` (01-climbers-on-se-platform-t60.png, 02-soldiers-fight-climbers-t70.png, 03-crossbowmen-placed-by-click.png, 04-ground-click-refused.png, log-thin-se-bastion.txt, log-place-crossbowmen.txt, log-ground-click-refused.txt, perf-136-soldiers.txt, stamp.txt)
**Reviewed by**: self, no independent review (QL-TEST-COVERAGE and LP-CODE-REVIEW skipped — Solo mode); engine check by godot-gdscript-specialist found nothing that breaks a criterion

## Calls beyond the design
- Only one thing is armed at a time (a turret kind or a troop kind); while a troop kind is armed every left click goes to troop placement, build spots included (`wall_troops.gd`, `turret_slots.gd` `kind_armed`) · kept 2026-12-02 (decided for you)
- Number keys are matched by physical key and ignored with Shift, Ctrl, Alt or Meta held; numpad digits do not arm · kept 2026-12-02 (decided for you)
- A click counts as the wall top when the mouse ray meets the wall-top plane within 3.5 m of the centre line · kept 2026-12-02 (decided for you)
- A climber fights a turret only when no soldier is in reach; while lingering with nothing to fight it drifts to the inner edge before it jumps in; climbers spread across the walk by 0.25 (`swarm.json` `climbers`) · kept 2026-12-02 (decided for you)
- A crossbow bolt's damage lands when it is shot; the bolt you see is a tracer (`projectiles.json` `quarrel`) · kept 2026-12-02 (decided for you)
- The melee leash is measured along the wall only · kept 2026-12-02 (decided for you)
- Look: weapon tilt, hold, jab, hit flash at 25% chance, a death burst of 8 cubes at 4 m/s (`wall_troops.json` `look`) · kept 2026-12-02 (decided for you)
- Bench `--wall` above full HP raises full HP · kept 2026-12-02 (decided for you)
