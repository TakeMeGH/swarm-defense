# Blender Build, Cleanup and Collision (Phases 3–5)

Run each block through `mcp__blender__execute_blender_code`. Run one small step
at a time and print what you need. Pass the user's own words as `user_prompt`.

Blender 5.x is newer than the model's training data. Code here uses only
`bpy.data`, `bmesh` and `mathutils` calls that need no editor context. When a
call fails, print `dir()` of the object or the operator's RNA properties and
adapt. Do not guess.

## Build

**Work in a scene of its own**, named after the file stem, so the user's scene
is left alone:

```python
import bpy
stem = "char_swarmer_base"            # the Phase 2 file stem
scene = bpy.data.scenes.get(stem) or bpy.data.scenes.new(stem)
bpy.context.window.scene = scene
scene.unit_settings.system = 'METRIC'
print("unit scale", scene.unit_settings.scale_length)   # must be 1.0
```

**Flat-colour material.** Find the node by type and the input by identifier.
**Colours are given in sRGB** (as Godot's `Color(...)`, the art bible and hex
codes write them), and **Blender's Base Color takes linear values**. Convert,
or every colour comes out lighter in Godot. On the first real run (2026-12-01),
a dark red `Color(0.78, 0.09, 0.07)` passed in unconverted came out salmon:

```python
def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def flat_material(name, srgb):
    lin = tuple(srgb_to_linear(c) for c in srgb)
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    try:
        mat.use_nodes = True          # deprecated/always-on in newer Blender
    except Exception:
        pass
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    base = next(s for s in bsdf.inputs if s.identifier == "Base Color")
    base.default_value = (*lin, 1.0)
    rough = next((s for s in bsdf.inputs if s.identifier == "Roughness"), None)
    if rough: rough.default_value = 0.8
    mat.diffuse_color = (*lin, 1.0)   # viewport only
    return mat
```

Phase 8 compares the colour in the Godot capture with the brief. Colour that is
clearly lighter or paler means the conversion was skipped.

Take the colours from the art bible, or from `design/game-brief.md` § Look when
there is none (red swarm, gold spearmen, blue swordsmen, teal crossbowmen, grey
stone fort on sand).

**Parts with bmesh.** Build every part of one object into one bmesh, so each
part's segment count is under control and so is the budget:

```python
import bmesh
from mathutils import Vector, Matrix

def add_box(bm, size, loc):
    r = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=r["verts"])
    bmesh.ops.translate(bm, vec=Vector(loc), verts=r["verts"])
    return r["verts"]

def add_cylinder(bm, radius, depth, loc, segments=8):
    r = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments,
                              radius1=radius, radius2=radius, depth=depth)
    bmesh.ops.translate(bm, vec=Vector(loc), verts=r["verts"])
    return r["verts"]

def add_ball(bm, radius, loc, subdivisions=1):
    r = bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=radius)
    bmesh.ops.translate(bm, vec=Vector(loc), verts=r["verts"])
    return r["verts"]

def bm_to_object(bm, name, materials, scene):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    for m in materials: me.materials.append(m)
    obj = bpy.data.objects.new(name, me)
    scene.collection.objects.link(obj)
    return obj
```

Triangle costs, to plan against the budget: a box is 12 tris; a cylinder with
`n` segments and n-gon caps is 4n − 4 tris once triangulated (8 segments: 28); an
icosphere at subdivision 1 is 80 tris and at 0 is 20.

To give faces different materials (`unit`, `structure`), set
`face.material_index` on the bmesh faces of that part before `bm_to_object`. A
`swarm` asset uses exactly one material.

**Orientation while modelling.** The front faces **-Y**, Z is up, and the base
sits on z = 0. A face or weapon that points at the enemy points along -Y.

## Cleanup

**Triangle count** (evaluated, so modifiers are counted):

```python
def tri_count(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    m = ev.to_mesh(); m.calc_loop_triangles(); n = len(m.loop_triangles)
    ev.to_mesh_clear()
    return n
```

