# Changelog

## v0.22.0 - Edits by instruction (2026-12-29)

- **`generate -Edit photo.png -Prompt "make the jacket red"`** sends the picture to the installed instruction-edit model, with its preset. Until now an edit request went to a repaint on the image model. `plan` routes edits there, and photo requests to an installed photo preset.
- `plan` names the ComfyUI templates that do what no lane does: a cover of a song, textures for a mesh, a material from a photo, 4x upscaling. Sound and speech requests go to Asset Forge's `audio-sfx` and `audio-voice`.
- `status`, `capabilities` and `doctor` see models in `diffusion_models` and `unet` too, and the folders SwarmUI's settings name.
- `doctor` answers in under 1 KB (`-Full` for everything), `presets -Json` lists names (`-Name` or `-Full` for the settings), and every printed command runs from any folder.
- `workflow templates --ready` says when the backend's list was never read, and keeps that list where Windows does not clean it up.
- Every lane accepts `--json`. ComfyUI MCP moves to 1.3.3 (only its browser panel changed).

## v0.21.3 - ComfyUI MCP 1.3.0 (2026-12-25)

- The opt-in ComfyUI MCP config pins `comfyui-mcp@1.3.0` (was 1.2.7): the same 41 tools. It no longer sends a
  ComfyUI login to every address: only to this computer, the ComfyUI it was started with, addresses saved for that
  login and your own RunPod pods, and never on to another address after a redirect. An older entry keeps working.

## v0.21.2 - ready for ComfyUI 0.50.0 (2026-12-25)

- Every lane calls ComfyUI under `/api`. ComfyUI 0.50.0 warns that the same addresses without it will be
  removed, and a SwarmUI from 2026-12-24 on expects that version. Older ComfyUI versions have both, so nothing
  changes for them.
- Tested with SwarmUI at 2ee59f98 and its ComfyUI 0.50.0: start, an image, the shipped test graph, the pose
  nodes, the template list and a render through the MCP server.
- The opt-in ComfyUI MCP config pins `comfyui-mcp@1.2.7` (was 1.2.5). It has the same tools. An older
  entry keeps working.
- The MCP render test says why a job failed. It said "no image within 300s" also when the server had refused at once.

## v0.21.1 - the ComfyUI MCP entry leaves your ComfyUI alone (2026-12-24)

- The config `comfy-forge mcp` prints and writes now has `COMFYUI_MCP_PANEL_AUTOINSTALL=0`. Without it the
  ComfyUI MCP server installs its browser panel, a node pack, into your ComfyUI the first time it
  starts. An entry written by an older version keeps working and is not changed; run
  `comfy-forge mcp -Write -Agent <config>` again to renew it. `docs/UPDATING.md` says how to keep the panel.
- `generate` waits up to a minute for SwarmUI to open a session, as for every other step of a render. It gave
  up after ten seconds, so a server that was busy at that moment ended the render.

## v0.21.0 - a finished 3D model says how to look at it (2026-12-23)

- `model3d` ends with the commands that show the result from every side: `assetforge look` with seven
  views, and `eyeproof model` with the picture it was made from. They are printed and are in the JSON
  line and the sidecar as `look`. `TOOLS\game-ready.ps1` prints them too.
- When only one picture was used, the run says that the back and the sides were guessed by the model.
  With two or three views it names the sides that had no picture.
- When Asset Forge leaves a look check open for the game-ready mesh, the run prints the
  `assetforge review` command that stores the verdict, and the folder to run it in. Asset Forge 0.32.1
  leaves none after `mesh-gameready`, so `look.record` is `null` with it.
- The opt-in ComfyUI MCP config pins `comfyui-mcp@1.2.5` (was 1.2.0). Checked without a GPU:
  handshake, the same tool list, and a call against the test suite's stand-in for ComfyUI. A render
  through it was not run.
- The MCP handshake test no longer lets that server install its browser panel into the ComfyUI it
  finds. `docs/UPDATING.md` names that node pack and the setting that keeps it out.
- `hades-anima-suite` stays on its tested commit. The changes up to 0.5.0 were read and fit; the pin
  moves after its nodes have loaded and rendered in a running ComfyUI.

## v0.20.0 - any ComfyUI workflow, and no limits set by one model version (2026-12-23)

- New lane `comfy-forge workflow` (`TOOLS/workflow.py`): search the template library of the installed
  ComfyUI, `show` what a workflow needs and every input it has, `fetch` its missing models (listed
  first, SHA-256 checked), and `run` a template, a workflow file, an API graph, or the graph inside a
  PNG. It covers video, speech, segmentation, new image and 3D models: nothing in it names a model.
  Every result has a sidecar that runs again. Templates on a paid API are hidden and refused unless
  `--paid` is given. Guide: `docs/WORKFLOWS.md`.
- One command for every lane: `comfy-forge music generate ...`, `model3d`, `facevideo`, `dataset` and
  `window` work like the separate commands, which stay.
- `--set KEY=VALUE` changes any input of the graph in `music`, `model3d` and `facevideo`; `key=@file`
  reads a value from a file, in `generate -Set` too, where a picture is sent as a picture. A missing
  file is refused; `key=@@text` is a text that starts with @. `-Set` / `--set` may be repeated.
- `generate -Model <file>` without a preset uses a preset of that model's family, or SwarmUI's own
  defaults when there is none (`-Preset none` asks for them). Before, a model of another family got the
  Anima settings and rendered noise. The size defaults to the preset's own, else to what the
  model was made for, and an edit of one reference picture keeps that picture's shape.
- Limits that came from one model's documentation are gone or are warnings: song length, tempo, time
  signature and language, face templates, upscale factor.
- `plan` and `route` know the workflow lane, and answer a request they do not recognise with a workflow
  search instead of the image lane.
- A node pack that is newer than the pin, edited, or cloned from a fork counts as ready when it works.
  `install` moves a clean older checkout forward and never touches the others.
- Fixed: an earlier result's `.json` is never overwritten when its media file is gone; `generate -Json`
  always ends with the JSON line when a `-Set` file is missing; a usage error of any lane under `--json`
  is one JSON object with `fix` and `next`.
- Fixed: started from PowerShell 7, the Windows PowerShell 5.1 tools failed with `Get-FileHash` not found.
- Verified with real renders on SwarmUI 0.9.8.4 at 8cc46249 and ComfyUI 0.49.3; the ComfyUI MCP config pins `comfyui-mcp@1.2.0`
  (was 1.1.0).
- Guides rewritten: old measurements, dated verdicts and "do not change" rules are out, reasons are in.

## v0.19.0 - plans that match the request, budgets from Asset Forge (2026-12-22)

- `comfy-forge plan` and `route` write the command for what was asked, not one fixed line per
  lane: a song with vocals gets `--lyrics-file` and its length, an edit gets `-InitImage`, and
  `-Transparent`, `-Upscale`, a wide or tall frame, a turnaround sheet, a text-only 3D request
  and a character budget are filled in. A seamless texture request gets a note on how to make it
  repeat. "Restyle my character portrait" goes to the image lane instead of face video. `plan`
  also answers in about two thirds of the time.
- `generate -Set aspectratio=16:9` gives a wide image. SwarmUI ignores the ratio when it comes
  without a side length, so the picture came back square; the closing JSON line and the sidecar
  now report the size that was requested.
- `--game-ready` and `TOOLS\game-ready.ps1` accept every budget of the installed Asset Forge,
  `character` (100,000 triangles) and `full` (keeps everything) included, plus `--tris` and
  `--texture`. With Asset Forge 0.30.0 or newer your own number is used as given, over the budget
  too; an older one refuses the count and cuts the texture down, and the run says so. An unknown
  budget or an impossible number stops `model3d.py` before the render instead of after it, and a
  missing Asset Forge is said at the start. `game-ready.ps1 -Check` tests a budget without a model.
- The default budget is still `game`, 20,000 triangles. Asset Forge 0.30.0 keeps its textures up
  to 2048 (was 1024): the file can be larger, and `--texture 1024` gives the old size.
- `docs/GAME-READY.md` separates the real engine limits (Roblox: 20,000 triangles per mesh, 4,000
  per accessory) from Asset Forge's own budgets. When Asset Forge is installed beside this folder,
  the gate compares that table with it.
- The opt-in ComfyUI MCP config pins `comfyui-mcp@1.1.0` (was 1.0.0).
- `presets/ANIMA-HANDOFF.md` and the README name the model `install` really fetches
  (Anima aesthetic-v1.1, about 5.6 GB in all), not the older 2.9B preview.

## v0.18.4 - SwarmUI 786a93a5 (2026-12-18)

- Verified against SwarmUI 0.9.8.4 at 786a93a5 (from 76a1f293; upstream added alpha handling to
  init images on alpha-capable models and to the masked recomposite step), ComfyUI still on the
  0.49.3 stable tag, adopted by `docs/UPDATING.md`: node-pack compatibility clean, the full gate
  with the backend up (33 of 33), a real render (`integration_live.py`), a real song
  (`integration_music.py`, `aio`, same seed identical) and an inpaint through
  `generate -InitImage -Mask` (pixels outside the mask unchanged, the masked area repainted).
- No command, flag, preset or workflow change.

## v0.18.3 - SwarmUI 76a1f293, ComfyUI 0.49.3, learning loop (2026-12-18)

- Verified against SwarmUI 0.9.8.4 at 76a1f293 (one upstream fix to the video-cleanup
  workflow step) and its bundled ComfyUI on the 0.49.3 stable tag (from 0.49.2), adopted by
  `docs/UPDATING.md`: node-pack compatibility clean, the full gate with the backend up (33 of
  33), a real render (`integration_live.py`) and a real song (`integration_music.py`, `aio`).
- Agent rules: lessons in `lesson-inbox/` are taken on their merits (a defect is reproduced and
  fixed, anything else that holds is applied, the rest rejected with a reason), and anything
  learned about another owner's tool goes to that owner through the bundle's `lesson.py drop`,
  not only defects.
- The opt-in ComfyUI MCP config pins `comfyui-mcp@1.0.0` (was 0.52.214): a version-line
  release with nothing changed in tools, skills or configuration; handshake and a workflow
  render through it proven with the backend up.
- No command, flag, preset or workflow change.

## v0.18.2 - Node.js minimum in the doctor and MCP hints (2026-12-17)

- `comfy-forge doctor` and the MCP lane's fix text now say "install Node.js 22.14 or newer"
  when node or npx is missing. 0.18.1 changed only the README row and the requirements
  list, so these two hints still named Node.js 18, which `comfyui-mcp` 0.52.214 no longer
  supports.
- The repository contract checks that the README and every CLI hint name one Node.js minimum.
- No command, flag, preset or workflow change.

## v0.18.1 - comfyui-mcp 0.52.214, upstream declaration (2026-12-17)

- The opt-in ComfyUI MCP config pins `comfyui-mcp@0.52.214` (was 0.52.206). The releases
  in between fix the panel, ComfyUI-Manager installs and remote pods; the one behaviour
  change (an `upload_image` output sent to a loopback or LAN URL needs
  `COMFYUI_MCP_ALLOW_PRIVATE_UPLOAD=1`) is not a path comfy-forge uses. The package now
  needs Node.js 22.14 or newer, which README and the missing-Node hint now say.
- `upstreams.json` declares the external dependencies (node packs, SwarmUI, ComfyUI,
  `comfyui-mcp`, pinned model repositories) for an update watch to compare.
- No command, flag, preset or workflow change.

## v0.18.0 - current models and stack: ACE Music V1 Flash, FLUX.3 Klein, official Anima v1, ComfyUI 0.49.2 (2026-12-17)

Music
- ACE Music V1 Flash is the new default variant (`--variant flash`, `Install-MusicModels.ps1 -Set flash`,
  one 6.9 GB int8 checkpoint pinned by commit and SHA-256). Its score writer plans the song from
  the caption and renders up to 600 s at 48 kHz stereo. The graph is the stock Comfy-Org template
  (`presets/music/audio_ace_music_flash.json`) and is locked against it by `TESTS/test_music.py`.
- Flash has no BPM/key/time-signature/language inputs: when those flags are given they are written
  into the caption, and unset ones add nothing. `--duration` is a ceiling for Flash (no warning
  when a take comes in shorter), `--instrumental` sends empty lyrics, and `--shift`, `--lm-*` and
  `--no-audio-codes` are ignored with a warning. The six ACE-Step 1.5 variants are unchanged and
  stay available through `--variant`.
- Each take's sidecar records which musical settings were set on purpose (`explicit`). Replaying a Flash take with `--from`
  sends the same caption again, rather than adding the default BPM and key, and `--time-signature 6` reaches Flash as 6/8.

Images
- The FLUX.1 presets are gone; three FLUX.3 Klein presets replace them (`FLUX3 Klein - Official
  (ER-SDE, 16 steps)`, `- Fast (8 steps)`, `- Edit 1.5MP`). There are still 42 presets.
- `COMFY_FORGE_MODEL` is a per-family default. It is used only when it matches the preset's family,
  so `COMFY_FORGE_MODEL=woomixAnima_v180` sets the Anima model and leaves Z-Image and FLUX.3
  presets alone (the skip is printed). Before this, it was applied to every preset.
- `docs/IMAGES.md` names the models a 16 GB card should run for anime (Anima aesthetic-v1.1 or
  woomixAnima v1.80, with turbo-v1.2b for drafts), photoreal (Z-Image Turbo int8) and edits
  (FLUX.3 Klein bf16).

Install
- `install` now fetches the official Anima aesthetic-v1.1 (28 blocks, 4.2 GB) instead of the
  40-block 2.9B preview. The preview (bf16 and int8) and turbo-v1.2b remain as optional pins.
- If SwarmUI re-saved a model's header with its own metadata, the file is still recognised:
  its tensor bytes are checked against a pinned `tensor_sha256`, so it is not downloaded again.
  Previously SwarmUI's re-saved Qwen Image VAE was reported as missing.
