# Godot 3D Asset Import — Quick Reference

Last verified: 2026-12-01 (Godot 4.7 docs, pages below) | Engine: Godot 4.7 |
Blender side probed: 2026-12-01, Blender 5.2.5 LTS, glTF exporter 5.2.42

Read by `/blender-godot-asset`. A fact this page does not hold is not
sourced: write it down as `NOT SOURCEABLE` rather than filling it from memory.

## Sources

Each page's header read "Godot Engine 4.7 documentation":

- https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_3d_scenes/node_type_customization.html
- https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_3d_scenes/model_export_considerations.html
- https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_3d_scenes/import_configuration.html
- https://docs.godotengine.org/en/stable/classes/class_vector3.html
- https://docs.godotengine.org/en/stable/classes/class_node3d.html

## Import name suffixes

The suffix goes on the **object (node) name inside the model file**, never on
the file name. Accepted separators are `-`, `_` and `$`, and matching ignores
case. Godot removes the suffix from the imported node name.

| Suffix | What Godot builds | Visual mesh |
|---|---|---|
| `-col` | Child static collision, triangle-mesh (concave) shape, same geometry | kept |
| `-convcol` | Same, with a `ConvexPolygonShape3D` | kept |
| `-colonly` | `StaticBody3D` with a triangle-mesh shape | removed |
| `-convcolonly` | `StaticBody3D` with a convex shape (convex decomposition) | removed (implied) |
| `-rigid` | Imported as a `RigidBody3D` | the page does not say |
| `-noimp` | Node removed at import | removed |
| `-occ` | `Occluder3D` from the mesh | kept |
| `-occonly` | Mesh converted to an `Occluder3D` | removed (implied) |
| `-navmesh` | Converted to a navigation mesh | removed |
| `-vcol` | Material gets vertex colour as albedo (sRGB) | kept |
| `-alpha` | Material gets alpha transparency | kept |
| `-loop` / `-cycle` | Animation clip loops (no hyphen needed) | n/a |

**`-convcol` does not make a rigid body.** Use `-rigid` for anything that physics
moves.

**Empties as cheap primitive shapes.** A Blender Empty named with `-colonly`
becomes a collision shape based on its display type: Cube becomes `BoxShape3D`,
Sphere (and any type not listed) becomes `SphereShape3D`, Single Arrow becomes
`SeparationRayShape3D`, Image becomes `WorldBoundaryShape3D`. There is no
capsule or cylinder Empty type. The docs advise "try to use a few primitive
collision shapes". **The docs give this rule for Collada files and Blender
empties. They do not say the glTF exporter keeps an Empty's display type, so it
is unverified for `.glb` files.** `/blender-godot-asset` uses box proxy meshes
(`-colonly` / `-convcolonly`) instead.

**Which shape Godot builds for `-rigid`** is not stated on the page:
NOT SOURCEABLE. Check it in the imported scene.

**Turning suffixes off.** If the import option `nodes/use_node_type_suffixes`
is false, node suffixes are ignored (`-noimp`, `-vcol` and `-loop` still work).
If `nodes/use_name_suffixes` is false, all name suffixes are ignored. Both must
stay on for this pipeline.

## Orientation and units

- Godot is right-handed and Y-up. **Cameras and lights look down -Z.**
- **Models face +Z.** This is the glTF 2.0 convention. Constants:
  `Vector3.MODEL_FRONT = (0, 0, 1)`, `MODEL_REAR = (0, 0, -1)`,
  `MODEL_LEFT = (1, 0, 0)`, `MODEL_RIGHT = (-1, 0, 0)`, `MODEL_TOP = (0, 1, 0)`.
  The `Vector3.FORWARD` docs warn that lights and cameras face a different way
  from characters.
- **In Blender, a model's front faces -Y** (and +Y is its rear), with Z up. The
  glTF exporter converts to Y-up (`export_yup`, on by default). Never rotate the
  model to face -Z.
- Turning a model to face a target:
  `look_at(target, Vector3.UP, true)`. The full signature is
  `look_at(target: Vector3, up: Vector3 = Vector3(0, 1, 0), use_model_front: bool = false)`.
  `look_at_from_position` takes the same `use_model_front` flag.
