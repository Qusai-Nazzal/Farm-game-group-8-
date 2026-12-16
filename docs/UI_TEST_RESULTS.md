# UI verification · 16 December 2026

Godot 4.8.stable.official.6b1d9928d on Windows, using the Desktop console executable on UI-Design, based on 820b580. Automated suites used headless mode. Visual checks used the OpenGL Compatibility renderer on an NVIDIA GeForce 940MX. No models or credentials were required.

## Final polish verification

Before the fix, a 1280 × 720 capture reproduced four white rectangles and the texture cache reported false for inn, tree_oak_large, tree_round_blossom and tree_pine_large after drawing. With retained textures, all four checks returned true. Captures of the home and multiplayer screens showed the actual sprites and planted landscape. The same render pass checked the Fullscreen switch, HUD, inventory and waiting lobby. The final mouse binding labels and crop badge were subsequently covered by layout and icon checks. Render captures were temporary and no screenshots were added to the game.

The manual session was still using UDP 7000. To avoid interrupting it, the rerun used a temporary test project pointing to the working scenes, resources and scripts. Only its autoload copy used UDP 17008. No game port, networking code or live session was changed for testing.

### Debugger investigation

The original editor counter showed 28 diagnostics. The session log available on disk was empty. A fresh rendered debug run through the menu and farm reproduced 24 GDScript warnings. The remaining four entries could not be identified from the counter alone. The UI warning was a local variable named offset shadowing CanvasLayer.offset in farm_panel.gd. Renaming it to scroll_position reduced the same run to 23 warnings, with no UI warnings or renderer errors.

| Source | Remaining warnings | Cause |
| --- | ---: | --- |
| GameManager.gd | 4 | Integer assignments to enum fields |
| signal_bus.gd | 7 | Signals declared here and used externally |
| player.gd | 3 | Shadowed position and cell names |
| farming_manager.gd | 6 | Integer division, enum assignments and unused actor parameter |
| time_manager.gd | 1 | Integer division |
| quest_manager.gd | 1 | Unused chicken_id parameter |
| oliver_service.gd | 1 | Shadowed database name |

These are outside UI ownership. No global warning settings were changed. In a separate debug scan that explicitly loads every test script, the old test drivers contribute another 25 warnings. They are excluded from the normal game count. The new UI test script emitted none.

## Results

The completed checks below total **721 passing assertions** including repeated layouts. This count does not include startup or import checks. Each passing test process exited with code 0.

| Suite | Passed | Scope |
| --- | ---: | --- |
| test_inventory.gd | 157/157 | Inventory, recipes, transaction validation |
| test_farming.gd | 87/87 | Farming, grid, day and time |
| test_multiplayer.gd | 24/24 | Off-tree multiplayer and save validation |
| test_farm_life.tscn | 22/22 | Oliver schedule, contextual fallback, props, soil and interaction dispatch |
| test_qa_save.tscn | 24/24 | Save, load, invalid saves, slots and autosave |
| test_qa_sp.tscn | 110/110 | Gameplay, keyboard events, modal exclusivity, clock, day end and interactions |
| mp_driver.tscn | 33 host + 30 client | ENet sync, replication, concurrent collection, saves, rejoin and slot operations |
| mp_probe2.tscn | 22 host + 20 client | Rain and seasonal growth, fruit dormancy, sale, crafting, day advance validation and disconnect during collection |
| mp_playthrough.tscn | 19 host + 18 client | Movement, till, plant, water, harvest, trade, craft, upgrade, Oliver offline reply and host departure |
| mp_playthrough.tscn with saved farm | 5 host + 7 client | Co-op restart and restored state |
| test_ui.tscn at 640 × 360 | 36/36 | Project logical canvas |
| test_ui.tscn at 1280 × 720 | 36/36 | Larger logical canvas |
| test_ui.tscn at 1920 × 1080 | 36/36 | Larger logical canvas |
| test_ui.tscn through Host and Join | 15 host + 12 client | Real ENet, card separation, waiting, connected, both ready, start and guest exit |
| test_ui.tscn with unavailable host | 8/8 | Address validation, timeout, actionable menu feedback |

