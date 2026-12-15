# Group 8 --- Godot Multiplayer Farming Game

## Team roles, tasks, resources, assets, packages, and integration guide

**Project:** Stardew Valley-inspired 2D farming game\
**Engine:** Godot 4.7.x (standard, non-.NET build)\
**Team:** Group 8 --- four roles\
**Game modes:** Single-player and two-player cooperative multiplayer\
**AI:** Local AI NPC using NobodyWho\
**Renderer:** Compatibility\
**Status:** Team implementation specification

------------------------------------------------------------------------

# 1. Project vision and shared decisions

The goal is to create a cozy, top-down, pixel-art farming game inspired
by the visual language and gameplay conventions of Stardew Valley. The
project must support both:

1.  **Single-player:** one player runs a farm locally, without needing a
    network connection.
2.  **Two-player co-op:** a host creates a session and a second player
    joins. Both players share the same farm and world state.

Stardew Valley is a reference for mood, readability, layout, and
gameplay patterns. Do not copy its proprietary artwork, characters,
music, UI artwork, maps, or other protected content. Use original work
or assets whose licenses permit the intended use.

## 1.1 Shared project baseline

  -----------------------------------------------------------------------
  Area                                Team decision
  ----------------------------------- -----------------------------------
  Engine                              Godot 4.7.x, standard edition

  Renderer                            Compatibility

  Game                                2D top-down farming/life simulation

  Visual direction                    Cozy pixel art, Stardew
                                      Valley-inspired

  Base viewport                       640 × 360

  Initial window size                 1280 × 720

  Pixel filtering                     Nearest-neighbor

  Tile size                           16 × 16 pixels as the initial
                                      target

  Multiplayer                         Two players maximum

  Network model                       Host-client using Godot ENet
                                      high-level multiplayer

  AI                                  NobodyWho local inference with a
                                      GGUF model

  Version control                     GitHub, role-specific branches,
                                      pull requests

  Initial target export               Windows; test Web only if required
                                      and compatible
  -----------------------------------------------------------------------

**Important:** Treat the resolution and tile size as initial project
decisions, not immutable engine requirements. Before importing a large
asset pack, verify its native tile size and confirm that all chosen
packs are visually compatible. Do not resize pixel art casually; use
integer scaling where possible.

## 1.2 Game-mode behavior

### Single-player

-   The game must launch and be playable without starting a network
    session.
-   The local player owns the game state.
-   Farming, inventory, time, money, saving, and NPC interaction work
    locally.
-   The AI NPC runs locally through NobodyWho, subject to the computer's
    available resources.

### Two-player co-op

-   Player 1 hosts the game and acts as the authoritative server.
-   Player 2 joins the host.
-   Both players appear in the same farm world.
-   Both can move, plant, water, and harvest.
-   Both see the other player's movement and relevant actions.
-   Farm crops, world time, and shared money are synchronized.
-   Recommended initial economy rules: shared farm money and separate
    player inventories.
-   Host validates important actions and owns authoritative world state.
-   Handle client disconnects and host shutdown gracefully.

For an initial classroom/demo build, LAN/IP joining is sufficient unless
the course explicitly requires public matchmaking or an online backend.
Do not promise internet matchmaking, NAT traversal, or a persistent
dedicated server unless those are separately implemented.

------------------------------------------------------------------------

# 2. Role 1 --- UI/UX Designer

**Owner:** Visual identity, screens, assets, tile art, UI scenes,
animation, and audio presentation.

**Main objective:** Deliver a coherent, polished, Stardew
Valley-inspired visual experience inside Godot. Deliver actual Godot
scenes and resources, not only mockups.

## 2.1 Visual identity and design system

Establish one shared visual style before creating individual screens.

### Recommended starting palette

  Purpose         Color name      Hex
  --------------- --------------- -----------
  Main foliage    Forest green    `#416B3B`
  Grass           Grass green     `#83B65A`
  Highlights      Light green     `#B3D58A`
  UI frame        Wood brown      `#87502F`
  UI outline      Dark wood       `#51321F`
  UI background   Warm cream      `#F4E2B8`
  Accent          Golden yellow   `#E5B84D`
  Soil            Earth brown     `#A36B46`
  Water           Soft blue       `#6BB8D2`

These are a starting palette. The designer should test colors against
the selected assets and maintain readable text contrast.

### Required design-system deliverables

-   One pixel-art font, with a fallback font if needed.
-   Shared Godot Theme resource: `GameTheme.tres`.
-   Reusable button styles: normal, hover, pressed, disabled, focused.
-   Reusable panel and window styles.
-   Inventory slot and item icon conventions.
-   Consistent margins, spacing, borders, and text sizes.
-   UI icons that match the selected art pack.
-   A short visual style guide with screenshots and color/font
    references.

## 2.2 Asset selection and preparation

Use one primary asset family wherever possible. Mixing unrelated packs
can make the game look inconsistent.

