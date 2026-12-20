# location_debug — agent and developer guide

This file is the working reference for modifying, testing, building and releasing Location Debug.
Player-facing usage lives in `README.md`.

## Identity and scope

- Mod id: `location_debug`; version/game version live in `mod.json`.
- World-space debug shapes for regions, named places, hot spots and living-world places, plus a
  per-pony AI location/goal overlay.
- Lives only under `res://mods/location_debug/`; never edit base-game files, `chat_commands`, or
  other mods. The overlay is an independent visualization and must not alter world state.
- Overlay starts off; no desktop hotkey. The debug console and optional Chat Commands are the entry
  points.
- The map status line is intentionally untouched; do not re-add map HUD hooks or overrides.

## Files and responsibilities

- `mod.json`, `changelog.txt` — metadata and release notes; both ship in the pack.
- `main.gd` — entry script, shape collection, overlay meshes/materials/labels, pony readout, and the
  optional Chat Commands API bridge.
- `ext/command_console.gd` — extends `res://world/debug/command_console.gd` to dispatch `locdebug`
  to the entry script's `command()` and append four `locdebug ... — ...` help lines; other commands
  and base `help` go through `super`.
- `scripts/build_manifest.py` — prints the tracked/untracked non-ignored runtime files; critical
  files are `mod.json` and `changelog.txt`. `ext/` is runtime; tests/tools/scripts/docs/CI/build
  files/logs/dist are excluded.
- `tools/pack.gd` — manifest-verified packer copied from the shared release pattern: packs only the
  staged runtime tree + `mod.built.json`, verifies exact file equality and import sidecars, writes a
  `.sha256`, and removes the pack if verification fails.
- `build.sh` — Godot `4.5.2`/`python3`/`git` check, stages manifest files, runs `tools/pack.gd`.
  Default output is `dist/location_debug-<version>.pck` + `.sha256`; `--out FILE.pck` is supported.
- `.github/workflows/build.yml` — minimal CI matching `chat_commands`: build, verify checksum,
  upload branch artifacts, and create a GitHub Release from `v*` tags.
- `tools/lab.gd`, `lab.sh` — manual Horseville lab (`--mod-src`, skips opening, turns overlay on,
  prints status via `command("")`, dumps loaded ponies, saves `user://location_debug_lab.png`).
  `lab.sh` stashes an installed pack while running from source and restores it on exit.
- `tests/test_main.gd` — headless unit/integration tests for geometry, shapes, labels, materials,
  current selection, map-status removal, the new command grammar/invariants, and the Chat Commands
  subcommand tree/callbacks (`LOCATION_DEBUG_PASS`).
- `tests/test_console.gd` — headless console extension grammar/help/forwarding test; when new
  `chat_commands` is active it also checks `/locdebug` subcommand execution, nested completion,
  recursive `/help`, and source hints. With old/unsupported `chat_commands` it verifies legacy
  help-derived forwarding instead; without it, it prints a SKIP after the console checks.
- `README.md`, `AGENTS.md` — player and developer documentation (not shipped).

## Shape and rendering invariants

- **Shape representation:** entries hold `shapes`, world `bounds`, `label_pos`, `color`, `label`,
  `kind`, `priority`, `label_radius`, `selectable`, `label_color`. Shape types:
  - `box`: `{"type":"box", "xf": Transform3D, "aabb": local AABB}`. Corners are transformed by `xf`;
    containment transforms the query point into local space; volume uses `aabb.get_volume() *
    abs(determinant(basis))`.
  - `ring`: `{"type":"ring", "center": Vector3, "radius": float, "min_y": float, "max_y": float}`.
    World-space horizontal circle with a camera-facing vertical ring sharing center/radius
    (sphere scaffold). `min_y`/`max_y` remain the vertical containment range.
