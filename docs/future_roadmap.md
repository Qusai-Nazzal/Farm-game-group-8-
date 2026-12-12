# Future Development Roadmap — Post-Phase 7 Observations

Recorded from playtest feedback after Slice 7.8 (`bd36ded`). These are
**not** part of Slice 7.9 scope; they are ranked candidate milestones for
Phase 8 planning. Rankings consider player-experience impact, development
complexity, dependency on existing systems, and importance for a playable
release.

## Current-state snapshot (verified against the repo)

- **HUD footprint:** Day/Time pill 188×48, Objective chip 236×48, Money
  pill 120×48, hotbar panel 208×44, prompt panel 200×32, toast stack up
  to ~232px wide — at 640×360 the top band plus bottom bar cover a
  meaningful share of the farm.
- **Tools:** exactly two (hoe, watering can). `ItemDefinition.ToolType`
  is `{NONE, HOE, WATERING_CAN, HAND}`; shop rows are database-driven, so
  new tools slot into shop/inventory plumbing automatically once defined.
  Trees/rocks are decoration-layer tiles with no harvestable state;
  there is no water body in the farm.
- **Animals:** no animal code, scenes, or data exist (grep-verified).
- **Farmhouse:** exterior-only landmark (Slice 7.7) with collision;
  `scenes/world/FarmHouse.tscn` and `resources/tilesets/interior_tileset.tres`
  are 0-byte stubs. The Kenney Tiny Dungeon atlas PNG is committed but
  unused. Day advancement already exists (`DayCycleManager.advance_to_next_day`)
  and is exactly what a bed/sleep interaction would call.
- **Main menu:** painted backdrop from generator code (Slice 7.3) — coherent
  but simpler/flatter than the 7.7 world it now precedes.

## Ranked observations

### 1. HUD compaction & visibility options — DO NEXT (quick win)
- **Impact:** high (every minute of play; world should dominate the screen).
- **Complexity:** low. Pure layout work in `HUD.tscn`/`hud.gd`: shrink
  pills (day/time and money into single-line rows, objective chip to one
  line with progress), reduce hotbar panel padding, move controls hint
  into the pause/settings area or make it fade after first minutes.
- **Dependencies:** none beyond current HUD; modal/toast/prompt behaviour
  must be preserved (7.4/7.5 contracts).
- **Release importance:** high — recommended as the immediate next slice
  (e.g. "7.9 HUD compaction") before new systems. Optional settings toggle
  ("Compact HUD") reuses the existing SettingsPanel pattern if a two-mode
  HUD is wanted; a single slimmer layout is probably enough.

### 2. Main menu artwork upgrade — bundle with audio milestone
- **Impact:** medium (first impression; players see it once per launch).
- **Complexity:** low–medium. Re-paint the backdrop at higher detail with
  the generator (layered hills, farmhouse, fields, characters in scene),
  optionally two-frame cloud drift retained. No code changes expected
  beyond swapping the texture.
- **Dependencies:** none. Pairs naturally with the audio slice (menu music
  is the other half of the first impression).
- **Release importance:** medium — worth one focused pass, not a redesign.

### 3. Farmhouse interior + sleep — Phase 8 opener
- **Impact:** high (a home base changes how the farm feels day to day).
- **Complexity:** medium for interior + sleep (new interior scene via
  scene transition, door interaction reusing the existing prompt/E-key
  flow, bed calling the existing day-advance path); storage (chest
  inventory) is a new saved system — defer to a follow-up slice;
  crafting/cooking are separate systems — defer further.
- **Dependencies:** interior tileset work (Kenney Tiny Dungeon atlas is
  already in-repo CC0, or original tiles in the 7.7 style); scene-transition
  pattern must respect MP spawning (host/client both enter own instance —
  interiors can be local-only instances with no replication, simplest and
  safest); save format only if storage is added (v3 migration then).
- **Release importance:** medium-high; the strongest "content" milestone
  that doesn't require new economy rules.

### 4. Additional tools (axe, pickaxe, fishing) — design spikes first
- **Impact:** high per tool, but each is a small system, not a reskin.
- **Complexity:** medium-high each:
  - *Axe/trees:* trees are currently decoration tiles with no state —
    needs a harvestable-tree state (grid cell flag or node entities),
    regrowth rules, wood item, stump visuals, MP sync of removals.
  - *Pickaxe/mining:* needs mineable rock/ore nodes, yields, respawn rules.
  - *Fishing:* needs a water body (new terrain), fishing spots, timing
    interaction design, fish items; animations exist in planning (7.8
    tool pattern extends cleanly).
- **Dependencies:** `ToolType` enum extension, `FarmingManager` validation
  branches, item definitions (auto-flow into shop), save/MP sync for any
  new world state. Recommend one design spike per tool (half-day paper
  design + state model) before committing to build order; axe first
  (trees already visually present).

### 5. Farm animals — flagship Phase 8/9 feature, design first
- **Impact:** highest (new core loop: care → products → economy).
- **Complexity:** highest in this list — animal entities with movement/
  idle AI, feeding/care daily loop, products (eggs/milk/wool), ownership
  per player, MP replication (spawner + synchronizers per animal),
  persistence (new save section → format migration with back-compat),
  pen/fence interaction, art + animation set.
- **Dependencies:** almost everything — schedule only after tools/interior
  patterns are proven, with its own design document and save-version plan.
  Not required for a playable release; treat as the first post-release
  expansion candidate.

## Suggested ordering

| Order | Milestone | Why here |
|---|---|---|
| Next | HUD compaction (7.9 candidate) | Highest impact ÷ effort; de-risks later art additions being hidden by HUD |
| Then | Audio identity + menu art refresh (bundle) | First-impression pair; both low-risk |
| Phase 8.1 | Farmhouse interior + sleep | Reuses day-advance; home-base feel |
| Phase 8.2 | Axe + trees (design spike → implementation) | Trees already drawn; first new tool proves the pattern |
| Phase 8.3 | Storage/crafting inside farmhouse | Builds on interior |
| Phase 8.4 | Pickaxe/mining, then fishing | Each needs its own world-state decision |
| Phase 9 | Animals (design doc first) | New subsystem + save migration; flagship expansion |

Explicitly **not** in scope for the next slice: any of the above systems
implementation. Slice 7.9 should remain its planned polish/effects scope;
pursue item 1 above only as its own approved slice.
