# Heartverse promotional media

Selected genuine gameplay captures of the current build (1280×720,
captured 2026-12-20 during the pre-submission UI audit). Copy these
into the landing-page repository (`Ai`) as needed; keep the originals
here.

## Selected screenshots (`screenshots/`)

| File | Shows |
|---|---|
| `01-main-menu.png` | Main menu with polished save-slot list (Legacy MP save + empty Slot 1) |
| `02-settings.png` | Settings: display mode, audio sliders, accessibility section |
| `03-oliver-indicator-available.png` | Speech bubble above Oliver when he can be talked to, `[E] Talk to Oliver` prompt, fixed hotbar |
| `04-oliver-indicator-generating.png` | Animated three-dot bubble while Oliver generates a response |
| `05-farm-gameplay.png` | Farm at spawn: fields, coop/chickens, farmhouse, HUD + hotbar |
| `06-oliver-dialogue.png` | Oliver dialogue panel (greeting, input line) |
| `07-inventory.png` | Inventory grid with item detail |
| `08-shop.png` | Shop buy/sell columns |
| `09-quest-log.png` | Quest log (all five objectives) |
| `10-crafting.png` | Crafting recipes |
| `11-crafting-upgrades.png` | Crafting scrolled: Preserved Tomatoes, Vegetable Stew, Tool Upgrades |
| `12-day-summary.png` | Day summary screen |

## Gameplay demo video (user-provided, not in git)

- `Screen Recording 2026-12-17 155925.mp4` — 6:06, 1280×720.
  Two copies exist: the compressed repo-root copy (38 MB, untracked)
  and the original in `~/Videos/Screen Recordings/` (386 MB).
  Preserve the original; use the compressed copy for the landing page.
- Content sampled at 0:10 / 1:30 / 3:00 / 4:30 / 5:30: main menu →
  Oliver dialogue (typing a question at ~1:30, AI conversation
  demonstrated) → Day 2 planting/farming → Multiplayer menu
  (Host/Join) → Day 3 grown crops, shop sales, well interaction.
- It matches the final game version (recorded 2026-12-17, same day as
  HEAD at the time). UI polish landed afterwards is minor in footage:
  no overhead Oliver indicator and the old clipped hotbar are visible
  in older segments.
- Recommended trims for the landing page: start after the menu's
  save list (a `100000g` test save is visible), keep the Oliver
  dialogue segment, farming/shop progression, and multiplayer
  segment; cut idle walking time. Do not replace with fabricated
  footage.

## Excluded material

- `eval/*.png` (2026-12-12/13 QA captures): predate the 2026-12-16
  UI redesign merge and show the old HUD — outdated for public use.
  The folder is git-ignored and stays local.
- `eval/vendor_thetogi/showcase/*` and `eval/candidates/*`: third-party
  asset-vendor showcase art, not Heartverse gameplay.
- Editor/test-driver output and audit harness captures not listed
  above (kept outside the repo).

## Still to capture (recommended, short)

1. Oliver indicator clip (~10 s): approach Oliver (bubble appears),
   press E, send a message (dots bounce while generating, panel
   shows "thinking"), reply arrives. The 2026-12-17 demo predates
   the indicator, so this segment needs a fresh recording.
2. Two-player co-op gameplay (host + client in frame, or sequential
   client view joining a hosted farm) — the demo only shows the
   multiplayer menu.
3. Mature-crop harvest close-up with the current HUD (the December
   crop-stage shots show the old HUD).
