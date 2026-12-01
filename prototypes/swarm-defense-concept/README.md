<!-- PROTOTYPE - NOT FOR PRODUCTION -->
<!-- Question: Does holding a castle wall against a 1,000+ swarm with a mix of turrets and troops feel tense and powerful? -->
<!-- Date: 2026-12-01 -->

# swarm-defense — concept prototype

**Status:** in progress (built, waiting for play)

## Hypothesis

If the player spends gold on a mix of 3 turret types and 2 troop types along a
castle wall while a swarm of 1,000+ enemies charges it, holding the line will
feel tense and powerful. It holds up if the player plays 3+ waves without being
pushed, rebuilds with a different mix after the wall falls, and can name one
moment that felt like holding the line.

Riskiest assumption: that it is fun. Swarm scale is measured on screen (FPS and
enemy count in the HUD), not assumed.

## How to run

Open this folder (`prototypes/swarm-defense-concept/`) as its own project in
Godot 4.7, or from the repo root:

```
"E:/GodotEngine/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe" --path prototypes/swarm-defense-concept
```

Controls:

| Key | Does |
|---|---|
| 1 / 2 / 3 | Build mode: Archer 40g / Cannon 90g / Ballista 110g, then click an empty spot on the wall |
| 4 / 5 | Build mode: Oil Cauldron 80g / Wall Blades 100g (they only hit the wall foot right below them) |
| 6 / 7 / 8 | Troops on the wall: Spearmen 70g (8) / Swordsmen 90g (6) / Crossbowmen 80g (6), then click the top of a wall |
| Click with nothing selected | Drop rocks on the ground at the foot of a wall (free, 10 s cooldown) |
| Right-click / Esc | Cancel the mode |
| Space | Start the next wave now |
| WASD, Q / E, wheel | Pan, rotate, zoom |
| R | Restart |

Bench mode (measures performance, takes screenshots, quits):

```
<godot> --path prototypes/swarm-defense-concept --windowed --resolution 1280x720 -- --bench --wave=5 --shots=8,16 --shot-dir=<abs dir> --quit-at=24
```

Options after `--`:

| Option | Does |
|---|---|
| `--bare` | No defences (watch the pile-up) |
| `--thin` | A thin defence: archers on every third spot, blades and oil beside each bastion point, soldiers posted a few metres from each point. Climbers get onto the wall and the soldiers come to them |
| `--side=1` | The wave comes only from this side (0 N, 1 E, 2 S, 3 W) |
| `--focus=24,0`, `--yaw=95`, `--dist=34` | Camera target (x, z), angle and distance |
| `--follow` | The camera drifts to the highest pile |
| `--wall=60000` | Start with this much wall HP, to watch a long fight |

In bench mode the rocks drop on the highest pile on their own. Each `PERF` line
counts the wall fight too: enemies on the walls, climbed, got inside, turrets
smashed, oil pours, blade cuts, rocks, spear stabs, melee blows, crossbow bolts,
soldiers lost.

## How it is built

- **Map (`map.gd`)**: a star fort (square with a bastion on each corner) with 8 m
  thick walls, inside a ring of blocky rocks with 8 passes, plus boulders. 56
  build spots every 4 m along the outer side of the wall tops, plus one on each
  bastion point; the rest of the width is walkway. Each wave attacks from 1-3
  sides, shown by red ground arrows during the build pause.
- **Pathing**: a flow field (Dijkstra over a 2 m grid, computed once at start)
  gives every cell the direction to the fort wall; enemies look up their cell.
- **Swarm (`swarm.gd`)**: ECS-style, each enemy is a row across packed arrays,
  updated in one loop, drawn with one `MultiMeshInstance3D` per enemy kind, and
  found through a counting-sort spatial grid rebuilt every frame. No node per
  enemy. Crowded enemies slow down and drift toward the emptier side, so columns
  fan out into a front.
- **Pile-up**: enemies at the wall take places in a per-cell pile (3 side by side,
  then stacking 0.9 m a layer). The 6th layer climbs up onto the wall. Cannon
  blasts, oil and rocks break piles.
- **The wall walk**: a place on the wall top is (s, lat): s is metres along the
  wall's centre line (one loop round the fort), lat is metres across it. Near a
  corner the "across" direction turns smoothly, so the outer edge goes round a
  bastion point. Lookups use 1 m bins along s with a linked list per bin.
- **Climbers (`swarm.gd`)**: one that gets to the top stays in the swarm's arrays
  as a raider and lands at the outer edge. It fights a soldier within 1.2 m or a
  turret within 1.8 m, else walks to the nearest one within 14 m along the wall.
  With nothing to fight it jumps into the fort after 1.5 s (wall damage, no
  gold). Turrets have HP; a smashed one leaves its spot empty to rebuild.
  Raiders are left out of the ground grid, so turrets, rocks and oil can't hit
  them; only soldiers on the wall can.
- **Soldiers on the wall (`wall.gd`)**: placed as a squad formation round the
  clicked point. Spearmen (8) hold their post in two ranks; the outer rank stabs
  down at the top of the pile, and all of them fight climbers within 5 m of the
  post. Swordsmen (6) run up to 20 m from their post to reach climbers and come
  back. Crossbowmen (6) stand at the parapet and shoot climbers within 14 m, else
  the top of the pile below. Damaged turrets are repaired, and soldiers healed
  and sent back to their posts, when a wave is held.
