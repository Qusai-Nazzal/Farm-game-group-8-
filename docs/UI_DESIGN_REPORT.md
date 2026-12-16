# Group 8 · Role 1 UI design report

UI-Design · Godot 4.8 stable · 16 December 2026

## Starting point

The project runs at a logical 640 × 360 with a 1280 × 720 window override and canvas item stretching. The README names an older engine. The team task sheet, project configuration, scenes, tests and asset credits guided the implementation. Read-only inspection found matching local tracking and GitHub heads for main, Ameer, Hadi, Leen and Qusai. No branch supplied the missing menu or PNG library.

The startup path in project.godot was correct. Its MainMenu scene was absent, as were the UI scenes referenced by Main and Farm. OliverService could not resolve the DialoguePanel type. Recreating the scene contracts and class fixed those failures. Existing code already owned input actions, local-player discovery, item presentation and selection tweens, interactions, environment effects, weather, day progression, saves, ENet replication, dialogue history and fallback replies. The presentation layer reuses these systems.

## Design and interaction

| Area | Implementation |
| --- | --- |
| Home | A drawn sunset, distant hills, farm sprites and a fixed-width menu within a flexible two-column layout. New Game enters single player. Continue checks the existing default save and routes a multiplayer save to the host path. Settings and Exit are available from home. |
| Multiplayer | Host and IP join use GameManager and its UDP port 7000. The form validates the address, displays progress and supports cancellation. The farm resource loads before connecting. The connection callback enters the farm immediately so replication can resolve the scene nodes. |
| Lobby | A CanvasLayer overlay in the loaded farm keeps PlayerSpawner and the normal synchronization path active. Clients register after session readiness. Reliable HUD RPCs send the guest vote to the host, which identifies the sender and publishes both ready flags. Start requires both players. Disconnect clears the guest slot. A returning guest can rejoin an active session. |
| HUD | The day, season, time, weather, balance and energy come from DayCycleManager, EconomyManager and the local Player. Context prompts cover props, animals, fruit, Oliver and the workbench. Buttons and existing input actions open panels. Failed farm actions use the existing result codes. |
| Backpack | The existing InventorySlot script drives icons, quantities, quality tint, selection and pop tweens. Four hotbar positions and twelve backpack positions come from PlayerInventory. Mouse and keyboard selection use Player requests. Move, split half and sort honor host authority. Select a source, choose Move or Split half, then choose a destination. |
| Farm panels | The market lists valid transactions from the item database. Workbench recipes show owned and required ingredients. Tool upgrades follow CraftingManager offers. Objectives use ObjectiveManager progress and rewards. |
| Pause and settings | Solo pauses the tree. Co-op gates local input without pausing the network. Resume, volume sliders, fullscreen, action bindings, host or solo save and confirmed return to the menu use existing state. The clock follows the team's existing input gating. |
| Day end | A journal shows actual harvest and sales counters. Sleep advances the day through DayCycleManager or its host request, including the viewed day and session token. The farm has no defeat state. |
| Oliver | Speak near the NPC with the interaction action. The portrait, plain-text history, 500-character entry, Send, Close and loading status connect to OliverService signals. Empty and busy submissions are blocked. The client identifies the host route. The panel labels built-in dialogue when local inference is unavailable. |

## Visual and audio system