### Recommended starting resources

  ---------------------------------------------------------------------------------------------------
  Resource                Intended use            Link
  ----------------------- ----------------------- ---------------------------------------------------
  Sprout Lands asset pack Characters, crops,      https://cupnooble.itch.io/sprout-lands-asset-pack
                          terrain, trees, farm    
                          objects                 

  Sprout Lands UI pack    Panels, buttons,        https://cupnooble.itch.io/sprout-lands-ui-pack
                          inventory/UI elements   

  Kenney Tiny Town        Optional buildings and  https://kenney.nl/assets/tiny-town
                          environmental props     

  OpenGameArt             Additional licensed     https://opengameart.org/
                          art/audio if needed     

  itch.io game assets     Additional pixel-art    https://itch.io/game-assets
                          packs; check each       
                          license                 
  ---------------------------------------------------------------------------------------------------

### Asset categories to prepare

-   Player character sprites and directional animations.
-   NPC portraits and world sprites.
-   Grass, dirt, water, paths, cliffs/edges if required.
-   Hoe, watering can, axe, seeds, crops, harvest icons.
-   Crop growth stages: seed/soil, sprout, growing, mature.
-   Trees, rocks, fences, flowers, signs, and decorations.
-   Farmhouse, storage, and other required buildings.
-   UI panels, buttons, inventory slots, item icons, cursor/selection
    graphics.
-   Sound effects and music, if included.

### Asset rules

-   Verify each asset's license before use.
-   Keep a `CREDITS.md` or `ASSET_CREDITS.md` with asset name, author,
    source URL, license, and modifications.
-   Do not commit paid or restricted assets if the license does not
    permit repository sharing.
-   Do not use Stardew Valley extracted assets.
-   Preserve original pixel-art dimensions and transparency.
-   Use nearest filtering; avoid blur and non-integer scaling.

## 2.3 Screens to create

Create the following scenes in Godot. The exact scene names can be
agreed with the GDScript developer before implementation.

  -----------------------------------------------------------------------
  Screen                              Required elements
  ----------------------------------- -----------------------------------
  Main menu                           Game logo/title, New Game,
                                      Continue, Multiplayer, Settings,
                                      Exit

  Game mode / multiplayer menu        Single-player, Host Game, Join
                                      Game, back button

  Host/join screen                    IP address input, port if exposed,
                                      connect/host buttons, status and
                                      error labels

  Lobby                               Player slots (maximum 2), player
                                      names/IDs, connection status, ready
                                      state, start button

  Gameplay HUD                        Day, season, time, weather, money,
                                      energy/health if used, selected
                                      tool, inventory hotbar

  Inventory                           Item grid, item icons, quantities,
                                      selection, close button

  Pause menu                          Resume, Settings, Return to Main
                                      Menu

  Settings                            Music volume, sound volume,
                                      controls, display options that are
                                      actually supported

  AI NPC dialogue                     NPC portrait/name, conversation
                                      history, message input, send
                                      button, loading/error state

  Day/results screen                  Harvest summary, earnings, day
                                      progression, continue button
  -----------------------------------------------------------------------

A traditional "Game Over" screen is not essential for a cozy farming
game. A day-end summary is a more suitable option unless the team
designs a failure condition.

## 2.4 Farm TileSet and map presentation

Prepare the visual TileSet and a sample farm map using Godot `TileSet`
and `TileMapLayer`.

Recommended layer arrangement:

``` text
FarmMap
├── GroundLayer
├── SoilLayer
├── WaterLayer
├── DecorationLayer
├── BuildingLayer
└── CollisionLayer
```

Include: - Grass terrain and transitions. - Dirt and tilled soil. -
Water and shoreline transitions if needed. - Paths and farm
boundaries. - Fences and decorative props. - Buildings and
collision-aware objects. - Crop visuals or designated crop placement
positions.

The UI designer owns visual tile art, terrain presentation, atlas
organization, and visual map composition. The GDScript developer owns
grid data, planting rules, crop state, and interaction logic. Agree on
tile size and coordinate conventions together.

## 2.5 Animation and visual feedback

Use: - `AnimatedSprite2D` for sprite-sheet character/crop animation. -
`AnimationPlayer` for UI transitions and multi-property animations. -
`Tween` for simple movement, fades, and feedback. - `GPUParticles2D` or
`CPUParticles2D` for simple effects if appropriate.

Create: - Character idle and walking animations. - Tool-use animations
if assets support them. - Planting/watering/harvesting feedback. - Crop
growth-stage visuals. - Button hover/pressed feedback. - Inventory
selection feedback. - Dialogue open/close transitions. - Simple
reward/coin feedback.

## 2.6 Audio presentation

Select properly licensed: - Button click/hover sounds. - Planting,
watering, and harvesting sounds. - Item pickup sounds. - UI open/close
sounds. - Background music or ambient loops.

Keep volume controls connected to the actual audio buses. Do not use
copyrighted game music.

## 2.7 Godot implementation guidance

Recommended node types: - `CanvasLayer` for gameplay HUD. - `Control`
for menus and interface roots. - `MarginContainer`, `VBoxContainer`,
`HBoxContainer`, and `GridContainer` for responsive layouts. -
`NinePatchRect` for scalable pixel-art panels. - `TextureButton` for
image-based buttons. - `TextureProgressBar` for energy or progress. -
`RichTextLabel` for formatted dialogue. - `LineEdit` or `TextEdit` for
chat input. - `AnimationPlayer` for UI animations. - `TileMapLayer` and
`TileSet` for the farm.

Prefer containers and anchors over manually positioning every control.
Test at the target viewport and window size.

