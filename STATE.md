# STATE

**Goal** — a beginner-usable Anima stack for SwarmUI/ComfyUI: install models and
node packs, render from presets, and merge checkpoints into real, loadable files.

**Goal (since 0.11.0)** — the generative lane for an agent that writes only text and
code: prompt to image, to game-ready 3D model, to song, with no window or manual
server start, and a clean hand-off to Asset Forge.

**NEXT ACTION** — none open for 0.11.2. Candidates: ComfyUI 0.46 once SwarmUI's
backend is updated, `-Tileable` with an SDXL model, `trellis2` once its weights are
installed, a clean-machine install.
Live note: this machine no longer has `woomixAnima_v175`, the default checkpoint of
`integration_live.py` and `test_mcp_handshake.py --workflow`; run them with
`--checkpoint woomixAnima_v180`.

**0.11.3 (2026-12-01)** - `--version` works for all four commands (`image-stack.ps1`,
`music.py`, `model3d.py`, `anima_dataset.py`); test in `Test-CliSurface.ps1`. Pins re-checked
current (HaDeS 3c0a603, RES4LYF cb2c312, comfyui-mcp 0.52.206, actions). ComfyUI 0.46.0 still
not adopted (SwarmUI's bundled backend is 0.45.0).

**Released 2026-12-01** — tag `v0.11.2` = `c70be0c` (PR #50, squash). `ci` and
`release-verify` green on that SHA; published source archive byte-identical to the
tagged blobs (104 files); Dependabot, code-scanning and secret-scanning alerts 0
open. Local preflight before the PR: 27 passed, 0 failed, 0 unverified (RELEASE:
ELIGIBLE) with a live backend.

**Released 2026-12-03** — `v0.13.0` = `21d3c62` (PR #56). `ci` and `release-verify`
green on that SHA; source archive byte-identical to the tagged blobs (107 files);
Dependabot, code-scanning and secret-scanning alerts 0 open. Installed checkout on
`v0.13.0`, `comfy-forge doctor` exit 0.

**2026-12-03 lessons from a wallpaper session (0.13.0)** — folded the session's lessons
inbox (outpainting and repairing a 2560x1440 image) into `docs/IMAGES.md`, with neutral
public wording, and removed the inbox. Built what it asked for: `-NegativeAppend`, seed
names for batch files, `TOOLS/image_window.py` (crop/sheet/paste). Live round trip on the
reference card passed (one masked 3-take render took ~5 min only because two other
sessions were using the GPU at the same time). Kept: the shipped merge workflow still
names the donor file it loads; only the docs use a neutral name.

**Released 2026-12-01** — `v0.12.0` = `8212e55` (PR #54) and the previously untagged
`v0.11.3` = `676b369` (PR #53). `ci` and `release-verify` green on both SHAs; source
archives byte-identical to the tagged blobs (105 and 104 files); Dependabot,
code-scanning and secret-scanning alerts 0 open. Installed checkout on `v0.12.0`,
`comfy-forge doctor` exit 0, every lane ready, `gpu.available` true.

**2026-12-01 speed (0.12.0)** — asked whether GPU-Forge can speed up image and music
generation. Measured (RTX 4080 SUPER, warm backend): 120 s `aio` song 10-45 s, LM
planning pass 70-85 % of it (3.5-9 s with `--no-audio-codes`), GPU at ~140 W / 88 % in
that pass (launch-bound, so clock presets and the tensor unlock barely move it); Anima
1024 image 13-16 s at ~290 W (compute-bound); backend cold start ~49 s. SwarmUI already
passes `--fast fp16_accumulation cublas_ops`. The logon preset (`daily`, +135/+1000) is
already applied; `ai-image` adds 45 MHz core (~1.5 %), not worth an elevation per job.
Done: read-only `gpu` object in `capabilities`/`doctor` from `gpuforge oc status`,
`docs/SPEED.md`, field report to Asset Forge (it cold-starts and stops a backend per
job). Not verified: the tensor unlock with comfy-forge (needs Secure Boot off; the
operator keeps it on for anti-cheat games).

**2026-12-01 maintainer audit (0.11.2)** — fixes from a full audit (`PLAN.md` F01-F12):
an unreadable install record no longer crashes every verb and `doctor` really always
exits 0; `generate` never overwrites an earlier image; `COMFY_FORGE_STATE_DIR` is
honoured by `install` and the weight installers too; ComfyUI candidates, install-record
paths and the Asset Forge locator exist once (`comfy-root-lib.ps1`); the three Python
launchers share `py-launch.ps1`; `release-verify` pins Python 3.13; update/uninstall
written down in `docs/UPDATING.md`. Pins checked current (HaDeS, RES4LYF, comfyui-mcp,
actions). Incident during the work: the first (red) run of the new installer
state-folder test wrote a temp SwarmUI path into this machine's real install record
(`%LOCALAPPDATA%\Ultimate-AI-Starter-Bundle\anima-swarmui.json`). Its `frontends`
entry was restored to the SwarmUI folder and `ran_at` to its previous value; the
`verified` map was untouched. The test now also redirects `LOCALAPPDATA`.
Not verified: ComfyUI 0.46.0 (released upstream 2026-11-18); this machine runs
SwarmUI's bundled 0.45.0, the operator's install, which is not upgraded from here.

**2026-11-30 doctor alias (0.11.1)** — `image-stack.ps1 doctor` is a health-check
alias for `capabilities`: the same one-JSON-object lane report, and it always exits
0. A lane that is not ready (backend down) is data in the JSON, not a failed command,
so an automated check that runs `doctor` no longer reads a cold stack as broken
(`generate` starts the backend itself). New `TESTS/Test-CliSurface.ps1` case asserts
`doctor` exits 0 with the capabilities JSON; `TOOLS/preflight.ps1` green before tag.
Also made `TESTS/fixtures/backend_stub.py` start its loading window at first contact
(not process start) so the `start waits...` assertion is not racy on a slow runner.

**2026-11-25 presentation pass (docs and CI only, untagged, still 0.11.0)** — README
rebuilt to the fleet layout with `docs/presentation/` (hero, social preview, three
terminal shots made by the branding kit from real runs, and `render-blacksmith.jpg`, the
file a real seed-1 render wrote; a second render with the same seed was pixel-identical).
Docs now call `powershell -ExecutionPolicy Bypass -File` (plain `-File` is refused by the
default execution policy). `ci.yml` got `permissions: contents: read` for code-scanning
alert #1 (`actions/missing-workflow-permissions`); code scanning default setup is now
enabled on the repository. Baseline preflight before the pass: 26 passed, 0 failed,
1 unverified (MCP, no backend). The social preview image must be uploaded by hand
(Settings > General > Social preview).

**Released 2026-11-17** — tag `v0.11.0` = `e87acba` (PR #46, squash). `ci` and
`release-verify` green on that SHA; published source archive byte-identical to the
committed blobs (95 files); Dependabot and secret-scanning alerts 0 open; code
scanning not configured at the time (404; enabled 2026-11-25).

**0.11.0 verified on this machine (2026-11-17, RTX 4080 SUPER, SwarmUI 0.9.8.4,
ComfyUI 0.45.0)** — `TOOLS/preflight.ps1` at `2b6a85c`: 27 passed, 0 failed,
0 unverified (RELEASE: ELIGIBLE). Live: SwarmUI started headless by the tool (web 3 s,
backend ~45 s); default `generate` with no `-Model`; image to image, transparent
background (alpha channel present), LoRA, upscale 768 -> 1152, a Japanese prompt;
`-Tileable` on Anima refused with the fix named; `model3d.py` pixal3d (699,928 tris,
58 s), pixal3d-multi (699,926 tris, 64 s), idol (`.spz` + 145,412-tri `.glb` + `.mp4`,
50 s); `--prompt ... --game-ready`: Anima concept -> 699,350-tri PBR `.glb` -> Asset
Forge 17,000 tris, rendered in Blender and checked by eye; `music.py generate` after
the auto-start change; `integration_music.py` PASS (identical samples on the same
seed); `integration_live.py` PASS; `test_mcp_handshake.py --workflow --checkpoint
woomixAnima_v180` PASS; Asset Forge `comfy-generate` job SUCCEEDED through this repo.
`stop` refused while two jobs were rendering.
Not verified: `-Tileable` with an SDXL model (none installed), `trellis2` (weights not
installed), standalone ComfyUI start outside the stub test, PowerShell 7 beyond CI.
Owned elsewhere, at the time: Asset Forge `mesh-gameready` failed its own GLB-014 on
the axe mesh (field report filed in Asset Forge, reproducer
`out/3d/repro-rune-axe-raw.glb`). The bundle's `comfy-3d` command has since been
registered (it runs `TOOLS\model3d.ps1`).

**Version** — see `VERSION` (0.13.0). Since 0.5.1 the tag, VERSION, changelog
heading and STATE must agree exactly, enforced by `TESTS/Test-Release.ps1` and the
`release-verify` workflow that runs on every tag.

**Done**

- Four-way merge keeps every donor's weight when an anchor donor substitutes for
  a missing ancestor; shares are 31.48/27.78/22.22/18.52 at scale 1.
- `--dtype` converts only tensors that are actually blended: integer counters,
  bool masks, `.scale_weight`, protected adapters and encoder/VAE tensors keep
  their original dtype. Unsupported safetensors dtypes abort instead of being
  guessed. Verified by 56 assertions in `TESTS/test_merge.py`.
- Merge writes to a unique staging file, validates every tensor's byte length,
  reopens the file with the safetensors library, and only then publishes it; a
  failed verification leaves an existing destination untouched.
- Mirror verified by Windows file identity, not by name; copies verified by
  SHA-256; a failed replacement restores the file it displaced.
- Node-pack dependencies resolve from `requirements.txt` **and** `pyproject.toml`
  (HaDeS ships only the latter), constraints preserved, pip called with argv,
  torch never replaced. `TOOLS/check_deps.py`.
- Model downloads keep an existing mismatched checkpoint as a `.replaced-*`
  backup and restore it if publication fails (`TESTS/Test-ModelInstall.ps1`).
- Node packs are pinned by commit in `config/dependencies.lock.json`; `status`
  reports drift and never resets a checkout.
- Shipped workflows validate structurally, and block-count lineage is checked
  when models are present (UNVERIFIED otherwise).
- Live integration proven: `TESTS/integration_live.py` submitted an API-format
  graph to ComfyUI 0.44.0, with 25 HaDeS nodes loaded and `beta57` selecting,
  and returned a non-degenerate 512×512 image.

- The shipped workflow is the one under test: `tests/integration_merge_graph.py`
  converts `workflows/anima-4way-merge.json` itself (same loaders, weights,
  scale and scheduler), runs it, and proves save -> reload -> render. Verified:
  4.18 GB, 685 tensors, render mean 157.0, range 0-255.
- Merge artifacts are owned: a run refuses to overwrite an existing model,
  checks free space before a cross-volume copy, and removes every file it
  created on any failure path (`TESTS/test_merge_artifacts.py`).

**Next**

- `image-stack.ps1 install` on a clean machine (standalone ComfyUI included).
- ComfyUI 0.46 once SwarmUI's backend is updated: rerun `test_nodepack_compat.py`,
  `integration_live.py` and the 3D/music checks, then update `verified_on` in the lock.

**Unverified** — the standalone (non-SwarmUI) ComfyUI install on a clean
machine. The code paths exist and are exercised on this machine, but no clean
environment has been used, so this stays UNVERIFIED rather than claimed.
PowerShell 7 beyond CI is also unverified; local checks run on 5.1.
- v0.10.0 (audit): `mcp -Write` keeps the rest of an agent config and a backup
  (`mcp_config.py`); 3D/music installers no longer crash without a D: drive and
  share one root resolver (`comfy-root-lib.ps1`), 3D downloads resume instead of
  restarting; dataset `--exclude` reaches existing captions, UTF-16 captions read,
  stale pairs pruned safely; music `--from` replays the planning pass; `-Weights`
  binds in-session, bare checkpoint names resolve; `status` 63 s -> 5 s and
  `music.py check` 28 s -> 0.7 s with no backend; mirror reads the volume serial;
  gates widened (parse gate 4 -> 21 files, release-verify = all offline CI checks).
  Verified by every local suite, and live on SwarmUI's bundled ComfyUI 0.45.0
  started headless: image render, MCP workflow render, music render and a
  sample-identical `--from` replay of a take with non-default planning settings.
  Released 2026-11-15: tag `v0.10.0` = `d9dd715` (PRs #43, #44); `ci` and
  `release-verify` green on that SHA; preflight 25 passed, 0 failed, 0 unverified
  (RELEASE: ELIGIBLE, backend up); published source archive byte-identical to the
  committed blobs (88 files); Dependabot and secret-scanning alerts 0 open; code
  scanning not configured.
- v0.9.0: music takes. Backend discovery (COMFYUI_URL, 8188, 7820-7832), `--count`, `--name`, `.json` sidecar per take, `--from`/`--reseed` replay, early-silence warning, `--tags-file`, `check --variant all`, language and lyric-length checks, no overwrite, console-encoding safety. Verified: `TESTS/test_music.py` (108 checks, stub backend); live through SwarmUI 0.9.8.4's backend with no `--url`: `integration_music.py` PASS (30 s, RMS 0.170, same seed twice gives identical samples), `--count 2`, `--from` replay bit-identical, MP3, a 40 s take that went silent at 34.1 s flagged; Asset Forge `audio-music` run end to end against the real tool. Not run: the five non-aio variants (weights not installed).
- v0.8.0: ACE-Step 1.5 music. `TOOLS/music.py` (+ `music.ps1`) generates through ComfyUI's native nodes; six variants in `presets/music/` (upstream Comfy-Org templates, MIT); `TOOLS/Install-MusicModels.ps1` size-verifies the weights; `status` reports ready variants. Verified: `TESTS/test_music.py` (generator vs templates vs installer, stub-backend CLI runs); all six graphs x flac/mp3/opus accepted by a headless ComfyUI 0.44.0 except for the uninstalled model files; a bad key and a bad `format.quality` were rejected. Live render verified 2026-11-13 on the RTX 4080 SUPER, ComfyUI 0.44.0: `aio` weights installed (10,025,478,736 bytes, size-checked), `integration_music.py --variant aio --seconds 30` PASS (30.0 s FLAC at 48 kHz, RMS 0.170, peak 0.992, ~9.5 s wall), plus a 75 s vocal take (seed 777) in about 6 s. Installer: a connection stuck under 5 MB/s for 30 s is dropped and resumed (`TESTS/test_music_install.py`, stub server); retries moved out of curl's `--retry`, which restarted files at byte 0. Not rendered: `turbo`, `turbo-4b` and the three XL variants (weights not installed); `--instrumental` was rendered, but whether `[Instrumental]` suppresses vocals was not judged by ear.
- v0.7.0: dataset pipeline end to end. `anima_dataset.py inspect` (read-only folder report with exact and near duplicates, sizes, tag statistics, next command), `validate` (folder or archive), booru prefix handling (`artist:` to `@name`, `rating:` to a safety tag), post-bookkeeping tags dropped and listed, Anima section order, duplicate and `--min-side` filtering, flat upload archive, `--json`. `TESTS/test_dataset_pipeline.py` drives real processes through a folder named with a space, `!`, parentheses and a non-ASCII letter. Not run: an actual upload, and the tagger path on a real collection in this release.
- v0.6.2: 3D generation widgets locked in `presets/3d/generation.json` (stock knobs; the 700,000 decimate value is a sculpt and fails the game-ready gate). `TOOLS/game-ready.ps1` delegates to Asset Forge `mesh-gameready`. Default budget `game` hard-fails above 20,000 triangles. comfy-forge does not ship a second optimizer.
- v0.9.1 (first tagged by mistake as 0.6.2): fixed the RES4LYF 1.2.1 / ComfyUI 0.45 breakage (removed `is_directml_enabled` call) by pinning RES4LYF 1.2.2; new TESTS/test_nodepack_compat.py guard in CI; verified with a real SwarmKSampler + beta57 render on woomixAnima_v180.
- v0.6.1: 3D templates verified end-to-end (idol/pixal3d single/pixal3d multi, see docs/3D-MODELS.md); docs/PRODUCTION-WORKFLOWS.md added (AssetForge vs comfy-forge decision matrix). Pixal3D recommended overall; Idol kept for previews.
- v0.6.0: repo renamed comfy-kit -> comfy-forge (state folder keeps `%LOCALAPPDATA%\comfy-kit`); `presets/3d/` ships Idol/Pixal3D templates; `TOOLS/Install-3DModels.ps1` downloads weights opt-in; docs/3D-MODELS.md is the decision guide (props -> Pixal3D single; characters -> turnaround sheet -> Pixal3D multi-view; previews -> Idol). 3D renders UNVERIFIED (backend not running).
- MCP is proven end to end: `test_mcp_handshake.py --workflow` enqueues through the MCP tool and waits for a rendered image.

**Log** — dtype policy, transactional writer, dependency resolver, safe model
publish, pinned node packs, live integration test, 0.10.0 audit fixes.
**Build/run** — no build step. `TOOLS/image-stack.ps1 <status|capabilities|doctor|start|stop|install|presets|generate|merge|mcp>`; `python TOOLS/model3d.py`, `python TOOLS/music.py`, `python TOOLS/anima_dataset.py`. Gate: `powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/preflight.ps1`. The installed commands (`comfy-forge`, `comfy-3d`, `comfy-music`, `comfy-dataset`) run this checkout.
**Logs** — backend started by comfy-forge: `%LOCALAPPDATA%\comfy-kit\logs\backend-*.log` (last 10 kept); record `%LOCALAPPDATA%\comfy-kit\backend.json`.
**Last good release** — v0.13.0 (`21d3c62`; `ci` and `release-verify` green on it).
**Live test** — `python TESTS/integration_live.py --url http://127.0.0.1:7821`
(use the backend's actual port; SwarmUI increments it when one is busy).
