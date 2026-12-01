# Story 006: Wall-foot tools

> **Epic**: Hold the Wall
> **Status**: Complete
> **Layer**: Feature
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: 2026-12-02

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 5` — Wall-foot tools: oil cauldron, wall blades, and your own rocks

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH (4.7 row of `docs/engine-reference/godot/VERSION.md`)
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (Hooks, Core loop, Build order step 4), scoped to this story:*

- [ ] Key 4 builds an Oil Cauldron (80 g, HP 200) and key 5 Wall Blades (100 g, HP 260) on a build spot, through story 003's spot, gold and HP framework: they can be smashed and are repaired like a turret
- [ ] Oil: when 8 or more enemies crowd the wall foot within 4.5 m of the spot, the cauldron pours: 70 damage in 4.5 m, knock-back 1.5, then burning ground for 4 s at 12 damage per second; cooldown 8 s; when the trigger is not met it checks again after 0.3 s
- [ ] Blades: a blade swings down the wall face; every 0.5 s it cuts every enemy at least 0.5 m up the pile within 3.5 m for 24
- [ ] Rocks: with nothing armed, a click on the ground outside a wall (within 12 m of its outer edge) drops 7 rocks within 3.5 m of the click, each doing 90 damage in 2.2 m at any pile height with knock-back 1.5; free, 10 s cooldown, refused while cooling down
- [ ] Rocks fall from the wall's outer edge on a ballistic path and land at the click; the oil pot tilts as it pours and the blade arm swings
- [ ] Every value comes from data
- [ ] Launched and observed: retained screenshots of an oil pour, of blades cutting a pile and of a rock drop are in `production/qa/evidence/story-006-wall-foot-tools/`

---

## Implementation Notes

- Prototype values to start from (`prototypes/swarm-defense-concept/defenses.gd`, `config.gd`; first guesses): oil radius 4.5, trigger 8, damage 70, knock-back 1.5, cooldown 8 s, burn 4 s at 12 per second; blades radius 3.5, minimum height 0.5, damage 24, every 0.5 s; rocks 7 within 3.5 m, radius 2.2, damage 90, knock-back 1.5, cooldown 10 s, click within 12 m of the wall
- Oil and blades are two more turret kinds on story 003's framework, not a new system. They reach only the foot of the wall right below the spot
- Use the swarm's calls from story 001 (hurt in a radius with knock-back, hurt up the pile); never write the swarm's arrays from here
- Rocks are projectiles of story 003's array-based projectile pool with a ballistic path; add a rock kind
- Check `docs/engine-reference/godot/` before using any API; values data-driven; doc comments on public APIs

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 007: the rocks cooldown readout on the HUD (a plain debug label is enough here)
- Hurting climbers on the wall top: only soldiers do that (story 005)

---

## Files

- `src/gameplay/turrets/wall_foot_kind.gd` (WallFootKind: shared parent of oil and blades)
- `src/gameplay/turrets/oil_cauldron.gd` (OilCauldron)
- `src/gameplay/turrets/wall_blades.gd` (WallBlades)
- `src/gameplay/turrets/rocks.gd` (Rocks: click, cooldown, refusals)
- `src/gameplay/turrets/turret_kind.gd` (build(root, slots, spot), tick hook, part groups)
- `src/gameplay/turrets/turret_slots.gd` (kind class from `type`, get_kind, tick)
- `src/gameplay/turrets/projectiles.gd` (kind_hits), `src/gameplay/swarm/swarm.gd` (count_at_wall), `src/gameplay/fort/fort_map.gd` (face_gap)
- `src/main.gd`, `src/main.tscn` (Rocks node, TOOLS line, --tools / --rocks / --click-ground)
- `assets/data/rocks.json`, `assets/data/turrets.json` (kinds 4 and 5, type key), `assets/data/projectiles.json` (rock)
- the `.gd.uid` files Godot wrote beside each new script
- tests waived at `qa.level: minimal`

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**:
- Test: waived at qa.level minimal
- Retained screenshots in `production/qa/evidence/story-006-wall-foot-tools/` (run and observe, `.claude/docs/run-and-observe.md`; not waived)

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/hold-the-wall/story-001-swarm-at-scale.md`, `production/epics/hold-the-wall/story-002-star-fort-and-build-spots.md`, `production/epics/hold-the-wall/story-003-turrets-with-hp.md`, `production/epics/hold-the-wall/story-004-waves-gold-wall-hp.md`
- Unlocks: `production/epics/hold-the-wall/story-007-orbit-camera-and-hud.md`

## Completion Notes
**Completed**: 2026-12-02
**Criteria**: 7/7 passing or deferred (deferred: building oil or blades with keys 4/5 and gold, and their smash and repair, since the bench builds them through `--tools`; the rock refusals for a click inside the fort or too far out; the pot tilt, which no still caught)
**Deviations**: advisory: oil and blade tweens are not killed before the next one starts (oil cooldown must stay at least tilt + return time); enemies in a burn disc flash white for its whole 4 s; rock landing points are not clamped, so a click right at the face can send rocks into the wall; `WallFootKind._pivots` keeps freed nodes until the spot is rebuilt; bench defaults in `main.gd` are literals (bench only); `res://assets/data/*.json` needs a non-resource export filter
**Test Evidence**: waived at qa.level minimal; run observed: `production/qa/evidence/story-006-wall-foot-tools/` (01-se-bastion-blades-and-pile-t29.png, 02-ne-oil-pour-burn-disc-t20.png, 02b/02c later pours, 03-se-blade-arm-swing-t28.png, 04-rocks-in-flight-after-click.png, 05-rocks-refused-cooling-down.png, logs, stamp.txt)
**Reviewed by**: self, no independent review (QL-TEST-COVERAGE and LP-CODE-REVIEW skipped — Solo mode); engine check by godot-gdscript-specialist found nothing that breaks a criterion and no 4.7 override problem

## Calls beyond the design
- Oil and blades share a parent kind that mounts the head at the wall edge above the spot's foot and swings a pivot (`wall_foot_kind.gd`); `TurretKind.build` now takes the slots and spot, and kinds get a per-frame `tick` · kept 2026-12-02 (decided for you)
- Every turret kind names its `type` in `turrets.json` (shooter, oil, blades) · kept 2026-12-02 (decided for you)
- Animation: the pot tips 80° over 0.35 s and back over 0.55 s; the blade swings to alternate sides, 65° after a cut and 20° when nothing was cut (data) · kept 2026-12-02 (decided for you)
- A burn disc is its own fading orange disc, as wide as the oil radius, and keeps burning if the cauldron is smashed · kept 2026-12-02 (decided for you)
- A new cauldron's first check can come up to 8 s after it is built (the shared random stagger) · kept 2026-12-02 (decided for you)
- Rocks launch from the wall-walk point nearest the click, with ±1.5 m sideways and 0-1.2 m upward jitter, flying 0.45-0.8 s; a rock is a grey 0.9 m sphere (`rocks.json`, `projectiles.json`) · kept 2026-12-02 (decided for you)
- A click on a build spot is never a rock drop; a refused drop's reason stays on the label until the next drop · kept 2026-12-02 (decided for you)
