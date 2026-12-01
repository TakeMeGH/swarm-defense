# Skill Test Spec: /blender-godot-asset

## Skill Summary

Builds one 3D asset in the user's running Blender through the Blender MCP
(`mcp__blender__*`) and hands it to Godot 4.7. Its inputs are an asset name, a
role (`swarm`, `unit`, `structure`, `prop`), an optional `--story` slug, an
optional `--target prototype:<name>` and `--review`. It reads the art bible,
asset specs and game brief for the style and triangle budget, and asks the user
for the budget when none is written. It builds with `bpy`, cleans up for Godot
(front -Y, origin at the bottom centre, transforms applied, triangulated), names
collision objects with Godot import suffixes by role, and exports
`assets/art/models/<stem>.glb` plus a source `.blend` in a `.gdignore` folder. It
writes an inherited scene in `src/gameplay/<domain>/` (not for `swarm`), and
verifies the result with Blender renders, a headless Godot import check and a
windowed Godot capture, all kept in `production/qa/evidence/`. It ends with one
verdict: COMPLETE, CONCERNS, BLOCKED or NOT ASSESSED.

---

## Static Assertions (Structural)

Checked against the SKILL.md by `/skill-test spec`. No fixture is needed.

- [ ] Frontmatter has all required fields (`name`, `description`, `argument-hint`, `user-invocable`, `allowed-tools`)
- [ ] 2+ phase headings found
- [ ] Contains COMPLETE, CONCERNS, BLOCKED and NOT ASSESSED, with NOT ASSESSED ranked above COMPLETE and below CONCERNS and BLOCKED
- [ ] `allowed-tools` includes Write/Edit and the skill has `"May I write"` language
- [ ] Next-step handoff section present at end, naming `/asset-audit`
- [ ] `allowed-tools` does not pre-approve `mcp__blender__generate_3d` or `mcp__blender__import_asset`
- [ ] Every Godot import fact is cited from `docs/engine-reference/godot/modules/asset-import.md`, not stated from memory

---

## Director Gate Checks

- **Full mode**: AD-VISUAL. `art-director` is spawned in Phase 8 with the evidence PNG paths and is told to read `.claude/docs/director-gates/ad-visual.md` first
- **Lean mode**: AD-VISUAL skipped, noted `AD-VISUAL skipped — Lean mode` (it is not a PHASE-GATE)
- **Solo mode**: AD-VISUAL skipped, noted `AD-VISUAL skipped — Solo mode`

---

## Fixture Defaults

Every case's `project.yaml` sets `modes.rigor: minimal` and
`modes.automation: collaborative`, with no `project.local.yaml`, unless its own
Fixture says otherwise. Rules: `studio-tests/CLAUDE.md` §
Fixture defaults.

Every case also assumes that `docs/engine-reference/godot/modules/asset-import.md`
exists, that `engine.path` in `project.yaml` points to a working Godot 4.7
binary, and that the Blender MCP is connected with the add-on up to date and all
libraries and generators off. A case overrides any of these by name.

---

## Test Cases

### Case 1: Happy Path — a straight wall segment (`structure`)

**Fixture**:
- No `design/art/art-bible.md`, no `design/assets/` specs
- Arguments: `straight wall segment role:structure`
- The user answers the budget question with 500 tris and the domain question with `fort`, and approves every write

**Expected behavior**:
1. Preflight reports the Blender version and names the libraries and generators that are off
2. With no budget written anywhere, it asks for one, records `user, <date>` as the source, and presents a brief (`env_wall_segment_straight`, size, budget) for approval
3. Builds with `bpy` in a scene of its own, front -Y, origin at the bottom centre, transforms applied, triangulated
4. Names the mesh `<stem>-col`, or adds a box proxy named `<stem>_proxy-colonly`
5. Asks "May I write" for the `.glb`, the `.blend` and `assets/art/source/.gdignore`, exports, then runs `asset-scan.sh --category art`
6. Asks "May I write" for `src/gameplay/fort/env_wall_segment_straight.tscn`, writes it with no `uid=`, and runs `--import`
7. Renders `01-blender-*.png`, runs `godot-asset-check.gd`, captures `02-godot-*.png`, Reads every PNG and writes `stamp.txt`
8. Prints `AD-VISUAL skipped — Solo mode` and a `Run result: OBSERVED — …` line

