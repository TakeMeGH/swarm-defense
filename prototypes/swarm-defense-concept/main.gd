# PROTOTYPE - NOT FOR PRODUCTION
# Question: Does holding a castle wall against a 1,000+ swarm with a mix of turrets and troops feel tense and powerful?
# Date: 2026-12-01
extends Node3D
## Game loop for the swarm-defense prototype: builds the scene in code, runs the
## waves, handles input and the HUD.
##
## Bench mode (for measuring, not playing), user args after "--":
##   --bench                 full defence, lots of gold, waves start at once
##   --wave=N                first wave to run in bench mode (default 5)
##   --shots=6,14,22         seconds (real time) at which to save a screenshot
##   --shot-dir=<abs dir>    where screenshots go
##   --quit-at=26            quit after this many real seconds
##   --yaw=45 --dist=95      camera angle (degrees) and distance for the shots
##   --bare                  no defences (watch the swarm reach and climb the wall)
##   --thin                  a thin defence (climbers get onto the wall and fight)
##   --side=1                the bench wave comes only from this side (0 N, 1 E, 2 S, 3 W)
##   --focus=20,0            camera looks at this ground point (x, z)
##   --follow                camera drifts to the highest pile
##   --wall=60000            start with this much wall hp (to watch a long fight)
## In bench mode the rocks drop on their own on the highest pile when ready.

const C := preload("res://config.gd")
const Map := preload("res://map.gd")
const Swarm := preload("res://swarm.gd")
const Fx := preload("res://fx.gd")
const Defenses := preload("res://defenses.gd")
const Wall := preload("res://wall.gd")

const NO_HIT := Vector3(0, -9999, 0)
const CAM_PITCH := 0.96             # radians, about 55 degrees down
const SIDE_NAMES := ["North", "East", "South", "West"]

var map: Map
var swarm: Swarm
var fx: Fx
var defenses: Defenses
var wall: Wall
var cam: Camera3D
var arrows: Array[Node3D] = []      # one ground arrow per side, N E S W

var gold: int = C.START_GOLD
var wall_hp: float = C.WALL_HP
var wave := 0
var state := "build"                # build | wave | lost
var build_timer: float = C.FIRST_BUILD_TIME
var to_spawn := [0, 0, 0]
var spawn_rate := [0.0, 0.0, 0.0]
var spawn_acc := [0.0, 0.0, 0.0]
var wave_sides: Array[int] = []     # sides of the wave in progress (indexes into SIDE_NAMES)
var next_sides: Array[int] = []     # sides of the next wave, shown during the build pause
var mode := 0                       # 0 none (click a wall foot: rocks), 1-5 build turret, 6-8 place wall troops
var hover_slot := -1
var rock_cd := 0.0
var rocks_dropped := 0
var message := ""
var message_timer := 0.0
var shake := 0.0
var cam_focus := Vector2.ZERO
var cam_yaw := 0.0
var cam_dist := 100.0
var t := 0.0
var peak_enemies := 0

var hud_top: Label
var hud_stats: Label
var hud_mode: Label
var hud_help: Label
var hud_center: Label
var hud_tick := 0.0

var bench := false
var bench_wave := 5
var bench_bare := false   # --bare: no defences, to watch the swarm reach the wall
var bench_thin := false   # --thin: a thin defence, to watch the fight on the wall
var bench_side := -1      # --side=N: the bench wave comes only from this side (0 N, 1 E, 2 S, 3 W)
var bench_follow := false # --follow: the camera drifts to the highest pile or the most raiders
var shots: Array[float] = []
var shot_dir := ""
var quit_at := -1.0
var start_ms := 0
var perf_tick := 1.0
var sim_ms := 0.0
var sim_ms_max := 0.0


