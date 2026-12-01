# PROTOTYPE - NOT FOR PRODUCTION
# Question: Does holding a castle wall against a 1,000+ swarm with a mix of turrets and troops feel tense and powerful?
# Date: 2026-12-01
extends RefCounted
## Every tuning value for the swarm-defense prototype, in one place.
## Distances are metres. The fort sits at the origin; x is east, +z is south.

# --- Map: star fort ---------------------------------------------------------
const FORT_HALF := 20.0             # half-size of the square between the bastions (wall centre line)
const BASTION_SHOULDER := 9.0       # how far along each wall the bastion starts
const BASTION_TIP := 10.0           # how far the bastion point sticks out past the corner
const WALL_HEIGHT := 5.0
const WALL_THICKNESS := 8.0         # the wall top is a walkway this wide
const TIP_TOWER_RADIUS := 4.8       # the round platform on each bastion point
const SLOT_SPACING := 4.0           # build spots along the wall tops, this far apart
const SLOT_MARGIN := 2.0            # keep spots this far from a wall corner
const SLOT_TIP_MARGIN := 6.0        # and this far from a bastion point (it has its own spot)

# --- Map: rocky valley ------------------------------------------------------
const ROCK_RING_INNER := 62.0
const ROCK_RING_OUTER := 70.0
const ROCK_RING_WOBBLE := 3.0       # the ring's edges wander in and out by this much
const PASS_OFFSETS_DEG := [-22.0, 22.0]   # two passes either side of each compass side
const PASS_HALF_WIDTH := 6.0
# Boulders: [distance from centre, angle in degrees (0 east, 90 south), radius]
const BOULDERS := [
	[52.0, -90.0, 4.0], [52.0, 0.0, 4.0], [52.0, 90.0, 4.0], [52.0, 180.0, 4.0],
	[88.0, -135.0, 5.0], [88.0, -45.0, 5.0], [88.0, 45.0, 5.0], [88.0, 135.0, 5.0],
	[82.0, -65.0, 3.5], [82.0, 25.0, 3.5], [82.0, 115.0, 3.5], [82.0, -155.0, 3.5],
]
const SIDES := {"North": -90.0, "East": 0.0, "South": 90.0, "West": 180.0}

# --- Grids ------------------------------------------------------------------
const FIELD_MIN := -125.0           # square field, both axes
const FIELD_MAX := 125.0
const FLOW_CELL := 2.0              # flow field cell (pathing)
const CELL := 2.5                   # spatial grid cell (neighbour queries, crowding)
const CELL_CAP := 6                 # enemies in the cell ahead before the crowd backs up
const SPREAD_START := 3             # enemies in own cell before the crowd pushes sideways
const SPREAD_SPEED := 1.4           # sideways speed per extra enemy on the crowded side (m/s)
const GRAVITY := 25.0

# --- Spawning ---------------------------------------------------------------
const SPAWN_R_MIN := 104.0
const SPAWN_R_MAX := 114.0
const SIDE_SPREAD_DEG := 24.0       # a side's packs come from within this angle of it
const LANES_PER_SIDE := 2
const LANE_SPREAD_DEG := 5.0        # half-width of a pack, in degrees
const LANE_STRAY := 0.15            # share of enemies that ignore the lanes
const SPEED_JITTER := 0.08          # +/- share of speed, so a pack stays together

# --- Economy and pacing -----------------------------------------------------
const START_GOLD := 1200
const WALL_HP := 6000.0
const FIRST_BUILD_TIME := 30.0      # seconds before wave 1 (Space skips)
const BUILD_TIME := 15.0            # seconds between waves (Space skips)
const WAVE_CLEAR_BONUS := 100
const WAVE_CLEAR_BONUS_PER_WAVE := 50

# --- Capacity ---------------------------------------------------------------
const MAX_ENEMIES := 8000
const MAX_PER_KIND := [8000, 1500, 120]   # MultiMesh capacity per enemy kind
const MAX_DEBRIS := 8000
const MAX_PROJECTILES := 2000
const MAX_WALL_TROOPS := 400