**Over budget.** For an imported or generated mesh, add a `DECIMATE` modifier
(ratio = budget / count), apply it, then unwrap again. Rebuild a `bpy`-built
asset with fewer segments instead.

**UVs.** One UV layer, named `UVMap`. Smart UV Project needs edit mode on the
active object. If `bpy.ops` refuses because of context, run it inside
`bpy.context.temp_override(...)` with a `VIEW_3D` area from
`bpy.context.window.screen.areas`:

```python
for uv in list(obj.data.uv_layers)[1:]: obj.data.uv_layers.remove(uv)
bpy.context.view_layer.objects.active = obj
obj.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
bpy.ops.mesh.select_all(action='SELECT')
bpy.ops.uv.smart_project()
bpy.ops.object.mode_set(mode='OBJECT')
```

**Apply transforms, origin at bottom centre, object at world origin.** Bake the
whole object transform into the mesh, then move the mesh so that the bottom
centre of its bounds is the origin. Run this on every mesh object of the asset,
with one shared offset taken from the main object, so proxies stay aligned:

```python
def bake_transform(obj):
    obj.data.transform(obj.matrix_basis)
    obj.matrix_basis = Matrix.Identity(4)

def bottom_centre(obj):
    xs = [v.co.x for v in obj.data.vertices]; ys = [v.co.y for v in obj.data.vertices]
    zs = [v.co.z for v in obj.data.vertices]
    return Vector(((min(xs)+max(xs))/2, (min(ys)+max(ys))/2, min(zs)))

# main = the visible mesh; others = collision proxies
for o in [main, *others]: bake_transform(o)
offset = bottom_centre(main)
for o in [main, *others]: o.data.transform(Matrix.Translation(-offset))
```

Then print the main object's dimensions, its minimum z (must be 0) and its
bounds centre in x and y (must be 0, 0).

**Triangulate.** Add a `TRIANGULATE` modifier to each visible mesh. The export
applies it (`export_apply=True`), so there is no need to apply it here.

**Swarm: one mesh, one material.** If a `swarm` asset was built from several
objects, join their bmeshes into one object. Check with
`len(obj.data.materials) == 1`.

**Normals.** Recalculate them outward on closed meshes
(`bmesh.ops.recalc_face_normals(bm, faces=bm.faces)` before `bm.to_mesh`). Phase
8's backface-culled render shows any face that is still inside-out.

## Collision

The suffixes come from `docs/engine-reference/godot/modules/asset-import.md` §
Import name suffixes.

**Do not use Empties as collision shapes in a `.glb`.** The Godot docs give the
Empty display-type rule (Cube becomes a box, Sphere becomes a sphere) for Collada
files and Blender empties. They do not say the glTF exporter carries an Empty's
display type, so a `-colonly` Empty in a `.glb` is unverified. Use a small proxy
**mesh** instead. A box proxy is 12 tris, and as a convex shape it has 8 points.

| Role | Do this |
|---|---|
| `swarm` | Nothing. No object name carries a suffix. |
| `structure`, simple mesh | Rename the visible mesh to `<stem>-col` (it keeps its mesh and gains a static trimesh shape). |
| `structure`, detailed mesh | Keep the mesh named `<stem>`, and add a box (or a few boxes joined) named `<stem>_proxy-colonly`. |
| `unit` | Keep the mesh named `<stem>`, and add a box proxy fitted to the body, named `<stem>_proxy-convcolonly`. |
| `prop` | Name the visible mesh `<stem>-rigid` and add **no** proxy. A `-colonly`/`-convcolonly` proxy makes a *static* body, which is wrong inside a rigid body. The docs do not say which shape Godot builds for `-rigid`, so Phase 8's import check reports it. If it is not convex and simple, the report says CONCERNS. |

A proxy is built with `add_box` and `bm_to_object`, needs no material, and gets
the same bake-and-offset as the main mesh (see Cleanup). Keep every object name
the same from one export to the next. An inherited scene in Godot cannot remove
nodes, so a renamed node leaves a dead override behind.