- 1 Blender unit = 1 m = 1 Godot unit when the Blender scene unit scale is 1.0.
  This is not stated on the pages above: check `scene.unit_settings.scale_length`
  in Blender before export.

## Export from the modelling tool

From `model_export_considerations.html`:

- Apply the object transform before exporting.
- Triangulate before exporting: add a Triangulate modifier and export with
  modifiers applied.
- Reset armatures to their rest pose before exporting.

## Keeping edits across re-exports

From `import_configuration.html`:

- Changing the source asset is preferred over changing the scene after import.
- When the source changes, Godot re-imports the **whole** scene, so edits made
  directly to the imported scene are lost.
- **Inherited scene**: a scene that inherits from the imported model keeps its
  own changes across re-imports. Nodes can be **added** anywhere, but nodes from
  the base scene **cannot be removed**. Sub-resources cannot be edited and must
  be saved externally. So keep node names in the source model the same from one
  export to the next.
- **Post-import script**: a script extending `EditorScenePostImport`, set as the
  Import Script in the Import dock, runs `_post_import(scene)` after every
  import and must return the scene.

## Getting a mesh for a `MultiMesh`

NOT SOURCEABLE from the pages above. Neither page says how to pull one `Mesh`
out of an imported `.glb` for a `MultiMesh`.

The method this project uses relies only on long-standing APIs: load the `.glb`
as a `PackedScene`, `instantiate()` it, take the first `MeshInstance3D`'s `.mesh`,
then free the instance. `.claude/scripts/godot-asset-check.gd` prints the mesh it
finds this way (`multimesh_source` line).

**Observed working on Godot 4.7.2, 2026-12-01:** `char_swarmer_base.glb` gave an
`ArrayMesh` with 1 surface and 120 tris. A `MultiMesh` drew 200 instances of it
(`godot-asset-preview.gd --crowd=200`,
`production/qa/evidence/asset-char_swarmer_base/03-godot-crowd.png`). The
imported material keeps the `.glb` base colour, so a swarm kind's colour comes
from the model unless the code overrides the material.

## Colour space

NOT SOURCEABLE from the pages above, but observed on 2026-12-01: Blender's
Principled BSDF Base Color holds **linear** values, and Godot shows imported
colours in sRGB. A Godot-style colour such as `Color(0.78, 0.09, 0.07)` must be
converted sRGB → linear before it is set in Blender, or it imports noticeably
lighter. `/blender-godot-asset`'s `flat_material` helper does the conversion.

## Blender side (probed, not from Godot docs)

Read from the live Blender through the Blender MCP on 2026-12-01. Blender 5.x is
newer than the model's training data, so `/blender-godot-asset` reads these at
run time and does not rely on this list.

- `bpy.ops.export_scene.gltf` options: `export_format` (its values are built at
  run time, so read the valid ones by calling it), `use_selection` (default
  False), `export_yup` (True), `export_apply` (**False: set it True** so
  modifiers such as Triangulate are applied), `export_texcoords` (True),
  `export_normals` (True), `export_materials` (EXPORT / PLACEHOLDER / VIEWPORT /
  NONE), `export_vertex_color` (MATERIAL / ACTIVE / NAME / NONE),
  `export_cameras` (False), `export_lights` (False), `export_animations` (True),
  `export_extras` (False), `export_image_format` (AUTO / JPEG / WEBP / NONE),
  `export_draco_mesh_compression_enable` (False). There is no `export_colors`.
  Scope options: `use_selection`, `use_visible`, `use_renderable`,
  `use_active_collection`, `use_active_scene` (all False by default). **Set
  `use_active_scene=True` along with `use_selection`.** Without it, objects
  selected in other scenes are exported too (observed 2026-12-01).
- Modifiers `DECIMATE` and `TRIANGULATE` exist, and so does `bpy.ops.uv.smart_project`.
- `RenderSettings.engine` lists only `BLENDER_EEVEE` through its RNA enum. As the
  Blender MCP instructions note, that list is incomplete: set another engine
  inside `try/except TypeError` and read the valid values from the error message.

## Related

- `.claude/rules/scene-files.md` covers hand-editing `.tscn` files (no
  invented `uid=`, then `godot --headless --path . --import`).
- `.gdignore`: Godot skips any folder that contains one. This repo already uses
  `prototypes/.gdignore`.