- Without curl.exe, the model download fallback writes to a literal path. Under Windows PowerShell
  5.1, `Invoke-WebRequest -OutFile` treated `[ ]` in a model folder as a wildcard and wrote
  nothing (`Unable to find the specified file`). The fix is reproduced in `TESTS/test_installers.py`.

Stack (verified on this machine and pinned in the lock)
- SwarmUI 0.9.8.4 at de0539df, its bundled ComfyUI 0.49.2, RES4LYF 1.2.3 and ComfyUI-SYSTMS-Pose
  0.2.0 (13 nodes; the 9 from 0.1.0 are kept).
- `docs/UPDATING.md` describes updating SwarmUI and its bundled ComfyUI, with a rollback.
- `integration_music.py --variant flash` accepts a take shorter than the ceiling. The live tests
  now default to `woomixAnima_v180`.

## v0.17.0 - the PATH command keeps the agent contract; generate saves any file name (2026-12-15)

The agent contract on the command agents actually run
- `comfy-forge plan "<request>"` (also `plan -Prompt ...`) names the lane and command for
  a request, as JSON with `ok` and `next`; `route` answers the same way.
- `capabilities`, `doctor` and `status -Json` print one compact line, brief by default
  (under 8 KB here: 7 KB instead of 24 KB): no route keywords, missing variants by name,
  at most 20 checkpoints, guides relative to `root`, no GPU notes. `-Full` / `--full`
  gives the whole report.
- A usage error (unknown verb or argument, `plan`/`route` without a request) exits 2, not
  1; with `--json` it is one JSON object on stdout with `error`, `fix` and `next`, and
  nothing on stderr. A typo names the verb it was close to. Refusals and failures keep
  exit 1 and their closing JSON line.
- `comfy-forge.cmd` (TOOLS/comfy_forge.py) reports its usage errors as the same JSON
  envelope with stderr empty, prints compact JSON to a pipe, and passes `doctor --full`.
- `TESTS/test_agent_contract.py` now holds the PATH launcher (read from
  `uabs-companion.json`) and `comfy_forge.py` to the contract: exit 2 with empty stderr,
  `next`, and the 8 KB ceiling.

Fixes
- `generate` downloads each image to a literal path. A SwarmUI name with `[ ]`, or an
  `-Out` folder with them, made Windows PowerShell 5.1's `Invoke-WebRequest -OutFile`
  write nothing and the rename fail. The local name is now the server's with `[ ] * ?`
  and characters Windows refuses turned into `_`, capped at 60 characters (long prompts
  and model names reached the 260-character path limit). A download that writes nothing
  is a named failure.

Docs and records
- AGENTS.md (now 9 KB, was 14 KB) names both entry points, the exit-2 usage contract
  and measured gate times (about 45 s quick, 150 s full). The per-lane agent rules moved
  into the opening "Rules for agents" section of each guide. `CLAUDE.md` is `@AGENTS.md`
  and ships in the release archive.
- STATE.md is current truth only; PLAN.md holds open rows only (the release, and the
  items that need the operator). `test_repo_contract.py` checks both, that QUALITY.md
  assesses the current version, and that no tracked file names this machine's checkout
  path or another name; `test_release_build.py` checks that every tracked file the agent
  docs and README name is in the archive (or is checkout-only, as AGENTS.md says).

## v0.16.4 - agent contract docs (2026-12-12)

- Re-cut of 0.16.3 (its tag is locked by GitHub's immutable-release protection after the 0.16.3 release was deleted during a republish; the tag itself cannot move either). Same tree plus the agent-contract block in AGENTS.md.

## v0.16.3 - agent contract (2026-12-11)

- Re-cut of 0.16.2: its tag name cannot be re-created after a mistaken deletion (repository ruleset), so the same tree ships as 0.16.3.
- `comfy-forge plan|doctor|capabilities`, lane passthrough, opt-in MCP bridge (`forge_mcp.py`), agent-contract test in preflight. No command, flag or workflow changes.

## v0.16.2 - agent contract (2026-12-11)

AI-first contract: --json accepted on every command, capabilities and plan on every forge, an opt-in stdio MCP bridge (python forge_mcp.py: plan, capabilities, doctor, run), and an agent-contract test in the suite. Gains `comfy-forge plan|doctor|capabilities` and one entry point per lane.

## v0.16.1 - plain wording in the merge guide

Docs only; no command, flag, preset or workflow change.

- `docs/MERGE.md` now describes the ComfyUI merge node's save step as inactive by
  default, in plain terms. The command line remains the way to write a merged
  `.safetensors` file to disk.

## v0.16.0 - audit: no tool loses a file, every failure answers in JSON, face video on the shared helpers

Fixes that keep files safe
- `anima_dataset.py build --limit N` into a dataset that is already built is refused
  with a trial command (`--out "<out>-trial"`). Before, every earlier pair whose source
  the limit cut was pruned as "removed".
- `build --resume` keeps a hand-edited caption that is not UTF-8 untouched and reports
  it (`caption-not-utf8`, exit 2) instead of rewriting it with replacement characters.
- `image_window.py crop` refuses to write over an earlier window (`--force` to
  replace) and always refuses when `--image` or `--mask` is one of its own outputs;
  `crop`, `paste` and `sheet` save through a temporary file and rename it.
- `model-install-lib.ps1` never adopts or deletes a `<file>.part` it cannot prove it
  wrote (a browser download of the same name stays where it is).
- `mirror-lib.ps1` removes its staging file when a copy or move fails.
- `build_release.py` never leaves `.second` behind when the reproducibility check
  fails; `model3d.py` repairs a `.glb` through a temporary file.

Fixes that make results true
- `merge_anima.py` refuses an fp8 (or any non-float) donor tensor by name instead of
  blending raw byte values; `--weights "0.5,"` is a named error; a new `--out` folder
  is created; `--help` works without torch.
- `anima_dataset.py`: a `--zip` of sources dated before 1980 works; `validate` on a
  corrupt archive is FAIL exit 2, not a `zlib.error` traceback; a build that exports
  nothing exits 2; `inspect` reports near-duplicates across two exact-duplicate groups.
- `image_window.py sheet` checks the image size like `paste`; 16k x 16k images open
  (Pillow's decompression-bomb limit raised to 2^30 pixels for this tool).
- `Ensure-AnimaSwarmUI.ps1 -SwarmUIRoot X` keeps the other recorded frontends in the
  install record (the 3D, music and face-video installers read it); `-Force` help and
  the "differs" warning say what happens to a file of another hash.
- `py-launch.ps1` skips the Microsoft Store `python` stub and interpreters older than
  3.10, and exits 1 when nothing started.
- `check_deps.py` reads a `requirements.txt` with a BOM and reports a malformed
  `pyproject.toml`; `validate-lock.py` decodes `gh` output as UTF-8.

The machine contract
- `image-stack.ps1 generate -Width abc -Json` (and every number option) is a named
  refusal with an example and the JSON line, not a PowerShell binding error. Numbers
  are read with the invariant culture (`1.5`, never `1,5`); `NaN` and `Infinity`
  are refused.
- `facevideo.py` usage errors (missing picture, unknown flag, missing `--image`) end
  with the JSON line on `pose`/`morph`/`video`, and every input is checked before the
  backend is started; progress goes to stdout, so stderr is empty on success.
- `model3d.py generate` ends with the JSON line when a template does not convert.
- The orphaned-backend notice goes through the run's warnings (in the closing line's
  `warnings`), not stderr of a successful run.

Integrity
- `presets/anima-manifest.json` points at two pinned Hugging Face commits, not the
  moving `resolve/main` (all four files re-verified by size and SHA-256).
- `Install-Tagger.ps1` uses the same transaction as the other installers: pinned
  commits, byte count and SHA-256 per file, `-WhatIf`, resume, one-line failure.
- `model-install-lib.ps1`: a clean download with the wrong hash fails without a
  second full download; a short download continues once.

Speed
- `facevideo.py check` with no backend: 28.3 s -> 1.2-2.9 s (parallel port probe,
  shared with music and 3D; five runs on a busy machine).
- `doctor` / `capabilities` / `route`: node-pack state asked once per pack per run
  and `git --version` once per process: 32 -> 13 git processes per `doctor`, median
  4.10 s -> 2.79 s (five runs each, interleaved, same busy machine).
- `image_window.py sheet`: no full-image copy per take (4 takes on a 144 MP image
  0.85 s -> 0.51 s).

Face video
- `facevideo.py` runs on the music/3D helpers: orphaned backends skipped,
  `COMFY_FORGE_PROBE_PORTS` honoured, `.part` downloads, queue-aware waiting,
  `--version`. An offline CLI test runs it against the backend stub.

Verified live (RTX 4080 SUPER, ComfyUI 0.45.0 through SwarmUI)
- A pose video from a new Anima portrait through the reworked tool: 81 frames at
  768x768 in 6.0 s, dots on the eyes, brows, nose and lips, the mouth wave visible
  across frames, stderr empty. `integration_live.py`, the MCP workflow handshake,
  face-video node registration and `integration_music.py` all pass.

CI
- A Python 3.15 job beside 3.14; the required `test` job keeps its name.

## v0.15.1 - face video: photoreal portraits verified, odd-size guard

Fixes
- `facevideo.py` refuses odd pixel dimensions up front with the resize fix named.
  Live, a 1347x1500 (and a 2419x3225) portrait ran the whole pose graph and only
  then failed inside SaveVideo: libx264/yuv420p cannot encode odd sizes. The refusal
  now happens before anything is submitted (exit 2), pinned by
  `TESTS/test_facevideo.py`.

Verified
- Photoreal portraits track and render: face crops of three photographs (frontal,
  ~25 degree head tilt, squinting smile) all show the 0.4B dots on the features in
  the pose overlays, and the frontal portrait's Wan render holds identity with the
  template's wink landing mid-cycle (some skin smoothing; the winking side's brow
  can fade at the bottom of the wink). See `docs/FACE-VIDEO.md`.

## v0.15.0 - face-video lane (SYSTMS-Pose + Sapiens2, Wan 2.2 VACE)

New lane
- Portrait pose video and portrait-to-video (`TOOLS/facevideo.py`, `docs/FACE-VIDEO.md`):
  Sapiens2 finds 308 landmarks on a face; SYSTMS-Pose drives them by FaceFX template
  (`pose`), by retargeted expression references (`morph`), or feeds them to Wan 2.2
  VACE FP8 (`video`, 512x704). Both node packs are pinned in
  `config/dependencies.lock.json` and installed by `image-stack.ps1 install`; weights
  are opt-in through `TOOLS/Install-FaceVideoModels.ps1` (`pose` set 1.6 GB, `video`
  set ~43 GB), each file pinned to a Hugging Face commit with byte count and SHA-256.
  `capabilities` / `doctor` / `status` / `route` carry the lane with its fix commands.
  Verified on an RTX 4080 SUPER with ComfyUI 0.45.0: the 0.4B pose checkpoint tracks
  an Anima portrait cleanly (the lane's kill criterion; the 1B checkpoint was not
  downloaded), and the Wan render (81 frames) took ~95 s at 13,880 MiB peak VRAM with
  identity held. LTX 2.5 / MiniMax H3 lanes and photoreal portraits are not verified
  and not productized. One conversion trap is pinned by test: FaceBank's autogrow
  images must be sent as flat dotted API keys, or the backend drops them silently
  and the morph video comes back frozen.

## v0.14.1 - orphaned backend detection, companion manifest kind

Fixes
- A ComfyUI backend that outlived the SwarmUI that started it (its parent process is
  gone) still answered `/system_stats` and `/object_info`, so `status` called it the
  music and 3D target, and `music.py` / `model3d.py` sent jobs to it. It has no
  console, so every sampler failed with `OSError [Errno 22]`, and it held VRAM. Such
  a listener is now passed over by discovery (`image-stack.ps1`, `music.py`,
  `model3d.py`); `status` prints a warning with the `taskkill` line that ends it, and
  `doctor` / `capabilities` list it under `backend.orphaned` and as a `discovery`
  health warning. With only an orphan answering, the backend is started fresh as
  before. Reproducer: `TESTS/test_music.py` (`test_orphaned_backend`).
- `uabs-companion.json` declared `install.kind: source_only` while naming the release
  archive and `SHA256SUMS`; the bundle's registry rejects that pair and fell back to
  its built-in row. The kind is now `release_zip`, which is what the release
  publishes.

## v0.14.0 - owner upgrade: safe dataset builds, verified downloads, one gate, reproducible releases

Nothing was removed or renamed: every command, flag, file format, preset and model
choice works as before. New JSON keys and parameters are additions.

Data safety
- Dataset build: `--out` that is the source folder under another letter case is
  refused, and so is a folder inside the source that already holds files that are not
  a comfy-forge dataset (both used to overwrite source files with exit 0).
  The stale-file prune never removes a pair the current run wrote. Two images can no
  longer land on one output name. `--zip` does not replace a file that is not a
  comfy-forge archive without `--force`.
- Dataset results are true: a failed write is `write-failed` (exit 2) and the manifest
  and archive are built from what is on disk; a truncated JPEG is `unreadable`; the
  duplicate that is kept is the one with a usable caption; `@_@` stays a tag;
  `--resume` keeps a hand-edited caption as written; a source image named `trigger.*`
  no longer breaks the archive; manifest, review file and archive are written whole
  or not at all.
- `image_window.py paste` keeps transparency and honours EXIF orientation.
- A download that fails midway never leaves a truncated image, song or `.glb` under
  its final name. `model3d.py --game-ready` no longer replaces an existing file.
- Two `generate` or `start` calls at the same moment start one backend, not two.

Downloads and installs
- 3D and music weights are pinned to a repository commit with byte count and SHA-256
  and verified before they are moved into place (3D had no check; music checked size
  only). A partial download a server cannot resume is restarted once instead of
  failing forever.
