# Visual Style Guide

> **Superseded (Phase 7, Slice 7.2):** the binding art direction is now
> `docs/golden_hour_art_direction.md` (Golden-Hour Storybook). This guide is
> retained as history for the Kenney-era decisions below.

Group 8 — cozy top-down pixel-art farming game (Godot 4.7.x, Compatibility).

This guide defines the shared visual direction for every role. Keep new art,
scenes, and UI consistent with these rules. When in doubt, reuse an approved
asset instead of creating a near-duplicate.

---

## 1. Selected asset family

| Pack | Role | Source | License | Native grid |
| --- | --- | --- | --- | --- |
| **Kenney Tiny Farm** (1.0, 2026-07-01) | Primary farm environment, crops, animals, fences, farm props, NPC/scenery figures | https://kenney.nl/assets/tiny-farm | CC0 1.0 | 16 × 16 |
| **Kenney Tiny Town** (1.1, 2025-01-01) | Town buildings, roads, castle, villagers, foliage | https://kenney.nl/assets/tiny-town | CC0 1.0 | 16 × 16 |
| **Kenney Tiny Dungeon** (1.0, 2022-07-05) | Interiors: floors, walls, doors, props (for the farmhouse/interiors) | https://kenney.nl/assets/tiny-dungeon | CC0 1.0 | 16 × 16 |
| **Kenney Fonts** (1.0) | UI text: `Kenney Pixel` (primary), `Kenney Mini Square` (secondary) | https://kenney.nl/assets/kenney-fonts | CC0 1.0 | TTF |

All four are by **Kenney** and are part of the same `Tiny` series. Each pack
ships its own `License.txt` (imported next to the assets).

## 2. Why these fit together

- **Same series and pipeline:** Tiny Farm, Tiny Town, and Tiny Dungeon are
  authored by the same artist in the same 16 × 16 `Tiny` series, with matching
  outlines, shading, and color treatment.
- **Same projection:** all use a top-down / 3/4 view, so buildings, props, and
  characters read correctly when combined.
- **Same grid:** every tile is exactly 16 × 16 with no fractional scaling.
- **Complementary coverage:** Tiny Farm supplies crops, soil, plants, animals,
  and farm props; Tiny Town supplies town buildings and villagers; Tiny Dungeon
  supplies interiors. Together they cover the full game loop's environments.
- **Repo-safe license:** CC0 1.0 allows use, modification, and redistribution in
  the repository, unlike some itch.io farm packs (see §11).

## 3. Palette

Starting palette (used for UI, effects, and integration; do not recolor the
Kenney atlases to force these values). Adjust only toward the assets when a
strong readability need appears.

| Purpose | Name | Hex | Typical use |
| --- | --- | --- | --- |
| Main foliage | Forest green | `#416B3B` | Tree canopies, dark UI accents |
| Grass | Grass green | `#83B65A` | Ground, positive/harvest accents |
| Highlights | Light green | `#B3D58A` | Sprouts, growth highlights |
| UI frame | Wood brown | `#87502F` | Panel borders, button frames |
| UI outline | Dark wood | `#51321F` | Outlines, separators, text shadow |
| UI background | Warm cream | `#F4E2B8` | Panel fill, dialog background |
| Accent | Golden yellow | `#E5B84D` | Coins, selection, focus, warnings |
| Soil | Earth brown | `#A36B46` | Tilled soil, earth icons |
| Water | Soft blue | `#6BB8D2` | Water, info states |

Rules:
- Use the cream + wood + gold trio for UI so screens feel like one product.
- Keep saturation moderate; avoid neon or high-contrast gradients.
- Text: dark wood `#51321F` on cream `#F4E2B8` for body text; cream on dark wood
  for headers/inverted panels.

## 4. Fonts

| Font | File | Use | Import notes |
| --- | --- | --- | --- |
| **Kenney Pixel** | `assets/ui/fonts/Kenney Pixel.ttf` | Primary UI, HUD, buttons, dialogue | Antialiasing **off**, hinting **off**, subpixel positioning **off** |
| **Kenney Mini Square** | `assets/ui/fonts/Kenney Mini Square.ttf` | Small labels, counters, dense text | Same crisp settings |

- Use pixel-font sizes that are multiples of 8 (e.g. 8, 16, 24) to keep glyphs
  sharp.
- Never scale a pixel font by a fractional amount.
- Both fonts are CC0 (credit appreciated, not required).

## 5. Tile and sprite specifications

- **Base tile size:** 16 × 16 px.
- **Tile atlas:** `tilemap_packed.png` is **192 × 176 px** = **12 columns × 11
  rows = 132 tiles**, packed with **no spacing or margin**.
- **Individual tiles:** the source packs also contain 132 separate 16 × 16 PNGs;
  only the packed atlas is committed to keep the repo clean. Re-extract from the
  official pack if a single tile file is ever needed.
- **Scenery/NPC figures:** the Tiny packs provide single 16 × 16 figures (e.g.
  the farmer and villagers in the samples). These are scenery sprites, **not**
  animated walk cycles.
- **Playable character (planned):** 16 × 16 frames, four-direction walk sheet
  (down/up/side with a mirrored side), original placeholder art until an
  approved animated CC0 character set is chosen. See §11.