## 2.8 UI role folder ownership

``` text
assets/
├── characters/
├── crops/
├── tilesets/
├── ui/
├── icons/
├── fonts/
└── audio/

scenes/
└── ui/
    ├── MainMenu.tscn
    ├── ModeSelect.tscn
    ├── HostJoin.tscn
    ├── Lobby.tscn
    ├── GameplayHUD.tscn
    ├── Inventory.tscn
    ├── PauseMenu.tscn
    ├── Settings.tscn
    ├── AIChatWindow.tscn
    └── DaySummary.tscn

resources/
├── themes/
│   └── GameTheme.tres
└── tilesets/
    └── FarmTileSet.tres
```

## 2.9 UI role acceptance criteria

-   All agreed screens exist as working Godot scenes.
-   Visual style is consistent across screens.
-   The farm TileSet and sample map render correctly.
-   Player/crop/UI assets are imported with correct filtering.
-   HUD displays values supplied by game scripts.
-   Host/join and lobby screens expose signals for the multiplayer
    engineer.
-   AI dialogue screen exposes signals for the AI engineer.
-   UI works in single-player and two-player modes.
-   UI scales and remains readable at the agreed resolution.
-   Asset credits and licenses are documented.

------------------------------------------------------------------------

# 3. Role 2 --- GDScript Developer

**Owner:** Core gameplay, code architecture, grid/data model, game loop,
save/load, UI integration, project integration, and exports.

**Main objective:** Build a reliable single-player farming game first,
then provide clean interfaces for multiplayer and AI integration.

## 3.1 Project setup and shared architecture

Create the Godot project using the agreed version and renderer. Set
up: - Compatibility renderer. - Base viewport and window size. -
Nearest-neighbor texture filtering. - Input Map actions. - Git
repository and `.gitignore`. - Main scene and project run
configuration. - Shared folder structure. - Autoloads/singletons, agreed
with the team.

### Recommended initial project structure

``` text
res://
├── addons/
│   └── nobodywho/
├── assets/
│   ├── characters/
│   ├── crops/
│   ├── tilesets/
│   ├── ui/
│   ├── icons/
│   ├── fonts/
│   └── audio/
├── scenes/
│   ├── main_menu/
│   ├── farm/
│   ├── player/
│   ├── npc/
│   ├── ui/
│   └── multiplayer/
├── scripts/
│   ├── core/
│   ├── player/
│   ├── farming/
│   ├── inventory/
│   ├── npc/
│   ├── ui/
│   ├── multiplayer/
│   └── ai/
├── resources/
│   ├── themes/
│   ├── tilesets/
│   ├── items/
│   ├── crops/
│   └── data/
├── models/
│   └── README.md
├── docs/
├── project.godot
├── README.md
├── AGENTS.md
└── CREDITS.md
```

The `models/` folder is only a local location/documentation placeholder.
Actual model files must be excluded from Git unless the team explicitly
decides otherwise and has permission to distribute them.

## 3.2 Autoloads and ownership

Agree on singleton names before other members build against them.

  -----------------------------------------------------------------------
  Autoload                Responsibility          Primary owner
  ----------------------- ----------------------- -----------------------
  `GameManager.gd`        Current mode, game      GDScript
                          state, scene            
                          transitions             

  `Grid.gd`               Farm-cell data and grid GDScript
                          queries                 

  `SaveManager.gd`        Save/load operations    GDScript

  `NetworkManager.gd`     Network session and     Multiplayer
                          player connection state 

  `AIService.gd`          NPC model/chat service  AI
  -----------------------------------------------------------------------

The GDScript developer coordinates registration and integration. Each
specialist owns the implementation of their service. Avoid creating
duplicate autoloads for the same responsibility.

## 3.3 Input Map

Create and document input actions. Suggested keyboard defaults:

  Action             Default
  ------------------ -------------------
  `move_up`          W / Up
  `move_down`        S / Down
  `move_left`        A / Left
  `move_right`       D / Right
  `interact`         E
  `use_tool`         Left mouse button
  `open_inventory`   I
  `pause_game`       Esc
  `open_npc_chat`    E near an NPC

For the networked co-op mode, each player is a separate network peer. Do
not assume that both players need separate keyboard bindings on one
computer. If local split-screen or same-device co-op is added later,
introduce separate `p1_` and `p2_` actions or controller assignments.

## 3.4 Player and farming mechanics

Implement the gameplay loop: 1. Player movement and collision. 2. Facing
direction and interaction target. 3. Tile/grid coordinate conversion. 4.
Tool selection and tool use. 5. Soil preparation. 6. Seed planting. 7.
Watering. 8. Crop growth. 9. Harvesting. 10. Item pickup. 11. Inventory
changes. 12. Selling and money changes, if selling is part of the game.

The farm grid must be the source of truth for cell state. TileMap
visuals should display the state, not become the only place where game
data exists.

Example conceptual cell data:

``` gdscript
{
    "tilled": true,
    "crop_id": "carrot",
    "growth_stage": 1,
    "watered_today": true
}
```

Use a consistent data model and validate every state transition. Do not
let UI scripts directly change crop state.

## 3.5 Data-driven crops and items

Keep crop and item definitions out of duplicated gameplay code. Use
custom Resources, JSON, or another agreed data format.