- There are no troops on the ground any more.
- **Oil Cauldron**: pours when 8+ enemies crowd the wall foot below it: 70 damage
  in 4.5 m, knock-back, then burning ground for 4 s. 8 s cooldown.
- **Wall Blades**: a blade swinging down the wall face; every 0.5 s it cuts every
  enemy at least 0.5 m up the pile within 3.5 m.
- **Rocks**: the player's own power, 7 rocks onto the clicked spot at the wall
  foot, 90 damage each in 2.2 m at any height of the pile.
- **Giants** (wave 3+): 4,000 HP, not knocked back, pound the wall hard.
- Turret targeting samples about 300 enemies per shot and falls back to the grid,
  so 44 turrets against thousands of enemies stay cheap.
- Soldiers, projectiles and debris use the same layout. Turrets are nodes.
- Every tuning value is in `config.gd`.

## Measured (bench mode, 2026-12-01, Godot 4.7.2, this machine)

Straight-wall version: wave 5, peak 1,289 enemies, 294-470 FPS, game logic
1-4 ms per frame.

Star-fort version (current): full defence (16 turrets, 8 spearmen lines, 1
knight group) against wave 5 from 3 sides: peak 959-1,100 enemies, 213-432 FPS,
game logic 2-5.6 ms per frame. Screenshots: `screenshots/fort_start_screen.png`,
`screenshots/fort_wave5_overview.png`.

Scaled-up version: 44 turrets, 8 spearmen squads of 16, 1 knight
group of 8, wave 5 (3,186 enemies incl. 6 giants) from 3 sides: peak about
1,900 alive, 148-290 FPS, game logic 1.3-7 ms per frame. With no defences,
wave 4 reached 2,103 alive at 158+ FPS; piles formed and 67 enemies climbed over
before the wall fell. Screenshots: `screenshots/scaled_wave5_full_walls.png`,
`screenshots/scaled_wave5_giants.png`, `screenshots/scaled_pileup_climbing.png`.

Wide-wall version (current), 8 m walls, troops only on the wall:
- Full defence (56 turrets, 136 soldiers), wave 5 from 3 sides: peak 2,403
  alive, 101-234 FPS, game logic 2-7 ms per frame (spikes to 12). Nothing got
  onto the wall.
- Thin defence (25 turrets, 80 soldiers posted a few metres from the bastion
  points), wave 5 from the east, wall HP raised: up to 2,700 alive, logic
  6-9 ms. 464 climbed up, up to 108 were on the walls at once, 21 soldiers
  died, 7 turrets were smashed, 42 got inside.
- Before a balance tweak (crossbow bolts 22 -> 12 damage, swarmers 5 -> 8
  damage per second against soldiers and turrets), the same run had 442 climbers
  die almost on arrival: no soldier died and no turret was smashed.
- Screenshots: `screenshots/wide_fort_overview.png`,
  `screenshots/wide_wall_bastion_troops.png`,
  `screenshots/wide_wall_climbers_on_platform.png`,
  `screenshots/wide_wall_push_along_walk.png`.

Wall-fight version (3 m walls, Wall Guards, ground troops):
- Full defence (all 44 spots, 8 guard squads, troops), wave 5 from 3 sides: peak
  about 1,850 alive, 124-230 FPS, game logic 2-7 ms per frame. Almost nothing
  reaches the wall, so oil, blades and guards stay idle; the giants still take
  the wall to about 3,300.
- Thin defence, wave 4 from the east: about 1,800 alive, 110-180 FPS, logic
  4-6 ms. Blades cut 218 times, guards stabbed the pile 113 times, oil poured 3
  times. The wall fell from the mass at its foot before more than 7 climbed up.
- Thin defence, wave 5 from the east, wall HP raised: up to 2,400 alive, logic
  4-9 ms. 212 climbed up and overran both east bastions, 12 guards died, 9
  turrets were smashed, 68 got inside once nothing was left to fight.
- Screenshots: `screenshots/wallfight_guards_blade_oil.png`,
  `screenshots/wallfight_climbers_smash_turret.png`,
  `screenshots/wallfight_both_bastions_overrun.png`.

Swarm scale is not the risk at this size. Balance numbers in `config.gd` are
first guesses.

## Findings

- 2026-12-01, first play (straight wall): the layout felt boring, one straight
  wall with identical slots gives no decision about where to defend. Replaced
  with the star fort, rocky passes and attacks from several sides.
- 2026-12-01, second play (star fort): liked the layout and flow; did not feel
  tense or powerful yet. Too few turrets (could afford 3-4), swarm not scary,
  lost before wave 3. Scaled up: ~3x gold and cheaper turrets, 44 build spots,
  troop squads doubled, enemy counts doubled, pile-up and climbing at the wall,
  giants from wave 3.
- 2026-12-01, third play (scaled up): the fight at the wall did not feel like
  the "defend the Great Wall" fantasy; everything was ranged. Wanted climbers
  to smash turrets and troops on the wall to fight them. Added: climbers fight
  on the wall walk and smash turrets, Wall Guards, Oil Cauldron, Wall Blades,
  and rocks the player drops by hand.
- 2026-12-01, fourth play (wall fight): liked it. Wants a wider area on the
  wall so the action can happen there, and troops only on the wall, none on the
  ground. Walls widened from 3 m to 8 m (fort and rock ring grown to fit); the
  wall top became a 2D area; ground troops removed; Spearmen, Swordsmen and
  Crossbowmen are placed on the wall.