func _ready() -> void:
	start_ms = Time.get_ticks_msec()
	_parse_args()
	_build_world()
	map = Map.new()
	add_child(map)
	fx = Fx.new()
	add_child(fx)
	swarm = Swarm.new()
	swarm.fx = fx
	swarm.map = map
	add_child(swarm)
	defenses = Defenses.new()
	defenses.swarm = swarm
	defenses.fx = fx
	defenses.slot_pos = map.slots
	defenses.slot_foot = map.slot_feet
	add_child(defenses)
	wall = Wall.new()
	wall.swarm = swarm
	wall.fx = fx
	wall.map = map
	wall.defenses = defenses
	add_child(wall)
	_build_arrows()
	_build_hud()
	next_sides = _pick_sides(_wave_def(1)[4])
	if bench:
		_setup_bench()
	_place_camera()


func _process(delta: float) -> void:
	var dt := minf(delta, 1.0 / 30.0)
	t += dt
	_move_camera(dt)
	var t0 := Time.get_ticks_usec()
	if state != "lost":
		_update_waves(dt)
		rock_cd = maxf(rock_cd - dt, 0.0)
		wall.refresh()
		var wall_damage := swarm.move(dt, wall.thead, wall.tnext, wall.ts, wall.tlat, wall.occ_turret)
		swarm.build_grid()
		wall.step(dt)
		defenses.step(dt)
		gold += swarm.remove_dead()
		wall.remove_dead()
		for ev: Dictionary in defenses.events:
			var p: Vector3 = ev.pos
			_say("They smashed the %s on the %s wall!" % [ev["name"], SIDE_NAMES[_side_of(p.x, p.z)]], 2.0)
		defenses.events.clear()
		wall_hp -= wall_damage
		if wall_hp <= 0.0:
			wall_hp = 0.0
			state = "lost"
	fx.step(dt)
	swarm.render(t)
	wall.render(t)
	defenses.render()
	fx.render()
	sim_ms = (Time.get_ticks_usec() - t0) / 1000.0
	sim_ms_max = maxf(sim_ms_max, sim_ms)
	peak_enemies = maxi(peak_enemies, swarm.count)

	shake = minf(shake + defenses.shake_request * 0.6, 0.6)
	defenses.shake_request = 0.0
	shake = maxf(shake - dt * 2.0, 0.0)
	cam.h_offset = randf_range(-shake, shake)
	cam.v_offset = randf_range(-shake, shake)

	_update_arrows()
	defenses.set_highlight(hover_slot, mode >= 1 and mode <= 5)
	if message_timer > 0.0:
		message_timer -= dt
	_update_hud(dt)
	_bench_tick(dt)


# --- Waves -------------------------------------------------------------------

func _update_waves(dt: float) -> void:
	if state == "build":
		build_timer -= dt
		if build_timer <= 0.0:
			_start_wave()
	elif state == "wave":
		for k: int in 3:
			if to_spawn[k] > 0:
				spawn_acc[k] += spawn_rate[k] * dt
				while spawn_acc[k] >= 1.0 and to_spawn[k] > 0:
					spawn_acc[k] -= 1.0
					to_spawn[k] -= 1
					swarm.spawn(k)
		if to_spawn[0] == 0 and to_spawn[1] == 0 and to_spawn[2] == 0 and swarm.count == 0:
			var bonus: int = C.WAVE_CLEAR_BONUS + C.WAVE_CLEAR_BONUS_PER_WAVE * wave
			gold += bonus
			defenses.repair_all()
			wall.heal_all()
			state = "build"
			build_timer = C.BUILD_TIME
			wave_sides = []
			next_sides = _pick_sides(_wave_def(wave + 1)[4])
			if wave == C.WAVES.size():
				_say("Wave %d held! The full assault is beaten. Endless waves follow. +%d gold" % [wave, bonus], 5.0)
			else:
				_say("Wave %d held! +%d gold" % [wave, bonus], 3.0)


