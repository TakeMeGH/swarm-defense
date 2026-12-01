# PROTOTYPE - NOT FOR PRODUCTION
# Question: Does holding a castle wall against a 1,000+ swarm with a mix of turrets and troops feel tense and powerful?
# Date: 2026-12-01
extends Node3D
## Death pops and blast debris: small cubes in packed arrays, one MultiMesh.

const C := preload("res://config.gd")
const STRIDE := 16

var n := 0
var dx := PackedFloat32Array()
var dy := PackedFloat32Array()
var dz := PackedFloat32Array()
var dvx := PackedFloat32Array()
var dvy := PackedFloat32Array()
var dvz := PackedFloat32Array()
var dlife := PackedFloat32Array()
var dr := PackedFloat32Array()
var dg := PackedFloat32Array()
var db := PackedFloat32Array()
var mm: MultiMesh
var buf := PackedFloat32Array()


func _ready() -> void:
	var m: int = C.MAX_DEBRIS
	dx.resize(m); dy.resize(m); dz.resize(m); dvx.resize(m); dvy.resize(m); dvz.resize(m)
	dlife.resize(m); dr.resize(m); dg.resize(m); db.resize(m)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = mat
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = box
	mm.instance_count = m
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-135, -5, -135), Vector3(270, 40, 270))
	add_child(mmi)
	buf.resize(m * STRIDE)
	buf.fill(0.0)
	for i: int in m:
		buf[i * STRIDE + 15] = 1.0


func burst(p: Vector3, col: Color, cnt: int, power: float) -> void:
	for k: int in cnt:
		if n >= C.MAX_DEBRIS:
			return
		var a := randf() * TAU
		var sp := randf_range(0.3, 1.0) * power
		dx[n] = p.x
		dy[n] = p.y
		dz[n] = p.z
		dvx[n] = cos(a) * sp
		dvz[n] = sin(a) * sp
		dvy[n] = randf_range(0.5, 1.3) * power
		dlife[n] = randf_range(0.7, 1.4)
		dr[n] = col.r
		dg[n] = col.g
		db[n] = col.b
		n += 1


func step(dt: float) -> void:
	var g: float = C.GRAVITY
	var i := 0
	while i < n:
		dlife[i] -= dt
		if dlife[i] <= 0.0:
			var last := n - 1
			dx[i] = dx[last]; dy[i] = dy[last]; dz[i] = dz[last]
			dvx[i] = dvx[last]; dvy[i] = dvy[last]; dvz[i] = dvz[last]
			dlife[i] = dlife[last]; dr[i] = dr[last]; dg[i] = dg[last]; db[i] = db[last]
			n -= 1
			continue
		dvy[i] -= g * dt
		dx[i] += dvx[i] * dt
		dy[i] += dvy[i] * dt
		dz[i] += dvz[i] * dt
		if dy[i] < 0.12:
			dy[i] = 0.12
			dvy[i] = 0.0
			dvx[i] *= 0.8
			dvz[i] *= 0.8
		i += 1


func render() -> void:
	for i: int in n:
		var o := i * STRIDE
		var s := clampf(dlife[i] / 0.5, 0.0, 1.0) * 0.3
		buf[o] = s
		buf[o + 5] = s
		buf[o + 10] = s
		buf[o + 3] = dx[i]
		buf[o + 7] = dy[i]
		buf[o + 11] = dz[i]
		buf[o + 12] = dr[i]
		buf[o + 13] = dg[i]
		buf[o + 14] = db[i]
	mm.buffer = buf
	mm.visible_instance_count = n