- `install`: no crash for a ComfyUI one folder below a drive root or a model folder on
  an unmounted drive; an explicit `-SwarmUIRoot` / `-ComfyUIRoot` that is not an
  install is an error instead of being ignored; a sibling folder such as
  `SwarmUI-Comfy` is no longer taken for a folder inside `SwarmUI`; models are not
  re-hashed on every run; a crash during a model replacement always restores the old
  file; leftover staging folders are cleaned up.
- A node-pack folder that is moved aside gets a name ComfyUI does not load.
- The install record is read as UTF-8, so a folder with a non-ASCII name is found.
- One state folder for every script, including a host that redirects
  `%LOCALAPPDATA%` (then `%USERPROFILE%\.comfy-kit`); see `docs/UPDATING.md`.
- Mirror: file names containing `%` or `[` link correctly; no English-only parsing.
- Merge report: `full_checkpoint` means encoder and VAE; the dry run breaks kept
  tensors down by role.

Contract for programs
- A mistyped verb, an unknown flag or a stray argument is a named error with one
  working example, not a PowerShell binding error. (A value of the wrong type for a
  typed flag, such as `-Width abc`, is still reported by PowerShell itself.)
- With `-Json` / `--json`, a run that fails still ends with one JSON object:
  `{"ok": false, "error": {"message", "example"}}`. `music.py generate` and
  `model3d.py generate` always do, usage errors included, and list the files already
  written. The closing line of a generating command that succeeded carries `"ok": true`.
- Warnings from `music.py` and `model3d.py` are in the closing JSON (`warnings`);
  stderr stays empty on success.
- New `-Json` output: `presets`, `mcp`, `start`, `stop`, `merge`, `status`;
  `music.py check --json`, `model3d.py check --json`.
- `doctor` / `capabilities` gain `health` (`ok`, and each problem by cause - toolchain,
  discovery, payload - with the command that fixes it) and per-lane `guide`,
  `keywords`, `avoid`. `doctor` still always exits 0.
- New `route -Prompt "<request>"`: the lane and command that fit a request, as JSON.
- Dataset tool: JSON on every failure, usage errors show an example, `--dry-run` and
  `inspect` exit 2 when the real build would leave an image out. A missing
  `onnxruntime` is a clear message instead of a traceback. `dataset.ps1`, `music.ps1`
  and `model3d.ps1` pass empty and quoted arguments through unchanged and no longer
  die when the caller redirects stderr.

Speed
- `doctor` 5.9 s to about 2 s, `status` 4.9 s to about 2.4 s (no more importing torch
  to see whether it is installed; one port probe per run).
- The gate 170 s to about 60 s: checks run three at a time.

Gate and release
- New `verify [-Quick] [-Only <pattern>] [-Json]`: `TOOLS/preflight.ps1` holds the one
  list of checks, prints each with its time and the failing lines, and with `-Json`
  ends in a `failures` list. CI runs the same script, on Python 3.13 and 3.14.
- `TOOLS/build_release.py` builds the release archive twice from the tag and compares
  the bytes. Releases now carry the archive, `SHA256SUMS`, `MANIFEST.json`,
  `RECEIPT.json` and a build provenance attestation.
- New `SECURITY.md`, `DECISIONS.md`, `uabs-companion.json`, `.gitattributes`.
- New tests: `test_repo_contract.py` (facts written in two places stay equal),
  `test_release_build.py`, reproducers for every fixed defect.

## v0.13.0 - large-image repair: windows, appended negatives, sortable batches

From a session that outpainted and repaired a 2560x1440 wallpaper with `generate`.
- `generate -NegativeAppend "<text>"` adds to the preset's negative prompt (or to
  `-Negative`) instead of replacing it. `-Negative` alone still replaces it, as before.
- With `-Count` above 1, every file name ends in `-s<seed>`. SwarmUI names all images of
  a batch alike, so they used to arrive as `name.png`, `name-1.png`, `name-2.png`, which
  sorts out of batch order and once led to the wrong take being picked by position.
- New `TOOLS/image_window.py` (Pillow only): `crop` cuts a window from a large image with
  a mask feathered along the window edges that lie inside the image, `sheet` shows every
  take pasted into its surroundings with its file name, `paste` puts the chosen take
  back through the same mask into a new file (never overwriting). `--takes` expands a
  file pattern itself, since PowerShell passes `*.png` through unexpanded.
- `docs/IMAGES.md`: window-by-window repair, measured creativity ranges for an anime
  model, guides over prompts, narrow masks, and matching the original's colour and grain
  after outpainting.
- Docs use a neutral name for one example merge donor.
- New `TESTS/test_image_window.py` (in preflight, `ci` and `release-verify`); new
  `test_generate.py` cases for `-NegativeAppend` and batch names.
- Verified live: crop -> 3-take masked `generate` with `-NegativeAppend` -> sheet -> paste
  on a real render; the sidecar's negative is the preset's plus the appended terms.

## v0.12.0 - speed: measured time budget, GPU-Forge view of the card

- `capabilities` and `doctor` gain a `gpu` object: GPU-Forge's read-only view of the
  card (`card`, `core_offset_mhz`, `mem_offset_nvml`, `power_limit_w`,
  `power_default_w`), its commands (`status`, `presets`, `unlock`) and three measured
  speed notes. Read through `gpuforge oc status` (~0.4 s); `available: false` when
  GPU-Forge is not installed, an `error` field when it does not answer.
  `COMFY_FORGE_GPUFORGE` names the command, `none` turns the probe off. `status`
  prints one `gpu` line. comfy-forge never changes clocks, presets or the unlock.
- `docs/SPEED.md`: where render time goes, measured on an RTX 4080 SUPER. Backend cold
  start ~49 s; a warm Anima 1024 image 13-16 s (compute-bound, ~290 W); a warm 120 s
  `aio` song 10-45 s, of which the LM planning pass is 70-85 % (3.5-9 s with
  `--no-audio-codes`). What helps, biggest first: keep the backend running across a
  batch, `--no-audio-codes` where the planned structure is not needed, then GPU compute
  (the tensor unlock is the GPU-Forge change that targets image sampling; untested here).
- SwarmUI already launches ComfyUI with `--fast fp16_accumulation cublas_ops`; nothing
  to add there.
- New `Test-CliSurface.ps1` cases: GPU state read from a stand-in `gpuforge`, probe
  off, and a broken `gpuforge` that leaves `doctor` at exit 0.

## v0.11.3 - clean `--version` for every command

Fixed:
- `comfy-forge --version` printed a PowerShell parameter-binding error instead of the
  version. `image-stack.ps1` now answers `--version` (also `-Version`) with
  `comfy-forge <VERSION>` and exit 0. `comfy-music`, `comfy-3d` and `comfy-dataset`
  (`music.py`, `model3d.py`, `anima_dataset.py`) accept `--version` too, with the same
  line. `TESTS/Test-CliSurface.ps1` asserts all four.

Checked, unchanged: HaDeS-Anima-Suite and RES4LYF pins, `comfyui-mcp` 0.52.206 and the
  workflow actions are current upstream.

## v0.11.2 - maintainer audit: fixes, one copy of each helper

Fixed (broken or untrue before):
- An unreadable install record (`anima-swarmui.json`, half-written or hand-edited) no
  longer ends every verb with a `ConvertFrom-Json` traceback. `status` names it and
  carries on; `capabilities`/`doctor` report it under `install_record` (`readable`,
  `error`). `doctor` now really always exits 0: anything that stops the report is
  one JSON object with an `error` field.
- `generate` never overwrites an earlier image or its `.json` sidecar in `-Out`;
  a repeated SwarmUI file name gets `-1`, `-2`, ... like `model3d.py` and `music.py`.
- `COMFY_FORGE_STATE_DIR` now moves the state folder for every script: `install`
  (`Ensure-AnimaSwarmUI.ps1`) and the 3D/music weight installers used to read and
  write `%LOCALAPPDATA%` regardless, so one run could read one install record and
  write another.

One copy of each helper (overlaps removed):
- ComfyUI candidate folders, install-record paths and the Asset Forge locator live
  in `TOOLS/comfy-root-lib.ps1` only. `image-stack.ps1` had its own drifted list
  (it missed `~\ComfyUI_windows_portable\ComfyUI`) and its own state-path logic;
  `game-ready.ps1` had its own Asset Forge search.
- `music.ps1`, `model3d.ps1` and `dataset.ps1` share `TOOLS/py-launch.ps1`; they stay
  parameter-less entry points with the same names, arguments and exit codes.

Gates and docs:
- `release-verify.yml` pins Python 3.13 like `ci.yml`, so the tag gate tests the
  interpreter the PR gate tested.
- New tests: unreadable install record (`Test-CliSurface.ps1`), no overwrite
  (`test_generate.py`), state folder honoured by `install` and the weight installers
  (`Test-AnimaInstall.ps1`, `test_installers.py`, the installer case now also points
  `LOCALAPPDATA` at a scratch folder so it can never touch a real record), launcher
  forwarding and exit codes (`Test-CliSurface.ps1`).
- `docs/UPDATING.md`: how to update comfy-forge itself and what to remove to
  uninstall it. Script help examples pass `-ExecutionPolicy Bypass`. The lock lists
  `comfyui-mcp` under `npm_packages` (it is not a Python package). STATE, PLAN and
  WORKSPACE_OWNERSHIP brought up to date.
- Checked current, no bump: HaDeS-Anima-Suite and RES4LYF pins are their upstream
  heads, `comfyui-mcp` 0.52.206 is npm latest, the action pins are latest.

## v0.11.1 - doctor health-check alias

- `image-stack.ps1 doctor` is a health-check alias for `capabilities`: the same
  one-JSON-object lane report (every lane, whether it is ready, the command that runs
  it and the command that fixes what is missing), and it always exits 0. A lane that
  is not ready because the backend is down is data in the JSON, not a failed command,
  so an automated check that runs `doctor` no longer reads a cold stack as broken;
  `generate` starts the backend on its own.
- New `TESTS/Test-CliSurface.ps1` case asserts `doctor` exits 0 with the capabilities
  JSON. No shipped behaviour changed beyond the added verb; `capabilities` and
  `status` are untouched.
- Test-only: the `backend_stub.py` loading window now starts at first contact instead
  of process start, so `test_generate.py`'s "start waits until the backend has loaded"
  assertion is deterministic on a slow runner (it was a pre-existing race, not a
  product change).

## v0.11.0 - every generative lane, with no human step

**After the release (docs and CI only, not tagged)**
- README rebuilt: cover image, proof screenshots from real runs (status and a seed-1
  render, 3D variant check and a music take, a dataset build) and the image that run
  wrote; install steps, commands, how it works and what is verified, in one place.
- Every documented `powershell -File ...` command now passes `-ExecutionPolicy Bypass`:
  on a default Windows install the old form stopped at "running scripts is disabled on
  this system".
- Corrected: the merge `--dry-run` hint (it is a `merge_anima.py` flag, not an
  `image-stack.ps1` one), the embedded Python version (3.13), the dataset exit-code
  wording (an exact duplicate left out still exits 0), the 3D timing note, the banner's
  preset count (42), and example paths that named a real drive.
- CI runs with a read-only `GITHUB_TOKEN` (`permissions: contents: read`), which closes
  the code-scanning alert `actions/missing-workflow-permissions`.

For an agent that can only write text and code: a prompt becomes an image, a
game-ready 3D model or a song with no window to open and no server to start by
hand. Six defects found on the way are fixed; each has a test that fails without
the fix.

**New**
- `TOOLS/model3d.py` (and `model3d.ps1`): image, turnaround or text to a 3D model.
  `generate --image f.png --game-ready` uploads the picture, runs the shipped
  template, saves the `.glb` with a sidecar, and hands it to Asset Forge's
  `mesh-gameready`. `--prompt "..."` renders the picture first. Variants: `pixal3d`,
  `pixal3d-multi` (a four-view sheet, or `--views front,left,back,right`),
  `trellis2`, `idol`. `variants`, `check` and `build` work like the music tool's.
  The graph that runs is the template file itself, converted to API format at run
  time (subgraphs expanded, constant switches folded, previews dropped), so
  `presets/3d/generation.json` now guards what executes and no second copy of the
  graph exists. Before this the templates could only be run by hand in the node
  editor.