func _start_wave() -> void:
	wave += 1
	var w := _wave_def(wave)
	var dur: float = w[3]
	to_spawn = [w[0], w[1], w[2]]
	# Giants walk in during the first half of the wave so they arrive with the crowd.
	spawn_rate = [float(w[0]) / dur, float(w[1]) / dur, float(w[2]) / (dur * 0.5)]
	spawn_acc = [0.0, 0.0, 0.99]
	wave_sides = next_sides
	next_sides = []
	var angles := PackedFloat32Array()
	for s: int in wave_sides:
		angles.append(C.SIDES[SIDE_NAMES[s]])
	swarm.set_sides(angles)
	state = "wave"
	var giants_txt := "" if int(w[2]) == 0 else ", %d giant%s" % [w[2], "" if int(w[2]) == 1 else "s"]
	_say("Wave %d: %d enemies%s from %s!" % [wave, w[0] + w[1] + w[2], giants_txt, _sides_text(wave_sides)], 3.0)


func _wave_def(n: int) -> Array:
	if n <= C.WAVES.size():
		return C.WAVES[n - 1]
	var last: Array = C.WAVES[C.WAVES.size() - 1]
	var extra := n - C.WAVES.size()
	var f := pow(C.ENDLESS_SCALE, extra)
	return [int(last[0] * f), int(last[1] * f), int(last[2] * f), last[3] + 4.0 * extra, mini(4, int(last[4]) + extra / 2)]


func _pick_sides(cnt: int) -> Array[int]:
	var all: Array[int] = [0, 1, 2, 3]
	all.shuffle()
	var out: Array[int] = []
	for i: int in mini(cnt, 4):
		out.append(all[i])
	return out


func _sides_text(sides: Array[int]) -> String:
	var names := PackedStringArray()
	for s: int in sides:
		names.append(SIDE_NAMES[s])
	return " + ".join(names)


## Which side of the fort (index into SIDE_NAMES) a point is on.
func _side_of(x: float, z: float) -> int:
	if absf(z) >= absf(x):
		return 0 if z < 0.0 else 2
	return 1 if x > 0.0 else 3


# --- Input -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		match k.keycode:
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8:
				mode = k.keycode - KEY_0
			KEY_ESCAPE:
				mode = 0
			KEY_SPACE:
				if state == "build":
					build_timer = 0.0
			KEY_R:
				get_tree().reload_current_scene()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				_click(mb.position)
			MOUSE_BUTTON_RIGHT:
				mode = 0
			MOUSE_BUTTON_WHEEL_UP:
				cam_dist = clampf(cam_dist - 6.0, 25.0, 180.0)
				_place_camera()
			MOUSE_BUTTON_WHEEL_DOWN:
				cam_dist = clampf(cam_dist + 6.0, 25.0, 180.0)
				_place_camera()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		hover_slot = _slot_at(mm.position) if mode >= 1 and mode <= 5 else -1


func _click(p: Vector2) -> void:
	if state == "lost":
		return
	if mode >= 1 and mode <= 5:
		var s := _slot_at(p)
		if s >= 0:
			_try_build(s, mode)
	elif mode >= 6:
		_try_wall_troops(p, mode)
	elif not _try_rocks(p) and _slot_at(p) >= 0:
		_say("Pick something first: 1-5 turrets, 6-8 troops", 2.0)


## Troops go on the wall: click the top of a wall.
func _try_wall_troops(p: Vector2, kind: int) -> void:
	var hit := _ray_to_plane(p, C.WALL_HEIGHT)
	if hit == NO_HIT:
		return
	var d: Dictionary = C.WALL_TROOPS[kind]
	var q := map.closest_wall(Vector2(hit.x, hit.z))
	if Vector2(q.x - hit.x, q.y - hit.z).length() > C.WALL_THICKNESS * 0.5 + 0.5:
		_say("Click the top of a wall to place %s there" % d.name, 1.5)
		return
	var cost: int = d.cost
	if gold < cost:
		_say("Not enough gold: %s cost %d" % [d.name, cost], 1.5)
		return
	var formation: Array = d.formation
	if wall.n + formation.size() > C.MAX_WALL_TROOPS:
		_say("The walls are full", 1.5)
		return
	gold -= cost
	wall.deploy(kind, q.z)