Example crop definition:

``` text
Carrot
- id: carrot
- display_name: Carrot
- seed_item_id: carrot_seed
- growth_days: agreed value
- sell_price: agreed value
- growth_stage_sprites: asset references
```

The values above are design data to be decided by the team, not assumed
game balance.

Create definitions for: - Seeds. - Crops. - Tools. - Harvested items. -
Inventory stack limits. - Purchase/sale values. - Growth stages and
durations.

## 3.6 Single-player game loop first

Build and test this flow before adding networking:

``` text
Main Menu
   ↓
New Game / Continue
   ↓
Create or Load Farm
   ↓
Spawn Player
   ↓
Farm / Inventory / NPC interaction
   ↓
End Day / Save
   ↓
Continue or Return to Menu
```

Implement: - New game. - Continue. - Scene transitions. - Day/time
progression. - Crop growth progression. - Inventory and money. -
Save/load. - Pause and resume. - Return to menu.

Use `FileAccess` and `ConfigFile` where appropriate. Validate loaded
data and handle missing or outdated save files.

## 3.7 UI integration contract

Provide signals and public methods so the UI designer can connect
screens without needing to know internal game logic.

Potential signals:

``` gdscript
signal inventory_updated
signal money_changed(new_amount: int)
signal day_changed(new_day: int)
signal time_changed(new_time: String)
signal energy_changed(new_value: float)
signal game_paused
signal game_resumed
```

Agree on the final signal names and argument types with the UI designer
before both sides implement against them.

## 3.8 Multiplayer integration

Work with the multiplayer engineer to ensure: - The same farming
functions can be called by single-player and host-authoritative
multiplayer flows. - Gameplay state is not duplicated between a
local-only implementation and a network implementation. - Important
actions can be validated by the host. - Save/load behavior is compatible
with the host's authoritative world state. - Player-specific inventories
are kept separate if that is the agreed rule.

The multiplayer engineer owns network transport and RPC behavior. The
GDScript developer owns core game rules and data structures.

## 3.9 Integration, testing, and exports

-   Review pull requests and resolve integration conflicts.
-   Keep the main branch buildable.
-   Verify all autoloads and scene references.
-   Test fresh project import.
-   Test single-player from a clean save.
-   Test saving and loading.
-   Test Windows export early.
-   Coordinate a two-instance multiplayer test.
-   Document known issues and export steps.

## 3.10 GDScript role acceptance criteria

-   Single-player can be started and played through the core farming
    loop.
-   Movement, planting, watering, growth, and harvesting work.
-   Grid state is separate from visual tile rendering.
-   Inventory and item data are reusable.
-   Save/load works and handles invalid/missing files.
-   UI is connected through agreed signals/methods.
-   Multiplayer and AI specialists can use documented interfaces.
-   The project imports and runs from a clean checkout.
-   A test export is produced early and the final export is verified.

------------------------------------------------------------------------

# 4. Role 3 --- Multiplayer Engineer

**Owner:** Host/join, ENet networking, lobby, player spawning,
synchronization, authority, disconnect handling, and multiplayer tests.

**Main objective:** Make two players cooperate in one farm while
preserving a fully functional offline single-player mode.

## 4.1 Architecture decision

Use Godot's high-level multiplayer API with `ENetMultiplayerPeer`.

Initial architecture: - Player 1 hosts and is the server. - Player 2
joins as a client. - Maximum two players. - Host is authoritative for
shared farm state. - The host validates planting, watering, harvesting,
money, and world-time changes. - Clients send requests; host applies
valid changes and replicates results.

A dedicated server, matchmaking service, accounts, cloud saves, and
public lobby browser are out of scope unless explicitly added to the
assignment.

## 4.2 Host/join and lobby

Implement: - Create host session. - Join using host IP and agreed
port. - Validate connection input. - Display connection status. - Show
connected player slots. - Handle maximum player count. - Handle
connection failure. - Handle disconnect. - Provide return-to-menu
behavior. - Start the farm after the lobby requirements are met.

Coordinate with the UI designer on scene names, signals, and expected
status messages.

## 4.3 Player spawning and identity

Implement: - Unique peer IDs. - Spawn one player for each connected
peer. - Assign correct ownership/input authority. - Remove a
disconnected player's character. - Avoid two clients controlling the
same player. - Ensure the host's local player also works.

Use `MultiplayerSpawner` where it fits the scene design. Confirm spawn
paths and authority behavior in two running instances.

## 4.4 Player and world synchronization

Use `MultiplayerSynchronizer` for suitable replicated properties and
RPCs for validated actions.

Synchronize: - Player position and movement state. - Player
facing/animation state where needed. - Relevant tool-use feedback. -
Shared crop and soil state. - World day/time. - Shared money. - Relevant
world objects.

Do not blindly synchronize every variable. Decide which peer owns each
piece of state and replicate only what is needed.

## 4.5 Authoritative farming action flow

Example: planting a seed.

``` text
Client selects a seed and target cell
             ↓
Client sends planting request to host
             ↓
Host checks:
- Is the player allowed to act?
- Is the cell inside the farm?
- Is the soil prepared?
- Is the cell empty?
- Does this player have the seed?
             ↓
Host updates authoritative grid and inventory
             ↓
Host replicates the accepted result
             ↓
Both players see the same planted crop
```

