# Asset Credits

This file records every third-party asset used in the project, its source,
license, and modification status. Add an entry **before** using a new asset.
See [the UI design report](docs/UI_DESIGN_REPORT.md) for the current visual direction.

## UI-Design working tree

This branch arrived with empty asset directories. The Kenney, TheTogi
and earlier foundation-art entries below describe historical work. Their
missing files were not imported or redistributed for this implementation.

The current 57 PNGs in `assets/sprites` and `assets/ui`, two WAVs in
`assets/audio/sfx`, menu drawing, synthesized melody and theme are new
project artwork and sound made for Group 8 using code. The existing
TileSet filenames retain their historical suffixes to preserve scene
references. Text uses Godot's built-in fallback font.

Attribution is **not required** for CC0 assets, but crediting Kenney is good
practice: *“Pixel art and fonts by Kenney (kenney.nl), CC0 1.0.”*

---

## Historical third-party asset inventory

### Kenney Tiny Farm

- **Author:** Kenney
- **Version / date:** 1.0 — 2026-07-01
- **Source:** https://kenney.nl/assets/tiny-farm
- **License:** CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- **License file (in repo):** `assets/tilesets/farm/kenney_tiny_farm/License.txt`
- **Imported files:**
  - `assets/tilesets/farm/kenney_tiny_farm/tilemap_packed.png` (192 × 176, 132 tiles of 16 × 16)
  - `assets/tilesets/farm/kenney_tiny_farm/tilemap_packed.png.import`
- **Modifications:** none. Packed atlas imported as-is; original resolution preserved.
- **Used for:** farm ground, soil/crops, plants, animals, fences, farm props, farmer/NPC scenery.

### Kenney Tiny Town

- **Author:** Kenney
- **Version / date:** 1.1 — 2025-01-01
- **Source:** https://kenney.nl/assets/tiny-town
- **License:** CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- **License file (in repo):** `assets/tilesets/town/kenney_tiny_town/License.txt`
- **Imported files:**
  - `assets/tilesets/town/kenney_tiny_town/tilemap_packed.png` (192 × 176, 132 tiles of 16 × 16)
  - `assets/tilesets/town/kenney_tiny_town/tilemap_packed.png.import`
- **Modifications:** none. Packed atlas imported as-is.
- **Used for:** town buildings, roads, castle, villagers, foliage.

### Kenney Tiny Dungeon

- **Author:** Kenney
- **Version / date:** 1.0 — 2022-07-05
- **Source:** https://kenney.nl/assets/tiny-dungeon
- **License:** CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- **License file (in repo):** `assets/tilesets/interiors/kenney_tiny_dungeon/License.txt`
- **Imported files:**
  - `assets/tilesets/interiors/kenney_tiny_dungeon/tilemap_packed.png` (192 × 176, 132 tiles of 16 × 16)
  - `assets/tilesets/interiors/kenney_tiny_dungeon/tilemap_packed.png.import`
- **Modifications:** none. Packed atlas imported as-is.
- **Used for:** farmhouse/interior floors, walls, doors, props.

### Kenney Fonts

- **Author:** Kenney
- **Version / date:** 1.0 — 2014-05-20
- **Source:** https://kenney.nl/assets/kenney-fonts
- **License:** CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- **License file (in repo):** `assets/ui/fonts/License.txt`
- **Imported files:**
  - `assets/ui/fonts/Kenney Pixel.ttf` (+ `.import`) — primary pixel UI font
  - `assets/ui/fonts/Kenney Mini Square.ttf` (+ `.import`) — secondary small font
- **Modifications:** none to the font files. Import settings set to
  `antialiasing=0`, `hinting=0`, `subpixel_positioning=0` for crisp pixel text.
- **Used for:** HUD, menus, buttons, dialogue.

---

## Project-original assets

### Golden-Hour Storybook foundation art (Phase 7, Slice 7.2)

- **Author:** Group 8 contributors (project-original artwork)
- **License:** project-original; included in this repository under the same
  terms as the project code. Not third-party stock.
- **Source of truth:** `tools/generate_foundation_art.gd` (deterministic
  procedural pixel painting; re-run headless, then re-import in the editor)