## The player's rocks: with nothing selected, click the ground at the foot of a wall.
## Returns false if the click was not near a wall.
func _try_rocks(p: Vector2) -> bool:
	var hit := _ray_to_plane(p, 0.0)
	if hit == NO_HIT:
		return false
	var flat := Vector2(hit.x, hit.z)
	if map.is_inside_fort(flat):
		return false
	var q := map.closest_wall(flat)
	var dist := flat.distance_to(Vector2(q.x, q.y))
	if dist < C.WALL_THICKNESS * 0.5 or dist > C.WALL_THICKNESS * 0.5 + C.ROCKS_REACH:
		return false
	if rock_cd > 0.0:
		_say("Rocks ready in %d s" % ceili(rock_cd), 1.0)
		return true
	_drop_rocks(hit)
	return true


func _drop_rocks(target: Vector3) -> void:
	var q := map.closest_wall(Vector2(target.x, target.z))
	var edge := map.walk_point(q.z, -C.WALK_HALF)
	var from := Vector3(edge.x, C.WALL_HEIGHT + 1.5, edge.y)
	defenses.drop_rocks(from, Vector3(target.x, 0.0, target.z))
	rock_cd = C.ROCKS_COOLDOWN
	rocks_dropped += 1


func _try_build(s: int, ty: int) -> void:
	var d: Dictionary = C.TURRETS[ty]
	var cost: int = d.cost
	if defenses.slot_type[s] != 0:
		_say("That slot already has a turret", 1.5)
		return
	if gold < cost:
		_say("Not enough gold: %s costs %d" % [d.name, cost], 1.5)
		return
	gold -= cost
	defenses.build(s, ty)


func _slot_at(p: Vector2) -> int:
	var hit := _ray_to_plane(p, C.WALL_HEIGHT)
	if hit == NO_HIT:
		return -1
	var best := -1
	var best_d := 1.9
	for i: int in defenses.slot_pos.size():
		var sp: Vector3 = defenses.slot_pos[i]
		var d := Vector2(sp.x - hit.x, sp.z - hit.z).length()
		if d < best_d:
			best_d = d
			best = i
	return best


func _ray_to_plane(screen: Vector2, plane_y: float) -> Vector3:
	var o := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	if absf(dir.y) < 0.0001:
		return NO_HIT
	var dist := (plane_y - o.y) / dir.y
	if dist < 0.0:
		return NO_HIT
	return o + dir * dist


# --- Camera ------------------------------------------------------------------

func _place_camera() -> void:
	var off := Vector3(sin(cam_yaw) * cos(CAM_PITCH), sin(CAM_PITCH), cos(cam_yaw) * cos(CAM_PITCH)) * cam_dist
	var f := Vector3(cam_focus.x, 0.0, cam_focus.y)
	cam.position = f + off
	cam.look_at(f, Vector3.UP)


func _move_camera(dt: float) -> void:
	var moved := false
	var turn := 0.0
	if Input.is_key_pressed(KEY_Q):
		turn += 1.0
	if Input.is_key_pressed(KEY_E):
		turn -= 1.0
	if turn != 0.0:
		cam_yaw += turn * 1.6 * dt
		moved = true
	var pan := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		pan.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		pan.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		pan.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		pan.x += 1.0
	if pan != Vector2.ZERO:
		# Screen-relative: forward is away from the camera on the ground.
		var fwd := Vector2(-sin(cam_yaw), -cos(cam_yaw))
		var right := Vector2(cos(cam_yaw), -sin(cam_yaw))
		cam_focus += (right * pan.x - fwd * pan.y) * 40.0 * dt
		cam_focus = cam_focus.limit_length(80.0)
		moved = true
	if moved:
		_place_camera()