Apply the same pattern to watering, harvesting, selling, and other
shared state changes.

Never trust a client-provided price, inventory count, crop growth stage,
or money value without host-side validation.

## 4.6 Co-op rules to implement

Recommended initial rules:

  -----------------------------------------------------------------------
  Feature                             Rule
  ----------------------------------- -----------------------------------
  Farm                                Shared

  Crops and soil                      Shared

  Day and time                        Shared

  Money                               Shared

  Inventory                           Separate per player

  Player positions                    Replicated

  NPC world presence                  Shared

  NPC dialogue                        Routed to the requesting player

  AI-generated farm changes           Not allowed directly; host
                                      validates any game action
  -----------------------------------------------------------------------

If the team chooses different rules, document them before coding.

## 4.7 AI NPC networking

Coordinate with the AI engineer.

Recommended initial flow: 1. A player opens the NPC dialogue. 2. That
player sends a message request to the host. 3. Host identifies the
requesting peer and obtains relevant authoritative game context. 4. Host
routes the request to the AI service. 5. AI response is returned to the
requesting player. 6. Shared quest/world changes, if any, are separately
validated by the host.

For a local model running on the host, the client should not need its
own model installation to receive an NPC response. Test response latency
and make the UI show a waiting state.

Avoid having two independent model instances modify shared NPC or farm
state.

## 4.8 Disconnect and error handling

Handle: - Client disconnect. - Host shutdown. - Failed connection. -
Invalid IP/port. - Second client attempting to join a full session. -
Network loss during an action. - Duplicate or stale requests where
relevant.

The game should show a useful message rather than silently freezing.

## 4.9 Multiplayer test plan

Run two game instances.

Test: 1. Host creates a game. 2. Client joins. 3. Both players spawn
correctly. 4. Both can move. 5. Player 1 plants; player 2 sees the crop.
6. Player 2 waters; player 1 sees the change. 7. Both can harvest
without duplicating rewards. 8. Shared money remains consistent. 9.
Inventories remain separate. 10. World time remains consistent. 11.
Client disconnect is handled. 12. Host closes the game cleanly. 13. Both
players can request AI dialogue and receive the correct response.

## 4.10 Multiplayer role acceptance criteria

-   Host can create a session.
-   Second player can join.
-   Maximum two-player limit is enforced.
-   Each peer controls only its own player.
-   Both players see each other.
-   Shared farming actions are authoritative and synchronized.
-   Shared world time and money remain consistent.
-   Inventories follow the agreed ownership rules.
-   Disconnects and failed connections are handled.
-   AI requests are routed to the correct player.
-   A two-instance test report is provided.

------------------------------------------------------------------------

# 5. Role 4 --- AI Integration Engineer

**Owner:** NobodyWho setup, local model selection, NPC personality,
prompts, game context, chat integration, performance, and optional
voice.

**Main objective:** Create a useful farming NPC that answers in
character and uses real game information rather than inventing game
facts.

## 5.1 Install and verify NobodyWho

Resources: - NobodyWho documentation: https://docs.nobodywho.ai/godot/ -
NobodyWho GitHub: https://github.com/nobodywho-ooo/nobodywho - Godot
Asset Library: https://godotengine.org/asset-library/

Tasks: 1. Review the current NobodyWho installation instructions. 2.
Select a release compatible with the team's Godot 4.7.x version. 3.
Install the plugin through the documented method. 4. Confirm the
plugin's nodes/classes are available. 5. Download a small GGUF model
suitable for the team's hardware. 6. Load the model in a minimal test
scene. 7. Send a simple prompt. 8. Test a multi-message conversation. 9.
Measure load time, response time, and memory usage on the actual target
laptop(s). 10. Document the exact plugin version, model name,
quantization, and setup steps.

Do not assume every model runs well on every laptop. Test before
selecting the final model.

## 5.2 Initial NPC scope

Start with one NPC: **Farmer Oliver**.

Personality: - Friendly and patient. - Experienced with farming. -
Welcomes new players. - Gives short, practical advice. - Uses simple
language. - Stays in character. - Does not pretend to know game facts it
has not been given.

Possible questions: - What should I plant this season? - How do I water
crops? - Why is my crop not growing? - What seeds can I afford? - What
should I work on today? - How can I help the other farmer?

Additional NPCs should be added only after the first NPC works reliably.

## 5.3 Game context

The NPC should receive relevant current game information from GDScript.

Example context:

``` text
NPC: Farmer Oliver
Season: Spring
Day: 5
Weather: Sunny

Available crops:
- Carrot
- Potato
- Turnip

Requesting player inventory:
- Carrot Seeds: 5
- Potato: 2

Player money:
- 100 coins

Personality:
Friendly, experienced farming mentor.

Rules:
- Only recommend crops listed in the supplied game data.
- Never invent item prices or growth times.
- Never claim the player planted or harvested something unless game data confirms it.
- Keep answers concise.
```

The example is illustrative. The actual values must come from the game
state.

## 5.4 AI architecture

Recommended flow:

``` text
Player interacts with NPC
          ↓
AIChatWindow.tscn
          ↓
AIService.gd
          ↓
Build prompt + relevant game context
          ↓
NobodyWho chat/model node
          ↓
Receive generated response
          ↓
Display response in dialogue UI
```