- **Files:**
  - `assets/ui/panels/panel.png`, `assets/ui/panels/dialogue_panel.png`
    (48×48 nine-patch, margin 10)
  - `assets/ui/buttons/button_{normal,hover,pressed,disabled}.png`
    (48×24 nine-patch, margins 10×6)
  - `assets/ui/slots/slot.png`, `assets/ui/slots/slot_selected.png`
    (32×32 nine-patch, margin 4)
  - `assets/ui/icons/{coin,hoe,watering_can,seed_bag,carrot,turnip,tomato}.png`
    (16×16)
  - `assets/sprites/characters/farmer_sheet.png`,
    `assets/sprites/characters/oliver_sheet.png` (64×24 sheets;
    frames: down, up, side, side-walk)
  - `assets/sprites/environment/proof_tiles.png` (128×32 atlas; order
    documented in the generator), `assets/sprites/environment/tree.png`
    (32×48)
  - `assets/ui/menu_backdrop.png` (640×360 painted menu vista),
    `assets/ui/cloud.png` (96×28 drifting cloud) — Slice 7.3
  - `assets/sprites/characters/farmer_anim.png` (256×72 animation sheet),
    `assets/sprites/characters/oliver_anim.png` (128×48),
    `assets/sprites/environment/butterfly.png` (32×16, 2 frames),
    `assets/sprites/environment/farm_tiles.png` (192×176 farm atlas) —
    Slices 7.7–7.8
- **Modifications:** n/a (authored for this project)
- **Visual direction:** `docs/golden_hour_art_direction.md`
- **Status:** UI textures live via `resources/themes/GameTheme.tres` v2;
  characters/tiles/icons proven in `scenes/visual/ArtProof.tscn` and
  integrated into gameplay scenes by later Phase 7 slices.

---

## Project-original assets (pre-existing)

### `icon.svg`

- **Author:** Group 8 (project-original)
- **License:** project-owned (CC0-style placeholder, replaceable)
- **Location:** `icon.svg`
- **Status:** placeholder project icon using the palette; replace with final branding later.

---

## Evaluated but NOT used

### Sprout Lands / Sprout Lands UI — Cup Nooble

- **Sources:** https://cupnooble.itch.io/sprout-lands-asset-pack and
  https://cupnooble.itch.io/sprout-lands-ui-pack
- **License (free version):** non-commercial use only; modifications allowed;
  raw assets may **not** be resold/redistributed.
- **License (premium, $3.99+):** commercial use allowed; raw assets may **not**
  be resold/redistributed even if modified.
- **Decision:** **excluded from the repository.** Committing the raw Sprout Lands
  files to a shared public repo would violate the “no redistribution of raw
  assets” term. The project also targets an open, clone-and-run repository.
  Using it would require explicit written permission from the author or keeping
  the pack strictly local (not committed), which breaks clean-checkout builds.
  The Kenney `Tiny` series is used instead because it is CC0 and provides
  consistent farm, town, and interior art.

### TheTogi Starter Village (vendor-local, NOT committed)

- **Author:** TheTogi
- **Version:** v2.0.1 (full pack, `starter_village_v2.0.1_full.zip`, 5,701,895 bytes)
- **Source:** https://thetogi.itch.io/starter-village
- **License:** Free license (see pack `LICENSE.txt`, kept in the local vendor
  copy): use in personal/commercial games and modify/recolor/edit permitted;
  **resell/redistribute of the assets themselves (original or modified) is
  prohibited**; no AI training; no NFT/crypto. Credit appreciated:
  “Art by TheTogi”.
- **Distribution:** separately acquired per developer into the gitignored
  `vendor/thetogi/StarterVillage/` folder — see
  `docs/thetogi_vendor_setup.md`. No raw or modified pack pixels are tracked
  in this repository; `resources/tilesets/farm_ground_thetogi.tres` only
  references vendor atlas coordinates.
- **Used for:** production farm ground terrain (grass, dirt, cobblestone)
  from Phase E.4, extended in E.5 to the farmhouse (inn), trees, fences,
  scatter vegetation, and props, and in E.8 to soil tiles and crop-stage
  sprites (turnip uses cabbage-row art; the pack has no turnip).

### Stardew Valley assets

- Not used. All Stardew Valley artwork, characters, music, UI, and maps are
  proprietary and are explicitly out of scope. Stardew Valley is a design
  reference only.

---

## Import policy

- Only assets with a verified, redistributable license are committed.
- Keep the source pack's `License.txt` beside the imported files.
- Do not commit paid/gated assets whose license forbids repository sharing.
- AI model files remain excluded (`models/ai/*.gguf`).
- Record any modification (recolor, crop, pack) next to the affected entry.

## License text references

- CC0 1.0 Universal: https://creativecommons.org/publicdomain/zero/1.0/
