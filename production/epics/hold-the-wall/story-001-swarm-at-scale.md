# Story 001: Swarm at scale

> **Epic**: Hold the Wall
> **Status**: Complete
> **Layer**: Foundation
> **Type**: Logic
> **Estimate**: L
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: 2026-12-01

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 1` — Swarm of thousands (swarmers, brutes, giants) that paths to the fort, piles up at the wall and climbs it

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH (4.7 row of `docs/engine-reference/godot/VERSION.md`)
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (Features, Build order step 1, Question), scoped to this story:*

- [ ] Enemies are rows in packed arrays, drawn with one `MultiMeshInstance3D` per enemy kind; there is no node per enemy
- [ ] Three enemy kinds (swarmer, brute, giant) take their stats (HP, speed, wall damage per second, damage to soldiers per second, gold, spill damage, size, colour, knockable) from data files, not code
- [ ] A debug wave spawns enemies in packs on a ring about 104-114 m from the fort; every enemy finds its way to the fort through a flow field computed once from the wall cells and the rock-ring obstacles
- [ ] A counting-sort spatial grid, rebuilt every frame, makes crowded enemies slow down and drift sideways, so a column fans out into a front along the wall
- [ ] At the wall foot enemies take places in a pile (3 side by side, then stacking in layers); an enemy that would take the 6th layer climbs over: it leaves the ground and is counted as climbed (until story 005 lands it on the wall top, a climber costs its spill damage and is gone)
- [ ] The swarm reports wall damage every frame (enemies at the wall foot by their wall damage per second, climbers by spill) for story 004's wall HP; a giant has 4,000 HP, is not knocked back and hits the wall hard
- [ ] The swarm offers calls to other systems: nearest enemy in range, hurt in a radius (with knock-back), hurt along a line (pierce), the highest pile; dead enemies are removed and report their gold
- [ ] Bench run: with 3,000+ enemies alive (giants included) at 1280x720 on the dev machine, the game holds at least 60 FPS; a PERF line each second prints FPS, enemies alive and logic milliseconds
- [ ] Launched and observed: a retained screenshot of a pile at the wall is in `production/qa/evidence/story-001-swarm-at-scale/`

---

## Implementation Notes

- A working version exists in `prototypes/swarm-defense-concept/` (`swarm.gd`, `map.gd`, `config.gd`). Read it for the approach and the numbers; rewrite to production standards, never copy or import it. It measured 101-234 FPS at 2,403 alive with 56 turrets and 136 soldiers, logic 2-7 ms
- Engine API: check `docs/engine-reference/godot/` before using any call (4.7 is HIGH risk), `MultiMesh` buffer writes especially
- Layout that worked: one packed array per field, swap-remove on death; MultiMesh buffer written in one call (16 floats per instance: transform and colour)
- COW rule: never write another object's packed array through a reference; hot loops stay in the owning script, other systems read through method calls
- Flow field: Dijkstra over a 2 m grid, computed once from the wall cells; each enemy reads its cell's direction. Spatial grid: counting sort, cell 2.5 m. Pile: per wall cell 3 spots, 0.9 m per layer, the 6th layer climbs
- Stand-in fort: a plain star-fort outline (wall cells and boxes) is enough here; story 002 replaces it with the real fort
- Until story 007: a plain fixed debug camera and an FPS/alive label
- Bench mode: a launch argument spawns a debug wave, prints the PERF line, saves a screenshot and quits (`.claude/docs/run-and-observe.md`, Godot section)
- `assets/art/models/char_swarmer_base.glb` (120 triangles, from the asset skill's dry run) exists: try it as the swarmer mesh, fall back to a box if 3,000+ cost too much
- Values start from the prototype's `config.gd` as data files; they are first guesses
- Doc comments on public APIs, static typing

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 002: the real star fort, rock ring visuals and build spots
- Story 003: turrets and projectiles
- Story 004: waves from several sides, gold, wall HP and the lose state
- Story 005: climbers on the wall top and soldiers
- Story 007: the real camera and HUD

---

## Files

- `src/core/game_data.gd` (GameData: JSON loader)
- `src/gameplay/swarm/swarm.gd` (Swarm)
- `src/gameplay/swarm/flow_field.gd` (FlowField)
- `src/gameplay/swarm/spatial_grid.gd` (SpatialGrid)
- `src/dev/bench_driver.gd` (BenchDriver, reusable)
- `src/dev/stand_in_fort.gd` (StandInFort, replaced by story 002)
- `src/dev/swarm_bench.gd`, `src/dev/swarm_bench.tscn`
- `assets/data/enemies.json`, `assets/data/swarm.json`, `assets/data/debug_wave.json`, `assets/data/stand_in_fort.json`
- the `.gd.uid` files Godot wrote beside each script
- tests waived at `qa.level: minimal`

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**:
- Test: waived at qa.level minimal
- A retained screenshot in `production/qa/evidence/story-001-swarm-at-scale/` (run and observe, `.claude/docs/run-and-observe.md`; not waived)

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: None
- Unlocks: `production/epics/hold-the-wall/story-002-star-fort-and-build-spots.md`, story-003 to story-007

## Completion Notes
**Completed**: 2026-12-01
**Criteria**: 9/9 passing or deferred (deferred: a giant hitting the wall is not in a retained run, since giants need about 48 s to arrive; enemy_died with gold is not exercised by a retained run until story 003 kills enemies)
**Deviations**: advisory: `Swarm._query()` and `hurt_line()` allocate a PackedInt32Array per call (fix with a reused out-array once story 003 calls them every frame); `res://assets/data/*.json` needs a non-resource include filter when an export preset is made; `material.roughness = 0.85` is a literal in `swarm.gd` (render value, not gameplay)
**Test Evidence**: waived at qa.level minimal; run observed: `production/qa/evidence/story-001-swarm-at-scale/` (01-overview-3175-alive.png, 02-pile-nw-bastion-t30.png, 03-pile-nw-bastion-t58.png, perf-overview.txt, perf-closeup-60s.txt, stamp.txt)
**Reviewed by**: self, no independent review (QL-TEST-COVERAGE and LP-CODE-REVIEW skipped — Solo mode); engine check by godot-gdscript-specialist found nothing that breaks on 4.7.2

