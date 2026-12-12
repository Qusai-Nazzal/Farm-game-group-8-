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
- This repo's `addons/nobodywho/` is a **Windows-x86_64-trimmed** copy of the
  release layout: `nobodywho.gdextension` (Windows library entries only),
  `libnobodywho-godot-x86_64-pc-windows-msvc-release.dll` (145,620,992 bytes),
  `LICENSE`, `icon.svg`. The 40 MB `.pdb` and non-Windows libraries from the
  zip are intentionally not committed. To enable other platforms, re-copy the
  full `addons/nobodywho` folder from the release zip over this one.
- License: **EUPL-1.2** (see `addons/nobodywho/LICENSE`, shipped upstream).
  Keep the license file with any redistribution of the extension binary and
  review EUPL obligations before public distribution.
- The Windows DLL (145,620,992 bytes) exceeds GitHub's 100 MB file limit and
  is therefore stored via **Git LFS** (see `.gitattributes`). Clone with
  `git lfs install` + `git clone` (or `git lfs pull`) or the DLL will be a
  small text pointer instead of the real library.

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
- Config: `n_ctx` 2048, `template_variables.enable_thinking = false`
  (Qwen3 reasoning output suppressed), temperature sampler 0.3, display
  truncated to ~600 chars. System prompt lives in `oliver_service.gd`.
- GPU uses Vulkan independently of the game's Compatibility (OpenGL)
  renderer; CPU fallback is automatic when Vulkan is unavailable
  (`use_gpu: false` forces CPU-only).
- Multiplayer: inference is **not** run on clients and there are no dialogue
  RPCs in this slice — clients keep the Slice 6.2 host-only canned line.
  Host-routed inference is planned for Slice 6.7.

## Measured on the development laptop (2026-12-12)

Lenovo IdeaPad Gaming 3 15IAH7, i5-12450H, RTX 3050 Laptop 4 GB, 16 GB RAM,
Godot 4.8, headless editor/game runs:

- GPU create (cached model): ~1.8 s (first-ever create incl. download: ~15.8 s)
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
  (system prompt and recent turns retained). No embeddings/RAG and no
  persistent relationship memory yet (planned for Slice 6.6).

## Removing the integration

Delete `addons/nobodywho/` and revert `oliver_service.gd` to the Slice 6.2
canned-only version (see git history at commit `24c360e`). The service
references the `NobodyWhoChat`/`NobodyWhoSamplerPresets` class identifiers,
so without the extension present the script will not compile — that is
deliberate fail-loud behavior for this Windows-supported setup.