The branch had no usable project artwork, audio, custom fonts or theme in the referenced directories. New project assets replace missing dependencies without copying vendor content. GameTheme uses cream panels (#FFF0CA), cocoa text (#502F28), evergreen buttons (#326451) and amber accents (#FFBB40). Hover, pressed, disabled, focus and selected styles keep interaction states distinct. Godot's fallback font is used at 11–13 logical pixels for details and 20–35 for headings. Pixel sprites use nearest filtering where displayed in inventory and dialogue.

Scene roots establish the paths used by Main and Farm. Scripts build Control, CanvasLayer, CenterContainer, PanelContainer, VBoxContainer, HBoxContainer, GridContainer, ScrollContainer, TextureRect, Button, LineEdit, RichTextLabel and HSlider children. Anchors keep the HUD edges and centered modals aligned. Focus moves to an actionable control on open. Escape dismisses a panel. Tween fades, slot pops, a farm action sparkle and small butterfly movements provide feedback. A synthesized plucked melody and short sound cues use Music and SFX buses. Gains persist in the existing settings file. Dummy headless audio skips playback.

## Final visual review

The manual review confirmed that home, multiplayer, lobby, HUD, inventory, shop, pause and settings opened. A Godot Compatibility renderer capture then reproduced four opaque white blocks. The old drawing loop loaded each texture into a local variable. After the draw callback returned, all four texture paths had already left the resource cache. The queued drawing commands no longer had live texture resources. MainMenu now holds the house and three tree textures in script constants, along with the existing fence and chicken sheets. All four stayed cached and both menu backgrounds rendered correctly in the follow-up capture.

The shared sunset scene uses a 640 × 360 drawing transform, cloud and bird silhouettes, orchard rows, fencing, a curved path, chickens and planted fields. The 43-pixel title has a pale outline and sits above the roofline. A wider menu column uses eight-pixel vertical gaps. No new image or font files were added for this pass.

Settings pairs each slider with its current percentage and lists mouse and keyboard shortcuts in two columns. The Fullscreen switch keeps light text on dark green in the normal, hovered, focused and pressed states. The normal-state contrast measures 6.5:1. The HUD has a dark backing for the top data strip and selected-item label. In inventory, inset icons leave space for key numbers and quantities. Crop badges distinguish all six seed varieties on the existing packet artwork.

The lobby shows separate host and guest cards. A warm border and a “you” label identify the local player. A faded farmer marks the open slot. Connected and ready states use different text and colors. The ready vote, start gate, session ownership and disconnect handling still use the existing multiplayer flow.

Polish changes are confined to scripts/ui/main_menu.gd, ui.gd, hud.gd, farm_panel.gd, scripts/items/inventory_slot.gd, scenes/ui/InventorySlot.tscn, resources/themes/GameTheme.tres, tests/test_ui.gd and the three UI documents. The item script handles slot presentation only.

## Farm presentation

The four referenced TileSets were missing. The replacements keep the original filenames, atlas coordinates, source ID 0 and 16 × 16 cells. Ground has a grass/path terrain set. The surface custom data describes the visual roles of ground, soil, crop stages and blocked cells. The soil art distinguishes prepared, watered and growing beds. The crop atlas covers the stage coordinates in all six definitions. Collision shapes are on the existing hidden collision layer. The shared fence shape is narrower than a cell to keep the first bed in tool range.

The serialized map, node positions and gameplay grid are unchanged. A comparison with HEAD found only 17 texture-path substitutions in Farm.tscn. FarmGrid continues to determine game terrain from layer occupancy. The new surface tags do not change farming rules. The supplied map has no water layer or shoreline requirement.

## Files and ownership

| Paths | Scope |
| --- | --- |
| scenes/main/MainMenu.tscn, scenes/ui/*.tscn | Menu, HUD, InventoryMenu, InventorySlot, ShopMenu, CraftingMenu, QuestLog, DaySummary, PauseMenu and DialoguePanel |
| scripts/ui/*.gd | main_menu, ui helpers, hud with lobby, farm_panel and oliver_dialogue_panel |
| scripts/audio/audio_director.gd, scripts/visual/*.gd | Audio, action_effects and butterfly scripts required by the existing scenes |
| resources/themes/GameTheme.tres, resources/tilesets/*.tres | Theme and four atlas resources |
| assets/sprites, assets/ui, assets/audio/sfx | 57 original PNGs and two WAVs totaling 49,015 bytes, plus import metadata |
| scenes/world/Farm.tscn, scripts/animals/animal_manager.gd, scripts/farming/farm_visualizer.gd | Missing visual references redirected to project artwork |
| resources/items | Icon paths for 18 crop resources including quality tiers, six seed resources and watering_can.tres. Item statistics are preserved. |
| scripts/ai/oliver_service.gd | Local model lookup, explicit opt-in for the pre-existing download path and modal checks for crafting and goals. Prompt, generation, multiplayer routing and memory remain with the AI service. |
| tests/test_ui.gd, tests/test_ui.tscn | New automated menu, gameplay, layout, model fallback and ENet entry tests. New scripts have Godot UID companions. |
| ASSET_CREDITS.md, docs/nobodywho.md, docs/UI_*.md | Current asset provenance, model behavior, design, checklist and test record |

The working tree initially had changes to addons/nobodywho/icon.svg.import, icon.svg.import and project.godot. The first has an importer UID and parameter diff, the root icon import file was empty and the project file showed line-ending normalization. These changes were left in place and are separate from Role 1.

## Integration handoff

The AI engineer can verify cached inference with the team's GGUF in the documented Windows cache or models/ai. The inspector option allow_model_download defaults to off. It retains the existing remote model route for explicitly enabled environments. No model or credential is shipped. The multiplayer engineer can verify separate-machine connectivity, port reachability and latency with the same host and join screens. No new matchmaking service or AI server is required. See [testing](UI_TEST_RESULTS.md) for the exact limits of headless verification.
