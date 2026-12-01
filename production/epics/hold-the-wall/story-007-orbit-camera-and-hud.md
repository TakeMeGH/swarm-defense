# Story 007: Orbit camera and HUD

> **Epic**: Hold the Wall
> **Status**: Complete
> **Layer**: Presentation
> **Type**: UI
> **Estimate**: M
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: 2026-12-02

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 7` — Orbit camera and a HUD (wave, gold, wall HP, enemies)

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH (4.7 row of `docs/engine-reference/godot/VERSION.md`)
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (Controls, Look and references, Build order step 5), scoped to this story:*

- [ ] Orbit camera: WASD pans (the focus stays within 80 m of the fort), Q / E rotates, the mouse wheel zooms between 25 and 180 m; it starts angled over the fort at about 100 m
- [ ] A top bar shows wave, gold, wall HP, enemies alive, kills and FPS
- [ ] A selection line names the armed turret or troop with its cost and hotkey; the key help for 1-8 and the rocks cooldown are always visible
- [ ] A stats line shows enemies on the walls, climbed up, got inside, turrets built (n of 56) and smashed, soldiers and soldiers lost
- [ ] A centre warning shows the worst danger at the moment (3 or more climbers on a wall, a pile climbing, the wall cracking, under attack), and a message line shows events such as which turret was smashed on which wall
- [ ] Wave start, wave clear and game over each show a clear message
- [ ] Story 001's debug camera and FPS label, and the debug labels of stories 004 and 006, are removed
- [ ] Launched and observed: a retained screenshot of each HUD state touched (build pause, mid-wave with a warning, game over) is in `production/qa/evidence/story-007-orbit-camera-and-hud/`

---

## Implementation Notes

- Prototype values to start from (`prototypes/swarm-defense-concept/main.gd`; first guesses): camera distance 100 m, zoom 25-180 m, focus limit 80 m; the warnings rank "They're on the X wall!" (3 or more climbers) above climbing, cracking and under attack
- HUD as `Control` nodes in a `CanvasLayer`; read counts from the game-state object (story 004) and the swarm, soldiers and turret slots, never write them
- Simple readable text; no art or audio pass (brief, Out of scope)
- Check `docs/engine-reference/godot/` before using any API; doc comments on public APIs

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- New gameplay: this story only shows what stories 001-006 provide
- Menus, a title screen, options, audio

---

## Files

- `src/gameplay/camera/orbit_camera.gd` (OrbitCamera)
- `src/ui/hud/hud.gd`, `src/ui/hud/hud.tscn` (Hud)
- `src/main.gd`, `src/main.tscn` (debug camera and label replaced by OrbitCamera and Hud)
- `src/dev/bench_driver.gd` (frames the OrbitCamera; yaw doc fixed)
- `src/gameplay/swarm/swarm.gd` (`climbers_in_bin`), `src/gameplay/wall_troops/wall_troops.gd` (`kind_key`)
- `assets/data/camera.json`, `assets/data/hud.json`
- the `.gd.uid` files Godot wrote beside each new script

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

**Story Type**: UI
**Required evidence**:
- A retained screenshot of each screen touched, in `production/qa/evidence/story-007-orbit-camera-and-hud/` (run and observe, `.claude/docs/run-and-observe.md`; not waived at `qa.level: minimal`)

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/hold-the-wall/story-004-waves-gold-wall-hp.md`, `production/epics/hold-the-wall/story-005-soldiers-on-the-wall.md`, `production/epics/hold-the-wall/story-006-wall-foot-tools.md`
- Unlocks: None

## Completion Notes
**Completed**: 2026-12-02
**Criteria**: 8/8 passing or deferred (deferred: WASD / Q-E / wheel in a window and the 80 m focus clamp, checked by the programmer's headless input script only; the climbing, cracking and under-attack warnings, of which only the climbers-on-a-wall warning was on screen)
**Deviations**: advisory: walls are named by splitting at the diagonals, so climbers on a bastion tip can read "on the South wall" during a wave from the East; no `accessibility_live` on warnings and messages; the key help names keys by layout while the game reads physical keys (AZERTY players see WASD); HUD strings come from `hud.json` without `tr()`; scene references have no `uid=` (re-save in the editor); Space and R still match by layout keycode while the other keys match by physical key; the `_mcp_game_helper` autoload would ship in an export; `res://assets/data/*.json` needs a non-resource export filter. One fix round applied from the UI check: help, stats, selection and message lines wrap instead of cutting off, the rocks status has a fixed width, refresh and fade timings are validated, faded text is cleared, Main always processes
**Test Evidence**: UI: retained screenshots of each screen touched in `production/qa/evidence/story-007-orbit-camera-and-hud/` (01-build-pause-cannon-armed.png, 02-wave-start-banner.png, 03-mid-wave-t55.png, 03b-mid-wave-t62.png, 04-game-over.png, 05-wave-1-cleared-bonus.png, 06-turret-smashed-message.png, 07-build-refused-message.png, 08-bench-framing-from-east.png, logs, stamp.txt), captured after the fix round
**Reviewed by**: self, no independent review (QL-TEST-COVERAGE and LP-CODE-REVIEW skipped — Solo mode); engine checks by godot-gdscript-specialist and godot-specialist (UI) found nothing that breaks a criterion

## Calls beyond the design
- Camera: pitch 55°, pan 40 m/s at any zoom, rotate 92° a second, 6 m per wheel notch, far plane 600 m; W/A/S/D and Q/E by physical key, no arrow keys; Q turns one way, E the other (`camera.json`) · kept 2026-12-02 (decided for you)
- HUD refreshes 5 times a second; messages and banners stay 4 s and fade over the last 1 s (`hud.json`) · kept 2026-12-02 (decided for you)
- Warning thresholds: 3+ climbers on one wall; a pile at least half the wall height; the wall under 30%; 25+ enemies at the wall foot; no warnings in the build pause (`hud.json`) · kept 2026-12-02 (decided for you)
- A wall's name comes from its compass side seen from the fort centre, split on the diagonals · kept 2026-12-02 (decided for you)
- The top bar shows the coming wave during a pause; turrets read as standing out of 56 · kept 2026-12-02 (decided for you)
- Wording, e.g. "THE WALL HAS FALLEN", "Wave 1 cleared!  +150 gold bonus", "Nothing selected: press a number key to pick, or click the ground outside a wall to drop rocks.", help says "Right-click cancels" (`hud.json`) · kept 2026-12-02 (decided for you)
- Look: white text with a black outline; top-left stats, centred gold banner, red game-over, orange warning, bottom message, selection and help; sizes 15-36 px · kept 2026-12-02 (decided for you)