- `image-stack.ps1 start` / `stop`: SwarmUI headless (no window, no browser), or a
  standalone ComfyUI when there is no SwarmUI. `start` waits until SwarmUI's
  ComfyUI backend has loaded, not just until the web server answers. `stop` ends
  only the process `start` launched; a record whose pid now belongs to something
  else is discarded, never acted on. While the backend is rendering (its own
  queue or SwarmUI's), `stop` refuses unless `-Force` is given, so a job another
  tool sent to the same backend is not killed.
- `generate`, `model3d.py generate` and `music.py generate` start the backend
  themselves when nothing answers and leave it running. `-NoStart`, `--no-start`
  or `COMFY_FORGE_NO_AUTOSTART=1` turn that off; an explicit `-Port`, `--url` or
  `COMFYUI_URL` is never replaced by another server.
- `generate` options: `-Negative`, `-InitImage` with `-Creativity` (image to
  image), `-Mask` (inpaint), `-Lora name[:weight]`, `-Transparent`, `-Tileable`,
  `-Upscale` (SwarmUI only resizes when a refiner method, a control share and an
  upscale method are all sent; all three are), `-Set key=value` for any other
  SwarmUI parameter, and `-Json` for a
  closing JSON line. Every image gets a `.json` sidecar with its own seed. A random
  seed is chosen here and reported, so any render can be repeated. `docs/IMAGES.md`.
- `image-stack.ps1 capabilities`: one JSON object with every lane (image, 3D,
  music, dataset, merge, MCP), whether it is ready, the command that runs it and
  the command that fixes what is missing. `status` gained a `3d` line.
- `comfy-forge --help` and `-h`.

**Broken**
- `generate` with no `-Model` asked for `Anima/Anima-2.9B-preview-v1.safetensors`
  whether or not SwarmUI had it, and used it for every preset, FLUX and SDXL
  included. On an install whose checkpoints live elsewhere the default render was
  refused. The model is now the preset's own, else `COMFY_FORGE_MODEL`, else the
  first one SwarmUI lists for the preset's family; `-Model` takes a bare file name;
  a name that fits two files, or a preset with no model of its family installed, is
  refused with the list of what is there.
- `comfy-forge --help` failed with "A parameter cannot be found that matches
  parameter name '-help'": the registered command passes its arguments straight to
  `image-stack.ps1`.
- A prompt with characters outside Latin-1 (Japanese names, for one) reached
  SwarmUI as question marks, and an image SwarmUI named after such a prompt could
  not be downloaded: Windows PowerShell 5.1 sent and read the API as ISO-8859-1.
  Requests and replies are UTF-8 now.
- `status` ended in a Python traceback on any interpreter without torch instead of
  reporting `missing merge deps`: under `ErrorActionPreference=Stop`, 5.1 turns a
  redirected stderr line into a terminating error. The same pattern hid the
  installer's "could not check out the pinned commit" message behind a crash. Every
  such call goes through one helper now.
- The mesh nodes write a zero-length normal on a few vertices of every Pixal3D
  mesh (8 of 424,368 on the test axe), which is invalid glTF and an error in the
  Khronos validator. `model3d.py` repairs them (the normal of a triangle that uses
  the vertex) and changes nothing else in the file.
- `-Tileable` with a transformer model (Anima, FLUX, Z-Image) failed inside the
  backend with "ctypes objects containing pointers cannot be pickled"; it is now
  refused before anything is sent, with what to use instead.
- ComfyUI nodes that describe a choice as `["COMBO", {"options": [...]}]` were read
  as having no options, so a model file that was present was reported missing.

**Fragile**
- A backend started from a command whose output is captured kept that pipe open,
  so the caller waited until the backend exited. `start` launches it detached.
- Waiting on a long render (a 700,000-triangle bake), one slow `/history` reply
  failed the whole music or 3D job; the wait now retries and gives up only when
  the backend keeps refusing.
- SwarmUI restarts a backend that failed to load; `start` no longer gives up on
  the first `errored` reading.
- `Install-MissingRequirements` carried an unreachable branch after its
  clone-failure `continue`; removed.

**Tests**
- `TESTS/test_generate.py`: the real CLI against `TESTS/fixtures/backend_stub.py`
  (a stand-in for SwarmUI and ComfyUI that records every request), with `start`
  and `stop` driving a real process through a fake SwarmUI folder and the state
  folder redirected by `COMFY_FORGE_STATE_DIR`.
- `TESTS/test_model3d.py`: every variant converts; the converted graph carries
  the locked sampler, decimate and bake values; the branch a switch does not take
  is gone; `variants` and the installer agree; subgraphs keep values and wiring;
  the CLI uploads, queues, saves and skips previews; glTF repair is byte-exact.
- Both run in `preflight.ps1`, `ci.yml` and `release-verify.yml`.
  `Test-CliSurface.ps1` covers `--help`, `-h` and `capabilities`.

## v0.10.0 - audit: fixes for broken and untrue behaviour

A full audit of the tools, tests, gates and docs. Every fix below was reproduced
first and has a test that failed before it and passes now.

**Broken**
- `image-stack.ps1 mcp -Write` damaged the agent config it edited: non-ASCII text
  came back as mojibake, anything nested deeper than 12 levels was replaced by a
  string, a BOM was added, and no backup was kept. It now goes through
  `TOOLS/mcp_config.py`: the rest of the file is kept as it was (text, nesting, key
  order, BOM or not), the old file is saved as `<file>.bak-<time>`, the new one is
  written to a temporary name and renamed, an identical entry changes nothing, and
  a file that is not a JSON object is refused untouched. (`TESTS/test_mcp_config.py`)
- `Install-3DModels.ps1 -WhatIf` crashed with "Cannot find drive" on any machine
  without a `D:` drive; `Install-MusicModels.ps1` did too when no install record
  existed. Both now use one resolver (`TOOLS/comfy-root-lib.ps1`) whose probes never
  throw, and the 3D installer now finds the SwarmUI the install record names.
  (`TESTS/test_installers.py`)
- Dataset: `--exclude` only filtered tagger predictions, so `--exclude watermark`
  kept `watermark` in every existing caption - the case `inspect` recommends it for.
  It now filters every caption, matches an artist tag by name, and notes each
  removal in `_review.tsv`.
- Dataset: a caption saved as UTF-16 (Windows PowerShell 5.1's `>`) was exported as
  NUL-separated letters with status `ok`. UTF-16 with or without a BOM is now read
  as text.
- Dataset: rebuilding after a source image was removed left the old pair in the
  output, and `validate` failed the folder the tool had just written. Such pairs
  (and ones now left out as duplicate or too small) are removed while they still
  hold what the tool wrote; a hand-edited file is kept and reported; a failed
  regeneration keeps the previous pair. (`TESTS/test_dataset_regressions.py`)
- Music: `--from` did not replay `--no-audio-codes` or the `--lm-*` values the
  sidecar recorded, so a "sample for sample" replay could be a different song.
- `merge -Weights 0.85,0.75` failed to bind when called from a PowerShell prompt.
  `-Donors "name.safetensors"` (the README example) now resolves a bare name in the
  model folders; a name matching two files is refused with both paths.
- The merge engine's stderr could become a terminating error under
  `ErrorActionPreference=Stop`, skipping the exit-3 fallback-anchor retry.

**Untrue**
- The installer wrote a `PRESETS-IMPORT.md` into SwarmUI saying RES4LYF names are
  not used; three shipped presets use them.
- Docs: two commands whose backslash escapes had become control bytes
  (`TESTING.md`, `UPDATING.md`), MERGE's sample output from the old dropped-anchor
  run, DATASET contradicting itself on style filtering and near duplicates, the
  presets README (39 presets, "RES4LYF cannot be used"), the handoff's state path
  and staging, and the AssetForge page (`COMFY_FORGE_ROOT`, the `audio-music` recipe
  that was verified, an `image-stack.ps1 --json` that does not exist).
- `release-verify` said it ran the same checks as CI and ran a subset; it now runs
  every offline check. `preflight.ps1` lacked the node-pack compat scan.

**Fragile / slow**
- `status` took 63 s and `music.py check` 28 s with no backend running: 14 ports
  asked one by one, ~2 s each on Windows. Ports are now asked in parallel
  (5 s and 0.7 s measured).
- File identity never read the volume serial (`fsutil fsinfo volumeinfo` was given
  `X:\:`, and needs elevation anyway); it now reads it from WMI.
- 3D downloads used `curl --retry`, which restarts at byte 0; retries now resume
  with `-C -`. `-Force` (declared, never used) now replaces a file and keeps the old
  one as `.replaced-*`.
- The PowerShell parse gate covered 4 files; it now covers every `.ps1`.
- `TESTS/test_nodepack_compat.py` reported SKIP on a machine with the packs
  installed unless `SWARMUI_ROOT` was set; it now reads the install record (here:
  4 packs scanned, PASS).

- `TESTS/test_mcp_handshake.py --workflow` was hardwired to `woomixAnima_v175` and
  reported UNVERIFIED on a machine with a different model; `--checkpoint NAME`
  picks another (the default is unchanged).

**Verified live** (RTX 4080 SUPER, SwarmUI's bundled ComfyUI 0.45.0, headless):
- `integration_live.py --checkpoint woomixAnima_v180`: PASS, 512x512, mean 121.2, beta57.
- `test_mcp_handshake.py`: PASS (real backend operation); with `--workflow
  --checkpoint woomixAnima_v180`: PASS, image rendered through the MCP tool.
- `integration_music.py` (aio, 30 s): PASS, same seed twice gives identical samples.
- `music.py generate --no-audio-codes --lm-temperature 1.1`, then `--from` its
  sidecar: decoded audio identical (PCM md5 `d073bf43e49d` both); the same take
  with default planning settings, which is what 0.9.x replayed, differs.

Not changed: formats, flags, file names, the music closing JSON line Asset Forge
reads, presets, workflows, locks.

## v0.9.1 - fix: RES4LYF 1.2.1 broke every generation on ComfyUI 0.45

**Symptom (reported by the operator):** every SwarmUI generation failed with
`AttributeError: module 'comfy.model_management' has no attribute 'is_directml_enabled'`,
reported against the sampler node (SwarmKSampler) with model `woomixAnima_v180`.

**Cause:** ComfyUI 0.45 removed the DirectML helpers from `comfy.model_management`.
RES4LYF 1.2.1 (the pinned node pack, `6780724`) still called
`comfy.model_management.is_directml_enabled` in three files (`helper.py`,
`chroma/math.py`, `flux/math.py`). RES4LYF patches ComfyUI's sampling internals, so the
call fired inside every KSampler - including SwarmUI's own SwarmKSampler - and the
error named the sampler, not the pack at fault. Not a comfy-forge regression: no code
here changed between v0.6.0 and this failure; the pack's API call aged out.

**Fix:** RES4LYF 1.2.2 (`cb2c312`, upstream 2026-11-12) guards the call
(`getattr(comfy.model_management, "is_directml_enabled", None)`). The lock now pins
1.2.2.

**Verified on this machine (2026-11-14, ComfyUI 0.45.0):**
- RES4LYF imports clean; no removed-API call sites remain.
- `TESTS/integration_live.py --checkpoint woomixAnima_v180`: PASS - real 512x512 image,
  mean 109.1, beta57 scheduler.
- The exact failing node: an API graph with **SwarmKSampler + beta57 + woomixAnima_v180**
  rendered `swarmksampler-fix_00001_.png` (512x512, mean 203.9, coherent image).

**New regression guard:** `TESTS/test_nodepack_compat.py` scans installed packs for
calls to APIs ComfyUI removed; fails on the offending file/line, passes on a clean tree.
Proven both ways: FAIL on 1.2.1's three call sites, PASS on 1.2.2. Wired into CI.

Docs: `docs/UPDATING.md` gains a "When ComfyUI removes an API a pack calls" section
(symptom, one-command check, fix, re-pin).

No changes to the 3D templates, dataset tooling or merge code.

## v0.9.0 - Music: takes, sidecars and replay

Making music is mostly rendering several takes and keeping the good one. The music tool now
does that, records every take, and can get back to one exactly.

- The backend is found without `--url`: `COMFYUI_URL`, then port 8188 (standalone ComfyUI),
  then 7820-7832 (SwarmUI's ComfyUI backend). Before, a SwarmUI user had to pass `--url`.
- `--count N` queues N takes at once; seeds count up from `--seed` or are random and printed.
  `--name` names the files.
- Every take is saved with a `<file>.json` sidecar: caption, lyrics, variant, seed, tempo, key,
  sampler values, ComfyUI version, render time and where the music ends.
- `generate --from <sidecar>` renders a take again; the same seed and settings give identical
  samples. Flags change one thing, `--reseed` keeps the settings with new seeds. Only values set
  by hand carry over, so a take moved to another variant gets that variant's step count.
- A take that goes silent before the end is flagged (ffmpeg's silence detection), since ACE-Step
  sometimes finishes early and pads with silence.
- `--tags-file` for long captions. `check --variant all` lists every variant's state.
- Refused before anything is sent: a language the node does not accept, zero takes, a negative
  seed. Lyrics past the documented 4096 characters warn.
- An existing file is never overwritten, a path the console cannot show no longer crashes the run,
  a lost backend is a clean failure instead of a traceback, and long renders report progress.
- `TESTS/integration_music.py` finds the backend the same way and now also renders the same seed
  twice and requires identical samples.
- Docs: prompt, lyric and duration guidance from ACE-Step's own guides; `[Instrumental]` confirmed
  against ACE-Step's inference guide.

## v0.8.0 - Music: ACE-Step 1.5

Text-to-music through ComfyUI's built-in ACE-Step 1.5 support: a style description and
optional lyrics in, an audio file out.

- `TOOLS/music.py` (`TOOLS\music.ps1` from PowerShell) with `variants`, `check`, `build` and
  `generate`. It builds the ComfyUI API graph directly, submits it, waits, downloads the file and
  prints the seed. `--instrumental`, `--lyrics` / `--lyrics-file`, `--duration`, `--bpm`, `--key`,
  `--time-signature`, `--language`, `--seed`, `--format flac|mp3|opus`, and sampler overrides.
  Exit 3 means no backend (unverified, never a pass), 2 bad arguments, 1 failure.
- Six variants as stock Comfy-Org templates in `presets/music/` (MIT): `aio`, `turbo`, `turbo-4b`,
  `xl-turbo`, `xl-sft`, `xl-base`. `check` names the missing node or model file and the installer
  set that fixes it; `generate` refuses before submitting anything.
- `TOOLS/Install-MusicModels.ps1` fetches the weights on request (`-WhatIf` lists them first). Every
  file is checked against its published byte size before it is moved into place, and an existing file
  that does not match is left alone.
- A download connection that stays under 5 MB/s for 30 s is dropped and resumed on a new one, up to
  five times, then one last try with no speed floor (`-MinSpeedMB`, `-SlowSeconds`, `-Reconnects`).
  Retries no longer use curl's `--retry`, which restarted a file at byte 0. `TESTS/test_music_install.py`
  proves it against a stub server that trickles the first connection.
- `image-stack.ps1 status` ends with a `music` line listing the variants whose files are installed.
- `TESTS/test_music.py` compares the generator with each shipped template (wiring, sampler,
  shift, loader files, encoder defaults) and the installer table with the model URLs inside the
  templates, then drives `generate` as a real process against a stub backend. `TESTS/integration_music.py`
  is the live check: it decodes the rendered audio and checks length and signal.
- Checked against ComfyUI 0.44.0: every variant and save format was submitted to a headless backend,
  which accepted every node and widget value and refused only the weights that are not installed.
- Not in this release: cover, repaint and extend (not part of ComfyUI's native support), reference-audio
  timbre, and the Gemini-assisted template.
- Live render: `aio` on an RTX 4080 SUPER produced a 30 s, 48 kHz FLAC with real signal in about
  9.5 s (`TESTS/integration_music.py`). The other five variants have not been rendered.

## v0.7.0 - Tagged folder in, verified upload archive out

The dataset tool now covers the whole path from a folder of tagged images to an
archive that is ready to upload, and tells you what it found before it writes.

- `inspect --images <folder>` is a read-only report: image and caption pairs,
  images with no caption, captions with no image, files that do not decode, exact
  duplicates, near duplicates (the same picture resized or re-encoded), short-side
  sizes, the most common tags, tags present in almost every caption, and the
  command to run next. `--json` gives the same report to a program.
- `validate <folder-or-zip>` checks a finished dataset or archive: every image has
  one non-empty caption, every caption has its image, the trigger leads each
  caption, images still match the manifest, and an upload archive has no folders.
- Booru prefixes are understood. `artist:name` becomes `@name`, `rating:` becomes
  the matching safety tag (`safe`, `sensitive`, `nsfw`, `explicit`), and
  `character:`, `copyright:` and `meta:` are recorded and used for ordering. Tags
  that merely contain a colon (`:3`, `re:zero`) are left alone.
- Post-bookkeeping tags (`commentary request`, `bad pixiv id`, `translated`,
  `tagme` and the like) are dropped, and the review file lists each one that was.
  `--keep-bookkeeping` keeps them. Picture tags such as `highres` are not touched.
- Captions follow Anima's section order: quality and meta, safety, subject count,
  character, series, artist, then everything else. Order inside a section is the
  source order. `--order source` keeps the old behaviour.
- Byte-identical images are exported once; the copy whose caption has the most
  tags is the one kept. `--keep-duplicates` exports them all.
- `--min-side N` leaves out images whose short side is under N pixels, and a
  warning counts the images under 768 either way.
- The upload archive is flat: every pair sits at the archive root, with names
  kept unique when two source folders hold the same file name. `--zip-layout tree`
  keeps the folders and `--zip-layout kohya --repeats N` writes one
  `<repeats>_<trigger>` folder.
- `--json` prints one machine-readable result (counts, reasons for every image
  left out, warnings, the archive path and whether it verified); the readable
  report moves to stderr.
- A file name or tag that the console code page cannot show no longer ends the
  run with an encoding error.
- `TOOLS/dataset.ps1` launches the tool from PowerShell and passes every argument
  through untouched.
- A manifest written by an earlier version still resumes when the run asks for
  the earlier behaviour (`--order source --keep-bookkeeping --keep-duplicates`).
  Resuming it under the new defaults is refused with the list of what changed,
  because the captions would no longer be the ones this run produces.

Nothing here trains a model or uploads anything, and source folders are still
read-only.

## v0.6.2 - Locked 3D generation settings; game-ready handoff

The Pixal3D and Idol widgets stay on the stock values that produced the measured
meshes (Pixal3D single-image axe: 699,878 tris, 4096 albedo). Those values are
recorded in `presets/3d/generation.json` and checked by `TESTS/test_3d_generation.py`.
Sampler, CFG, flow shift and the 700,000-triangle generation cap are not the
size control.

`TOOLS/game-ready.ps1` sends a finished `.glb` to Asset Forge `mesh-gameready`.
Asset Forge runs Blender. This repo does not decimate or resize textures itself.
A `.spz` is left as a preview.

The default budget is `game`: 20,000 triangles and a 1024 texture. A result over
that cap fails. `hero` is 30,000 and is not a Roblox mesh. `accessory` is 4,000.
A 700,000-triangle sculpt does not pass. Rules: `docs/GAME-READY.md`.

One measured prop (699,878 triangles, 61.5 MB, three maps at 4096 and 2048) went through the default command and came out at 17,000 triangles, 21,186 vertices, 6.2 MB, and three 1024 maps. Structural checks passed. The official glTF validator reported 0 errors and 0 warnings. Engine import was not run.

## v0.6.1 - 3D templates verified end-to-end; AssetForge decision guide

The three 3D templates shipped in v0.6.0 were run end-to-end on this machine
(2026-11-12, RTX 4080 SUPER, SwarmUI driving ComfyUI 0.44.0): all pass.

- `presets/3d/3d_idol_image_to_gaussian_splat.json` — fur bear fixture:
  `.spz` 3.1 MB + `.glb` 20.4 MB (847,804 tris), no embedded textures, orbit MP4 written. Runtime ~3.5 min.
- `presets/3d/3d_pixal3d_trellis2_image_to_model.json` — viking_wolf_rune_axe.png:
  `.glb` 61.5 MB, 699,878 tris, double-sided, occlusion + normal material, 3 embedded PBR PNGs
  (4096x4096 base color + normal, 2048x2048 ORM/AO). Runtime ~4 min.
- `presets/3d/3d_pixal3d_multi_views.json` — 4-view mech turnaround sheet:
  `.glb` 699,770 tris, same PBR material structure. Runtime ~4.5 min.
- Templates kept at stock (upstream RescaleCFG 0.5/0.7, CFGOverride 1/0.769/0.667, flow shift 5, euler + SD3 sampler).
  All three run `fixed` seeds.
- `docs/3D-MODELS.md` rewritten: verified runtime/outputs/face counts; measured, not estimates.
- NEW `docs/PRODUCTION-WORKFLOWS.md`: which tool for which job. AssetForge is the deterministic,
  QA-gated production lane (2D sprites/atlases, procedural props with baked exports, glb optimize/retopo,
  roblox/godot budgets); comfy-forge is the generative AI lane (Anima renders, dataset captions, image->3D).
  Pattern: concept image -> comfy-forge 3D template (sub-asset) -> AssetForge retopo/LOD/export.
- `docs/ASSETFORGE.md` kept honest on AssetForge: its delegation through `comfy-generate` is UNVERIFIED
  (AssetForge has never run on this machine) even though SwarmUI is running now.
- README 3D section updated to verified; layout list updated.

No behaviour changes to code.

## v0.6.0 - comfy-kit is now comfy-forge; 3D image-to-model support

Two things in one release:

1. **Renamed: comfy-kit -> comfy-forge** (repository `SenjuWoo/comfy-kit` -> `SenjuWoo/comfy-forge`; GitHub redirects the old URL). On disk this checkout moves to `..\comfy-forge`. The `%LOCALAPPDATA%\comfy-kit\` state folder KEEPS its old name on purpose: the ~1.8 GB WD14 tagger weights and the install-state record live there, and renaming would force re-downloads. `COMFY_KIT_ROOT` likewise keeps its name - AssetForge reads it, and the env var is the compatibility contract.
   - banner, README badges/URLs, docs, CLI help/comments, test identifiers and the default `client_id`/`User-Agent` strings now say comfy-forge.
   - git history keeps the old name; CHANGELOG history is accurate to its period and was not rewritten.

2. **New: 3D image-to-model support.** `presets/3d/` ships three ComfyUI templates (copies of the MIT workflow templates from Comfy-Org, with provenance in `presets/3d/NOTICE.md`), and `docs/3D-MODELS.md` compares them for real workflows:
   - Idol (fine-tuned TripoSplat, Apache-2.0) - single image -> Gaussian splat; fastest, cheapest, previews/AR. Not a PBR mesh.
   - Pixal3D single image (MIT) - one concept image -> textured `.glb` with full PBR maps + UVs. The recommendation for game props.
   - Pixal3D multi-view (MIT) - a turnaround sheet -> consistent textured mesh. The recommendation for characters built from turnaround sheets (the Character Turnaround Sheet Generator template is the intended input).
   Recommended pick overall: **Pixal3D**. Idol loses on shipping-quality axes (no unwrapped PBR mesh; splat-only native output).
   - `TOOLS/Install-3DModels.ps1` downloads the weights opt-in (`-Set idol|pixal3d|trellis2|all`, `-WhatIf` lists first, resumable `curl -C -`). No 3D weights are committed.
   - `README.md` gains a 3D section with the same decision table, and `docs/ASSETFORGE.md` keeps the AssetForge pairing accurate across the rename.
   - IMPORTANT, HONEST STATUS: neither model has been run on this machine - SwarmUI/ComfyUI is not running. Templates, nodes and file lists are verified against the upstream notes; renders are UNVERIFIED.

No code paths changed besides branding. Tests and preflight are unchanged.

## v0.5.17 - AssetForge, the documented companion

AssetForge (https://github.com/SenjuWoo/AssetForge) is a separate toolkit for producing,
validating and exporting game assets. This release documents how the two work together and
recommends the pairing - no code in comfy-kit changed beyond the README pointer.

- New docs/ASSETFORGE.md: what AssetForge delegates to this repo (the
  comfy-generate recipe runs image-stack.ps1 generate), how to make comfy-kit ready first
  (install, then launch-windows.bat, then status), how to point AssetForge at this folder
  (COMFY_KIT_ROOT, project integrations.comfy_kit, markers), a typical asset session, and
  what AssetForge will and won't do.
- README gains an AssetForge section and the layout list names DATASET.md/ASSETFORGE.md.
- Verification table is honest: AssetForge delegating a render is UNVERIFIED on this
  machine (SwarmUI is not running); the markers it needs are present; the CLI verbs
  this repo ships are exercised by the existing test suite.

## v0.5.16 - a corrupt image never reaches the tagger

Regression introduced by 0.5.15, reproduced on the released build first.

Moving validation to the end of `build_entries()` meant an unreadable image could be handed
to the tagger first. WD14's preprocessing opens the file with PIL, so a folder holding one
good uncaptioned PNG and one corrupt PNG died with an uncaught
`UnidentifiedImageError` instead of reporting the bad file. Reproduced with a tagger that
genuinely decodes its input.

Sources are now decoded once, up front, before any resume, conflict or inference work. An
unreadable image is recorded as `unreadable` with the decoder's reason, skipped, and the run
exits non-zero; the other images are processed normally and the corrupt one never enters the
archive. The caption check after the build stays where it was, so a manually resolved conflict
is still validated - images are simply no longer decoded twice.

### Verified

```
probe_v0516.py on 0.5.15  UnidentifiedImageError, bad_marked_unreadable false   -> FAIL
probe_v0516.py on 0.5.16  no crash, exit 2, bad unreadable, good exported       -> PASS
test_dataset_prep.py      83 assertions                                        -> PASS
smoke_mixed + probe_v0510/0512/0514/0515  still PASS                           -> PASS
```
## v0.5.15 - a resolved conflict is still validated

One hole from the 0.5.14 audit, reproduced on the released build first.

### Resolved conflicts skipped validation

The `resolved` branch accepted a caption and marked the entry `ok` without checking that the
image still decodes or that the caption has content. A conflict could therefore be "resolved"
into an invalid pair:

- empty the kept caption, resume: exit 0, `status: ok`, empty caption inside a verified zip;
- corrupt the source image, edit the caption to resolve, resume: exit 0, unreadable bytes
  inside a verified zip.

Both reproduced. The zip hash proves the bytes match the source, not that the source is an
image - so the archive check could not catch either case.

### One validation point instead of a branch

The per-branch readability check is gone. After every entry is built, each one claiming
success is checked once: non-empty caption, then a real decode of its source image. Failures
become `empty-caption` or `unreadable`, are excluded from the archive and make the run exit
non-zero. Manually written captions are never rewritten - a rejected image leaves your caption
exactly where it was.

### Verified

```
probe_v0515.py on 0.5.14  empty_resolved_rejected false, corrupt_resolved_rejected false,
                          both not_archived false                          -> FAIL
probe_v0515.py on 0.5.15  all seven true                                   -> PASS
test_dataset_prep.py      78 assertions                                    -> PASS
smoke_mixed.py            PASS
probe_v0510 / probe_resume / probe_v0512 / probe_v0514  still PASS         -> PASS
merge, workflow, powershell suites  PASS
```
## v0.5.14 - a conflict stays a conflict until you say otherwise

Two resume holes from the 0.5.13 audit, each reproduced on the released build first.

### A second resume destroyed the caption a conflict had preserved

Export `red_hair`, edit the exported caption to `custom hand caption`, change the image,
resume: exit 2, status `conflict`, caption kept - correct. Resume again without touching
anything: exit 0, the caption was overwritten with `red hair` and the entry became `ok`.
Reproduced.

The conflict was recorded, but the next run treated `status != ok` as "recompute from source",
which is right for a failure and wrong for your edit. Conflicts are now their own state: while
the output caption still says what was preserved, every resume reports the same conflict and
writes nothing. Resolving it is deliberate - edit that caption, or rebuild with `--force`.

### Nested output folders escaped the manifest check

The "no manifest, no resume" guard listed `.txt` files in the output root only. A dataset with
`nested/a.png` and `nested/a.txt` slipped past it: delete the manifest, edit the nested
caption, change the source, resume - exit 0 and the edit was overwritten. Reproduced.

The check now walks the whole output tree, so any existing caption without a trustworthy
manifest refuses the run before a single byte is written. A corrupt manifest behaves the same
way. `--force` remains the deliberate rebuild.

### Verified

```
probe_v0514.py on 0.5.13  conflict_survives_second false, third false,
                          nested_no_manifest_refused false,
                          nested_output_untouched false                     -> FAIL
probe_v0514.py on 0.5.14  all eight true                                    -> PASS
test_dataset_prep.py      71 assertions                                     -> PASS
smoke_mixed.py            PASS
probe_v0510 / probe_resume / probe_v0512  earlier blockers still fixed      -> PASS
```
## v0.5.13 - resume trusts evidence, not assumptions

Three resume failures from the 0.5.12 audit, each reproduced on the released build first.

### A source caption edit was ignored

Resume only compared images. Edit `red_hair` to `green_hair` in the grabber `.txt`, leave the
picture alone, rerun with `--resume`: exit 0, exported caption still `red hair`. Reproduced.

The manifest now records a hash of every source caption beside the image hash. A changed source
caption regenerates the caption, unless you edited it by hand - then it is a `conflict`, kept,
excluded and reported.

### A deleted manifest made resume unsafe

Delete `dataset-manifest.json`, change the image, update its `.txt`, resume: the old caption
survived beside the new image and the run claimed success. Reproduced.

Resume without a readable manifest is now refused outright, with the reason and the way out
(`--force` to rebuild from source, or a new `--out`). There is no honest guess to make here.

### A changed uncaptioned image failed, then "succeeded" stale

The tagger decision was made before entries could be reclassified as needing inference, so a
changed uncaptioned image hit `caption needs regenerating but no tagger is loaded`. Worse, that
failed run rewrote the manifest with the new source hash, and the next resume reported success
while serving the old caption. Both reproduced.

Kinds are now resolved before the tagger decision, so nothing needs inference after the fact.
Entries are only resumable when the previous run recorded them as `ok`; a failed entry stays
invalid and is rebuilt on the next attempt instead of being blessed by the manifest it helped
write.

### Settings are part of the history

`--type`, `--trigger`, `--concept`, thresholds, `--max-tags`, `--exclude`, `--drop-artists` and
the tagger are recorded. Resume refuses to mix captions built under different settings, names
the ones that differ, and asks for `--force`.

### Verified

```
probe_v0512.py on 0.5.12  caption_edit false, no_manifest false, tagger_reload false,
                          second_resume_repairs false, settings false   -> FAIL
probe_v0512.py on 0.5.13  all true                                      -> PASS
test_dataset_prep.py      62 assertions                                 -> PASS
smoke_mixed.py            18 assertions                                 -> PASS
probe_v0510.py / probe_resume.py  earlier blockers still fixed          -> PASS
```
## v0.5.12 - resume stops lying about what changed

Two resume failures from the 0.5.11 audit, each reproduced on the released build first.

### Resume paired a changed image with a stale caption

Export `red_hair`, replace the picture with a green one and its source caption with
`green_hair`, rerun with `--resume`: the output held the new green image and the old `red
hair` caption, and the command returned success. Reproduced on 0.5.11.

Resume now compares the current source hash against the hash recorded in the manifest, so it
can tell "already done" from "the input changed":

- image changed, caption untouched - the caption is regenerated from the new source;
- image changed, caption hand-edited - the caption is kept, the entry is marked `conflict`,
  excluded from the archive, and the run exits non-zero;
- caption emptied - marked `empty-caption`, excluded from the archive, non-zero exit.

Nothing is silently discarded and nothing is silently trusted.

### Resume accepted an empty caption

A whitespace-only `.txt` in the output folder was exported as an empty caption, archived, and
reported as success. Reproduced. An empty resumed caption is now `empty-caption`, kept out of
the archive, with a non-zero exit, and the archive is not advertised as verified when it holds
no usable pairs.

### Cleanup

- `--link` is gone. A hard link shares bytes with the source, so editing the output would edit
  the original - that breaks the one promise this tool makes. Copying is the only option now.
- `docs/DATASET.md` no longer claims style mode drops the trigger; it has kept it since 0.5.11.
- The doc now names the three different mechanisms: deterministic tag conversion, WD14 vision
  tagging limited to booru vocabulary, and lexical concept matching that invents nothing.

### Verified

```
probe_resume.py on 0.5.11  changed_image_does_not_keep_stale_caption false,
                           empty_resumed_caption_rejected false,
                           edited_caption_preserved_and_flagged false      -> FAIL
probe_resume.py on 0.5.12  true, true, true                                -> PASS
test_dataset_prep.py       55 assertions                                   -> PASS
smoke_mixed.py             18 assertions                                   -> PASS
probe_v0510.py             the three earlier blockers still fixed          -> PASS
full suite                 merge, workflow, powershell, preflight 16/16    -> PASS
```
## v0.5.11 - dataset prep that tells the truth about what it did

Three blockers from 0.5.10, each reproduced on the released build before the fix, plus the
concept handling that was documented but not implemented.

### Auto mode demanded ONNX Runtime for a folder it did not need to tag

`build_entries()` constructed the tagger before checking whether any image lacked a caption,
so a grabber export with complete captions died with `ModuleNotFoundError: onnxruntime`.
Reproduced with `onnxruntime` blocked: `auto` exited with an ImportError while holding every
caption it needed.

The tool now plans first and loads the tagger only if at least one image actually needs
inference. A fully captioned folder runs with no ONNX Runtime, no weights and no GPU.

### A corrupt image could be exported and called verified

Image validation only ran on the inference path. `--mode convert` with a broken PNG and a
valid `.txt` reported success, and the zip verifier checked filenames and captions, not bytes.

Every image is now validated before export in every mode. Corruption is reported with the
decoder's reason, the entry is excluded from the archive, and the run exits non-zero. The
verifier hashes the archived image bytes against the source, so a file with the right name
and the wrong contents fails.

### --force left stale images beside fresh captions

`write_dataset()` skipped any destination that already existed. Change a picture, rerun with
`--force`, and the output kept the old image with the new caption - the worst possible pairing
for training.

Destinations are now compared by hash and refreshed when the source differs, with source
hashes recorded in the manifest. Captions and images are written through a temporary file and
an atomic rename, so an interrupted run cannot leave half a pair. `--resume` keeps captions
you edited and still revalidates and reports every entry.

### The concept sentence now changes the captions

The concept was recorded and then mostly ignored. Two real changes, both documented:

- Tags matching a word from the concept move to the front of the caption, after the trigger.
  Say "painterly fantasy" and a `painterly` tag leads.
- Style filtering uses tag categories read straight from the tagger's CSV - no ORT, no model
  load - so `convert` mode can drop a `hatsune miku` tag too. With no CSV present nothing is
  filtered; the tags are kept and the review file says so.

The trigger now applies to **every** concept type. Previously `--type style` silently dropped
a trigger the user had typed; a style token is exactly what a style LoRA needs.

### Verified

```
probe_v0510.py on 0.5.10  auto_without_onnxruntime false, corrupt_image_rejected false,
                          force_refreshes_image false        -> FAIL
probe_v0510.py on 0.5.11  true, true, true                    -> PASS
test_dataset_prep.py      24 assertions                       -> PASS
smoke_mixed.py            18 assertions, mixed grabber folder -> PASS
```

`smoke_mixed.py` runs a folder holding existing captions, a missing caption, a corrupt image, an
edited image, an edited caption, plus style and character concepts through `--zip`, `--force` and
`--resume`, and hashes every source before and after to prove nothing was written to it.
## v0.5.10 - dataset prep that cannot damage a grabber folder

Three bugs in 0.5.9, each reproduced on the released build before the fix, plus the
grabber workflow the tool needed to have in the first place.

### The source captions were overwritten

Default behaviour wrote `.txt` next to the images, so pointing it at an imgbrd-grabber
folder replaced the tags the grabber had collected. Reproduced: source caption hash
changed after a plain run.

Every run now writes to a separate output folder - `<images>/anima-dataset` by default,
`--out` to choose - and refuses to write into a non-empty one without `--force`. Sources
are never opened for writing.

### The archive caption disagreed with the output caption

`build_zip()` read captions from the image folder while `--out` had written them
elsewhere, so a converted caption could pair with a different caption in the zip.
Reproduced: archive body was `1girl, solo, long_hair...` while the output folder held the
converted text.

One entry list now drives the output folder, the review file, the manifest and the zip,
so the caption in the archive is the caption that was written. `--zip` reopens the archive
and fails the run if any pair is missing or differs.

### Resume lost images from the manifest

`--resume` skipped images that already had captions and dropped them from the manifest,
so a resumed run could report zero images while the archive held all of them. Resume now
records those entries as `resumed`, and the manifest counts every image it saw.

### Grabber input, three modes

- `auto` (default): convert an existing `.txt`, tag only the images without one.
- `convert`: existing captions only. No tagger, no ONNX Runtime, no weights.
- `retag`: tagger output merged into your tags as a baseline; additions are reported,
  nothing is replaced silently.

`--type character|style|outfit|object` changes the caption policy: style drops the trigger
and character/copyright tags so a fictional identity is not forced onto every image, while
character/outfit/object keep the trigger. The concept sentence is no longer pasted into
every caption unless `--append-concept` is passed.

Also handled: `score_7` keeps its underscore, duplicate tags collapse, empty or malformed
captions are reported, `same.png`/`same.jpg` get separate caption pairs, unreadable images
are excluded with the reason, EXIF rotation and alpha are applied before tagging, and a
partial run exits non-zero instead of reporting success. `_review.tsv` lists every caption
for inspection before training.

### Verified

```
probe_p0.py on 0.5.9  FAIL  (source_caption_preserved false, zip mismatch, manifest 1)
probe_p0.py on 0.5.10 PASS  (true, true, every image counted)
test_dataset_prep.py  PASS  22 assertions, stub tagger, no weights
real run, eva02       6/6 exported, archive verified, source caption byte-identical
```

## v0.5.9 - caption a LoRA dataset from a folder

Training LoRAs on Civitai needs captions; producing them by hand for a few hundred
images is the slow part. This adds the front half and nothing else: no trainer, no
dependency on ComfyUI's Python environment, no upload.

`TOOLS/anima_dataset.py` walks a folder, runs a WD14 v3 tagger over every image, and
writes a `.txt` beside it: trigger word, your concept sentence, then tags sorted by
confidence. `--zip` also produces the archive Civitai's trainer takes, with images,
captions, `trigger.txt` and a manifest.

Captions warn about the failures that quietly ruin a LoRA - a tag present in every
caption (it gets baked in), captions with almost no tags, and images where the tagger
had no confidence at all.

Tagger weights are Apache-2.0 and installed outside the repository by
`TOOLS/Install-Tagger.ps1`; inference uses the ONNX Runtime ComfyUI already ships.

Verified on six renders: `eva02` 1.3 s/image, `swinv2` 0.7 s/image on CPU, captions
read `1girl, red eyes, school uniform, cherry blossoms, white hair` for an anime
portrait. A normalised-RGB input makes the same model answer `monochrome, no humans`
for a colour image - the tool reads BGR at 0-255, which is what WD14 expects.

`TESTS/test_dataset_prep.py` covers tag filtering, caption order, the leak warning,
resume, dry-run and the archive, using a stub tagger so CI never downloads weights.

## v0.5.8 - metadata that was never written, a test that never wrote

Three findings from review of 0.5.7, each reproduced before the fix.

### Metadata copying was unreachable

`_copy_exclusive()` ended its failure path with `raise`, and `shutil.copystat()` sat
after that raise. A successful cross-volume copy therefore never copied metadata:
source mtime 1600000000 arrived as "now", and on POSIX a 0600 source became 0644.

Reproduced on 0.5.7 - `finding1_copystat_reached: false`; 0.5.8 - `true`. The stat copy
now runs after a completed write and inside the protected scope, so a failure there
still removes the partial this code created.

### The partial-copy test measured an empty file

The test copied a 4096-byte source with a 4 MiB chunk and `fail_after=1000`, and the
injection fired before any write - so it asserted cleanup of a zero-byte file while
reporting that a partial was removed.

Injection now fires after bytes are on disk. Reproduced on 0.5.7 -
`finding2_partial_bytes: 0`; 0.5.8 - `4096`. The test observes the partial at the
moment `_copy_exclusive` deletes it and asserts it existed, held bytes, and that the
failure name the byte count.

### The trusted output root was inferred from the thing it was meant to verify

`infer_output_root()` walked up from the backend-reported path to any directory named
`output` with a sibling `models`. Whoever fabricates the report also fabricates that
shape, so the check proved nothing.

`resolve_output_root()` replaces it: an explicit `--output-root`, `COMFYUI_OUTPUT_DIR`,
or the frontend installation record this machine already has. No backend-reported path
is consulted. When none of those names an existing directory the run fails closed with
the flag to pass. Reproduced on 0.5.7 - `finding3_forged_root: accepted`; 0.5.8 -
`refused`.

The bundled backend writes to `<frontend>/dlbackend/comfy/ComfyUI/output`, which is
checked before the frontend's own `Output` tree; `--output-root` remains the override
for nonstandard installs.

### Verified

```
probe_058.py on 0.5.7 ..... FAIL (false, 0, accepted)
probe_058.py on 0.5.8 ..... PASS (true, 4096, refused)
test_merge_artifacts.py ... PASS
Test-CliSurface.ps1 ....... PASS (install skipped)
test_workflow_convert.py .. PASS
preflight.ps1 ............. 16 passed, 0 failed, 0 unverified
```

## v0.5.7 - a lost race no longer deletes the winner

Three findings from an external review of 0.5.6, each reproduced before it was fixed.

### P0 - the destination race deleted another writer's file

`expose()` refused an existing destination, then opened it exclusively - correct - but
on any failure it unlinked the destination if one existed. If another process created
that file between the check and the open, `_copy_exclusive` raised `FileExistsError`
and the handler deleted *their* file.

Reproduced against 0.5.6: `competing file survives: False`.

Cleanup now belongs to whoever created the file. `expose()` never unlinks the
destination; `_copy_exclusive` removes only the partial it created, and a lost race
propagates untouched. Failure injection moved inside the real writer (`fail_after`),
so tests exercise the ownership rule instead of substituting their own writer.

### P1 - the CLI-surface test could run the real installer

It recognised two hard-coded paths (one fixed drive folder and `C:\SwarmUI`). The CLI also
discovers a frontend through `SWARMUI_ROOT` and through its saved state file, so an
install at any other path would have made a read-only test run `install`.

The test now resolves the frontend the way the CLI does - env var, both state
locations (`comfy-kit` and the legacy bundle path), then the conventional folders -
and skips `install` whenever any of them exists. `-DiscoveryOnly` exposes the
resolution for verification, and a regression sets `SWARMUI_ROOT` to a temporary
directory to prove a nonstandard install is still found.

### P2 - backend-reported paths were trusted too broadly

`claim_saved()` took `root` as optional and `main()` never passed it, so any file with
the run's prefix anywhere on disk could be claimed and deleted. `preview_path()`
joined the backend's filename onto the saved path, so `../` traversal survived as long
as the basename matched.

`root` is now required with no default, containment is checked on real paths, and the
trusted root is inferred only from a ComfyUI-shaped tree (`output` next to `models`) or
supplied with `--output-root`. Preview filenames must be simple basenames with the
expected prefix and `type: output`; traversal and subfolders are refused.

### Verified

```
before: probe_race.py ....... competing file survives: False
after:  probe_race.py ....... competing file survives: True
test_merge_artifacts.py ..... PASS
Test-CliSurface.ps1 ......... PASS (install skipped, nonstandard root discovered)
test_workflow_convert.py .... PASS
compileall TOOLS TESTS ...... ok
```

## v0.5.6 - the merge test only deletes what it created

The live merge test wrote a multi-gigabyte checkpoint and trusted whatever path the
backend reported. A mocked or buggy backend could hand it a user's model, and the
test would delete it in cleanup. Ownership is now proven before anything is
registered for deletion, and cleanup no longer hides failures.

- **Ownership is the run's unique prefix, checked before deletion.** Every saver
  node is given `comfy-kit-4way-<run id>`; a reported `saved_path` is claimed only
  when its basename carries that prefix, it is a regular file, and (when the model
  directory is known) it sits inside it. Zero or several matches are refused with
  the reported paths in the message - ambiguity is never guessed at.
- **The preview is registered before `/view`, not after.** A failed download used
  to leave the PNG behind; it is now claimed and registered first, so every failure
  path after that takes it with it.
- **Cleanup reports what survived.** Gone paths are ignored; a permission or
  file-lock failure is printed with its reason and returned, and a run that leaves
  artifacts behind exits FAIL instead of PASS.
- **Publication is exclusive.** `expose()` checked `exists()` and then copied, so a
  file created in between was overwritten. The copy now opens the destination with
  `O_CREAT|O_EXCL` and streams into it: the second writer loses instead of
  destroying the first. The same-volume hard link was already exclusive.
- **New failure-injection coverage:** unexpected backend paths, a pre-existing user
  file, a preview download that dies, a locked file during cleanup, keep mode, and
  a forced exists()-lies race proving the exclusive open, not the pre-check, is the
  guard.

## v0.5.5 - the CLI surface is tested, not just parsed

0.5.4 restored `Get-NodePackDrift` and added `status` as a gate. That covered one
verb. `install`, `generate` and `merge` still had no regression coverage, and the
failure that started this - a helper deleted by a refactor - could happen again in
any of them.

`TESTS/Test-CliSurface.ps1` now checks four things:

- **every read-only verb runs**: `help`, `presets`, `status`, `mcp` must exit 0 and
  print what they claim to print
- **the call graph resolves**: both script and libraries are parsed, and any call
  to a function that is neither defined locally nor resolvable as a command fails
  the test. That is the deleted-helper bug caught statically, before a user runs it.
  `Get-NodePackDrift` also keeps a named check.
- **error paths refuse cleanly**: `merge` with no donors, `merge` with a missing
  donor file, `generate` with an unknown preset must exit non-zero with a clear
  message - and `merge` must write nothing when it refuses.
- **`install` is not run where a real SwarmUI exists**: it reports `skip` rather
  than touching an installation. On CI, with no SwarmUI, it must refuse cleanly.

Verified by mutation: renaming `Get-NodePackDrift` fails the suite three ways
(verb, call graph, named check), then passes again when restored.

The test found one real defect on a machine without SwarmUI: `install` printed
"nothing to do" and exited 0. It now refuses and names the launcher to run first.
The unknown-preset check also no longer depends on child-process `Write-Host`
output being captured - the exit code is the contract, the text is asserted when
it arrives.

## v0.5.4 - `status` works again

The 0.5.1 refactor that moved the node-pack evaluator into
`TOOLS/node-pack-lib.ps1` also deleted `Get-NodePackDrift`, which sat in the same
block. Every release since then shipped a `status` verb that threw
`CommandNotFoundException` after printing the model list. No test ran the verb, so
nothing caught it.

`Get-NodePackDrift` is restored, and `status` is now a preflight and CI check:
the verb has to run, not merely parse.

## v0.5.3 - cleanup covers the render preview

The merge test removed its checkpoint and the model link, but left the 0.35 MB
preview PNG that SaveImage writes into output/ - one file per run, forever. It is
now registered with the rest and removed unless --keep-artifacts is set.

## v0.5.2 - maintenance

Follow-up to 0.5.1. No behaviour changes for a normal run.

### Fixed

- **A failed merge test could leave 4.18 GB behind.** The saved checkpoint was
  only registered for cleanup after the file had been exposed to `UNETLoader`, so
  a failure in between (unreadable safetensors, name collision, link error) left
  the whole merge in `output/`. It is now registered the moment it exists, and a
  cross-volume copy that dies midway removes its own half-written file instead of
  leaving a truncated model. Collision refusal is unchanged, and no pre-existing
  file is ever removed.
- **`0.5.1-rc.1` satisfied the `0.5.1` heading check.** The changelog test matched
  a version prefix. It now compares the version token exactly, and the matcher is
  self-tested against `0.5.1-rc.1`, `0.5.10` and an unversioned heading.

### Added

- `TESTS/test_merge_artifacts.py` - failure injection for the merge test's
  artifacts: hard link vs copy, collision refusal, mid-copy failure, free-space
  refusal, and cleanup in keep and remove modes.

## v0.5.1 - safety patch after v0.5.0

`v0.5.0` shipped with a stable tag on a tree that still declared `0.5.0-rc.5`,
so the tag, the changelog and STATE.md disagreed. That is fixed here, and the
three user-data bugs found afterwards are closed.

### Fixed

- **The live merge test could delete a user's model.** It derived a predictable
  name under `models/diffusion_models`, unlinked whatever was there and linked the
  new merge over it. Every run now uses a unique name, refuses a collision
  outright, copies only when the volumes differ (after a free-space check) and
  removes nothing except the two files it created. `--keep-artifacts` leaves them
  for inspection.
- **The installer deleted partial files it did not own.** A `.partial` with a
  missing or unrecognised `.id` sidecar was treated as garbage. Ownership is now
  structural: staging lives in `.stage-<identity-hash>/` and only a directory
  whose `id` matches the expected `sha256|bytes` is resumed or removed. Anything
  else is left byte-for-byte where it is.
- **Crash recovery guessed from filenames.** If the destination was missing, the
  newest `.replaced-*` was moved back - including a historical backup the user had
  deliberately kept, and it ran before the lock. Recovery now happens inside the
  lock, from a transaction marker written before the move, and only for the same
  artifact identity. A complete staged file is published without another network
  request.
- **Resume did not work, and a 416 crashed the install.** Staging names changed
  per run, so `curl -C -` never had a partial. A server that rejects ranges
  (curl exit 33) is now handled as "restart clean" instead of an error the user
  cannot act on.
- **The shipped workflow was never executed by the tests.** The live test rebuilt
  an equivalent graph in Python with different weights and a bypassed saver. It
  now converts `workflows/anima-4way-merge.json` itself - the same loaders, the
  same weights, the same `anima_beta57` scheduler - and the saver is enabled by
  default so a beginner actually gets a file.
- **A failing `git status` could read as `locked`.** It is now `unverifiable`,
  because a status command that did not run proves nothing about the tree.
- **A failed clone blocked every later install.** A pack folder without `.git` is
  moved aside (contents preserved) instead of making `git clone` fail forever; a
  real checkout is never touched or reset.
- **The state file was written into another tool's folder.** `comfy-kit` now owns
  `%LOCALAPPDATA%\comfy-kit`, while still reading a record left at the old
  bundle path.

### Added

- `TESTS/workflow_to_api.py` - converts the shipped UI workflow with explicit
  widget tables and hard failures on any mismatch.
- `TESTS/test_workflow_convert.py` - asserts the shipped recipe, the enabled
  saver and that drift (short widget list, unknown class) is rejected.
- `TESTS/Test-Release.ps1` - VERSION, top changelog heading, STATE and (on a tag)
  the tag name must agree; a released tag may not declare an RC version.
- `.github/workflows/release-verify.yml` - runs those checks on the tagged tree.
- `TOOLS/node-pack-lib.ps1` + `TESTS/Test-NodePackState.ps1` - real temporary git
  repositories covering locked, dirty, drift, foreign, no-origin, failing-status
  and partial-clone states.
- `TESTS/Test-ModelInstall.ps1` now drives real HTTP against
  `TESTS/fixtures/http_range_server.py`: Range honoured (206), ignored (200),
  rejected (416), complete-partial, and user-owned partial preservation.

## v0.5.0-rc.5 - correctness and honest tests

### Verified live (RTX 4080 SUPER, ComfyUI 0.44.0, HaDeS 0.4.7)

```
integration_merge_graph.py
  donors 4 | merger HaDeSAnimaMultiModelMerger | method Task Arithmetic
  saver  -> ...\output\comfy-kit-4way-proof_00001_.safetensors (4.18 GB)
  saved  685 tensors, loadable by safetensors
  visible to UNETLoader in models/diffusion_models
  render mean=157.0 range=0-255
  MERGE GRAPH: PASS (merge -> save -> reload -> render)
```

This is the shipped four-way path executed end to end for the first time - the
previous integration test only generated an image from an existing checkpoint.


### Fixed

- **The fallback merge dropped `--report`.** The retry rebuilt its argument list
  by hand, so a full checkpoint merged through `-AcceptFallbackAnchor` was
  reported as diffusion-only and routed to `models/diffusion_models`, where
  `CheckpointLoaderSimple` cannot see it. One argument builder now serves every
  execution, and a missing, unreadable or mismatched report stops the run instead
  of guessing a category.
- **"Full checkpoint" now means model + encoder + VAE.** A file with only one of
  the two is treated as diffusion-only and says so.
- **`Test-NodePack` still meant "the folder exists".** Status and installation now
  share one state evaluator; only `locked` or `dirty` counts as installed.
- **The pack list was duplicated** between a hardcoded array and the lock. The
  lock is now the only source, a missing lock refuses to install anything, and
  clone/checkout/verification failures all reach the exit code.
- **A missing git origin could still read as `locked`**, and equivalent GitHub
  origin spellings were compared as raw strings. Origin is now normalised and an
  absent origin is `unverifiable`.
- **Resumable downloads were not resumable.** Staging used a fresh GUID per run,
  so `curl -C -` never had a partial to continue. The partial is now stable and
  tied to the expected SHA-256 and size, a partial from a different artifact is
  discarded, a second installer is refused by a lock file, and a server that
  ignores the range is detected and restarted cleanly.
- **The publication-failure test never reached publication.** It placed a
  directory at the destination, which the installer rejects before downloading.
  There is now a publication seam that fails after the backup exists, plus crash
  recovery for the window between `move aside` and `publish`, and an explicit
  message naming the backup when a restore itself fails.
- **First-run installs failed on a missing model category.** The staging
  directory is created with the destination.
- **`validate-lock.py` could turn a 404 into UNVERIFIED.** It now confirms the
  repository is reachable before deciding, classifies 401/403/rate-limit as
  unknown, rejects malformed entries and non-object packs, and has a mock-based
  self-test.
- **`check_deps.py` exited 0 with `status: failed`.** Exit 2 now means a mandatory
  requirement is missing or failed; `--report-only` is for the installer, which
  installs what is missing.
- **MCP reads had no deadline** and the port probe accepted any open socket. Reads
  are bounded, and the probe requires a real `/system_stats` answer.
- **Preflight judged a command that never launched by the previous exit code.**
  It now reports "could not run" and can emit JSON evidence with commit, version
  and per-check state.

### Added

- `TESTS/integration_merge_graph.py` - the four-way HaDeS graph through the real
  API: merge, save, reload through `UNETLoader`, render, with pixel verification.
- `TESTS/fixtures/http_range_server.py` - a local fixture that honours or ignores
  `Range:`, used to prove the resume logic against real bytes.

## v0.5.0-rc.4 - closeout

### Fixed

- **A logging helper that does not exist could lose a checkpoint.** The model
  installer moved an existing file aside, then called `Write-UabsNote` - defined
  nowhere in this repo - and the backup move sat outside the `try`. One missing
  function and the destination was gone. Model installation is now one
  transaction in `TOOLS/model-install-lib.ps1`: stage, verify size and SHA-256,
  back up, publish, roll back. Logging failures are swallowed by design.
- **The staging path was doubled.** The wrapper passed `file.part` into a function
  that appended `.part` again. There is now exactly one staging path, unique per
  run, cleaned only by the operation that owns it.
- **The lock pinned a commit that does not exist.** `fb2b26f` is a ComfyUI
  commit: the build machine's pack folder carried ComfyUI's `.git`, so the
  installer recorded the wrong repository's HEAD. HaDeS is now pinned to
  `3c0a603` (v0.4.7), verified by cloning it and confirming 25 node classes,
  including `HaDeSAnimaMultiModelMerger` and `HaDeSAnimaModelSaver`.
- **A failed checkout counted as installed.** Install now verifies HEAD after
  checkout and fails; pack state distinguishes `locked / drift / dirty /
  foreign-repo / unverifiable / missing` instead of "folder exists".
- **Encoder and VAE tensors could be blended.** The merge now classifies every
  tensor (`diffusion / encoder / vae / adapter / scale / other`) and only
  diffusion weights merge; everything else is copied from the base.
- **A checkpoint with two spellings of one tensor** (`net.x` and
  `model.diffusion_model.x`) was merged by silently picking one; it is refused.
- **Merge failures deleted an unrelated `<output>.part`.** The writer owns its
  unique staging file; the outer handler no longer touches anything.
- **Full checkpoints were mirrored into `diffusion_models`**, where
  `CheckpointLoaderSimple` cannot see them. The merge now reports whether the
  result carries encoder+VAE and routes it to `models/checkpoints` or
  `models/diffusion_models` accordingly.
- **Dependency validation could pass while unresolved.** Optional extras are no
  longer treated as mandatory, a missing `packaging` is a failed validation, and
  unsupported or unverified requirements make the install exit nonzero.
- **`Extensions` was treated as `custom_nodes`.** Removed: a node pack installed
  there registers nothing.

### Added

- `TOOLS/validate-lock.py` - schema plus "does this commit exist in the repo the
  lock names", with UNVERIFIED when the network cannot answer.
- `TOOLS/preflight.ps1` - one command, every local check, an explicit release
  verdict that blocks on failures *and* on unverified checks.
- `docs/MAINTAINERS.md` - ownership map, the rules that exist because they were
  violated, and the release sequence.
- MCP proof is now a real workflow: `TESTS/test_mcp_handshake.py --workflow`
  enqueues through the MCP tool and waits for a rendered image.

### Verified live (RTX 4080 SUPER, ComfyUI 0.44.0, HaDeS 0.4.7)

```
integration_live.py --url http://127.0.0.1:7821
  backend ComfyUI 0.44.0 | HaDeS 25 nodes | euler/beta57 | 512x512 mean=119.4
  INTEGRATION: PASS
test_mcp_handshake.py --workflow
  generate_image -> enqueued 665c13d5 | rendered ComfyUI_00001_.png
  MCP: PASS (workflow executed)
```

## v0.5.0-rc.3 - third candidate

### Fixed

- **`--dtype` rewrote tensors it must not touch.** The requested dtype was
  assigned to every tensor, so `--dtype fp16` turned an int64 counter, a bool
  mask, a `.scale_weight`, a protected adapter or an encoder tensor into FP16.
  Conversion now applies only to tensors that are actually blended; everything
  else keeps its original dtype and bytes. Non-float tensors are never converted.
- **Unknown safetensors dtypes crashed with `KeyError`** or would have been
  guessed. FP8 and complex dtypes are now sized for byte-exact copying, and any
  dtype this build cannot describe aborts the merge before writing anything.
- **The writer replaced the destination before proving the file was loadable.**
  It now stages to a unique temporary file, checks every tensor's byte length
  against the header, reopens the result with the safetensors library, and only
  then publishes. A failed verification leaves an existing destination intact and
  cleans up its staging file.
- **Input/output identity was compared as path text.** It now uses real file
  identity, so relative paths, hard links and symlinks are caught.
- **HaDeS declares its dependencies in `pyproject.toml`**, which the installer
  never read: it looked only for `requirements.txt` and found nothing. A new
  resolver (`TOOLS/check_deps.py`) reads both, keeps version constraints, reports
  directives it cannot replay instead of dropping them, and is covered by tests.
- **`Find-Python` returned the bare name `python`**, which `Test-Path` cannot
  test, so dependency work silently skipped. It now returns a verified executable
  path, and refuses to fall back to the global interpreter when a frontend exists
  without one.
- **A model download could destroy an existing checkpoint** whose filename
  matched the manifest but whose bytes did not. The installer now keeps it as a
  `.replaced-*` backup and restores it if publication fails.
- **`image-stack.ps1` contained two copies of every function**, the second older
  than the first: PowerShell executed the stale one, so new code was dead.
  Removed 281 duplicate lines.

### Added

- `config/dependencies.lock.json` pins HaDeS and RES4LYF by commit, with the
  node classes they provide. `install` checks out the pin; `status` reports drift
  and never resets a checkout.
- `TESTS/integration_live.py` submits a real API-format graph to a live ComfyUI,
  waits for completion, downloads the image and rejects a flat/black frame.
- `docs/TESTING.md`, `docs/UPDATING.md`, `TESTS/Test-ModelInstall.ps1`,
  `TOOLS/check_deps.py --self-test`, and PowerShell 5.1 steps in CI.

### Verified live (RTX 4080 SUPER, ComfyUI 0.44.0)

```
backend     ComfyUI 0.44.0
nodes       1432 registered
HaDeS       25 nodes, e.g. HaDeSAnimaModelBlockMerger
checkpoint  Anima\woomixAnima_v175.safetensors
sampler     euler / beta57
image       comfy-kit-integration_00001_.png (359817 bytes)
pixels      512x512 mean=119.4 range=0-255
INTEGRATION: PASS
```

This is the first time the shipped path is proven to execute: HaDeS had never
registered on the live backend before this round (a stale process was serving
the old node list).

## v0.5.0-rc.2 - second candidate

### Fixed

- **Integer and bool tensors crashed the writer** (`KeyError: I64`); full
  checkpoints carry step counters and masks. The dtype table now covers every
  safetensors dtype, non-float tensors are copied from the base verbatim, and
  they are reported separately instead of counted as "skipped".
- **An output path equal to an input checkpoint** is refused, with or without
  `--force`.
- **Inherited identity metadata** (`author`, `license`, `license_url`, `date`)
  is dropped like `workflow`, `prompt` and `hash_sha256` already were.
- **Dependency constraints were dropped** (`numpy>=1.26.4` became `numpy`) and
  pip was invoked through a concatenated shell string. Requirements now travel as
  argv with their constraints, torch is never replaced, and an unsatisfied
  requirement fails the install instead of printing a warning.
- **Standalone ComfyUI could not receive node packs**: `Get-ComfyNodeDir`
  required SwarmUI. It now resolves standalone roots (env, portable, venv).

### Changed

- Workflow and MCP validation return **UNVERIFIED (exit 3)** instead of PASS when
  they cannot verify; CI turns that into a warning, never a silent pass.
- The workflow validator no longer hardcodes one machine: paths come from
  `COMFYUI_MODEL_DIRS` / `COMFYUI_ROOT`, and `--self-test` proves the lineage gate
  with synthetic 40-block and 28-block headers.
- Mirror backups are GUID-suffixed, copies are verified by SHA-256, and a failed
  replacement restores the file it displaced.
- `TESTS/Test-Version.ps1` fails when VERSION, CHANGELOG and STATE disagree.

## v0.5.0-rc.1 - release candidate

### Fixed

- **Four-way merges silently used three donors.** A fallback that anchored on
  donor #1 also removed it from the donor list, so weights renormalised over the
  rest: 31.48/27.78/22.22/18.52 became 0/40.54/32.43/27.03. The anchor now keeps
  its weight (zero task vector) and the fallback is opt-in.
- **The mirror could delete the file it was mirroring** and verified links by
  name. It now compares volume serial + file id, detects in-place targets, sets
  collisions aside and verifies copies.
- **Node-pack dependencies were never installed.** Requirements are read from each
  pack's manifest and installed into the frontend's own interpreter.
- **MCP config pointed at 8188.** `comfyui-mcp` ignores `COMFYUI_HOST`/`PORT`;
  `--comfyui-url` is what it honours.
- **The shipped workflow paired a 40-block base with 28-block donors.**

## v0.4.2 — keep the kit generic

A model-release package (`civitai/`) was committed here for a personal
checkpoint. That was out of scope for a general toolkit and has been removed;
those materials live outside this repo. The merge fixes from v0.4.0 are
unaffected.

## v0.4.0 — full checkpoints and honest hashes

### Fixed

- **Merging a full checkpoint crashed.** Scalar (0-dim) tensors cannot be viewed
  as `uint8`; `tensor_bytes` now reshapes first. This blocked every merge whose
  base carried an encoder or VAE.
- **The reported `sha256` was not the file's hash.** The writer digested
  `header || data` and skipped the 8-byte length prefix, so the printed value
  never matched `sha256sum` — a hash you could not publish. The prefix is now
  included; the printed digest and an independent `sha256sum` agree.
- **`merge` could claim a link that did not exist.** `New-Item -ItemType HardLink`
  reported success while leaving a separate copy in ComfyUI's tree. The link is
  now made with `mklink /H` and verified with `fsutil hardlink list`.

## v0.3.1 — a merge no longer pretends to be its base

### Fixed

- A merged checkpoint inherited the base's `workflow` and `prompt` blocks and its
  `modelspec.hash_sha256`, so the file claimed to be the base model (and the hash
  no longer matched the weights). Both are dropped; `modelspec.title`,
  `modelspec.description` and `modelspec.merge` now describe the blend, and the
  topology facts (`architecture`, `resolution`) are kept.
- Verified the merge math independently: reconstructed output vs the formula over
  12 tensors, max deviation `0.0008` (bf16 rounding).

## v0.3.0 — RES4LYF samplers in SwarmUI

### Added

- `install` clones **RES4LYF** alongside HaDeS, so `beta57`, `bong_tangent`,
  `res_2s`, `res_2m` and `rk_beta` exist. SwarmUI merges ComfyUI's `KSampler`
  lists into its own dropdowns at backend connect, so they become selectable
  after a restart (schedulers 9 → 11, samplers 45 → 64 here).
- Three presets on the new schedules: `Anima - Official Best (ER-SDE + beta57)`,
  `Anima - Author Daily (Euler + beta57)`, `Anima - Combo (res_2s + bong_tangent)`.
- `install` also installs `pywavelets`, which RES4LYF imports.

### Fixed

- `presets/ANIMA-HANDOFF.md` claimed RES4LYF names could not be used from
  SwarmUI. That was wrong: `ComfyUIBackendExtension.AssignValuesFromRaw` merges
  the live KSampler list. Corrected with the measured numbers.
- Documented that HaDeS's `anima_beta57` is `beta57` (same beta 0.5/0.7 schedule).

## v0.2.1 — where the merge actually lands

### Fixed

- A merge was written only to SwarmUI's `Models\Stable-Diffusion\Anima\`, so
  ComfyUI, the HaDeS workflow and the MCP could not see it. `merge` now hard-links
  the result into ComfyUI's `models\diffusion_models\` as well (a copy only when
  the trees are on different volumes). `-NoMirror` opts out.
- `LICENSE` carried a trailing note that made GitHub classify the repo as
  `NOASSERTION`. It is plain MIT again; the third-party note lives in the README.

### Repo

- `main` is protected: the `test` check is required, force pushes and branch
  deletion are blocked, and conversation resolution is on.
- Secret scanning, push protection and Dependabot security updates enabled.

## v0.2.0 — comfy-kit

Renamed from `uabs-image-stack`, and the four-way merge now works on real files.

### Added

- `install` fetches **everything** that is missing, not just models: the Anima
  custom node pack (`custom_nodes/hades-anima-suite`), `safetensors`/`numpy` in
  ComfyUI's python, and a check for Node.js. torch is never replaced — ComfyUI's
  CUDA build stays untouched.
- `status` reports each requirement with the command that fixes it.
- `merge` anchors on the first donor automatically when the requested base is a
  different Anima lineage, and says so. An explicit `-Base` is never overridden.
- `docs/banner.svg`, a real sample render in the README.

### Fixed

- **The 40-block trap.** `Anima-2.9B-preview-v1` has 40 blocks; the four Anima
  fine-tunes have 28. Blending them by name loads fine and renders pure black.
  The merger now returns a distinct exit code for that case and the CLI retries
  with a same-lineage anchor instead of writing a dead checkpoint.
- `move explicit-base capture`: the retry never fired because the default base
  was assigned before the "did the user pick one" check.

### Verified

- Four-donor merge (0.85/0.75/0.60/0.50) anchored on `Versetility`: 567 tensors
  merged, 4.18 GB written, rendered a coherent 1024×1024 image with
  `Anima - Official Best (ER-SDE + SGM)`.

## v0.1.0 — first usable starter pack

Extracted from Ultimate-AI-Starter-Bundle and turned into something a new user
can actually run.

### Added

- `TOOLS/image-stack.ps1` — one entry point: `status`, `install`, `presets`,
  `generate`, `merge`, `mcp`. Reads the installer's state file instead of
  rescanning drives, talks to SwarmUI's HTTP API, and discovers the ComfyUI port
  by probing `/system_stats`.
- `TOOLS/merge_anima.py` — offline Anima checkpoint merger. Writes a real
  `.safetensors` with bounded memory (streamed tensor by tensor), records the
  merge settings in `modelspec.merge`, and reproduces the
  `HaDeSAnimaMultiModelMerger` Task Arithmetic formula exactly.
- `workflows/anima-4way-merge.json` — the 4-way merge + generate graph, with the
  operator's donor weights (0.85 / 0.75 / 0.60 / 0.50, scale 1.0).
- `docs/MERGE.md` — how a merge works, the parameter meanings, compatibility
  rules and how to check the result.
- `TESTS/test_merge.py` — 18 assertions on the merge math, namespaces, adapter
  protection, dtype handling and refusal cases.
- `TESTS/Test-PsSyntax.ps1` — parse gate for the PowerShell tools.
- `TESTS/test_mcp_handshake.py` — starts `comfyui-mcp`, completes the MCP
  handshake and lists the tools it exposes.
- `.github/workflows/ci.yml` — runs all of the above on every push.

### Fixed

- MCP wiring: the upstream server defaults to ComfyUI on 8188, which is wrong
  for a SwarmUI install (its backend starts at 7820). The `mcp` verb now probes
  the live port and emits the correct config.
- Presets carry `vae: "Automatic"`, which SwarmUI rejects outright. The CLI
  strips it before sending.
- The merged-checkpoint download URL was built as `View/View/...` because
  SwarmUI already prefixes returned image paths with `View/`.

### Replaced

- A vendored 168 MB checkout of the third-party `comfyui-mcp` server is no longer
  part of the project. It is used as a pinned npm dependency
  (`comfyui-mcp@0.52.206`) instead.