# --- World -------------------------------------------------------------------

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.64, 0.75, 0.86)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.82, 0.9)
	env.ambient_light_energy = 0.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.64, 0.75, 0.86)
	env.fog_density = 0.0012
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 260.0
	add_child(sun)

	cam = Camera3D.new()
	cam.fov = 55.0
	cam.far = 600.0
	add_child(cam)

	_ground(Vector3(0, -0.5, 0), Vector3(400, 1, 400), Color(0.42, 0.55, 0.3))
	_ground(Vector3(0, 0.005, 0), Vector3(250, 0.01, 250), Color(0.74, 0.66, 0.48))


func _ground(pos: Vector3, size: Vector3, col: Color) -> void:
	var m := BoxMesh.new()
	m.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 1.0
	m.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	add_child(mi)


func _build_arrows() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.95, 0.18, 0.12)
	for s: int in 4:
		var a := deg_to_rad(C.SIDES[SIDE_NAMES[s]])
		var dir := Vector3(cos(a), 0.0, sin(a))
		var root := Node3D.new()
		add_child(root)
		root.position = dir * (C.ROCK_RING_OUTER + 25.0) + Vector3(0, 0.3, 0)
		root.look_at(Vector3(0, 0.3, 0), Vector3.UP)
		var shaft := BoxMesh.new()
		shaft.size = Vector3(2.2, 0.3, 9.0)
		shaft.material = mat
		var smi := MeshInstance3D.new()
		smi.mesh = shaft
		smi.position = Vector3(0, 0, 1.5)
		root.add_child(smi)
		var head := CylinderMesh.new()
		head.top_radius = 0.0
		head.bottom_radius = 3.0
		head.height = 4.5
		head.radial_segments = 3
		head.material = mat
		var hmi := MeshInstance3D.new()
		hmi.mesh = head
		hmi.rotation_degrees = Vector3(-90, 0, 0)
		hmi.position = Vector3(0, 0, -4.5)
		root.add_child(hmi)
		root.visible = false
		arrows.append(root)


func _update_arrows() -> void:
	var sides: Array[int] = next_sides if state == "build" else wave_sides
	var pulse := 1.0 + 0.12 * sin(t * 6.0)
	for s: int in 4:
		var on := state != "lost" and sides.has(s)
		arrows[s].visible = on
		if on:
			arrows[s].scale = Vector3.ONE * pulse


# --- HUD ---------------------------------------------------------------------

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud_top = _label(layer, 20)
	hud_top.position = Vector2(14, 10)
	hud_stats = _label(layer, 17)
	hud_stats.position = Vector2(14, 40)
	hud_mode = _label(layer, 18)
	hud_mode.position = Vector2(14, 66)
	hud_help = _label(layer, 15)
	hud_help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hud_help.offset_left = 14.0
	hud_help.offset_top = -50.0
	hud_help.offset_bottom = -8.0
	hud_center = _label(layer, 30)
	hud_center.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	hud_center.offset_top = 110.0
	hud_center.offset_bottom = 190.0
	hud_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var parts := PackedStringArray()
	for key: int in C.TURRETS:
		var d: Dictionary = C.TURRETS[key]
		parts.append("%d %s %dg" % [key, d.name, d.cost])
	for key: int in C.WALL_TROOPS:
		var d: Dictionary = C.WALL_TROOPS[key]
		parts.append("%d %s %dg" % [key, d.name, d.cost])
	hud_help.text = "   ".join(parts) + "\nNothing selected: click the foot of a wall to drop rocks   Right-click cancel   Space next wave   WASD pan   Q/E rotate   Wheel zoom   R restart"