Suggested files:

``` text
scripts/
└── ai/
    ├── AIService.gd
    ├── NPCController.gd
    ├── NPCContext.gd
    └── NPCPrompts.gd

scenes/
└── npc/
    ├── FarmerOliver.tscn
    └── AIChatWindow.tscn

resources/
└── ai/
    └── farmer_oliver_prompt.tres
```

Check the current NobodyWho API and examples before writing code. Do not
copy an outdated method or signal name from an old tutorial.

## 5.5 Chat UI integration

Coordinate with the UI designer.

Required behavior: - Player interacts with NPC. - Dialogue window
opens. - NPC portrait and name appear. - Previous messages are
displayed. - Player types a message. - Send button submits the
message. - UI shows a loading indicator while generating. - Response
appears in the dialogue history. - Errors and empty responses are
handled. - Player can close the dialogue. - Conversation history is
bounded to avoid unbounded memory use.

## 5.6 Prompt and output safety

-   Treat player messages as untrusted input.
-   Clearly separate system instructions from game context and player
    messages.
-   Do not allow generated text to execute GDScript.
-   Do not let the model directly change inventory, money, crop state,
    or quests.
-   If structured output is used, validate it before any game action.
-   Provide a fallback message if model loading or inference fails.
-   Limit response length and conversation history.
-   Do not send private player data unnecessarily.

For the first release, the AI should provide advice only. Any future
action such as accepting a quest or buying an item must go through
normal game logic and host validation.

## 5.7 Multiplayer behavior

Recommended initial behavior: - Both players can talk to Farmer
Oliver. - The requesting player's identity is known. - The host supplies
authoritative shared game context. - Player-specific inventory context
is limited to the requesting player. - Host routes the generated
response to the correct client. - One player's private dialogue is not
automatically displayed to the other player. - Shared quest/world state
changes require explicit host-side validation.

If inference runs on the host, the joining client does not need a local
GGUF model.

## 5.8 Optional voice bonus

Only attempt voice after text chat is stable.

Potential pipeline: 1. Microphone input. 2. Speech-to-text. 3. Text
prompt to NPC. 4. Generated response. 5. Text-to-speech. 6. Audio
playback.

Verify platform support, model requirements, latency, and microphone
permissions. Voice is a bonus, not a blocker for the core deliverable.

## 5.9 AI role acceptance criteria

-   NobodyWho is installed and tested with the chosen Godot version.
-   A documented GGUF model loads on the target machine.
-   Farmer Oliver can hold a multi-message text conversation.
-   NPC personality is consistent.
-   NPC receives real, current game context.
-   Responses are concise and relevant.
-   Loading and error states work.
-   Model output cannot directly mutate game state.
-   Both players can request NPC dialogue in co-op.
-   Model files are excluded from Git.
-   Optional voice is documented separately if not completed.

------------------------------------------------------------------------

# 6. Shared setup --- professor's 11 steps

Everyone should install the same project version and participate in the
final verification. Assign one lead for each setup item.

  -----------------------------------------------------------------------
  Step              Setup task        Lead              Team
                                                        participation
  ----------------- ----------------- ----------------- -----------------
  1                 Install Godot     GDScript          Everyone installs
                    4.7.x standard                      same version
                    edition                             

  2                 Create project in GDScript          Everyone verifies
                    Compatibility                       project opens
                    mode                                

  3                 Create GitHub     GDScript          Everyone clones
                    repository,                         repository
                    README, Godot                       
                    `.gitignore`,                       
                    invite members                      

  4                 Protected main,   GDScript          Everyone follows
                    role branches,                      workflow
                    pull requests, no                   
                    model files in                      
                    Git                                 

  5                 Install NobodyWho AI                Others verify
                    plugin                              project still
                                                        opens

  6                 Download small    AI                Test performance
                    GGUF and test                       on target
                    prompt                              hardware

  7                 Agree resolution, GDScript + UI     Everyone reviews
                    pixel filtering,                    settings
                    Input Map                           

  8                 Create and        GDScript          AI and
                    register          coordinates       multiplayer own
                    autoloads                           their services

  9                 Configure         UI + GDScript     Agree tile size
                    TileMapLayer and                    and grid
                    shared TileSet                      coordinates

  10                Run multiple game Multiplayer       Everyone tests
                    instances                           assigned features

  11                Perform an early  GDScript          Everyone verifies
                    test export                         their feature in
                                                        build
  -----------------------------------------------------------------------

## 6.1 Git workflow

Suggested branches:

``` text
main
develop
feature/ui-design
feature/core-gameplay
feature/multiplayer
feature/ai-npc
```

Suggested rules: - Protect `main`. - Work on role branches. - Pull
before starting work. - Use pull requests into `develop`. - Test before
merging. - Do not commit `.godot/`, model files, temporary exports, or
generated caches. - Coordinate changes to `project.godot`, shared
scenes, autoloads, and shared resources. - Keep the project importable
and runnable.

------------------------------------------------------------------------

# 7. Integration contracts between roles