- **Viewport:** 640 × 360 (exactly 40 × 22.5 tiles); window 1280 × 720 (2×).
  Use integer scaling only.

## 6. Texture filtering and import

- **Nearest-neighbor filtering** (project setting
  `rendering/textures/canvas_textures/default_texture_filter = 0`).
- **No mipmaps** on pixel textures.
- **Lossless** texture compression (`compress/mode = 0`).
- Preserve original resolution; do not resize pixel art. If a size change is
  truly required, use integer scaling.
- Do not enable 3D-style filtering, sharpening, or MSAA for 2D sprites.

## 7. UI style direction

- Build panels from the palette using **NinePatchRect** pixel frames: warm cream
  fill, wood-brown border, dark-wood 1 px outline, golden-yellow focus accents.
- Buttons: solid cream/wood faces with a dark outline; hover = lighter face +
  gold edge; pressed = darker face, offset by 1 px; disabled = desaturated.
- **Icon slots:** 16 × 16 or 32 × 32 (integer multiples), matching the 16 × 16
  item icon convention.
- **Selection:** gold corner brackets or a 1 px gold border; never blur.
- **Cursor/selection:** crisp 16 × 16 sprites.
- Keep the HUD minimal and warm: day/season/time, weather, money, selected tool,
  and hotbar.
- Do **not** mix smooth/vector UI kits with the pixel art. If a pre-made UI pack
  is added later, it must be pixel art in the same palette, approved by the
  team.
- Text contrast: dark wood on cream, or cream on dark wood. Avoid low-contrast
  pastel-on-pastel.

## 8. Asset organization

```text
assets/
├── tilesets/
│   ├── farm/kenney_tiny_farm/
│   │   ├── tilemap_packed.png
│   │   ├── tilemap_packed.png.import
│   │   └── License.txt
│   ├── town/kenney_tiny_town/       (same layout)
│   └── interiors/kenney_tiny_dungeon/ (same layout)
└── ui/
    └── fonts/
        ├── Kenney Pixel.ttf
        ├── Kenney Pixel.ttf.import
        ├── Kenney Mini Square.ttf
        ├── Kenney Mini Square.ttf.import
        └── License.txt
```

Conventions:
- One folder per source pack, named `kenney_<pack>`; keep `License.txt` beside
  the assets.
- Reference assets by their committed `res://` paths. Do not duplicate an atlas
  under multiple folders.
- Wrap atlases in Godot `TileSet` resources so swapping a pack later only
  touches the `TileSet`, not every scene.
- Project-original placeholder art must be named `*_placeholder.*` and documented
  in `ASSET_CREDITS.md`.

## 9. Replaceability rules

- Assets are selected for an **initial** build; the pack may change.
- Keep all tile IDs, tile sizes, and animation frame counts centralized (e.g. a
  `TileSet` resource and `Constants.TILE_SIZE`) so a later pack swap is contained.
- Never bake pack-specific pixel coordinates into gameplay scripts.
- Do not modify/recolor committed source atlases in place; create derived assets
  in a separate clearly-named file and record the change.

## 10. Do / Don't

Do:
- Reuse the shipped atlases and fonts.
- Keep 16 × 16 alignment and integer scaling.
- Prefer one consistent outline/shading style.
- Credit Kenney in `ASSET_CREDITS.md` (optional under CC0, but good practice).

Don't:
- Use Stardew Valley or any extracted/proprietary assets.
- Import packs with unclear or non-redistributable licenses into the repo.
- Resize, smooth, or mix filtering styles.
- Combine the Tiny series with unrelated pixel packs that differ in outline,
  perspective, or palette.

## 11. Licensing decisions and excluded packs

- **Kenney `Tiny` series and Kenney Fonts are used.** CC0 1.0: free for personal,
  educational, and commercial use; no attribution required. Local
  `License.txt` files are committed with the assets.
- **Sprout Lands / Sprout Lands UI (Cup Nooble) were evaluated and are NOT
  committed.** The free version is non-commercial and forbids redistributing the
  raw assets; the premium version also forbids reselling/redistributing the raw
  files. That is incompatible with a shared public repository unless the team
  obtains explicit written permission or keeps the pack strictly local. See
  `ASSET_CREDITS.md` for details and the decision record.

## 12. Missing assets / open decisions

1. **Animated playable character** — the Tiny packs only provide static figures.
   Recommended: create an original 16 × 16 four-direction walk sheet
   (`*_placeholder`) for Phase 1 and replace later; alternative: approve a
   separate CC0 animated character pack in a matching style.
2. **UI 9-slice panels/buttons/icons** — recommended: build original pixel UI
   from this palette; alternative: approve a pixel CC0 UI pack.
3. **NPC portraits / dialogue portraits** — none in the current packs.
4. **Audio** (music, SFX, ambience) — none imported yet; must be licensed.
5. **Crop growth-stage mapping** — the farm atlas contains crop art; stage → tile
   mapping belongs to the gameplay role.

Any new asset must be added to `ASSET_CREDITS.md` with source, license, and
modifications before it is used.