# --- Pile-up at the wall ----------------------------------------------------
const PILE_SPOTS := 3               # enemies side by side per wall cell before they stack
const PILE_LAYER_HEIGHT := 0.9      # each layer of the pile is this much higher
const CLIMB_LAYERS := 5             # an enemy that would be this layer climbs over the wall
const CLIMB_SPEED := 2.5            # metres per second up the pile
const FALL_SPEED := 9.0             # metres per second back down when the pile breaks

# --- Enemies: index 0 swarmer, 1 brute, 2 giant -----------------------------
# spill = wall damage when one climbs over the top (it is gone, no gold).
const ENEMIES := [
	{"name": "Swarmer", "hp": 20.0, "speed": 5.5, "wall_dps": 2.0, "troop_dps": 8.0, "gold": 2, "spill": 30.0, "knockable": true,
		"size": Vector3(0.85, 1.2, 0.85), "color": Color(0.78, 0.09, 0.07)},
	{"name": "Brute", "hp": 320.0, "speed": 2.6, "wall_dps": 14.0, "troop_dps": 30.0, "gold": 15, "spill": 100.0, "knockable": true,
		"size": Vector3(1.7, 2.5, 1.7), "color": Color(0.3, 0.04, 0.1)},
	{"name": "Giant", "hp": 4000.0, "speed": 2.2, "wall_dps": 70.0, "troop_dps": 150.0, "gold": 150, "spill": 0.0, "knockable": false,
		"size": Vector3(3.4, 6.0, 3.4), "color": Color(0.16, 0.13, 0.12)},
]

# --- Waves: [swarmers, brutes, giants, spawn duration in seconds, sides] -----
# After the last row the final wave scales by ENDLESS_SCALE per extra wave.
const WAVES := [
	[300, 0, 0, 8.0, 1],
	[700, 16, 0, 10.0, 1],
	[1300, 50, 1, 12.0, 2],
	[2000, 100, 3, 14.0, 2],
	[3000, 180, 6, 16.0, 3],
]
const ENDLESS_SCALE := 1.35

# --- Turrets: built on wall slots. Key = the build hotkey. ------------------
# hp: climbers that get onto the wall smash turrets; a smashed turret leaves an
# empty spot to rebuild. Damaged turrets are repaired when a wave is held.
# Oil and Blades only reach the foot of the wall right below them ("radius").
const TURRETS := {
	1: {"name": "Archer", "cost": 40, "hp": 150.0, "range": 32.0, "cooldown": 0.22, "damage": 14.0,
		"speed": 75.0, "color": Color(0.3, 0.68, 0.3)},
	2: {"name": "Cannon", "cost": 90, "hp": 250.0, "range": 38.0, "cooldown": 2.2, "damage": 70.0,
		"splash": 4.0, "knock": 2.0, "flight": 1.0, "color": Color(0.28, 0.28, 0.32)},
	3: {"name": "Ballista", "cost": 110, "hp": 220.0, "range": 44.0, "cooldown": 1.5, "damage": 55.0,
		"speed": 60.0, "pierce": 14, "color": Color(0.55, 0.38, 0.2)},
	# Pours when this many enemies crowd the wall foot below it; burns the ground after.
	4: {"name": "Oil Cauldron", "cost": 80, "hp": 200.0, "radius": 4.5, "trigger": 8,
		"damage": 70.0, "knock": 1.5, "cooldown": 8.0, "burn_time": 4.0, "burn_dps": 12.0,
		"color": Color(0.2, 0.18, 0.16)},
	# Cuts every enemy at least min_y up the pile below it, every cooldown seconds.
	5: {"name": "Wall Blades", "cost": 100, "hp": 260.0, "radius": 3.5, "min_y": 0.5,
		"damage": 24.0, "cooldown": 0.5, "color": Color(0.82, 0.85, 0.9)},
}