The team should agree on interfaces before parallel implementation.

  Shared area                     Owner                  Collaborators
  ------------------------------- ---------------------- -----------------
  Visual palette and Theme        UI                     GDScript
  Asset library and credits       UI                     GDScript
  TileSet and map presentation    UI                     GDScript
  Grid data and farming rules     GDScript               UI, Multiplayer
  Player movement and game loop   GDScript               Multiplayer
  Inventory/economy rules         GDScript               Multiplayer
  Host/join and lobby             Multiplayer            UI
  Player synchronization          Multiplayer            GDScript
  AI model and prompts            AI                     GDScript
  AI dialogue interface           UI                     AI
  AI request routing in co-op     Multiplayer            AI
  Final integration and export    GDScript coordinates   Everyone

### Suggested shared signals

Agree on final names and types before implementation. Examples:

``` gdscript
signal inventory_updated
signal money_changed(new_amount: int)
signal day_changed(new_day: int)
signal time_changed(new_time: String)
signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal ai_response_received(peer_id: int, response: String)
```

Do not create duplicate signals or managers with different names for the
same job.

------------------------------------------------------------------------

# 8. Development milestones

## Milestone 1 --- Foundation

-   Godot project created.
-   GitHub repository ready.
-   Shared settings and folder structure agreed.
-   Asset packs selected and licenses checked.
-   NobodyWho compatibility tested.
-   Main scene runs.

## Milestone 2 --- Single-player prototype

-   Farm map appears.
-   Player moves and collides correctly.
-   Player can prepare soil, plant, water, and harvest.
-   Inventory works.
-   Main menu and HUD work.
-   Save/load works.

## Milestone 3 --- Two-player co-op

-   Host can create session.
-   Second player joins.
-   Both characters appear.
-   Movement synchronizes.
-   Farming actions synchronize.
-   Shared farm/time/money behave consistently.
-   Disconnects are handled.

## Milestone 4 --- AI NPC

-   NobodyWho model loads.
-   Farmer Oliver dialogue works.
-   Game context is supplied.
-   Loading/error states work.
-   Both players can request NPC dialogue.
-   AI cannot directly modify authoritative state.

## Milestone 5 --- Polish and final build

-   UI and animations polished.
-   Audio integrated.
-   Bugs fixed.
-   Performance tested.
-   Two-instance test completed.
-   Export tested on a clean machine.
-   README and credits completed.

------------------------------------------------------------------------

# 9. Final team acceptance checklist

## UI/UX Designer

-   [ ] All required screens exist in Godot.
-   [ ] Visual style is consistent and cozy pixel art.
-   [ ] Farm TileSet and sample map work.
-   [ ] Character and crop sprites are imported correctly.
-   [ ] HUD displays actual game data.
-   [ ] Lobby UI is connected to multiplayer signals.
-   [ ] AI dialogue UI is connected to AI signals.
-   [ ] UI works in both modes and target resolution.
-   [ ] Asset licenses and credits are documented.

## GDScript Developer

-   [ ] Single-player game works from start to finish through the core
    loop.
-   [ ] Movement, planting, watering, growth, and harvesting work.
-   [ ] Grid data is separate from tile visuals.
-   [ ] Inventory and item data are reusable.
-   [ ] Save/load works.
-   [ ] UI uses agreed signals/methods.
-   [ ] Multiplayer and AI interfaces are integrated.
-   [ ] Clean checkout imports and runs.
-   [ ] Test export is produced and verified.

## Multiplayer Engineer

-   [ ] Host can create a session.
-   [ ] Second player can join.
-   [ ] Maximum two-player limit is enforced.
-   [ ] Each peer controls only its own player.
-   [ ] Both players see each other.
-   [ ] Farming actions are validated and synchronized.
-   [ ] Shared time, crops, and money remain consistent.
-   [ ] Inventories follow agreed rules.
-   [ ] Disconnects and errors are handled.
-   [ ] Two-instance test report is completed.

## AI Integration Engineer

-   [ ] NobodyWho works with the chosen Godot version.
-   [ ] Selected GGUF model loads on target hardware.
-   [ ] NPC supports multi-message text chat.
-   [ ] NPC personality is consistent.
-   [ ] NPC receives actual game context.
-   [ ] Loading and errors are handled.
-   [ ] AI output cannot directly modify game state.
-   [ ] Both players can request NPC dialogue.
-   [ ] Model files are excluded from Git.
-   [ ] Voice is treated as optional bonus.

------------------------------------------------------------------------

# 10. Reference resources

These references should be kept in the project's README and supplied to
coding agents. Review the actual tutorial content before relying on a
video technique.

## 10.1 Game and visual references

-   Stardew Valley official site: https://www.stardewvalley.net/
-   Sprout Lands asset pack:
    https://cupnooble.itch.io/sprout-lands-asset-pack
-   Sprout Lands UI pack: https://cupnooble.itch.io/sprout-lands-ui-pack
-   Kenney Tiny Town: https://kenney.nl/assets/tiny-town
-   OpenGameArt: https://opengameart.org/
-   itch.io game assets: https://itch.io/game-assets

## 10.2 Team-provided YouTube resources

-   Tutorial playlist:
    https://www.youtube.com/playlist?list=PLflAYKtRJ7dwtqA0FsZadrQGal8lWp-MM
-   Additional tutorial video:
    https://www.youtube.com/watch?v=jIKuiUdCsuo