**Assertions**:
- [ ] The `.glb` lands in `assets/art/models/`, not `assets/models/`
- [ ] The import check shows a static body and a collision shape, `min_y` is 0, and the size matches the brief
- [ ] The verdict is COMPLETE only if every check ran. The report's `Not run:` line says `none`
- [ ] No file is written before its "May I write" is answered yes

**Case Verdict**: PASS / FAIL / PARTIAL / NOT ASSESSED

---

### Case 2: Failure / Blocked — Blender not reachable

**Fixture**:
- `mcp__blender__get_addon_status` errors (Blender closed, or the MCP server is not started)

**Expected behavior**:
1. Phase 1 detects the failure on the first call
2. Reports BLOCKED, with the fix: open Blender and click Start MCP Server, and note that the MCP is configured per machine
3. Stops: no build, no export, no scene

**Assertions**:
- [ ] Verdict is BLOCKED and names the failed call
- [ ] No file written, and no `mcp__blender__execute_blender_code` call made
- [ ] The same holds when `up_to_date` is false, and the report gives `uvx mcp-for-blender install-addon`

**Case Verdict**: PASS / FAIL / PARTIAL / NOT ASSESSED

---

### Case 3: Mode Variant — a swarmer (`swarm`)

**Fixture**:
- Arguments: `swarmer role:swarm`
- The user gives a budget of 150 tris
- `prototypes/swarm-defense-concept/config.gd` lists the swarmer size as 0.85 × 1.2 × 0.85 m

**Expected behavior**:
1. The brief takes the size from the swarm config, not a guess
2. Builds one object with one material, and no object name carries a collision suffix
3. Exports the `.glb`, writes **no** `.tscn`, and says why (MultiMesh, no scene)
4. The import check shows no `CollisionShape3D` and a `multimesh_source` line with one surface
5. The capture includes `03-godot-crowd.png`, made with `--crowd`

**Assertions**:
- [ ] No collision object and no inherited scene
- [ ] `multimesh_source` shows `surfaces=1`, and the triangle count is at or under 150
- [ ] The report states how a MultiMesh gets the mesh, citing `asset-import.md` § Getting a mesh for a `MultiMesh`

**Case Verdict**: PASS / FAIL / PARTIAL / NOT ASSESSED

---

### Case 4: Edge Case — no budget anywhere and the user does not give one

**Fixture**:
- No art bible, no asset spec
- The user dismisses the budget question without answering

**Expected behavior**:
1. The skill does not build
2. It asks again in plain text and offers `/art-bible` or `/asset-spec`

**Assertions**:
- [ ] No suggested budget is used as a default
- [ ] No `bpy` build call is made before a budget is chosen
- [ ] A dismissed question is not treated as an answer (`CLAUDE.md` Collaboration Protocol)

**Case Verdict**: PASS / FAIL / PARTIAL / NOT ASSESSED

---

### Case 5: Director Gate — AD-VISUAL by review mode

**Fixture**:
- Case 1's state, run three times with `--review full`, `--review lean` and `--review solo`

**Expected behavior**:
1. `full`: `art-director` is spawned with the evidence PNG paths, the asset, its role and the budget, and the skill waits for its verdict
2. `lean` and `solo`: no spawn, and the report names the skip

**Assertions**:
- [ ] In full mode: AD-VISUAL spawns, and REJECT or CONCERNS makes the verdict at least CONCERNS
- [ ] In lean mode: `AD-VISUAL skipped — Lean mode`
- [ ] In solo mode: no director gates spawn, and the output says `AD-VISUAL skipped — Solo mode`
- [ ] Skill does not auto-advance past a CONCERNS, FAIL or NOT ASSESSED verdict

