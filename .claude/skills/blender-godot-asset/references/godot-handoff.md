# Godot Handoff: Export, Scene and Verify (Phases 6–8)

`<godot>` below is the engine binary found in Phase 1: `engine.path` from
`project.yaml`, quoted, or `godot` when it is on the PATH. `<root>` is the
project root as an absolute path with forward slashes (`pwd -W` in Git Bash on
Windows). Blender needs absolute paths, because its working directory is not the
project.

## Export

Ask the Phase 6 "May I write" first. Then, in Blender:

```python
import bpy, os
root = "<root>"                      # absolute, forward slashes
stem = "<file-stem>"
names = {"<stem>", "<stem>_proxy-colonly"}   # every object of this asset, exact names
glb = f"{root}/assets/art/models/{stem}.glb"
blend = f"{root}/assets/art/source/{stem}.blend"
os.makedirs(os.path.dirname(glb), exist_ok=True)
os.makedirs(os.path.dirname(blend), exist_ok=True)

scene = bpy.data.scenes[stem]
vl = scene.view_layers[0]
bpy.context.window.scene = scene
for o in scene.objects:
    o.select_set(o.name in names, view_layer=vl)
try:
    with bpy.context.temp_override(scene=scene, view_layer=vl):
        bpy.ops.export_scene.gltf(filepath=glb, export_format='GLB', use_selection=True,
            use_active_scene=True, export_yup=True, export_apply=True,
            export_animations=False, export_cameras=False, export_lights=False)
except TypeError as e:
    print("export option rejected:", e)   # read the valid values from the message
print("glb bytes", os.path.getsize(glb))
```

**`use_active_scene=True` is required.** Without it, the exporter also takes the
objects selected in every other scene. The first real run (2026-12-01) wrote two
identical `.glb` files, each holding both assets. Check the export log: its
`Extracting primitive:` lines must name only this asset's meshes.

Every option name above was probed on Blender 5.2.5 (`asset-import.md` § Blender
side). If an option is rejected, print the operator's RNA properties and adapt.
Do not drop the option silently.

**Save the source** as a small `.blend` holding this asset's scene, so the user's
open file is not touched or renamed:

```python
bpy.data.libraries.write(blend, {scene}, fake_user=True)
with bpy.data.libraries.load(blend) as (src, _):
    print("blend holds", list(src.scenes), list(src.objects), list(src.meshes))
```

If the printed lists are missing this asset's objects, fall back to
`bpy.ops.wm.save_as_mainfile(filepath=blend, copy=True)`. That saves the whole
file, so say so in the report.

**`.gdignore`**: the first time, write `assets/art/source/.gdignore` with the
Write tool, holding one comment line. Godot then skips the folder and never
tries to import the `.blend` files.

**Naming scan**, since `validate-assets.sh` does not see files Blender writes:

```
bash .claude/scripts/asset-scan.sh --category art
```

Report every row that names the new files. A `NAMING` row means CONCERNS.

## Scene

Only for `unit`, `structure` and `prop`. Ask "May I write
`src/gameplay/<domain>/<file-stem>.tscn`?" first. Never overwrite an existing
one.

The inherited scene, written per `.claude/rules/scene-files.md`. Keep the
`format=` header, use no `uid=`, and use an `id` that is unique in the file:

```
[gd_scene load_steps=2 format=3]

[ext_resource type="PackedScene" path="res://assets/art/models/<file-stem>.glb" id="1_base"]

[node name="<FileStemInPascalCase>" instance=ExtResource("1_base")]
```

Then let Godot import the `.glb` and assign UIDs:

```
<godot> --headless --path . --import
```

Gameplay nodes and scripts are added to this `.tscn` later (in the editor or by
`/dev-story`), never to the `.glb`. Re-exporting the `.glb` then keeps them.

With `--target prototype:<name>`, there is no `.tscn`. The prototype loads the
`.glb` itself.

## Verify

Evidence folder: `production/qa/evidence/<story-slug>/`, or
`production/qa/evidence/asset-<file-stem>/` without `--story`.

```
mkdir -p production/qa/evidence/<folder>
```

### 1. Blender stills

Render with a temporary camera in Workbench, with **backface culling on**. A face
pointing inward then shows as a hole, which is how flipped normals become
visible. Restore every setting afterwards, and say so if one could not be
restored.