# --- The wall walk ----------------------------------------------------------
# A place on the wall top is (s, lat): s = metres along the wall's centre line
# (the fort outline, one loop), lat = metres across it, 0 on the centre line,
# negative toward the outer edge, positive toward the courtyard. Lookups use
# bins of WALL_BIN metres along s.
const WALL_BIN := 1.0
const WALK_HALF := 3.5              # |lat| up to this is walkable (the parapet is beyond)
const SLOT_LAT := -1.0              # turrets stand just outside the centre line
const SLOT_TIP_LAT := -1.5          # the spot on each bastion point
const CORNER_BLEND := 2.5           # metres either side of a corner where "across" turns smoothly

# --- Troops on the wall. Key = hotkey. Click the top of a wall to place them. --
# formation: Vector2(ds, lat) per soldier, round the clicked point along the wall.
# reach: melee distance. seek: how far they look for climbers; leash: how far from
# their post they will go. Spearmen in the outer rank (lat <= stab_lat) stab down
# at the top of the pile. Crossbowmen shoot climbers on the wall within range,
# else the top of the pile within pile_range below them.
const WALL_TROOPS := {
	6: {"name": "Spearmen", "cost": 70, "hp": 150.0, "damage": 16.0, "cooldown": 0.6,
		"speed": 3.5, "reach": 1.4, "seek": 5.0, "leash": 6.0,
		"stab_lat": -2.0, "stab_radius": 2.6, "stab_min_y": 1.2,
		"weapon": 2.6, "size": Vector3(0.7, 1.3, 0.7), "color": Color(0.96, 0.74, 0.16),
		"formation": [Vector2(-2.1, -2.9), Vector2(-0.7, -2.9), Vector2(0.7, -2.9), Vector2(2.1, -2.9),
			Vector2(-2.1, 0.8), Vector2(-0.7, 0.8), Vector2(0.7, 0.8), Vector2(2.1, 0.8)]},
	7: {"name": "Swordsmen", "cost": 90, "hp": 220.0, "damage": 30.0, "cooldown": 0.5,
		"speed": 7.0, "reach": 1.2, "seek": 16.0, "leash": 20.0,
		"weapon": 1.1, "size": Vector3(0.8, 1.45, 0.8), "color": Color(0.22, 0.42, 0.95),
		"formation": [Vector2(-1.5, 1.6), Vector2(0.0, 1.6), Vector2(1.5, 1.6),
			Vector2(-1.5, 2.9), Vector2(0.0, 2.9), Vector2(1.5, 2.9)]},
	8: {"name": "Crossbowmen", "cost": 80, "hp": 90.0, "damage": 12.0, "cooldown": 1.2,
		"speed": 0.0, "reach": 0.0, "seek": 0.0, "leash": 0.0, "range": 14.0,
		"pile_range": 9.0, "pile_min_y": 0.5,
		"weapon": 0.8, "size": Vector3(0.7, 1.25, 0.7), "color": Color(0.14, 0.74, 0.68),
		"formation": [Vector2(-2.5, -2.9), Vector2(-1.5, -2.9), Vector2(-0.5, -2.9),
			Vector2(0.5, -2.9), Vector2(1.5, -2.9), Vector2(2.5, -2.9)]},
}

# --- Climbers on the wall ---------------------------------------------------
const RAIDER_LAND_LAT := -3.2       # where a climber steps onto the wall
const RAIDER_REACH := 1.2           # it fights a soldier this close
const RAIDER_TURRET_REACH := 1.8    # and a turret this close
const RAIDER_SEEK := 14.0           # it looks this far along the wall for a soldier or turret
const RAIDER_SPEED := 0.7           # share of its ground speed on the wall walk
const RAIDER_LINGER := 1.5          # seconds with nothing to attack before it jumps into the fort

# --- Drop rocks: the player's own power ------------------------------------
# With nothing selected, click the ground at the foot of a wall.
const ROCKS_COOLDOWN := 10.0
const ROCKS_COUNT := 7
const ROCKS_SPREAD := 3.5           # rocks land within this far of the click
const ROCKS_RADIUS := 2.2           # each rock hits everything this close, at any height
const ROCKS_DAMAGE := 90.0
const ROCKS_KNOCK := 1.5
const ROCKS_REACH := 12.0           # the click must be within this far outside a wall