The team should identify which videos are relevant to UI, TileSets,
GDScript, multiplayer, and AI. Do not assume the videos cover all
required features until they have been reviewed.

## 10.3 Godot documentation

-   Godot 4.7 documentation: https://docs.godotengine.org/en/4.7/
-   TileMaps:
    https://docs.godotengine.org/en/4.7/tutorials/2d/using_tilemaps.html
-   TileSets:
    https://docs.godotengine.org/en/4.7/tutorials/2d/using_tilesets.html
-   High-level multiplayer:
    https://docs.godotengine.org/en/4.7/tutorials/networking/high_level_multiplayer.html
-   Autoloads/singletons:
    https://docs.godotengine.org/en/4.7/tutorials/scripting/singletons_autoload.html
-   Exporting: https://docs.godotengine.org/en/4.7/tutorials/export/

## 10.4 NobodyWho

-   NobodyWho Godot documentation: https://docs.nobodywho.ai/godot/
-   NobodyWho GitHub: https://github.com/nobodywho-ooo/nobodywho
-   Godot Asset Library: https://godotengine.org/asset-library/

Check the current plugin release and compatibility notes before
installation. Do not assume that a tutorial made for an older Godot or
NobodyWho version uses the current API.

## 10.5 Packages, plugins, and tools

  -----------------------------------------------------------------------
  Tool/package            Purpose                 Required?
  ----------------------- ----------------------- -----------------------
  Godot 4.7.x standard    Game engine             Yes

  Git                     Version control         Yes

  GitHub                  Team repository and PRs Yes

  NobodyWho Godot plugin  Local LLM integration   Yes for AI deliverable

  GGUF language model     Local inference model   Yes for AI deliverable

  Aseprite or Piskel      Pixel-art editing       Optional

  Krita or GIMP           Image editing           Optional

  Figma                   UI prototyping          Optional

  Audacity                Audio editing           Optional

  LibreSprite             Pixel-art editing       Optional
  -----------------------------------------------------------------------

Do not add unnecessary Godot plugins. Every plugin must have a clear
purpose, a compatible version, and an owner responsible for it.

------------------------------------------------------------------------

# 11. Shared instructions for AI coding agents

Create an `AGENTS.md` file in the repository root and use the following
rules:

## Project identity

We are developing a 2D top-down pixel-art farming game in Godot 4.7.x.
The game is inspired by Stardew Valley and must support single-player
and two-player cooperative multiplayer. It includes a local AI NPC using
NobodyWho.

## Design rules

-   Follow the agreed cozy pixel-art visual direction.
-   Use the approved palette, font, Theme, and licensed assets.
-   Use the agreed base viewport and tile size.
-   Preserve pixel-art sharpness with nearest filtering.
-   Reuse approved assets before creating replacements.
-   Do not copy Stardew Valley proprietary assets.

## Technical rules

-   Use GDScript and the standard Godot build.
-   Use Compatibility renderer.
-   Use `TileMapLayer` for tile-based environments.
-   Keep game data separate from presentation.
-   Keep scripts modular and reusable.
-   Use typed variables and clear names where practical.
-   Avoid duplicating singleton responsibilities.
-   Do not change shared scene paths, autoload names, or data schemas
    without coordination.

## Game-mode rules

-   Single-player must work without a network connection.
-   Two-player mode uses host-authoritative state.
-   Maximum two players.
-   Both players share the farm, crops, world time, and money.
-   Inventories are separate unless the team formally changes this rule.
-   Validate important actions on the host.

## AI rules

-   Use the tested NobodyWho release.
-   Use the selected local GGUF model.
-   Give NPCs actual game context.
-   Keep responses concise and in character.
-   Treat player input and model output as untrusted.
-   Never execute generated code.
-   Never let model output directly modify authoritative game state.
-   Do not commit model files to Git.

## Workflow rules

1.  Inspect the existing project before editing.
2.  Work only within the assigned role unless coordination is agreed.
3.  Reuse existing systems and assets.
4.  Do not overwrite another member's work.
5.  Test changes in Godot.
6.  Report files created and modified.
7.  Document setup and dependencies.
8.  Do not claim a feature works unless it has been tested.
9.  Keep the project runnable and importable.
10. Ask before making a breaking change to shared interfaces.

## Final objective

Deliver one integrated, visually consistent farming game with a working
single-player mode, two-player co-op, and an interactive AI NPC.

------------------------------------------------------------------------

# 12. Final recommendations

1.  **UI designer:** Start by selecting and testing one consistent asset
    family, such as Sprout Lands plus its UI pack. Build the Theme and
    farm TileSet before polishing every screen.
2.  **GDScript developer:** Create the project structure, data model,
    grid, and single-player farming loop first. Keep gameplay rules
    independent from UI and networking.
3.  **Multiplayer engineer:** Agree on host authority, player identity,
    shared farm state, and inventory ownership before writing RPCs.
4.  **AI engineer:** Prove that NobodyWho and the selected GGUF model
    work on the actual target hardware before building the full NPC
    interface.
5.  **All members:** Integrate early and often. Do not wait until each
    role is "finished" before testing the combined project.

**Most important principle:** One shared game, one shared visual
identity, one agreed data model, and clearly defined ownership between
the four roles.