- **Game representations to mirror:**
  - Regions: `WorldLayout.footprint()` is a world-XZ axis-aligned `Rect2`.
  - Houses: `HouseInterior.floors` are local `Rect2`s with local `floor_y`/`_ceiling_y`; use the
    house `global_transform` and emit one oriented box per local floor rect so rotation/scale and
    wings are preserved.
  - Landmarks/town buildings: `PlaceDirectory` stores scene `Node3D`s, not boxes; compute visual
    bounds in the node's local frame and transform by `global_transform`. Cache local bounds only.
  - Hot spots: `MapLayers.hot_spots` stores zone-local `pos: Vector2`, `radius`, `kind`; transform
    with the navigation `_content.to_global(Vector3(pos.x, 0, pos.y))` exactly like
    `walk_grid_service`. Use exact stored radius (scaled by frame) and a label from `name` or
    `id.replace("_", " ")`.
  - Living-world places: `LivingWorld.state.places` stores world `position`, `radius`, tags,
    `enabled`; use exact position/radius, never clamp radii. `region:anchor:<pony>` records are
    created by the game at first-discovery actor position and never moved, so an anchor outside a
    house is genuine save data. `house:*` records with `enabled=false` are inactive/unloaded: keep
    them visible (muted, ` (inactive)` suffix, non-selectable) as debug truth.
- **Current location:** choose the smallest containing shape volume (tie: closest center); skip
  entries with `selectable=false`; highlight the whole winning entry only in the separate highlight
  mesh (`HIGHLIGHT_WIDTH`, `COLOR_CURRENT`) drawn last with green label priority.
- **Materials:** ordinary geometry is unshaded, vertex-coloured, double-sided, depth-tested,
  `TRANSPARENCY_ALPHA` at `0.5` albedo alpha; labels are x-ray `Label3D`s. Highlight material is
  separate, x-ray, effective alpha `1.0`, higher render priority. Create fresh `ImmediateMesh`
  objects each rebuild and assign after building (assigning an empty pre-built mesh failed to draw
  in-game previously).
- **Labels:** place/current labels use `LABEL_FONT` (36); pony info labels only use
  `PONY_LABEL_FONT` (26) with outline `8` and collision rect sizing by font size. Pony lines clip
  at `PONY_LINE_CHARS` (64); navigator lines put `[STATE]` before destination.

## Command grammar and invariants

- Console/chat grammar (`main.gd` `command()` and the Chat Commands bridge):
  - `locdebug` (no arguments) — report status only; never toggle the overlay.
  - `locdebug true|false` — enable or disable the overlay, then report status. `true` requires an
    open world (`No world is open.`); `false` always reports status. Extra tokens return usage.
  - `locdebug layer <boxes|places|regions|spots|life|goals|labels>` — toggle that one layer
    only and report status. Layer flags (`_show_boxes`, `_layer_places`, `_layer_regions`,
    `_layer_spots`, `_layer_life`, `_show_goals`, `_show_labels`) are independent: toggling a
    layer never enables or disables the overlay and never changes another flag. `_show_boxes` is
    the master visibility switch only while drawing (`_collect_boxes` returns empty); do not
    reintroduce the old hidden coupling that forced boxes back on.
  - `locdebug radius <metres>` — validate a finite float, clamp to `MIN_RADIUS`..`MAX_RADIUS`
    (10–2000), rebuild if enabled and the overlay exists, and report `Radius N m.` plus status.
    Missing/non-numeric/non-finite values return `USAGE_RADIUS` without changing the radius.
  - `locdebug dump [pony]` — requires a world; no argument (or `*`, the chat all sentinel) lists
    every loaded pony, otherwise filter by id, name, node name or name substring.
  - Old syntax (`status`, `toggle`, `on|off`, `set layer|radius`, flat layer names) is rejected
    with `USAGE`; do not re-add those aliases. Extra tokens return usage too.
- `ext/command_console.gd` forwards the raw remainder after `locdebug` to `main.gd` `command()` and
  appends four `locdebug ... — ...` help lines (root `[true|false]`, `layer`, `radius`, `dump`)
  so old Chat Commands' legacy help parser still groups and forwards raw `/locdebug` arguments.
  Other console commands and base `help` pass through via `super`.

## Optional Chat Commands bridge

- Never add `"chat_commands"` to `mod.json` `depends` and never preload its files at compile time;
  Location Debug must load and work without Chat Commands.