## Calls beyond the design
- Data files `enemies.json`, `swarm.json`, `debug_wave.json`, `stand_in_fort.json` under `assets/data/`, schema in a `_comment` key · kept 2026-12-01 (decided for you)
- Enemy rows grouped per kind in fixed segments, capacities 8000 / 1500 / 120 (`swarm.gd`); a row id is valid only until the next `step()`, keep `uid_of()` · kept 2026-12-01 (decided for you)
- A giant does not climb (`climbs: false` in `enemies.json`): it stands at the wall foot and takes no pile layer · kept 2026-12-01 (decided for you)
- Every enemy in a pile, on any layer, deals its wall damage per second; a climber's spill counts in the frame it tops the wall (`swarm.gd`) · kept 2026-12-01 (decided for you)
- Giants spawn in the pack lanes like every kind (the prototype sent them anywhere on their side) · kept 2026-12-01 (decided for you)
- A blocked step retries forward-only, then each axis alone; foot contact points are clamped into their own foot cell, so enemies stand up to about 0.6 m from the wall face (`swarm.gd`, `flow_field.gd`) · kept 2026-12-01 (decided for you)
- `hurt_line` hits an enemy within the half-width plus its body radius; `lead_position` uses full velocity (`swarm.gd`) · kept 2026-12-01 (decided for you)
- Swarm steps in `_process` with dt clamped to 0.05 s (`swarm.json` `motion.max_step`) · kept 2026-12-01 (decided for you)
- Bench: `--bench` turns vsync off; camera yaw 0 looks north from the south; debug wave defaults 3000 / 180 / 6 over 16 s from N, W, E (`bench_driver.gd`, `debug_wave.json`) · kept 2026-12-01 (decided for you)
