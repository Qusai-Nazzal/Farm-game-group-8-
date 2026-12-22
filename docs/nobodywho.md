# NobodyWho Local Inference (Slice 6.4)

Farmer Oliver's dialogue backend runs locally via the NobodyWho GDExtension
with a small GGUF model. No server, Python runtime, or API keys are involved.
The deterministic canned responder from Slice 6.2 remains the fallback
whenever the model is loading, unavailable, cancelled, or timed out.

## Pinned dependency

- **NobodyWho Godot `nobodywho-godot-v14.0.0`** (published 2026-12-10)
  - Release asset: `nobodywho-godot-nobodywho-godot-v14.0.0.zip` (367,009,552 bytes, all platforms)
  - Upstream: https://github.com/nobodywho-ooo/nobodywho/releases/tag/nobodywho-godot-v14.0.0
  - Requires Godot 4.6 or newer (project uses 4.8 stable).
- This repo's `addons/nobodywho/` is a **Windows-x86_64 + macOS-trimmed**
  copy of the release layout: `nobodywho.gdextension` (Windows and macOS
  library entries), `libnobodywho-godot-x86_64-pc-windows-msvc-release.dll`
  (145,620,992 bytes), `libnobodywho-godot-x86_64-apple-darwin-release.dylib`
  (Intel macOS) and `libnobodywho-godot-aarch64-apple-darwin-release.dylib`
  (Apple Silicon), `LICENSE`, `icon.svg`. The 40 MB `.pdb` and Linux/Android/iOS
  libraries from the zip are intentionally not committed. To enable other
  platforms, re-copy the full `addons/nobodywho` folder from the release zip
  over this one.
- License: **EUPL-1.2** (see `addons/nobodywho/LICENSE`, shipped upstream).
  Keep the license file with any redistribution of the extension binary and
  review EUPL obligations before public distribution.
- The Windows DLL and both macOS dylibs exceed GitHub's 100 MB file limit
  and are therefore stored via **Git LFS** (see `.gitattributes`). Clone with
  `git lfs install` + `git clone` (or `git lfs pull`) or the binaries will be
  small text pointers instead of the real libraries.

## Model

- **NobodyWho/Qwen_Qwen3-0.6B-GGUF**, file `Qwen_Qwen3-0.6B-Q4_K_M.gguf`
  (484,220,608 bytes), loaded via
  `hf://NobodyWho/Qwen_Qwen3-0.6B-GGUF/Qwen_Qwen3-0.6B-Q4_K_M.gguf`.