The new single-player smoke test loads 193 project resources across assets, resources, scenes, scripts and tests. It checks panel bounds, scrolling, the Music bus gain, player data and hotbar updates, stack operations, tile metadata, collision polygons, tool reach, pause and resume, chat submission and fallback labeling, saving, menu return and Continue. It uses actual service history. It skips writing a save if a default save exists, so that run has two fewer assertions. On a machine with a local model it uses the service's existing retry cooldown to keep this specific offline test deterministic.

## Startup and integrity

- Initially reproduced the missing MainMenu scene and unresolved DialoguePanel type at OliverService line 54.
- Imported the new assets and ran standalone `--check-only --script scripts/ai/oliver_service.gd` successfully. The final project startup ran for 125 frames and exited 0.
- All 176 distinct literal resource references checked in project.godot, scenes, scripts, resources and tests existed. The runtime scan reported no missing project resources, compilation failures or invalid scene references.
- The serialized Farm scene matched HEAD after normalizing only the 17 changed texture paths and line endings. Every occupied tile had atlas data and a surface tag. Every occupied collision cell had a polygon.
- `git diff --check` passed. Git reported pre-existing line-ending warnings for project.godot and the add-on icon import.

## Issues fixed during testing

- Escape originally left inventory open on a physical-key event. Handling the configured pause action restored closing and workbench interaction.
- Loading the client farm too late lost replication paths. Loading it too early sent RPCs before connection. The client now prepares the scene, connects, then enters the ready scene from the success callback. Both menu-driven peers passed.
- Verbose settings labels overflowed the small canvas. Shorter labels fit. Scrollable recipe content is tested by its clipping window and actual scroll range.
- A full-cell replacement fence collider displaced the player targeting the first soil bed. A narrower polygon restored reach. The original two-process playthrough and save/restart passed on rerun.

## Diagnostics and limits

- Windows reported a root certificate-store read error before and after the changes. It did not block local scenes or ENet loopback. HTTPS and live model inference were not validated.
- Negative tests intentionally log duplicate/invalid recipe errors and rejected client saves. SaveService also warns when capturing a co-op save without the second player.
- The unavailable-host process returned to the menu and passed all eight checks. The final verbose run then reported two RefCounted instances with reference count zero at shutdown. The previous pass reported one. The full canvas runs and normal startup finished without that warning. The shutdown source remains unresolved.
- Headless Godot uses a dummy window and sound driver. The three sizes were set via Window.content_scale_size. Bounds and state assertions do not verify rendered artwork, monitor scaling, audio quality, fullscreen switching or manual input feel.
- Network checks used separate local processes, not separate devices. The two-player start flow was tested. A third simultaneous join was not exercised. No GGUF was present, so there is no claim of neural generation.

## Reproduction

Use PowerShell from the repository root. Use a fresh temporary APPDATA directory per independent run to isolate saves, settings and multiplayer markers. Use the same directory for both peers and for the restart of that playthrough.

```powershell
$godot = "..\Godot_v4.8-stable_win64_console.exe"
$env:APPDATA = Join-Path $env:TEMP ("farm-ui-" + [guid]::NewGuid())
& $godot --headless --import
& $godot --headless --quit-after 125
& $godot --headless --check-only --script scripts/ai/oliver_service.gd
foreach ($name in "inventory","farming","multiplayer") {
    & $godot --headless --script "res://tests/test_$name.gd"
}
foreach ($name in "farm_life","qa_save","qa_sp") {
    & $godot --headless "res://tests/test_$name.tscn"
}
foreach ($size in "640x360","1280x720","1920x1080") {
    $env:APPDATA = Join-Path $env:TEMP ("farm-ui-" + [guid]::NewGuid())
    & $godot --headless res://tests/test_ui.tscn -- "--canvas=$size"
}
& $godot --headless res://tests/test_ui.tscn -- --role=unavailable
```

Run paired scenes with `-- --role=host` followed about two seconds later by `-- --role=client` in the second process. Use test_ui.tscn, mp_driver.tscn, mp_probe2.tscn or mp_playthrough.tscn under res://tests. Wait for both peers to finish before starting the next pair on UDP 7000. For the playthrough restart append `--load=user://mp_test/play_save.json` after the role argument on both processes. Use a free test port for the unavailable-host case.
