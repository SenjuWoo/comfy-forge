# comfy-forge agent runbook

comfy-forge is the generative lane for an agent that writes text and code: a prompt becomes an image, a song, a 3D model or a portrait video through a local SwarmUI/ComfyUI, and Asset Forge takes over when the result has to become a game asset. It also installs that stack (Anima models, node packs), merges checkpoints, and prepares tagged image folders for LoRA training elsewhere. It does not train and does not upload.

## Start

```text
comfy-forge plan "<request>"      lane, readiness and the command for this request, as JSON; run `next`
comfy-forge doctor                every lane plus `health` (each problem by cause with its fix); always exits 0
comfy-forge capabilities          the same report without the verdict; both are one line under 8 KB, -Full gives everything
comfy-forge --help                every verb and option
```

`plan` (or `route` with `-Prompt`) fills in what the request says (size, duration, vocals, reference picture, budget); the values in `<...>` are yours, and the lane's guide has the rest. Anything it leaves out is a default, not a limit.

On PATH: `comfy-forge`, `comfy-3d`, `comfy-music`, `comfy-dataset`. Without them: `powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 <verb>` and `TOOLS\model3d.ps1`, `TOOLS\music.ps1`, `TOOLS\dataset.ps1`. `comfy-forge.cmd` in the repo root answers `plan`, `doctor`, `capabilities` and passes `image|model3d|music|facevideo|dataset|window <args>` through; `python forge_mcp.py` is the same as an opt-in stdio MCP server.

No server has to be running. Every generating command starts SwarmUI headless when nothing answers and leaves it up for the next job. `comfy-forge stop` ends only a backend this tool started. `-NoStart` / `--no-start` refuse instead.

## Jobs

Each guide opens with its "Rules for agents": read them before the first run of a lane.

| Job | Command | Guide |
|---|---|---|
| Image, edit, inpaint, LoRA, transparent, tileable, upscale | `TOOLS\image-stack.ps1 generate -Prompt ... -Out DIR -Json` with `-InitImage`, `-Mask`, `-Lora`, `-Transparent`, `-Tileable`, `-Upscale`, `-Set` | `docs/IMAGES.md` |
| Repair or extend a large image window by window | `python TOOLS/image_window.py crop\|sheet\|paste` around `generate` | `docs/IMAGES.md` |
| 3D model from a picture or text | `python TOOLS/model3d.py generate --image F` (or `--prompt "..."`) `--name N --out DIR --game-ready --budget B` | `docs/3D-MODELS.md` |
| Character mesh from a turnaround | the same with `--variant pixal3d-multi --image sheet.png` or `--views front,left,back,right` | `docs/3D-MODELS.md` |
| An existing `.glb` to an engine mesh | `TOOLS\game-ready.ps1 -Input model.glb -Budget B` (Asset Forge does the work) | `docs/GAME-READY.md` |
| Song or instrumental | `python TOOLS/music.py check\|generate` | `docs/MUSIC.md` |
| Portrait to pose video or clip | `python TOOLS/facevideo.py pose\|morph\|video` | `docs/FACE-VIDEO.md` |
| Tagged folder to training archive | `python TOOLS/anima_dataset.py inspect\|build\|validate` | `docs/DATASET.md` |
| Merge checkpoints | `TOOLS\image-stack.ps1 merge -Donors a,b` | `docs/MERGE.md` |
| Install or repair models and node packs | `TOOLS\image-stack.ps1 install`; 3D, music, face-video weights: `TOOLS\Install-*Models.ps1 -WhatIf`, then `-Set ...` | `docs/UPDATING.md` |
| Work with Asset Forge / wire an agent to ComfyUI | see the guide / `TOOLS\image-stack.ps1 mcp` | `docs/ASSETFORGE.md` / `README.md` |

Weights are opt-in downloads: never fetch them without the operator's go-ahead (`-WhatIf` lists the files). Render time and what shortens it: `docs/SPEED.md`.

## Results

Every generating command ends stdout with one JSON line and writes a `.json` sidecar beside each file. Read the last line.

- `generate -Json`: `files`, `seeds`, `model`, `preset`, `width`, `height`. `music.py`: `files`, `seeds`, `takes`. `facevideo.py`: `files`, `mode`, `prompt_hint`. `model3d.py`: `model` (the `.glb`), `triangles`, `game_ready`, `game_ready_error`. All: `ok`, `warnings`.
- A failure is `{"ok": false, "error": {"message", "example"}}`, with `files` for what was already written. A usage error under `-Json` / `--json` is one JSON object, stderr empty, exit 2: `error`, `fix`, and `next`, the command to run.
- Exit codes: `comfy-forge` 0 done, 1 refused or failed, 2 usage. The Python tools 0 done, 1 failed, 2 bad arguments, 3 no backend. `model3d.py --game-ready` exits 1 when only that last step failed; `model` still names the sculpt.

Nobody looks at the picture, the mesh or the song for you: open the file before you call it good. A structural check is not a render.

## Boundaries

- Source image folders are read-only. Never overwrite a model, merge or node pack the tool does not own; `status` reports drift and resets nothing.
- No training, no upload, no account action, no change to GPU clocks.

## Working on this repo

```text
comfy-forge verify -Quick -Json    fast loop, never a release verdict
comfy-forge verify -Only music     the checks whose name or file matches
comfy-forge verify -Json           every check; ends with `failures`: check, file, cause
```

The checks are the table in `TOOLS/preflight.ps1`; CI runs the same script, and a new suite goes into that table. UNVERIFIED means it could not run here (no backend, no network): not a pass, and it blocks a release. Real renders: `docs/TESTING.md`.

`STATE.md` has the next action, `PLAN.md` the open rows, `DECISIONS.md` the reasons, `config/dependencies.lock.json` the pins, `docs/MAINTAINERS.md` ("Releasing") the release. These and `TESTS/` and `lesson-inbox/` exist in the Git checkout only. Take each lesson in `lesson-inbox/` on its merits (reproduce and fix a defect, apply what holds, reject with a reason what does not) and close it with the bundle's `lesson.py done`. What you learn about another owner's tool goes to that owner with `lesson.py drop <owner>`, never as an edit to their tree.