- Downloaded **once** on first use into the per-user NobodyWho cache
  (`%LOCALAPPDATA%\nobodywho\models\NobodyWho\Qwen_Qwen3-0.6B-GGUF\` on
  Windows) and then fully offline. Model weights are **never committed to
  Git** (they live outside the repository). First download needs internet.
- Weights license: **Apache-2.0** (the HF repo's `LICENSE` is the standard
  Apache-2.0 text, identical to Qwen's official GGUF repos). Include the
  Apache notice with any redistribution that ships the weights.

## Runtime behavior

- Lazy load on the first submitted message; replies are canned while the
  model loads. Generation is async (`ask()` → token stream → `completed()`)
  with a 20 s watchdog, cancellation on dialogue close/walk-away/teardown,
  and one generation at a time (late submissions fall back to canned).
- Model loading has a 60 s watchdog: a stalled or failed create marks the
  load failed (canned replies continue) and a later message retries after a
  30 s cooldown — failure never latches for the whole session, and a stale
  completion can never overwrite a newer attempt. Exactly one
  `NobodyWhoModel` instance exists per `OliverService` lifetime; the local
  display history is bounded (newest 120 entries kept, panel rebuilt on
  trim) so long sessions cannot grow it without limit.
- Config: `n_ctx` 2048, `template_variables.enable_thinking = false`
  (Qwen3 reasoning output suppressed), temperature sampler 0.3, display
  truncated to ~600 chars. System prompt lives in `oliver_service.gd`.
- GPU uses Vulkan independently of the game's Compatibility (OpenGL)
  renderer; CPU fallback is automatic when Vulkan is unavailable
  (`use_gpu: false` forces CPU-only).
- Multiplayer (Slice 6.7): inference is **host-only** and clients never load
  the model. Client dialogue routes to the host over targeted RPCs
  (`request_open_dialogue` / `request_submit_dialogue` /
  `request_close_dialogue`, sender-derived identity, session-token,
  spawn/range/facing, length and rate guards); the host runs one shared
  `NobodyWhoModel` with a separate `NobodyWhoChat` per peer, serializes
  generation (busy line instead of queueing), and replies privately with
  the complete buffered reply. Single-player and host-local paths are
  unchanged.

## Measured on the development laptop (2026-12-12)

Lenovo IdeaPad Gaming 3 15IAH7, i5-12450H, RTX 3050 Laptop 4 GB, 16 GB RAM,
Godot 4.8, headless editor/game runs:

- GPU create (cached model): ~1.8 s (first-ever create incl. download: ~15.8 s);
  two further headless integration runs (2026-12-12) showed cached-file →
  model-loaded in ~1.4 s by NobodyWho's own timestamps. Repeated
  open/generate/close cycles in those runs showed no retained growth in
  Godot-tracked memory and clean shutdown (native llama.cpp memory is
  released with the model object at scene teardown).
- Greeting: first token ~196 ms, total ~299 ms; farming question ~131 ms
- CPU fallback (`use_gpu: false`): create ~0.6 s, first token ~1.6 s, total ~1.7 s
- VRAM peak during generation: 931 MiB (nvidia-smi sampled; baseline ~9 MiB)
- Process working set peak: ~629 MiB (external sampling; Godot's
  `OS.get_static_memory_usage()` does not include native llama.cpp
  allocations and stayed flat — do not use it for model memory)
- Cancellation: stop requested mid-stream terminated promptly; dialogue
  reopened and generated normally afterwards

## Personality and context (Slice 6.5)

- The canonical system prompt lives in
  `resources/ai/farmer_oliver_prompt.tres` (`OliverPrompt` resource:
  system prompt + fallback lines); `oliver_service.gd` falls back to
  built-in defaults if the resource is missing/empty. Edit the `.tres`
  to tune Oliver's voice without code changes.
- Every model request is preceded by a bounded `[Game context]` block
  built read-only from authoritative state: day/time, shared money,
  objective progress, today's harvests/sales, farm counts
  (tilled/planted/ripe/thirsty), shop prices for tradable items, crop
  facts (seed item, seed price, watered days to ripen, yield sell price),
  and the requesting player's inventory summary. Prices and growth times
  come from `ItemDatabase`/`CropDefinition` at runtime — never hardcoded
  in prompts — so answers stay correct if balance data changes.
- Replies are cleaned (speaker-prefix and `<think>` stripping, blank-line
  collapse, ~600-char cap) and exact repeats of the previous Oliver line
  are replaced with the canned responder. The canned backend mirrors the
  same grounded facts (prices, growth days, potato refusal, inventory,
  day) so fallback answers stay consistent with the model path.
- History is bounded by NobodyWho's context shifting at `n_ctx` 2048
  (system prompt and recent turns retained). No embeddings/RAG.

## Relationship memory (Slice 6.6)

Oliver keeps a small structured record per player role (`host`/`client`
slots in `oliver_service.gd`), never raw transcripts:

- `conversation_count` — incremented once per successfully opened
  conversation (reopens count again; duplicate signals can't double-count).
- `first_met_day` / `last_conversation_day` — game days, set on first
  conversation and on each submitted message.
- `last_topics` (max 4, most-recent first, de-duplicated) and
  `known_topics` — deterministic keyword classification of *player*
  messages against a fixed allowlist (`farming`, `planting`, `watering`,
  `harvesting`, `crops`, `inventory`, `shop`, `objectives`,
  `daily_routine`, `general_conversation`). The LLM never writes memory.
- Familiarity (`first meeting` → `old friend`) is derived from the count
  in GDScript and injected as a labeled Relationship memory line in the
  per-turn context; the prompt forbids inventing specific past words or
  events beyond these stored facts.

Persistence: SP saves gain an optional `oliver_memory` section (schema 1);
legacy v1 saves without it load with a clean default record. MP v2 saves
carry a `memory` object inside each per-role player entry; loading applies
the host entry immediately and stashes the client entry as a pending
restore, applied when that player spawns (and again at initial-sync bundle
build, whose `memory` field delivers it to the joining client). All memory
payloads are validated (schema, numeric bounds, allowlisted topics,
bounded list sizes) before mutation, and roll back with the rest of the
save. Since Slice 6.7 each submitted client message updates the host's
client-slot record before inference runs, so the host's saved client
record is authoritative and is delivered to joining clients through the
initial-sync bundle.

## Distribution and deployment (Slice 6.8)

- **Engine/platform:** Godot 4.8 stable. The committed extension is a
  **Windows x86_64** build only (`addons/nobodywho/`, trimmed from the
  upstream release zip). Linux/macOS export does **not** work with this
  tree: re-copy the full upstream `addons/nobodywho/` folder (all
  platforms) from the pinned release (above) and re-verify the
  `.gdextension` library entries before shipping on other platforms.
- **Git LFS:** the 145,620,992-byte Windows DLL exceeds GitHub's 100 MB
  limit and is stored via Git LFS (`.gitattributes`). Clone with
  `git lfs install` + `git clone` (or `git lfs pull`); without LFS the DLL
  is a small text pointer and the game will fail to load the extension.
  Release builds must include the **real** DLL, not the LFS pointer.
- **Licenses — read before redistributing:**
  - NobodyWho Godot extension: **EUPL-1.2** (see
    `addons/nobodywho/LICENSE`, shipped upstream). EUPL-1.2 is a reciprocal
    (copyleft-style) licence for the covered work; keep the licence notice
    with any redistribution of the extension binary and review EUPL
    obligations before public distribution. Do not relicense or swap the
    binary for a differently-licensed build without checking its terms.
  - Model weights: **Apache-2.0** (see *Model* above). Standard Apache-2.0
    notice/attribution obligations apply to redistributions of the weights
    themselves; this project does not redistribute the weights (below).
- **Model files: downloaded, never committed.** The 484,220,608-byte GGUF
  lives outside the repo in the per-user NobodyWho cache
  (`%LOCALAPPDATA%\nobodywho\models\NobodyWho\Qwen_Qwen3-0.6B-GGUF\` on
  Windows). It is fetched from Hugging Face on **first use on that
  machine** (needs internet once, ~15.8 s measured including download on
  the dev laptop, longer on slow connections) and loaded fully offline
  afterwards. A release therefore does **not** contain the model; each
  player's machine downloads it independently. If offline-first
  distribution is ever required, the weights would have to be bundled
  deliberately under Apache-2.0 terms — that is not the current setup.
- **GPU/CPU:** inference uses Vulkan when available (independent of the
  game's Compatibility renderer) and falls back to CPU automatically;
  CPU-only mode (`use_gpu: false`) works with higher latency (measured
  above). No discrete GPU is required to run the game.
- **Multiplayer players:** only the host needs the model/cache; clients
  never download or initialise it (the extension DLL still loads with the
  game on every peer, but `OliverService` never calls model creation on a
  client).
- **Release checklist:** export with Godot 4.8 → include the real
  (non-pointer) Windows DLL via LFS-aware packaging → ship
  `addons/nobodywho/LICENSE` → verify a clean machine can clone/pull,
  launch, talk to Oliver (first run downloads the model; later runs are
  offline), and host a co-op session where the client talks to Oliver
  through the host. No additional models are downloaded by the game.

## Removing the integration

Delete `addons/nobodywho/` and revert `oliver_service.gd` to the Slice 6.2
canned-only version (see git history at commit `24c360e`). The service
references the `NobodyWhoChat`/`NobodyWhoSamplerPresets` class identifiers,
so without the extension present the script will not compile — that is
deliberate fail-loud behavior for this Windows-supported setup.
