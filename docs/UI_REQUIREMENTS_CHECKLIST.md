# Role 1 requirements checklist

| Requirement | Result | Evidence |
| --- | --- | --- |
| Branch isolation and review | Complete | UI-Design only. Five remote heads inspected. No merge, commit, staging or push. |
| Startup and scene repair | Complete | MainMenu, dependent scenes, DialoguePanel class, theme, audio and visual resources load. |
| Mode selection | Complete | New Game, Continue, Multiplayer, Host Game, Join Game and Back. |
| Lobby and connections | Complete on loopback | Real ENet peer IDs, ready votes, start, leave, timeout and disconnect. |
| HUD and interactions | Complete | Local energy, day and season, time, weather, money, selection, contextual prompts and feedback. |
| Inventory and hotbar | Complete | Live grid, icons, counts, move, split, sort and four hotbar slots via existing APIs. |
| Shop, crafting and goals | Complete | Data-driven scrollable catalogues, crafting ingredients and objective progress. |
| Pause and settings | Complete | Resume, save, return confirmation, volume, fullscreen and binding reference. |
| Session ending | Complete | Day journal, harvest and sales, sleep confirmation and return to menu. |
| Oliver interface | Complete for service and offline dialogue | Portrait, history, loading, busy state, validation, fallback status and host-routed dialogue. |
| Styling, animation and audio | Implemented | Shared theme, focus and state styles, tween feedback, generated melody, sound cues and persistent gains. |
| TileSets and map | Complete | Four source-compatible atlases, terrain metadata and collision polygons. Existing cell data preserved. |
| Resource and regression checks | Passed with documented diagnostics | See [test record](UI_TEST_RESULTS.md). |
| Documentation | Complete | [Design and files](UI_DESIGN_REPORT.md), checklist and test record. |

## Polish review

- [x] Reproduce the four white blocks, keep drawing textures alive and verify both backgrounds in rendered captures.
- [x] Check the menu title, scenery, control spacing, Fullscreen contrast, HUD backing, inventory insets and separate lobby cards.
- [x] Add checks for retained textures, contrast, form bounds, crop badge and lobby state transitions.
- [x] Investigate debugger output and resolve the reproduced UI warning. See [the diagnostic breakdown](UI_TEST_RESULTS.md).

## Remaining validation

- [ ] Check extended mouse and keyboard play, physical fullscreen switching and audio levels on a graphical desktop.
- [ ] Verify live inference and model-loading time with an already provisioned GGUF.
- [ ] Exercise two physical machines with LAN latency and firewall conditions.
- [ ] Recheck the headless shutdown warning on an unavailable-host run and the Windows certificate-store diagnostic outside this environment.

The working changes remain uncommitted for review.
