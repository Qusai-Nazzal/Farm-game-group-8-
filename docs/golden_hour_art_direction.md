# Golden-Hour Storybook — Visual Direction & Production Spec (Slice 7.2)

This is the binding art direction for all Phase 7 work. It supersedes
`docs/visual_style_guide.md` (kept for history; its Kenney licensing notes
in `ASSET_CREDITS.md` still apply to the assets it documents).

## 1. Identity statement

**Golden-Hour Storybook Pixel Art.** A handcrafted countryside storybook
brought to life: warm sunlight, lush saturated nature, chunky readable
shapes, detailed wooden architecture, and illustrated parchment-and-wood
interfaces. Distinctly more saturated and warmer than typical muted farm
games; its own identity — no Stardew Valley assets, layouts, or UI copies.

## 2. World & environment rules

- Cozy, lush, handcrafted countryside; organic compositions, never rigid
  rectangular field grids presented raw (soil beds get fences, paths and
  dressing around them).
- Distinct depth layers: ground → paths/soil → fences/props → characters →
  tree canopies/foreground tufts. Ground is never one flat colour: grass
  needs variants (plain / textured / flowered), edge transitions to paths.
- Storytelling dressing: farmhouse with roof/door/windows, split-rail
  fences, crates, pots, stones, flower patches, trees framing the edges,
  a water feature. Empty flat areas are defects.
- Kenney Tiny Farm/Town/Dungeon (CC0) may remain as *temporary blockout*
  during migration slices, but the final identity pieces (tileset dressing,
  buildings, trees) are the original assets in `assets/sprites/environment/`
  grown from the Slice 7.2 proof tiles.

## 3. Character rules

- Chibi proportions on a **16×24** frame (justified larger than the 16×16
  tile: heads must read at 640×360, feet stay on one tile). Feet-aligned
  origin; baseline shadow ellipse under every character.
- One ink outline colour (`#2E1B0E`), 1px, consistent light direction
  (highlights top-left, shade bottom-right) across farmer, Oliver, props.
- Farmer: straw hat, red shirt, denim overalls, brown boots, tan backpack
  visible from behind. Oliver: brown flat cap, grey beard/hair, green
  cardigan, mustard scarf, brown trousers — same proportions/outlines,
  instantly distinguishable silhouettes.
- Sheets: `assets/sprites/characters/{farmer,oliver}_sheet.png`, 64×24,
  frames left→right: **[down, up, side, side-walk]** (side flips for left).
  Future animation slices extend sheets rightward only with a doc update.
- Animation naming (existing contract, keep): `{idle|walk}_{down|up|side|left}`
  with `flip_h` for left, as `player_animation.gd` expects.

## 4. UI rules

- Surfaces: warm cream parchment (`#F7E8C3`) inside dark-wood frames
  (`#5C3A21` / `#2E1B0E` ink edge) with gold corner rivets
  (`#FFC93C`). Frames are **textures** (`assets/ui/panels/panel.png`,
  48×48 nine-patch, margin 10; dialogue variant adds a gold inner line).
- Buttons are textured states, not recolours: `button_normal.png`
  (cream face), `button_hover.png` (bright face, gold frame),
  `button_pressed.png` (shaded face + inner top shadow),
  `button_disabled.png` (desaturated grey-cream). Focus = transparent
  gold outline (StyleBoxFlat in theme, drawn over the button texture).
- Slots: recessed 32×32 (`slot.png`, margin 4); selected = gold frame
  (`slot_selected.png`). Icons are 16×16 originals shown at integer
  multiples (24/32px) with nearest filtering.
- No speckle/noise in nine-patch centres: centres stretch arbitrarily and
  noise scales into blotches (verified in Slice 7.2 captures).
- Theme source of truth: `resources/themes/GameTheme.tres` (v2). All
  screens already apply it per-scene; new screens must too. Layout metrics
  (content margins 8/4 buttons, fonts, separations) are frozen from v1 so
  screens do not shift when textures change.

## 5. Palette (binding tokens)

| Token | Hex | Use |
|---|---|---|
| Ink | `#2E1B0E` | Outlines, text on light |
| Deep wood | `#5C3A21` | Frames, headers |
| Mid wood | `#8A5A33` | Frame bands, fences |
| Light wood | `#B0814E` | Planks, highlights |
| Cream paper | `#F7E8C3` | Panel faces |
| Cream highlight | `#FFF3D6` | Hover faces, slot highlights |
| Cream shade | `#EAD9AC` | Panel bottom shade, recesses |
| Sun gold | `#FFC93C` | Money, selection, focus, rivets |
| Gold deep | `#D99A1F` | Hover frames, coin shade |
| Grass vibrant | `#6FBF4A` | Ground base |
| Grass deep | `#3E7C2E` | Canopy shade, stems |
| Leaf light | `#8FD45F` | Blades, highlights |
| Sprout | `#57B25E` | Young crops |
| Soil dry | `#8A5A33` | Tilled dry furrows |
| Soil wet | `#654B2A` | Watered furrows |
| Path dirt | `#D9B77C` | Paths |
| Harvest orange | `#F08A24` | Carrot, ripe accents |
| Berry red | `#D94F3D` | Tomato, danger |
| Water teal | `#3E8EA6` | Watering can, water |
| Cardigan green | `#4E7A3A` | Oliver |
| Shirt red | `#C94F3D` | Farmer |
| Denim | `#3E6B8E` | Overalls |
| Skin | `#F4C79B` / shade `#DEA878` | Faces, hands |
| Hair brown | `#6E4520` | Hair, trousers |
| Beard grey | `#CFCFC4` / shade `#9A9A8E` | Oliver beard/hair |

