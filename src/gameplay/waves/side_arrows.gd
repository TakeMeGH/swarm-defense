class_name SideArrows
extends Node3D
## Red ground arrows that telegraph where the next wave comes from (design/game-brief.md:
## First minute, Core loop; story 004). One arrow per compass side, lying flat on the sand
## outside the rock ring and pointing in at the fort: a flat box shaft and a flat
## triangular head, unshaded red, gently pulsing while shown. The WaveDirector shows the
## next wave's sides during the build pause and hides them while the wave runs. All sizes
## come from waves.json "arrows".
##
## Thread safety: main thread only.
##
## Example:
##   arrows.setup(PackedFloat32Array([-90.0, 0.0, 90.0, 180.0]), waves["arrows"])
##   arrows.show_sides(PackedInt32Array([1, 3]))   # East and West
##   arrows.hide_all()

const _LOOK_KEYS := ["distance", "height", "thickness", "shaft_width", "shaft_length", "head_width",
		"head_length", "color", "pulse", "pulse_rate"]

var _arrows: Array[Node3D] = []
var _pulse := 0.0
var _pulse_rate := 0.0
var _time := 0.0


## Builds one hidden arrow per angle of [param angles_deg] (degrees, 0 east, 90 south, -90
## north), shaped by [param look] (waves.json "arrows"). Returns false after push_error
## when a key is missing. Call once.
func setup(angles_deg: PackedFloat32Array, look: Dictionary) -> bool:
	if not GameData.require(look, _LOOK_KEYS, "waves.json arrows"):
		return false
	_pulse = float(look["pulse"])
	_pulse_rate = float(look["pulse_rate"])
	var thickness := float(look["thickness"])
	var shaft_length := float(look["shaft_length"])
	var head_length := float(look["head_length"])
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = GameData.color_from(look["color"])
	var shaft := BoxMesh.new()
	shaft.size = Vector3(float(look["shaft_width"]), thickness, shaft_length)
	shaft.material = material
	# A prism's apex is its +y; laid flat (-90 degrees about x) it points along -z.
	var head := PrismMesh.new()
	head.size = Vector3(float(look["head_width"]), head_length, thickness)
	head.material = material
	# The arrow runs along its local z from -half (the tip, nearest the fort) to +half.
	var half := (shaft_length + head_length) * 0.5
	for angle: float in angles_deg:
		var outward := Vector3(cos(deg_to_rad(angle)), 0.0, sin(deg_to_rad(angle)))
		var arrow := Node3D.new()
		arrow.transform = Transform3D(Basis.looking_at(-outward),
				outward * float(look["distance"]) + Vector3.UP * float(look["height"]))
		var shaft_part := MeshInstance3D.new()
		shaft_part.mesh = shaft
		shaft_part.position = Vector3(0.0, 0.0, head_length * 0.5)
		arrow.add_child(shaft_part)
		var head_part := MeshInstance3D.new()
		head_part.mesh = head
		head_part.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		head_part.position = Vector3(0.0, 0.0, head_length * 0.5 - half)
		arrow.add_child(head_part)
		arrow.visible = false
		add_child(arrow)
		_arrows.append(arrow)
	return true


## Shows the arrows of [param sides] (indices into the setup angles) and hides the others.
func show_sides(sides: PackedInt32Array) -> void:
	for i: int in _arrows.size():
		_arrows[i].visible = sides.has(i)
	_time = 0.0


## Hides every arrow.
func hide_all() -> void:
	show_sides(PackedInt32Array())


func _process(delta: float) -> void:
	_time += delta
	var grow := 1.0 + _pulse * sin(_time * _pulse_rate)
	for arrow: Node3D in _arrows:
		if arrow.visible:
			arrow.scale = Vector3.ONE * grow
