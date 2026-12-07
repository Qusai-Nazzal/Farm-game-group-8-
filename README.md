# Farm Game — Group 8

A cozy, top-down, 2D pixel-art farming game inspired by Stardew Valley, built with **Godot 4.7.x** (standard edition, GDScript). The game supports a full **single-player** mode and **two-player cooperative multiplayer**, plus an interactive **AI NPC** powered by a local NobodyWho model.

> This is an original student project. Stardew Valley is used only as a design reference for mood, readability, and gameplay patterns. No proprietary assets, characters, music, maps, or UI artwork are copied.

---

## Features

- **Single-player:** start and play the full farming loop offline.
- **Two-player co-op:** host-authoritative sessions over Godot ENet; shared farm, crops, time, and money.
- **Farming loop:** move, prepare soil, plant, water, grow, and harvest crops.
- **Inventory & economy:** item stacks, seeds, tools, selling, and money.
- **Data-driven content:** crops and items defined as reusable resources.
- **Day/time system:** day progression, saving, and loading.
- **AI NPC (Farmer Oliver):** local LLM chat with real game context, not invented facts.
- **Polished presentation:** consistent pixel-art UI, tile art, animations, and audio.

---

## Tech Stack

| Area | Choice |
| --- | --- |
| Engine | Godot 4.7.x, standard (non-.NET) build |
| Language | GDScript |
| Renderer | Compatibility |
| Base viewport | 640 × 360 |
| Window size | 1280 × 720 |
| Tile size | 16 × 16 px (initial target) |
| Pixel filtering | Nearest-neighbor |
| Multiplayer | Godot high-level multiplayer (ENet), host-client, max 2 players |
| AI | NobodyWho local inference with a GGUF model |
| Version control | Git + GitHub, role branches, pull requests |

---

## Repository Structure

```text
res://
├── project.godot
├── README.md
├── .gitignore
│
├── scenes/
│   ├── main/           Main.tscn, MainMenu.tscn
│   ├── world/          World.tscn, Farm.tscn, FarmHouse.tscn, Town.tscn
│   ├── player/         Player.tscn, PlayerCamera.tscn
│   ├── farming/        FarmTile.tscn, Crop.tscn, CropPlot.tscn, ...
│   ├── items/          ItemPickup.tscn, Tool.tscn, InventorySlot.tscn
│   ├── npc/            NPC.tscn, FarmerOliver.tscn, Villager.tscn
│   ├── multiplayer/    Lobby.tscn, PlayerList.tscn, ConnectionStatus.tscn
│   ├── ui/             HUD.tscn, PauseMenu.tscn, InventoryMenu.tscn, ...
│   └── effects/        DustEffect.tscn, FootstepEffect.tscn, ...
│
├── scripts/
│   ├── autoload/       GameManager, Constants, Grid, SaveManager, ...
│   ├── player/         player.gd, player_movement.gd, ...
│   ├── world/          world.gd, farm.gd, ...
│   ├── farming/        farming_manager.gd, crop.gd, ...
│   ├── items/          item.gd, inventory.gd, ...
│   ├── npc/            npc.gd, npc_dialogue.gd, ...
│   ├── ai/             ai_service.gd, ai_npc_controller.gd, ...
│   ├── multiplayer/    network_manager.gd, player_sync.gd, ...
│   ├── ui/             main_menu.gd, hud.gd, ...
│   ├── systems/        day_night_cycle.gd, economy_manager.gd, ...
│   └── utilities/      signal_bus.gd, game_helpers.gd, ...
│
├── resources/
│   ├── tilesets/
│   ├── crops/          parsnip.tres, potato.tres, carrot.tres, ...
│   ├── items/          seeds/, crops/, tools/
│   ├── characters/     player_data.tres, npc_data/
│   ├── dialogue/       npc_dialogue.tres, ai_dialogue_settings.tres
│   └── quests/         starter_quests.tres
│
├── assets/
│   ├── sprites/        player/, npc/, crops/, items/, tools/, environment/
│   ├── tilesets/       farm/, town/, interiors/
│   ├── ui/             buttons/, panels/, icons/, fonts/
│   ├── audio/          music/, sfx/, ambient/
│   └── animations/
│
├── models/
│   └── ai/             model.gguf (local only — excluded from Git)
│
└── tests/              test_player.gd, test_farming.gd, ...
```

