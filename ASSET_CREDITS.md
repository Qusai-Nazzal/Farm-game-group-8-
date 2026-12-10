# Asset Credits

This file records every third-party asset used in the project, its source,
license, and modification status. Add an entry **before** using a new asset.
See `docs/visual_style_guide.md` for the visual direction.

Attribution is **not required** for CC0 assets, but crediting Kenney is good
practice: *“Pixel art and fonts by Kenney (kenney.nl), CC0 1.0.”*

---

## Third-party assets in use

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