- `_register_chat_command()` runs in `_ready()`, checks `Mods.is_active("chat_commands")`,
  `Mods.api_of("chat_commands") >= 1`, `ResourceLoader.exists("res://mods/chat_commands/api.gd")`,
  and dynamically checks that `res://mods/chat_commands/argument.gd` exposes `SUBCOMMAND` in its
  script constants. The precheck keeps old Chat Commands from receiving an invalid definition and
  emitting a warning. It then loads the API dynamically and calls
  `register_command("location_debug", "locdebug", Callable(self, "_chat_status"), _chat_command_tree(), CHAT_HELP)`.
  Registration fails quietly when Chat Commands is absent, disabled, old/unsupported, or missing the
  API; log registration success only after `register_command` returns true.
- Flat subcommand schema (`_chat_command_tree()`): Chat Commands does not allow optional regular
  arguments before a subcommand, so the optional boolean is represented by `true`/`false` branch
  tokens alongside the named branches:
  - Root arg: `{"name":"action","type":"subcommand","default":"","subcommands":{...}}`. Root
    callable `_chat_status()` (zero args) returns status for bare `/locdebug`.
  - `true`, `false`: zero-arg callables `_chat_on`, `_chat_off`.
  - `layer` -> callable `_chat_layer`, args
    `[{"name":"layer","type":"choice","choices":LAYER_CHOICES}]` where `LAYER_CHOICES` is
    `boxes|places|regions|spots|life|goals|labels`.
  - `radius` -> callable `_chat_radius`, args `[{"name":"metres","type":"number"}]`.
  - `dump` -> callable `_chat_dump`, args `[{"name":"pony","type":"pony_id","default":"*"}]`.
    Chat Commands accepts `"*"` as a non-empty pony_id default and only resolves typed tokens;
    `_command_dump` treats `CHAT_DUMP_ALL = "*"` as no filter (dump all loaded ponies).
- All branch callbacks call the same handlers as the console parser (`_command_enabled`,
  `_toggle_layer`, `_set_radius`, `_command_dump`). Keep `CHAT_HELP` describing the tree; keep old
  flat action/value bridge code and nested `set` branch removed.
- Fallback: `ext/command_console.gd` remains the universal interface and supports the exact same
  new grammar without Chat Commands. Old Chat Commands (predating subcommands) does not accept the
  bridge and parses the four `help` lines as a legacy command that forwards raw arguments to the
  console extension; `/locdebug` status/true/false/layer/radius/dump all still work through the
  console fallback. Do not break unknown/other console commands.
- Bridge tests: `tests/test_main.gd` inspects the subcommand tree keys, callables, layer choices,
  and pony default sentinel; `tests/test_console.gd` gates new assertions on registration acceptance
  (`_chat_registered` and `is_registered("locdebug")`), checks branch/nested/layer/pony completion,
  `/help locdebug`, and source hints on new Chat Commands, then verifies legacy `parse_help`
  forwarding/completion on old Chat Commands. Do not hardcode source-hint truncation: current
  Chat Commands shows `location_debug` (20-char hint cap), old packs show a truncated `location…`,
  and legacy shows `legacy`.

## Base-game and mod rules

- Follow `mods/AGENTS.md`: Godot 4.5.2 GDScript, tabs, snake_case, UPPER_SNAKE_CASE, no
  `class_name`, preloads by `res://` path, no `.uid` files or `uid://` dependencies, optional nodes
  checked with `is_instance_valid`/`has_method`/`"prop" in node`, no base-file edits, no network
  calls or external file I/O from the mod.
- Keep `_process` lightweight (rebuild at most every `INTERVAL` = 0.25 s; label/collision work is
  bounded by `MAX_LABELS` and `PONY_NEAR_METRES`). Fail quietly when game internals are missing.
- `.gdlintrc` excludes `.git`, `.godot`, `tests`, `tools`, `dist`, `sources`, `assets`.

## Development workflow

Run Godot from the mod root (`--path ../..` points at the game project) or the repo root with paths.

### Checks