> The folder tree is scaffolded with `.gitkeep` placeholders. Game scenes, scripts, and resources will be added by each role.

---

## Getting Started

### Prerequisites

- [Godot 4.7.x — standard edition](https://godotengine.org/download) (not the .NET build)
- Git

### Run the project

1. Clone the repository:
   ```bash
   git clone https://github.com/Qusai-Nazzal/Farm-game-group-8-.git
   ```
2. Open the folder in Godot via **Project → Import** and select `project.godot`.
3. Press **F5** to run once the main scene is configured.

> The project is currently a scaffold. `project.godot` and the autoloads will be added by the GDScript coordinator (Role 2).

---

## Team Roles

| Role | Owner | Responsibilities |
| --- | --- | --- |
| **Role 1 — UI/UX Designer** | Visual identity | Theme, screens, assets, tile art, animations, audio presentation |
| **Role 2 — GDScript Developer** | Core gameplay | Architecture, grid/data model, game loop, save/load, integration, exports |
| **Role 3 — Multiplayer Engineer** | Networking | Host/join, ENet, lobby, spawning, sync, authority, disconnect handling |
| **Role 4 — AI Integration Engineer** | AI NPC | NobodyWho setup, model selection, prompts, game context, chat integration |

---

## Integration Contracts

| Shared area | Owner | Collaborators |
| --- | --- | --- |
| Visual palette and Theme | UI | GDScript |
| Grid data and farming rules | GDScript | UI, Multiplayer |
| Player movement and game loop | GDScript | Multiplayer |
| Host/join and lobby | Multiplayer | UI |
| Player synchronization | Multiplayer | GDScript |
| AI model and prompts | AI | GDScript |
| AI dialogue interface | UI | AI |
| AI request routing in co-op | Multiplayer | AI |
| Final integration and export | GDScript (coordinates) | Everyone |

### Shared signals (agreed names)

```gdscript
signal inventory_updated
signal money_changed(new_amount: int)
signal day_changed(new_day: int)
signal time_changed(new_time: String)
signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal ai_response_received(peer_id: int, response: String)
```

---

## Co-op Rules

- Farm, crops, world time, and money are **shared**.
- Inventories are **separate per player**.
- Player positions and NPC world presence are replicated.
- NPC dialogue is routed to the requesting player.
- The **host is authoritative** and validates all important actions.
- AI output cannot directly mutate authoritative game state.

---

## Git Workflow

- `main` — protected, always buildable.
- `develop` — integration branch for pull requests.
- Role branches:
  - `feature/ui-design`
  - `feature/core-gameplay`
  - `feature/multiplayer`
  - `feature/ai-npc`

Rules: pull before starting work, use pull requests into `develop`, test before merging, and never commit `.godot/`, model files, or generated caches.

---

## Assets & Credits

- Use one consistent licensed asset family (e.g., [Sprout Lands](https://cupnooble.itch.io/sprout-lands-asset-pack) and the [Sprout Lands UI pack](https://cupnooble.itch.io/sprout-lands-ui-pack)).
- Verify each asset's license before use.
- Maintain `ASSET_CREDITS.md` with asset name, author, source URL, license, and modifications.
- Do **not** commit paid/restricted assets if their license forbids repository sharing.
- Do **not** use Stardew Valley extracted assets.

---

## References

- [Godot 4.7 documentation](https://docs.godotengine.org/en/4.7/)
- [High-level multiplayer](https://docs.godotengine.org/en/4.7/tutorials/networking/high_level_multiplayer.html)
- [TileMaps](https://docs.godotengine.org/en/4.7/tutorials/2d/using_tilemaps.html)
- [Autoloads/singletons](https://docs.godotengine.org/en/4.7/tutorials/scripting/singletons_autoload.html)
- [NobodyWho Godot docs](https://docs.nobodywho.ai/godot/)
- [NobodyWho GitHub](https://github.com/nobodywho-ooo/nobodywho)

---

## License

This project is developed for educational purposes as part of Group 8 coursework. Third-party assets remain under their respective licenses.
