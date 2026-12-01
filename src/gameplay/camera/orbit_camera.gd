class_name OrbitCamera
extends Camera3D
## The player's camera (story 007; design/game-brief.md Controls "WASD pan, Q/E rotate, wheel
## zoom", Look and references "an angled orbit camera over the fort"). It looks at a focus
## point on the ground from [member distance] metres away, [member pitch_deg] above the ground,
## from compass bearing [member yaw_deg] (0 = south of the focus looking north, 90 = east of it
## looking west). The pan keys move the focus relative to the view (forward = away from the
## camera along the ground), kept within focus_limit metres of the fort centre (the origin);
## the rotate keys turn the yaw; the mouse wheel zooms between zoom_min and zoom_max.
## Values and keys from assets/data/camera.json.
##
## Keys are polled by their physical place (any keyboard layout), so they work while other
## nodes read their own keys; the wheel is read in _unhandled_input, so HUD controls that
## ignore the mouse let it through. It keeps working while the tree is paused when its
## parent processes always (main.gd), so the player can look round after the wall fell.
##
## Thread safety: main thread only.
##
## Example:
##   camera.setup(GameData.load_json("res://assets/data/camera.json"))
##   camera.frame(Vector2(40.0, 0.0), 90.0, 45.0, 60.0)   # bench: look at (40, 0) from the east

## Ground point (x, z) the camera looks at.
var focus := Vector2.ZERO
## Compass bearing of the camera from the focus, degrees (0 south, 90 east).
var yaw_deg := 0.0
## Angle of the view above the ground, degrees.
var pitch_deg := 45.0
## Metres from the focus to the camera.
var distance := 100.0
## The pan keys (forward, left, back, right) and the rotate keys (left, right), as physical keycodes.
var pan_keys: Array[Key] = []
var rotate_keys: Array[Key] = []

var _pan_speed := 0.0
var _focus_limit := 0.0
var _rotate_speed := 0.0
var _zoom_step := 0.0
var _zoom_min := 0.0
var _zoom_max := 0.0


func _init() -> void:
	set_process(false)
	set_process_unhandled_input(false)


## Reads [param data] (parsed camera.json), places the camera at its start view and starts
## reading the keys and the wheel. Returns false after push_error when a key is missing or a
## key name is unknown.
func setup(data: Dictionary) -> bool:
	if not GameData.require(data, ["start_focus", "start_yaw_deg", "start_distance", "pitch_deg", "pan_speed",
			"focus_limit", "rotate_speed_deg", "zoom_step", "zoom_min", "zoom_max", "far", "keys"], "camera.json"):
		return false
	var keys: Dictionary = data["keys"]
	var names := ["forward", "left", "back", "right", "rotate_left", "rotate_right"]
	if not GameData.require(keys, names, "camera.json keys"):
		return false
	var codes: Array[Key] = []
	for key_name: String in names:
		var code := OS.find_keycode_from_string(String(keys[key_name]))
		if code == KEY_NONE:
			push_error("OrbitCamera: camera.json keys.%s '%s' is not a key name" % [key_name, keys[key_name]])
			return false
		codes.append(code)
	pan_keys = codes.slice(0, 4)
	rotate_keys = codes.slice(4, 6)
	_pan_speed = float(data["pan_speed"])
	_focus_limit = float(data["focus_limit"])
	_rotate_speed = float(data["rotate_speed_deg"])
	_zoom_step = float(data["zoom_step"])
	_zoom_min = float(data["zoom_min"])
	_zoom_max = float(data["zoom_max"])
	far = float(data["far"])
	var start: Array = data["start_focus"]
	frame(Vector2(float(start[0]), float(start[1])), float(data["start_yaw_deg"]), float(data["pitch_deg"]),
			float(data["start_distance"]))
	set_process(true)
	set_process_unhandled_input(true)
	return true


## Sets the whole view at once: focus (x, z), yaw and pitch in degrees, distance in metres.
## Not clamped (the bench frames views outside the player's limits); the next pan or zoom
## clamps. Example: camera.frame(Vector2.ZERO, 0.0, 55.0, 100.0)
func frame(focus_xz: Vector2, yaw: float, pitch: float, dist: float) -> void:
	focus = focus_xz
	yaw_deg = yaw
	pitch_deg = pitch
	distance = dist
	_place()


func _process(delta: float) -> void:
	var turn := 0.0
	if Input.is_physical_key_pressed(rotate_keys[0]):
		turn += 1.0
	if Input.is_physical_key_pressed(rotate_keys[1]):
		turn -= 1.0
	var pan := Vector2.ZERO  # x right, y forward
	if Input.is_physical_key_pressed(pan_keys[0]):
		pan.y += 1.0
	if Input.is_physical_key_pressed(pan_keys[1]):
		pan.x -= 1.0
	if Input.is_physical_key_pressed(pan_keys[2]):
		pan.y -= 1.0
	if Input.is_physical_key_pressed(pan_keys[3]):
		pan.x += 1.0
	if turn == 0.0 and pan == Vector2.ZERO:
		return
	yaw_deg = wrapf(yaw_deg + turn * _rotate_speed * delta, -180.0, 180.0)
	var yaw := deg_to_rad(yaw_deg)
	var forward := Vector2(-sin(yaw), -cos(yaw))
	var right := Vector2(cos(yaw), -sin(yaw))
	focus = (focus + (right * pan.x + forward * pan.y).normalized() * _pan_speed * delta).limit_length(_focus_limit)
	_place()


func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	var notches := button.factor if button.factor > 0.0 else 1.0
	if button.button_index == MOUSE_BUTTON_WHEEL_UP:
		distance = clampf(distance - _zoom_step * notches, _zoom_min, _zoom_max)
	elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		distance = clampf(distance + _zoom_step * notches, _zoom_min, _zoom_max)
	else:
		return
	get_viewport().set_input_as_handled()
	_place()


## Puts the camera at the focus + its offset for the yaw, pitch and distance, looking at the
## focus (yaw about the vertical, then pitch down; no roll, so straight down works too).
func _place() -> void:
	var yaw := deg_to_rad(yaw_deg)
	var pitch := deg_to_rad(pitch_deg)
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	transform = Transform3D(Basis.from_euler(Vector3(-pitch, yaw, 0.0)), Vector3(focus.x, 0.0, focus.y) + offset)
