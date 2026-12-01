# Story 002: Star fort and build spots

> **Epic**: Hold the Wall
> **Status**: Complete
> **Layer**: Foundation
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: 2026-12-01

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 2` — Star fort with 8 m wall tops and build spots along the outer side

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH (4.7 row of `docs/engine-reference/godot/VERSION.md`)
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (Features, Look, Avoid, Build order step 2), scoped to this story:*

- [ ] The fort is a square star fort with a bastion on each corner (half-size, shoulder and tip from data), 5 m high and 8 m thick, with a walkable top and a round platform on each bastion tip
- [ ] A rock ring (62-70 m out, edges wobbling by 3 m) with 8 passes, plus boulders, surrounds the fort on sand ground; story 001's flow field targets the real fort and funnels waves through the passes
- [ ] A place on the wall top is (s, lat): s metres along the wall's centre-line loop, lat metres across it (negative toward the outer edge); `walk_point(s, lat)` and `outward_at(s)` give the world point and the outward direction, and the outer edge turns smoothly round each bastion tip
- [ ] There are 56 build spots: one every 4 m along the outer side of the wall tops, plus one on each bastion tip; each knows its position, (s, lat), the ground point at the wall foot below it and the 1 m bins it covers
- [ ] Hovering an empty spot highlights it, and a click on it reports the spot (stories 003 and 006 consume it)
- [ ] Every layout value (sizes, ring, passes, boulders, spot spacing) comes from a data file
- [ ] Launched and observed: retained screenshots of the fort overview and of one bastion with its spots visible are in `production/qa/evidence/story-002-star-fort-and-build-spots/`

---

## Implementation Notes

- Prototype figures to start from (`prototypes/swarm-defense-concept/map.gd`, `config.gd`; first guesses): fort half-size 20 m, bastion shoulder 9 m and tip 10 m past the corner, wall 5 m high and 8 m thick, tip platform radius 4.8 m, rock ring 62-70 m, passes at ±22° either side of each compass side with half-width 6 m, field ±125 m
- Wall walk: the centre line is one loop (about 260 m); |lat| up to 3.5 m is walkable; blend the "across" direction within 2.5 m of a corner; look-ups use 1 m bins along s. Provide `walk_point`, `outward_at`, `along_at`, `closest_wall`, `bin_of`, `is_inside_fort`: stories 003, 005 and 006 all stand on them
- Spots sit at lat -1.0 (-1.5 on a tip), 2 m from corners and 6 m from tips: 14 per bastion. The foot point is on the ground just past the outer edge
- Look: grey stone fort on sand, simple boxes and cylinders (brief, Look and references)
- `src/gameplay/fort/env_wall_segment_straight.tscn` (from the asset skill's dry run) is a straight segment and does not cover bastions: generate boxes in code, or make new segments with `/blender-godot-asset`
- Replace story 001's stand-in fort; its flow field then runs from the real wall cells
- Check `docs/engine-reference/godot/` before using any API; values data-driven; doc comments on public APIs

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 003: what is built on a spot (turrets, gold)
- Story 005: soldiers and climbers on the wall top
- Story 007: the orbit camera (a fixed view is enough here)

---

## Files

- `src/gameplay/fort/fort_map.gd` (FortMap: fort, rock ring, wall walk, 56 spots, hover and click)
- `src/main.gd`, `src/main.tscn` (the game scene: FortMap, Swarm, BenchDriver, debug camera, label, debug wave until story 004)
- `assets/data/fort_layout.json`
- `project.godot` (one line: `run/main_scene="res://src/main.tscn"`)
- the `.gd.uid` files Godot wrote beside each script
- tests waived at `qa.level: minimal`

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**:
- Test: waived at qa.level minimal
- Retained screenshots in `production/qa/evidence/story-002-star-fort-and-build-spots/` (run and observe, `.claude/docs/run-and-observe.md`; not waived)

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/hold-the-wall/story-001-swarm-at-scale.md`
- Unlocks: `production/epics/hold-the-wall/story-003-turrets-with-hp.md`, story-005, story-006

## Completion Notes
**Completed**: 2026-12-01
**Criteria**: 7/7 passing or deferred (deferred: the wall-walk calls `walk_point` / `outward_at` are present and were checked by the programmer's headless script, not in a retained run; stories 005 and 006 exercise them on screen)
**Deviations**: advisory: hover reads mouse motion only in `_unhandled_input`, so it can go stale once HUD controls sit under the cursor (story 007); `main.gd` rebuilds the label string every frame; `res://assets/data/*.json` needs a non-resource export filter; the stand-in fort and swarm bench in `src/dev/` were kept, since deleting them needs the person's yes
**Test Evidence**: waived at qa.level minimal; run observed: `production/qa/evidence/story-002-star-fort-and-build-spots/` (01-fort-overview-swarm-t20.png, 02-se-bastion-spots-hover-6.png, 03-se-bastion-pile-t18.png, perf-overview.txt, perf-bastion.txt, stamp.txt)
**Reviewed by**: self, no independent review (QL-TEST-COVERAGE and LP-CODE-REVIEW skipped — Solo mode); engine check by godot-gdscript-specialist found nothing that breaks a criterion

## Calls beyond the design
- All fort geometry is built in code from `fort_layout.json`; no `fort.tscn`, and the dry-run straight wall segment is not used · kept 2026-12-01 (decided for you)
- Tip platforms count as wall for pathing, so enemies pile round the platform (`fort_map.gd` `_nearest_face`) · kept 2026-12-01 (decided for you)
- A spot's foot point is 0.9 m past the nearest outer face (`fort_layout.json` `foot_out`); a spot covers the bins within ± half its 2.4 m pad · kept 2026-12-01 (decided for you)
- `spot_clicked` fires on occupied spots too (consumers check `is_spot_occupied`); hover lights only empty spots; picking takes the nearest spot within 1.6 m on the wall-top plane, walls in front do not hide it · kept 2026-12-01 (decided for you)
- The wall-walk loop starts at the south-east shoulder of the east wall and runs clockwise seen from above · kept 2026-12-01 (decided for you)
- Look: merlons along the outer edge, a 0.3 m courtyard slab, no central keep, shadows off · kept 2026-12-01 (decided for you)
- The game starts from `src/main.tscn` (`project.godot` `run/main_scene`), which runs the debug wave until story 004 · kept 2026-12-01 (decided for you)
