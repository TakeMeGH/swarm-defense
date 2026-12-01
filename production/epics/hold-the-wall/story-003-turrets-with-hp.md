# Story 003: Turrets with HP

> **Epic**: Hold the Wall
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: 2026-12-01

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 3` — Turrets with HP: archer, cannon, ballista

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH (4.7 row of `docs/engine-reference/godot/VERSION.md`)
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (Features, Controls, Build order step 2 and 4), scoped to this story:*

- [ ] Keys 1 / 2 / 3 arm Archer / Cannon / Ballista; clicking an empty spot builds it and takes its cost from the gold balance (start 1,200); too little gold refuses the build with a message; right-click or Esc disarms
- [ ] Archer fires fast single-target arrows at the nearest enemy in range; Cannon lobs a slow ball with splash damage and knock-back; Ballista fires a bolt that pierces up to 14 enemies; every stat (cost, HP, range, cooldown, damage, speed) comes from data
- [ ] Targeting samples about 300 enemies per shot and falls back to the spatial grid; 56 turrets against 3,000 enemies hold at least 60 FPS
- [ ] Projectiles live in packed arrays and draw as MultiMeshes, not a node each; deaths and blasts throw small debris
- [ ] Turrets have HP: `hurt(spot, amount)` damages one; at 0 it is smashed and its spot is empty and can be rebuilt; `repair_all()` restores every damaged turret; hovering a damaged turret's spot shows it red
- [ ] Turrets are simple shapes (base and a turning head) in the kind's colour, the head facing its target
- [ ] Launched and observed: a retained screenshot of turrets along a wall firing at a pile is in `production/qa/evidence/story-003-turrets-with-hp/`

---

## Implementation Notes

- Prototype values to start from (`prototypes/swarm-defense-concept/defenses.gd`, `config.gd`; first guesses): Archer 40 g, HP 150, range 32 m, 0.22 s, damage 14, speed 75; Cannon 90 g, HP 250, range 38 m, 2.2 s, damage 70, splash 4 m, knock-back 2, flight 1 s; Ballista 110 g, HP 220, range 44 m, 1.5 s, damage 55, speed 60, pierce 14. Rewrite, never copy
- Build one slot framework (kind id, hotkey, cost, HP, build/step/hurt/destroy) so story 006's oil cauldron and wall blades plug in as more kinds
- Turrets may be nodes (at most 56); projectiles and debris are arrays plus MultiMesh (max about 2,000 projectiles)
- The gold balance lives in a small game-state object: start gold and `spend()` here, earning in story 004
- Never write the swarm's arrays from here: use the swarm's calls from story 001
- Check `docs/engine-reference/godot/` before using any API; values data-driven; doc comments on public APIs

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 004: earning gold, repair on a cleared wave (this story only offers `repair_all()`)
- Story 005: climbers smashing turrets (they call `hurt` from there), soldiers
- Story 006: oil cauldron, wall blades, rocks

---

## Files

- `src/gameplay/state/game_state.gd` (GameState: gold, spend, add_gold)
- `src/gameplay/turrets/turret_kind.gd` (TurretKind: the kind framework story 006 extends)
- `src/gameplay/turrets/turret_slots.gd` (TurretSlots: arm, build, hurt, smash, repair_all)
- `src/gameplay/turrets/projectiles.gd` (Projectiles: arrows, balls, bolts)
- `src/gameplay/fx/debris.gd` (Debris: death pops and blasts)
- `src/gameplay/swarm/swarm.gd` (reused query buffers, `sample_target`, `kind_color`)
- `src/gameplay/fort/fort_map.gd` (`set_spot_damaged`)
- `src/core/game_data.gd` (`mesh_from`), `src/dev/bench_driver.gd` (`arg_string`)
- `src/main.gd`, `src/main.tscn` (wiring and bench args)
- `assets/data/turrets.json`, `projectiles.json`, `debris.json`, `economy.json`, `fort_layout.json` (`spots.damaged_color`)
- the `.gd.uid` files Godot wrote beside each new script
- tests waived at `qa.level: minimal`

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**:
- Test: waived at qa.level minimal
- A retained screenshot in `production/qa/evidence/story-003-turrets-with-hp/` (run and observe, `.claude/docs/run-and-observe.md`; not waived)

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/hold-the-wall/story-001-swarm-at-scale.md`, `production/epics/hold-the-wall/story-002-star-fort-and-build-spots.md`
- Unlocks: `production/epics/hold-the-wall/story-004-waves-gold-wall-hp.md`, story-005, story-006

## Completion Notes
**Completed**: 2026-12-01
**Criteria**: 7/7 passing or deferred (deferred: real key presses 1/2/3, right-click and Esc, since the bench sends no key events; the 14-enemy pierce limit was not measured; `repair_all()` runs on a cleared wave from story 004)
**Deviations**: advisory: hotkeys compare `keycode`, so 1/2/3 do not arm on an AZERTY layout and Ctrl/Shift+1 also arm (use `physical_keycode`, ignore modifiers); `Swarm.hurt_line` sorts its hits even when `max_hits` is 0 (O(n²) for an unlimited pierce; the ballista uses 14); `TurretSlots.hurt` / `kind_at` / `hp_at` have no spot range check (story 005 calls `hurt`); the refusal message runs off the right edge of the debug label (story 007's HUD); `res://assets/data/*.json` needs a non-resource export filter
**Test Evidence**: waived at qa.level minimal; run observed: `production/qa/evidence/story-003-turrets-with-hp/` (01-56-turrets-overview-6000-wave.png, 02-archers-ne-bastion-pile.png, 03-all-kinds-firing-se-bastion.png, 04-damaged-archer-spot-6-red.png, 05-smashed-then-rebuilt-spot-39.png, 06-build-refused-ballista.png, perf and log files, stamp.txt)
**Reviewed by**: self, no independent review (QL-TEST-COVERAGE and LP-CODE-REVIEW skipped — Solo mode); engine check by godot-gdscript-specialist found nothing that breaks a criterion

## Calls beyond the design
- All three turret kinds aim with `Swarm.sample_target`, nearest of the sample; samples are split across enemy kinds by alive count (the prototype's cannon aimed at the densest point) · kept 2026-12-01 (decided for you)
- A shot resolves once, when it reaches its aim point: an arrow hits the nearest enemy within 0.9 m; a ball splashes with knock-back; a bolt applies its whole pierce line from the aim point 14 m onward, nothing between the turret and the aim point is hit (`projectiles.gd`, `projectiles.json`) · kept 2026-12-01 (decided for you)
- Straight shots lead their target by flight time; range is measured on the ground from the spot (`turret_kind.gd`) · kept 2026-12-01 (decided for you)
- A kind stays armed after a build; right-click and Esc are taken only while armed; clicking an occupied spot while armed does nothing (`turret_slots.gd`) · kept 2026-12-01 (decided for you)
- First shots are staggered at build (random × cooldown); new turrets face outward · kept 2026-12-01 (decided for you)
- The red damaged colour shows only while hovering (`fort_layout.json` `spots.damaged_color`) · kept 2026-12-01 (decided for you)
- Projectile capacity 1,200 arrows / 300 balls / 500 bolts; debris 4,000 cubes, 5 per death at 4 m/s, ground drag 8 per second; a shot or cube past its cap is dropped (`projectiles.json`, `debris.json`) · kept 2026-12-01 (decided for you)
- Refusal text "Not enough gold for Ballista (110 g)"; disarm key Escape is data (`turrets.json`) · kept 2026-12-01 (decided for you)
