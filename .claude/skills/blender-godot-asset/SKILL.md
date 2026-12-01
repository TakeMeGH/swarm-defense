---
name: blender-godot-asset
description: "Builds one 3D asset in the live Blender through the Blender MCP and hands it to Godot as a .glb with collision suffixes, an inherited scene and retained screenshots. COMPLETE, CONCERNS, BLOCKED or NOT ASSESSED."
argument-hint: "<asset-name> [role:swarm|unit|structure|prop] [--story <slug>] [--target prototype:<name>] [--review full|lean|solo]"
user-invocable: true
allowed-tools: Read, Glob, Grep, Write, Edit, Agent, AskUserQuestion, Bash(bash "*/.claude/skills/blender-godot-asset/../../hooks/yaml-helper.sh" resolve_config *), Bash(bash .claude/scripts/asset-scan.sh *), Bash(bash .claude/scripts/review-receipts.sh hash *), Bash(godot *), Bash(mkdir -p production/qa/evidence/*), mcp__blender__get_addon_status, mcp__blender__get_scene_info, mcp__blender__execute_blender_code, mcp__blender__look, mcp__blender__search_assets
model: sonnet
# import_asset (downloads a file) and generate_3d (may cost a credit) are left
# out of allowed-tools on purpose: each needs the user's yes in chat, and the
# permission prompt is a second check.
---

!`bash "${CLAUDE_SKILL_DIR}/../../hooks/yaml-helper.sh" resolve_config --keys review_mode,automation`

Resolved above — use as-is; `--review` overrides `review_mode`. No block →
defaults in `.claude/docs/config-resolution.md`.

# Blender → Godot Asset

Builds **one** 3D asset in the user's running Blender through the Blender MCP
(`mcp__blender__*`, the `mcp-for-blender` server), cleans it up for Godot,
exports a binary glTF with Godot collision suffixes, writes the Godot scene that
keeps gameplay edits across re-exports, and proves the result with retained
screenshots from both Blender and Godot.

Every Godot import fact this skill relies on comes from
`docs/engine-reference/godot/modules/asset-import.md`. Do not fill a gap from
memory: an import behaviour that page does not hold is `NOT SOURCEABLE`, and
the check that depends on it is NOT ASSESSED.

Step-by-step recipes live in `references/`:
- `references/blender-build.md`: Phases 3–5 (build, cleanup, collision), as `bpy` code.
- `references/godot-handoff.md`: Phases 6–8 (export, scene, verification), with commands.

---

## Phase 0: Parse Arguments

- **Asset name** (required): what the user calls it ("swarmer", "straight wall
  segment"). If missing, ask for it.
- **Role**: `role:swarm`, `role:unit`, `role:structure` or `role:prop`. If
  missing, propose one from the table in Phase 2 and ask.
- **`--story <slug>`**: evidence goes to `production/qa/evidence/<slug>/`.
  Without it the folder is `production/qa/evidence/asset-<file-stem>/`.
- **`--target prototype:<name>`**: write into `prototypes/<name>/` instead of the
  project root (Phase 6). That folder is its own Godot project.
- **`--review full|lean|solo`**: overrides the `review_mode` resolved above for
  this run only.

---

## Phase 1: Preflight

1. Call `mcp__blender__get_addon_status`.
   - It errors or Blender cannot be reached: **BLOCKED**. Tell the user: open
     Blender, then in the Blender MCP add-on panel click Start MCP Server. If the
     `blender` server is missing from the session, the MCP is configured per
     machine (in the Claude desktop app's MCP config, not `.mcp.json`) and the app
     must be restarted after adding it. Stop here: no build call and no file
     written.
   - `up_to_date` is false: **BLOCKED**. Give the `update_command` it reports
     (`uvx mcp-for-blender install-addon`) and its `after_install` step.
   - Otherwise note the Blender version, and which `libraries` and `generators`
     are on. Building with `bpy` scripts always works; say by name which
     libraries and generators are off.
2. Read `docs/engine-reference/godot/modules/asset-import.md`. If it is missing,
   every Godot-side check (Phases 5–8) is NOT ASSESSED: say so now and ask
   whether to continue with the Blender side only.
3. Find the Godot binary per `.claude/docs/run-and-observe.md` § Finding the
   engine (`engine.path` in `project.yaml`, then `godot` on the PATH). If none
   is found, Phase 8's Godot checks will be NOT ASSESSED: say so now, not at the
   end.
4. Call `mcp__blender__get_scene_info`. If the scene has objects other than the
   default cube, camera and light, ask whether to build in a new scene or next
   to what is there. Never delete the user's objects without asking.

---

## Phase 2: Spec, Role and Budget

Read, by section (Grep `^#` first, then Read the range):
- `design/art/art-bible.md`: style, palette, proportions, polygon budgets.
- `design/assets/specs/*-assets.md` and `design/assets/asset-manifest.md`: an
  `ASSET-NNN` entry for this asset, with its budget and description.
- `design/game-brief.md` § Look and references, when there is no art bible.

**Triangle budget.** Take it from the asset spec, then the art bible. If neither
gives one, **ask the user**. Never fall back to a default. Offer the role's
starting point below as a suggestion, and offer `/art-bible` or `/asset-spec`
as the alternative. Record where the budget came from (`ASSET-012`,
`art bible § Asset Standards`, or `user, <date>`). It goes in the report.

**Roles.** How this game draws each kind of thing decides how it is built:

| Role | Examples | Godot use | Collision | Scene | Suggested budget |
|---|---|---|---|---|---|
| `swarm` | swarmer, brute, giant, arrows, debris | one `MultiMeshInstance3D` per kind, thousands drawn at once | none | none | swarmer 150, brute 300, giant 800 |
| `unit` | turrets, troops on the wall | placed scene with a script | box proxy mesh (`-convcolonly`) | inherited | 500–1,500 |
| `structure` | wall segments, bastions, towers, rocks | static level piece | `-col`, or a box proxy mesh (`-colonly`) when detailed | inherited | 500–2,000 |
| `prop` | anything physics moves | `RigidBody3D` | `-rigid` on the mesh, no proxy | inherited | 200–800 |

`swarm` assets keep **one mesh and one material**, so each kind stays one draw
call. Their size must match the gameplay footprint the code already uses. Read
it from the swarm config before modelling. In the current prototype,
`prototypes/swarm-defense-concept/config.gd`: swarmer 0.85 × 1.2 × 0.85 m, brute
1.7 × 2.5 × 1.7 m, giant 3.4 × 6.0 × 3.4 m, troops about 0.7 × 1.3 × 0.7 m, wall
height 5 m.

**File name.** Use the art-director convention `[category]_[name]_[variant]_[size]`
(`.claude/agents/art-director.md` § Asset Naming Convention), lowercase snake_case
only: `char_swarmer_base`, `env_wall_segment_straight`. Ask when the category is
unclear. Hyphens and capitals in a file name are wrong. If the user asks for one,
say so and propose a valid name. If they keep theirs, go on: Phase 6's naming
scan reports it. Collision suffixes go in object names inside the file, never in
the file name.

Present the brief (role, size, budget and where it came from, file name, style
notes, palette) and get the user's yes before building.

---

## Phase 3: Build in Blender

Follow `references/blender-build.md` § Build.

- **Default: `bpy` scripts** through `mcp__blender__execute_blender_code`, built
  to the budget, in metres, front facing -Y, Z up. Work in small steps and print
  what you need to know.
- **Asset library** (`search_assets`, then `import_asset`): only when that
  library is on, and only after the user agrees to download that asset. Record
  source, author, license and URL. A license that requires attribution (CC-BY)
  is named to the user before import.
- **Generated model** (`generate_3d`): only after the user agrees, since it can
  cost a credit. One object per generation, never a whole scene.
- Check the work with `mcp__blender__look` as you go. Use a small `max_size`
  (384–512) for quick checks.

---

## Phase 4: Clean Up for Godot

Follow `references/blender-build.md` § Cleanup. In order:

1. Count triangles on the evaluated mesh. Over budget: decimate only imported or
   generated meshes, then unwrap UVs again. A `bpy`-built asset over budget is
   rebuilt simpler, not decimated.
2. One UV map (Smart UV Project).
3. Front faces -Y, Z up. Never rotate the model to face -Z (`asset-import.md` §
   Orientation and units).
4. Apply rotation and scale. Put the origin at the bottom centre of the bounding
   box, and the object at the world origin.
5. Add a Triangulate modifier (applied at export).
6. `swarm`: join into one mesh with one material.
7. Count triangles again. The final count goes in the report.

Find shader nodes by type, never by name, and read enum values at run time.
Blender 5.x is newer than the model's training data.

---

## Phase 5: Collision

Follow `references/blender-build.md` § Collision, using the role table:

- `swarm`: no collision object. The swarm uses its own spatial grid, not physics.
- `structure`: the mesh named `<name>-col`, or a box proxy mesh named
  `<name>_proxy-colonly` when the mesh is detailed.
- `unit`: a box proxy mesh fitted to the body, named `<name>_proxy-convcolonly`.
- `prop`: the visible mesh named `<name>-rigid`, with no proxy. A `-colonly`
  proxy would make a static body inside the rigid one.

Every suffix comes from the table in `asset-import.md` § Import name suffixes.
Collision proxies are meshes, not Empties: the docs do not say a `.glb` keeps an
Empty's display type.

---

## Phase 6: Export

Follow `references/godot-handoff.md` § Export.

Paths, for the project root:
- `.glb`: `assets/art/models/<file-stem>.glb`. Not `assets/models/`, because
  `/asset-audit` and `asset-scan.sh` only cover `assets/art`, `audio`, `vfx`,
  `shaders` and `data`.
- Blender source: `assets/art/source/<file-stem>.blend`, with
  `assets/art/source/.gdignore` so Godot does not import `.blend` files itself.

With `--target prototype:<name>`: `prototypes/<name>/assets/models/` and
`prototypes/<name>/assets/source/` (with `.gdignore`), nothing outside
`prototypes/<name>/`, and no scene in `src/` (`.claude/rules/prototype-code.md`).
Evidence still goes to `production/qa/evidence/`: it is a QA record, not
prototype code. `prototypes/.gdignore` hides the folder from the root project, so
Phase 8's Godot steps run against the prototype's own project (see
`references/godot-handoff.md` § Prototype target).

Ask before writing: "May I write `<glb path>` and `<blend path>` (and
`.gdignore`, if this is the first one)?" If a file already exists, say it will be
replaced and ask the same way.

Blender writes these files, not Claude's Write tool, so
`.claude/hooks/validate-assets.sh` never sees them. After export, run
`bash .claude/scripts/asset-scan.sh --category art` and report each `NAMING` row
for the new files. A naming row means CONCERNS: offer to re-export under a valid
name.

---

## Phase 7: Godot Scene

Follow `references/godot-handoff.md` § Scene.

- `unit`, `structure`, `prop`: an inherited scene at
  `src/gameplay/<domain>/<file-stem>.tscn`. Ask for `<domain>` (for example
  `fort`, `enemies`, `defenses`). Write it per `.claude/rules/scene-files.md`: no
  `uid=`, no invented ids. Then run `godot --headless --path . --import`. Ask
  "May I write `<tscn path>`?" first. If the file already exists, never
  overwrite it: it holds gameplay edits. Report that it exists, and only check
  it in Phase 8.
- `swarm`: no scene. The report says how the `MultiMesh` gets the mesh: the
  method in `asset-import.md` § Getting a mesh for a `MultiMesh`, and whether
  Phase 8 observed it working.

---

## Phase 8: Verify

Follow `references/godot-handoff.md` § Verify. Ask once: "May I write the
evidence (Blender renders, Godot captures, `stamp.txt`) to `<evidence folder>`?"
Then run `mkdir -p` on it. If the user says no, every step below that saves a
file is not run, and the verdict is NOT ASSESSED.

1. **Blender stills**: render `01-blender-front.png` and
   `01-blender-three-quarter.png` with `bpy` into the evidence folder.
   `mcp__blender__look` only shows an image in the chat; it does not save a file.
2. **Import check**: `godot --headless --path . --import`, then
   `godot --headless --path . -s res://.claude/scripts/godot-asset-check.gd -- <glb> [<tscn>]`.
   It prints observations only. Judge them against this asset:
   - The height matches the brief (±5 %), the width and depth fit inside the
     brief's footprint (a figure is not a box), and `min_y` is 0 (it sits on the
     ground).
   - The triangle count matches the Blender count (±2 %).
   - Collision is what the role expects. `swarm` has no `CollisionShape3D` and its
     `multimesh_source` line shows one mesh with one surface.
   - The `.tscn` loads and its root comes from the `.glb`.
3. **Godot capture**: `godot --path . --windowed --resolution 1280x720 -s res://.claude/scripts/godot-asset-preview.gd -- <glb> --role=<role> --out=<evidence>/02-godot-<view>.png`
   for `--view=front` and `--view=three_quarter`. `swarm` also gets
   `--crowd=200` for `03-godot-crowd.png`.
4. **Look**: Read every PNG. Check the silhouette, that no faces are inside-out
   (dark or missing patches), that the front faces the camera in the front view,
   the scale next to the 1 m reference cube, and that it sits on the ground. Each
   defect is CONCERNS, with the image path.
5. **Stamp**: `bash .claude/scripts/review-receipts.sh hash <glb> <blend> [<tscn>] > <evidence>/stamp.txt`.
6. **`Run result:` line**, in the vocabulary of `.claude/docs/run-and-observe.md`:
   `OBSERVED — <one line> — <path>`, or `NOT VERIFIED — <reason>` when Godot could
   not run or the capture is empty.
7. **AD-VISUAL gate.** Apply the review mode from the top of this skill
   (`.claude/docs/director-gates.md` § Invocation Pattern):
   - `solo`: note `AD-VISUAL skipped — Solo mode`.
   - `lean`: note `AD-VISUAL skipped — Lean mode`.
   - `full`: spawn `art-director` via `Agent`. Tell it to read
     `.claude/docs/director-gates/ad-visual.md` first, and pass the art bible path
     (if it exists), the asset and its role, the evidence PNG paths and the
     budget. REJECT means CONCERNS at least. Never move past it without the
     user's decision.

---

## Phase 9: Report

```
Blender → Godot Asset: <file-stem> (<role>)
Verdict: COMPLETE | CONCERNS | BLOCKED | NOT ASSESSED
Budget: <n> tris (<source>) — built: <n> tris
Size: <x × y × z m> — origin bottom-centre: yes/no — front -Y in Blender: yes/no
Collision: <what was added, or "none (swarm)">
Files: <glb>, <blend>, <tscn | "no scene (swarm)" | "no scene (prototype target, .claude/rules/prototype-code.md)">
Provenance: bpy | <library, author, license, URL> | generated (<provider>)
Evidence: <folder> — <PNG list>, stamp.txt
Import check: <one line per expectation, with what was observed>
Run result: OBSERVED — … | NOT VERIFIED — …
AD-VISUAL: <verdict> | skipped — <Mode> mode
Not run: <every check that did not run, and why — or "none">
```

**Verdicts**, worst first:
- **BLOCKED**: no asset was produced (Blender unreachable, add-on out of date,
  the user stopped it).
- **CONCERNS**: produced with a known defect (over budget, wrong size or facing,
  missing or unexpected collision, naming row, AD-VISUAL REJECT or CONCERNS).
- **NOT ASSESSED**: produced, but a check could not run (no Godot binary, no
  engine reference, capture empty). It ranks above COMPLETE and below the
  failures: a run that could not check part of its scope has not shown that
  part is good.
- **COMPLETE**: produced, and every check ran and passed.

Every check that did not run is named under `Not run:`. It is never left out.

Then offer, with "May I update", to add or update the asset's row in
`design/assets/asset-manifest.md` (status `Delivered`, the `.glb` path).

---

## Collaborative Protocol

**Applies in `collaborative` mode (the default).** For `guided` and
`autonomous` modes, see `.claude/docs/automation-modes.md`.

- Get the user's yes on the brief (Phase 2) before building anything.
- Ask "May I write" before every file the skill causes to be written: Blender
  exports, the `.tscn`, evidence and the manifest.
- Downloads (`import_asset`) and paid generation (`generate_3d`) each need their
  own yes in chat.
- Never delete or overwrite the user's Blender objects or an existing `.tscn`
  without asking.
- No commits.

---

## Recommended Next Steps

- `/asset-audit art` to check the new files against naming and size budgets.
- `/asset-spec` to write a spec for the next asset, if none exists yet.
- `/art-bible`, if budgets were supplied ad hoc. Pin them so the next run reads
  them instead of asking.
- To use the asset in gameplay code, run `/dev-story` on the story that wires it in.