```sh
gdlint *.gd ext/*.gd tests/*.gd tools/*.gd
python3 scripts/build_manifest.py .
./build.sh
./build.sh --out /tmp/location_debug.pck
sha256sum -c dist/location_debug-*.pck.sha256
XDG_DATA_HOME=/tmp/xdg-locdebug godot --headless --xr-mode off --path ../.. --script res://mods/location_debug/tests/test_main.gd
XDG_DATA_HOME=/tmp/xdg-locdebug godot --headless --xr-mode off --path ../.. --script res://mods/location_debug/tests/test_console.gd -- --mod-src location_debug
```

- `build.sh` stages only manifest-listed runtime files; dev files never ship. It does not need to
  move `.git`/tests/tools aside. The manifest uses `git ls-files --cached --others --exclude-standard`,
  so new runtime files must be unignored (and committed before release).
- Test the built pack in an isolated profile (`XDG_DATA_HOME=...`) to avoid unrelated mods in the
  default profile. Useful game flags: `--bundled-dir /tmp/empty_bundled`, `--mod-src location_debug`.
- For pack smoke tests, copy `dist/location_debug-<version>.pck` to
  `$XDG_DATA_HOME/home-equestria-public/mods/location_debug.pck` and run
  `res://tools/modding/list_mods_probe.gd` or `tests/test_console.gd`.
- To verify the optional bridge, build the working-tree `chat_commands` pack without touching its
  repo (`cd ../chat_commands && XDG_DATA_HOME=/tmp/opencode/xdg-chatbuild ./build.sh --out /tmp/opencode/chat_commands-subcommands.pck`),
  copy it as `chat_commands.pck` into an isolated profile's `home-equestria-public/mods/`, and run
  `tests/test_console.gd` there; it then runs the new subcommand integration assertions. Test the
  old `mods/chat_commands/dist/chat_commands-1.0.0.pck` in another profile for the legacy fallback
  branch. Without Chat Commands, the test prints a SKIP and verifies the console fallback.
- Lab: `./lab.sh` (needs a display; use `DISPLAY_DRIVER=wayland|x11` if needed). Screenshot path is
  `user://location_debug_lab.png`; logs go to `last-run.log`. The lab does not exit on timeout if
  run with a timeout wrapper; that is expected.

### Manual checks worth repeating

- Bare `locdebug` shows status without toggling; `locdebug true|false` enables/disables; no desktop
  hotkey exists. `locdebug layer ...` toggles one layer without enabling the overlay or forcing
  boxes back on; `locdebug radius N` clamps 10–2000; `locdebug dump [pony]` lists/filters; old
  `status`/`toggle`/`on|off`/`set ...`/flat layer syntax returns usage.
- Rotated houses/landmarks follow their scene/floor transforms; regions stay axis-aligned.
- Hot spots and living-world places show two-ring scaffolds at stored positions/radii; inactive
  house records are muted/labelled `(inactive)` and never become the green current shape.
- Current shape highlights green through terrain; labels stay readable; map status keeps the
  game's normal coordinates.
- With new Chat Commands enabled: `/locdebug` shows status, `/locdebug true|false`, `/locdebug
  layer ...`, `/locdebug radius 40`, `/locdebug dump [pony]` work; autocomplete suggests
  `true|false|layer|radius|dump`, layer choices, and pony ids; `/help locdebug` shows the
  subcommand tree; the source hint starts with `location` (not `legacy`). With old Chat Commands,
  the legacy console fallback still handles the same commands.

## Git, release and CI

- Git identity used for this repo: `rumpcrusader <rump@example.com>` (matches `chat_commands`).
- Origin URL uses the same SSH host alias as `chat_commands`:
  `git@github-horsefucker:rumpcrusader/location_debug.git` (alias maps to `github.com` with
  `~/.ssh/id_ed25519_rumpcrusader`). Default branch is `master`, tracking `origin/master`.
- Do not push or tag unless the maintainer asks. Commit locally and keep the working tree clean.
- Version `1.0.0` lives in `mod.json`; `changelog.txt` starts with `v1.0.0`. For a release, bump
  `mod.json.version`, prepend a `vX.Y.Z` changelog section, commit, then push the default branch and
  an annotated tag `vX.Y.Z`. The workflow builds, verifies checksums, and publishes a GitHub Release
  with `dist/*.pck` and `dist/*.pck.sha256`; branch pushes upload artifacts instead.