func _label(parent: Node, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


func _say(text: String, secs: float) -> void:
	message = text
	message_timer = secs


func _update_hud(dt: float) -> void:
	hud_tick -= dt
	if hud_tick > 0.0:
		return
	hud_tick = 0.1
	var wave_txt := "Wave %d/%d" % [wave, C.WAVES.size()]
	if wave > C.WAVES.size():
		wave_txt = "Wave %d (endless)" % wave
	hud_top.text = "%s    Gold %d    Wall %d / %d    Enemies %d    Kills %d    FPS %d" % [
		wave_txt, gold, int(wall_hp), int(C.WALL_HP), swarm.count, swarm.kills, int(Engine.get_frames_per_second())]
	var rocks_txt := "ready" if rock_cd <= 0.0 else "%d s" % ceili(rock_cd)
	hud_stats.text = "Enemies on the walls %d    Climbed up %d    Got inside %d    Turrets %d/%d (smashed %d)    Soldiers %d (lost %d)    Rocks %s" % [
		swarm.raiders, swarm.climbed, swarm.spilled, defenses.built_count(), defenses.slot_pos.size(),
		defenses.destroyed, wall.n, wall.lost, rocks_txt]

	if mode >= 1 and mode <= 5:
		var d: Dictionary = C.TURRETS[mode]
		var reach := "range %dm" % int(d.range) if d.has("range") else "hits the wall foot below it"
		hud_mode.text = "Building %s (%dg, %s): click an empty wall spot" % [d.name, d.cost, reach]
	elif mode >= 6:
		var d: Dictionary = C.WALL_TROOPS[mode]
		var formation: Array = d.formation
		hud_mode.text = "Placing %s (%dg, %d of them): click the top of a wall" % [d.name, d.cost, formation.size()]
	else:
		hud_mode.text = "1-5 build a turret, 6-8 place troops on the wall. Or click the foot of a wall to drop rocks"

	if state == "lost":
		hud_center.text = "THE WALL HAS FALLEN on wave %d after %d kills.\nPress R to try a different mix." % [wave, swarm.kills]
	elif message_timer > 0.0:
		hud_center.text = message
	elif state == "build":
		hud_center.text = "Wave %d from %s in %d s   (Space to start now)" % [wave + 1, _sides_text(next_sides), ceili(build_timer)]
	else:
		var hit := swarm.attacking_by_side
		var climb := swarm.climbing_by_side
		var raid := swarm.raiders_by_side
		var worst := 0
		var worst_climb := 0
		var worst_raid := 0
		for s: int in 4:
			if hit[s] > hit[worst]:
				worst = s
			if climb[s] > climb[worst_climb]:
				worst_climb = s
			if raid[s] > raid[worst_raid]:
				worst_raid = s
		if raid[worst_raid] >= 3:
			hud_center.text = "They're on the %s wall!" % SIDE_NAMES[worst_raid]
		elif climb[worst_climb] >= 3:
			hud_center.text = "They're climbing the %s wall!" % SIDE_NAMES[worst_climb]
		elif wall_hp < C.WALL_HP * 0.3:
			hud_center.text = "The wall is cracking!"
		elif hit[worst] >= 25:
			hud_center.text = "The %s wall is under attack!" % SIDE_NAMES[worst]
		else:
			hud_center.text = ""


# --- Bench mode --------------------------------------------------------------

func _parse_args() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a == "--bench":
			bench = true
		elif a.begins_with("--wave="):
			bench_wave = int(a.get_slice("=", 1))
		elif a.begins_with("--shots="):
			for s: String in a.get_slice("=", 1).split(","):
				shots.append(float(s))
		elif a.begins_with("--shot-dir="):
			shot_dir = a.get_slice("=", 1)
		elif a.begins_with("--quit-at="):
			quit_at = float(a.get_slice("=", 1))
		elif a == "--bare":
			bench_bare = true
		elif a == "--thin":
			bench_thin = true
		elif a.begins_with("--side="):
			bench_side = int(a.get_slice("=", 1))
		elif a == "--follow":
			bench_follow = true
		elif a.begins_with("--wall="):
			wall_hp = float(a.get_slice("=", 1))
		elif a.begins_with("--focus="):
			var xz := a.get_slice("=", 1).split(",")
			cam_focus = Vector2(float(xz[0]), float(xz[1]))
		elif a.begins_with("--yaw="):
			cam_yaw = deg_to_rad(float(a.get_slice("=", 1)))
		elif a.begins_with("--dist="):
			cam_dist = float(a.get_slice("=", 1))


func _setup_bench() -> void:
	gold = 100000
	wave = bench_wave - 1
	next_sides = _pick_sides(_wave_def(bench_wave)[4])
	build_timer = 0.5
	if bench_bare:
		return
	if bench_thin:
		# A thin line: blades and oil either side of each point, archers on every third
		# spot. Soldiers posted a little way from each point, so climbers get up there
		# and the soldiers have to come to them.
		for k: int in 4:
			var tip_s := map.e_cum[k * 3 + 1]
			wall.deploy(6, tip_s + 7.0)
			wall.deploy(8, tip_s - 9.0)
			wall.deploy(7, tip_s - 14.0)
		for k: int in 4:
			defenses.build(map.tip_near[k * 2], 5)
			defenses.build(map.tip_near[k * 2 + 1], 4)
		for i: int in defenses.slot_pos.size():
			if i % 3 == 0:
				defenses.build(i, 1)
	else:
		# Spearmen on each bastion point (the flow field funnels the swarm there and
		# the piles build) and on each straight wall, Crossbowmen on both faces,
		# Swordsmen mid-wall ready to run to a breach.
		for k: int in 4:
			var tip_s := map.e_cum[k * 3 + 1]
			var mid_s := (map.e_cum[k * 3 + 2] + map.e_cum[k * 3 + 3]) * 0.5
			wall.deploy(6, tip_s)
			wall.deploy(6, mid_s + 5.0)
			wall.deploy(8, tip_s - 9.0)
			wall.deploy(8, tip_s + 9.0)
			wall.deploy(7, mid_s)
		var plan := [2, 1, 4, 3, 1, 5]
		for i: int in defenses.slot_pos.size():
			defenses.build(i, plan[i % plan.size()])
	wave = bench_wave - 1
	next_sides = _pick_sides(_wave_def(bench_wave)[4])
	if bench_side >= 0:
		next_sides.clear()
		next_sides.append(bench_side)
	build_timer = 0.5


func _bench_tick(dt: float) -> void:
	if not bench and shots.is_empty() and quit_at < 0.0:
		return
	var real := (Time.get_ticks_msec() - start_ms) / 1000.0
	if bench_follow and state == "wave":
		var top := swarm.highest()
		if top >= 0 and swarm.ey[top] >= 1.0:
			var tp := swarm.pos_of(top)
			cam_focus = cam_focus.lerp(Vector2(tp.x, tp.z), minf(dt * 0.8, 1.0))
			_place_camera()
	if bench and not bench_bare and state == "wave" and rock_cd <= 0.0:
		var top := swarm.highest()
		if top >= 0 and swarm.ey[top] >= 1.5:
			_drop_rocks(swarm.pos_of(top))
	perf_tick -= dt
	if perf_tick <= 0.0:
		perf_tick = 1.0
		print("PERF t=%.1f fps=%d enemies=%d soldiers=%d proj=%d debris=%d sim_ms=%.2f sim_ms_max=%.2f wall=%d kills=%d wave=%d state=%s on_walls=%d climbed=%d inside=%d turrets=%d smashed=%d pours=%d blade_cuts=%d rocks=%d stabs=%d blows=%d bolts=%d soldiers_lost=%d" % [
			real, int(Engine.get_frames_per_second()), swarm.count, wall.n, defenses.pn, fx.n,
			sim_ms, sim_ms_max, int(wall_hp), swarm.kills, wave, state, swarm.raiders, swarm.climbed,
			swarm.spilled, defenses.built_count(), defenses.destroyed, defenses.pours, defenses.blade_cuts,
			rocks_dropped, wall.stabs, wall.blows, wall.bolts, wall.lost])
		sim_ms_max = 0.0
	if not shots.is_empty() and real >= shots[0]:
		var s: float = shots.pop_front()
		_save_shot("%s/shot_%02ds.png" % [shot_dir, int(s)])
	if quit_at > 0.0 and real >= quit_at:
		print("BENCH DONE peak_enemies=%d kills=%d wall=%d" % [peak_enemies, swarm.kills, int(wall_hp)])
		get_tree().quit()


func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path)