```python
import bpy, math
from mathutils import Vector
scene = bpy.data.scenes["<file-stem>"]; bpy.context.window.scene = scene
main = bpy.data.objects["<main object name>"]
out_dir = "<root>/production/qa/evidence/<folder>"

saved = dict(camera=scene.camera, engine=scene.render.engine, path=scene.render.filepath,
             rx=scene.render.resolution_x, ry=scene.render.resolution_y)
try:
    scene.render.engine = 'BLENDER_WORKBENCH'
except TypeError as e:
    print("workbench rejected:", e)
sh = scene.display.shading
saved_sh = dict(light=sh.light, color=sh.color_type, cull=sh.show_backface_culling)
sh.light = 'STUDIO'; sh.color_type = 'MATERIAL'; sh.show_backface_culling = True
scene.render.resolution_x, scene.render.resolution_y = 1024, 1024

cam = bpy.data.objects.new("qa_cam", bpy.data.cameras.new("qa_cam"))
scene.collection.objects.link(cam); scene.camera = cam
pts = [main.matrix_world @ Vector(c) for c in main.bound_box]
centre = sum(pts, Vector()) / 8
radius = max((p - centre).length for p in pts)
cam.data.lens = 50
dist = radius / math.sin(math.radians(19)) * 1.15     # ~38° vertical field of view
for view, d in {"front": Vector((0, -1, 0.25)), "three-quarter": Vector((0.7, -0.7, 0.45))}.items():
    cam.location = centre + d.normalized() * dist
    cam.rotation_euler = (centre - cam.location).to_track_quat('-Z', 'Y').to_euler()
    scene.render.filepath = f"{out_dir}/01-blender-{view}.png"
    bpy.ops.render.render(write_still=True)
    print("wrote", scene.render.filepath)

bpy.data.objects.remove(cam)
scene.camera = saved["camera"]; scene.render.filepath = saved["path"]
scene.render.resolution_x, scene.render.resolution_y = saved["rx"], saved["ry"]
sh.light, sh.color_type, sh.show_backface_culling = saved_sh["light"], saved_sh["color"], saved_sh["cull"]
try:
    scene.render.engine = saved["engine"]
except TypeError:
    print("engine not restored")
```

Blender's front is -Y, so the "front" still shows the asset's face.

### 2. Import check

```
<godot> --headless --path . --import
<godot> --headless --path . -s res://.claude/scripts/godot-asset-check.gd -- res://assets/art/models/<file-stem>.glb [res://src/gameplay/<domain>/<file-stem>.tscn]
```

The script prints observations only (`.claude/scripts/godot-asset-check.gd`
header). Judge them in SKILL.md Phase 8 step 2. A `NOT_LOADED` row means that
check is NOT ASSESSED, or CONCERNS when the cause is the asset itself (a broken
`.glb`, a `.tscn` that does not instance).

### 3. Godot capture

The preview builds its own camera, sun, sand ground and a 1 m grey reference
cube 0.5 m beyond the asset's left side (+X, `Vector3.MODEL_LEFT`), behind the
asset's rear plane so it never blocks the three-quarter view. It frames the
asset and saves one PNG at window size after a set number of frames, then quits.
It prints `distinct_colours=<n>`. A value of 1 means the frame is blank.

```
<godot> --path . --windowed --resolution 1280x720 -s res://.claude/scripts/godot-asset-preview.gd -- res://assets/art/models/<file-stem>.glb --role=<role> --view=front --out=production/qa/evidence/<folder>/02-godot-front.png
<godot> --path . --windowed --resolution 1280x720 -s res://.claude/scripts/godot-asset-preview.gd -- res://assets/art/models/<file-stem>.glb --role=<role> --view=three_quarter --out=production/qa/evidence/<folder>/02-godot-three-quarter.png
```

For `swarm`, add a crowd shot. It draws the mesh through a `MultiMesh`, which
also proves the mesh-extraction method:

```
<godot> --path . --windowed --resolution 1280x720 -s res://.claude/scripts/godot-asset-preview.gd -- res://assets/art/models/<file-stem>.glb --role=swarm --view=three_quarter --crowd=200 --out=production/qa/evidence/<folder>/03-godot-crowd.png
```

Never pass `--headless` here: it skips rendering and the PNG would be empty. A
missing PNG, or one that is all one colour, gives `Run result: NOT VERIFIED`.

The front view looks at the asset's front, along Godot's -Z toward
`Vector3.MODEL_FRONT` (+Z). If the back is showing, the asset faced +Y in Blender
instead of -Y. That is CONCERNS: fix it in Blender (Phase 4) and re-export.

### Prototype target

With `--target prototype:<name>` the `.glb` sits inside `prototypes/<name>/`,
which `prototypes/.gdignore` hides from the root project. Run the Godot steps
against the prototype's own project instead: `--path prototypes/<name>`, model
paths relative to it (`res://assets/models/<file-stem>.glb`), and the helper
scripts by absolute filesystem path (`-s <root>/.claude/scripts/godot-asset-check.gd`),
because they are not inside that project. Capture paths stay absolute, in
`<root>/production/qa/evidence/...`. If Godot will not load a script by absolute
path, those checks are NOT ASSESSED. Say so, and never copy the scripts into the
prototype.

### 4. Stamp

```
bash .claude/scripts/review-receipts.sh hash assets/art/models/<file-stem>.glb assets/art/source/<file-stem>.blend [src/gameplay/<domain>/<file-stem>.tscn] > production/qa/evidence/<folder>/stamp.txt
```
