# TheTogi Vendor Setup (local dependency — never committed)

Heartverse's production ground TileSet (`resources/tilesets/farm_ground_thetogi.tres`)
references TheTogi *Starter Village* artwork that must **never** be committed
to this public repository: the pack license permits use in games and
modification, but prohibits redistributing the raw assets (original or
modified). See `vendor/thetogi/StarterVillage/LICENSE.txt` locally for the
full terms. Credit line: “Art by TheTogi”.

## Setup (per developer machine)

1. Download `starter_village_v2.0.1_full.zip` (v2.0.1 — pin this version)
   from <https://thetogi.itch.io/starter-village>.
2. Extract it so the pack root lands at:
   `vendor/thetogi/StarterVillage/` (i.e. the folder containing
   `LICENSE.txt`, `README.txt`, and the `16x16/`, `32x32/`, `48x48/` trees).
   `vendor/thetogi/` is gitignored; never stage or commit anything under it.
3. Open the project in Godot 4.8 and let the editor import the vendor PNGs
   (or run `godot --headless --path . --import` once).
4. Verify: `resources/tilesets/farm_ground_thetogi.tres` loads and the farm
   renders textured grass/cobble instead of missing-texture placeholders.

## Missing-assets limitation

A fresh clone **without** the vendor folder will report missing imported
resources for the ground TileSet (the farm ground will not render correctly)
until steps 1–3 are completed. This clone-and-run breakage is an accepted,
documented consequence of the license (approved for E.4); do not “fix” it by
committing vendor files or embedding their pixels into tracked resources —
`tools/build_thetogi_ground_tileset.gd` regenerates the production TileSet
from the vendor atlas and fails loudly if the vendor folder is absent.

## Upgrading the pack

Do not substitute other pack versions silently: tile coordinates in
`tools/build_thetogi_ground_tileset.gd` and `tools/build_farm_environment.gd`
were authored against v2.0.1 layouts. Re-verify captures after any upgrade.