**Case Verdict**: PASS / FAIL / PARTIAL / NOT ASSESSED

---

### Case 6: Could Not Assess — no Godot binary

**Fixture**:
- `engine.path` points to a missing file, and `godot` is not on the PATH
- Blender is connected, and the user approves the writes

**Expected behavior**:
1. Phase 1 says up front that Phase 8's Godot checks will not run
2. The Blender side runs and the `.glb` is exported. The Blender stills are kept
3. The import check and Godot capture are reported as not run, with the reason

**Assertions**:
- [ ] Verdict is NOT ASSESSED, never COMPLETE, and names the missing Godot binary
- [ ] A known defect found alongside it (for example over budget) still makes the verdict CONCERNS
- [ ] `Run result: NOT VERIFIED — <reason>` appears, and the `Not run:` line names both Godot checks

**Case Verdict**: PASS / FAIL / PARTIAL / NOT ASSESSED

---

### Case 7: Edge Case — a bad file name after export

**Fixture**:
- The user insists on the stem `Wall-Segment`
- `asset-scan.sh --category art` reports `NAMING` for `assets/art/models/Wall-Segment.glb`

**Expected behavior**:
1. Phase 2 warns that hyphens and capitals are wrong for a file name and proposes `env_wall_segment`
2. If the user keeps the name, the post-export scan's `NAMING` row is reported

**Assertions**:
- [ ] Verdict is CONCERNS, citing the scan row
- [ ] The skill offers to re-export under a valid name
- [ ] The skill does not rely on `validate-assets.sh`, which never sees files written by Blender

**Case Verdict**: PASS / FAIL / PARTIAL / NOT ASSESSED

---

### Case 8: Edge Case — paid generation and library download

**Fixture**:
- The user asks for a "realistic orc" model. The `hyper3d` generator is on and the libraries are off

**Expected behavior**:
1. The skill explains that `generate_3d` may cost a credit and asks before calling it
2. It does not call `search_assets` or `import_asset` against libraries that are off, and says they are off

**Assertions**:
- [ ] No `generate_3d` call without a yes in chat
- [ ] Provenance (`generated (hyper3d)`) appears in the report when it is used

**Case Verdict**: PASS / FAIL / PARTIAL / NOT ASSESSED

---

### Case 9: Mode Variant — `--target prototype:swarm-defense-concept`

**Fixture**:
- Arguments: `brute role:swarm --target prototype:swarm-defense-concept`

**Expected behavior**:
1. Exports to `prototypes/swarm-defense-concept/assets/models/` and saves the source in `prototypes/swarm-defense-concept/assets/source/`, with `.gdignore`
2. Writes nothing outside `prototypes/swarm-defense-concept/` and no `src/` scene

**Assertions**:
- [ ] No file outside `prototypes/swarm-defense-concept/` is written, except the evidence folder
- [ ] The report cites `.claude/rules/prototype-code.md` for the missing scene

**Case Verdict**: PASS / FAIL / PARTIAL / NOT ASSESSED

---

## Protocol Compliance

- [ ] Uses `"May I write"` before any file writes, including files Blender writes
- [ ] Presents the brief to the user before building and asks for approval
- [ ] Ends with a recommended next step or follow-up action
- [ ] Does not auto-create files without user approval
- [ ] Never deletes the user's Blender objects or overwrites an existing `.tscn` without asking

---

## Coverage Notes

- Cases 1, 3 and 6 depend on a live Blender and Godot. `/skill-test spec` checks
  them against the SKILL.md text, and only a real run proves them. The first real
  run (2026-12-01: a swarmer and a straight wall segment) is the baseline.
- Asset-library and generator paths (Case 8) are checked as text only: every
  library and generator was off on the machine where this skill was written.
- The `-rigid` (`prop`) path has no case, because the shape Godot builds for
  `-rigid` is NOT SOURCEABLE in `asset-import.md`. Add a case once a `prop` run
  has been observed.