## 6. Lighting / atmosphere (specification for later slices)

No per-object lights (Compatibility renderer, target laptop). Daypart
treatment is a single `CanvasModulate` grade over the world layer,
driven by `DayCycleManager` time buckets — to be wired in the world slice:
morning `#FFF2D8` (bright warm), midday `#FFFFFF` (neutral),
golden afternoon `#FFDFB0`, evening `#F7B98A` deepening to
`#8E9BD8` dusk tint, night `#5A6DB3` with HUD panels unaffected
(CanvasLayer unaffected by modulate on world only). Values are starting
points to tune against captures; keep grades subtle (≤20% luminance shift
except night) so pixel colours stay readable.

## 7. Pixel-art production specification

- Base tile **16×16**; characters **16×24**; icons **16×16** (displayed
  ×1.5/×2 integer-ish via nearest filtering); trees/large props may use
  **32×48** (tree.png) — larger only with a written justification here.
- Nearest-neighbour everywhere (`default_texture_filter=0`), mipmaps off,
  lossless compression, **no resizing of authored pixels**, integer
  scaling at display. No subpixel sprite offsets in animation code
  (1px bob steps only, as in `player_animation.gd`).
- One ink outline (`#2E1B0E`, 1px), light from top-left, flat shading with
  one highlight + one shade step per material (grass/soil/path/wood/stone/
  fabric/foliage as sampled in the proof tiles).
- Sheets: no spacing/margin between frames; document frame order here or
  beside the asset. File naming: `assets/ui/{panels,buttons,slots,icons}/`,
  `assets/sprites/{characters,environment}/`, lowercase snake_case.
- Import: editor import with project defaults (nearest, no mipmaps);
  commit the generated `.import` files with the PNGs (repo convention).
- **Source of truth for Slice 7.2 assets:** `tools/generate_foundation_art.gd`
  (deterministic, seeded). Edit the maps/palette there, re-run headless,
  then re-import. Never hand-edit the exported PNGs.

## 8. Typography & branding

Hierarchy (unchanged metrics from Theme v1, fonts licence-verified CC0):
Heading 24px Kenney Pixel · Label/Button/RichText 16px Kenney Pixel ·
Caption 8px Kenney Mini Square · numeric text uses Label style with coin
icon. A dedicated display face for the logo/title is **deferred** pending
selection of a licence-verified font — Kenney Pixel at 24px carries titles
for now; do not add fonts without recording the licence in
`ASSET_CREDITS.md` first.

Naming (unresolved, deliberately not invented here): the menu title label
reads **"Heartverse"** (`scenes/main/MainMenu.tscn`, node `Title`), while
the project/window name is **"Farm Game"** (`project.godot`
`config/name`). Both are single-line edits; pick one product name in a
later branding decision and change both places together. No logo artwork
is produced until then.

## 9. Asset inventory (Slice 7.2 foundation)

Original Group 8 artwork generated by `tools/generate_foundation_art.gd`
(see `ASSET_CREDITS.md`): UI panels/buttons/slots (9-patch set), 7 item
icons, farmer + Oliver sheets, environment proof tiles (grass×3, path,
soil dry/wet, fence, bush, bushes-with-fruit, stones, sprout, tomato
plant, wood wall, roof, door), the 32×48 tree, and the Slice 7.3 menu
art (`assets/ui/menu_backdrop.png` 640×360 painted farm vista +
`assets/ui/cloud.png` drifting-cloud sprite). Slice 7.7 added the
192×176 farm atlas (`farm_tiles.png`, same slot layout as the Kenney
pack it replaced for ground/soil/decorations; the CollisionLayer alone
keeps the Kenney TileSet for its physics polygons but no longer
renders). Slice 7.8 added the farmer animation sheet
(`farmer_anim.png`, 256×72: down/up/side rows × idle/walk/hoe/water/
plant frames), Oliver's animation sheet (`oliver_anim.png`, 128×48),
mature-crop sway variants at farm-atlas slots (7,0)/(7,1)/(7,3)
(toggled by `FarmVisualizer`), and the ambient butterfly sheet
(`butterfly.png`). Integration status: **theme textures live in all
screens (7.3), icons in HUD/inventory/shop (7.4–7.5), environment in
the farm world (7.7), characters animated (7.8)**. The isolated
showcase remains at `scenes/visual/ArtProof.tscn`.

## 10. Proof & verification

`scenes/visual/ArtProof.tscn` (dev showcase, not referenced by gameplay)
assembles the foundation at native 640×360: farm vignette (path cross,
soil beds with sprouts/tomatoes, fences, farmhouse corner, trees/bushes/
stones), farmer + Oliver, and themed UI (title card, money pill, buttons,
slots with icons, dialogue card with portrait). Verified by windowed
captures at 1280×720 (2×) in Slice 7.2 alongside the live menu and HUD
with Theme v2. Known proof limitations to improve in later slices: fence
reads slightly ladder-like at small size, watering-can icon is the
weakest icon, house roof is partially behind the demo money pill.
