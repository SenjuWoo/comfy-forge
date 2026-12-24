# comfy-forge agent runbook

comfy-forge is the generative lane for an agent that writes text and code: a prompt or a file becomes an image, a video, a song, a 3D model or anything else the local SwarmUI/ComfyUI can make. Asset Forge takes over when the result has to become a game asset. It also installs that stack, merges checkpoints, and prepares tagged image folders for LoRA training elsewhere. It does not train and does not upload.

## Start

```text
comfy-forge plan "<request>"      lane, readiness and a command for this request, as JSON; run `next`
comfy-forge doctor                every lane plus `health` (each problem by cause with its fix); always exits 0
comfy-forge capabilities          the same report without the verdict; both are one line under 8 KB, -Full gives everything
comfy-forge --help                every verb and option
```

`plan` (or `route` with `-Prompt`) is a keyword hint, not a judge: when you know which lane or model fits, use it. The values in `<...>` are yours, and everything a command leaves out is a default, not a limit.

Every lane runs through the one command: `comfy-forge <verb> ...`. Without it on PATH: `powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 <verb> ...`, or the lane's own script (`python TOOLS/music.py ...`, `TOOLS\music.ps1 ...`; from inside a PowerShell session use these for the `--option` lanes). `python forge_mcp.py` is the same as an opt-in stdio MCP server.

No server has to be running. Every generating command starts SwarmUI headless when nothing answers and leaves it up for the next job. `comfy-forge stop` ends only a backend this tool started. `-NoStart` / `--no-start` refuse instead.

## Jobs

Each guide opens with its "Rules for agents": read them before the first run of a lane.

| Job | Command | Guide |
|---|---|---|
| Image, edit, inpaint, LoRA, transparent, tileable, upscale | `comfy-forge generate -Prompt ... -Out DIR -Json` with `-Model`, `-InitImage`, `-Mask`, `-Lora`, `-Transparent`, `-Upscale`, `-Set` | `docs/IMAGES.md` |
| Anything else ComfyUI can do: video, speech, sound, segmentation, depth, a new model, your own graph | `comfy-forge workflow templates "<words>"`, then `show` and `run` | `docs/WORKFLOWS.md` |
| 3D model from a picture or text | `comfy-forge model3d generate --image F` (or `--prompt "..."`) `--name N --out DIR --game-ready --budget B` | `docs/3D-MODELS.md` |
| Character mesh from a turnaround | the same with `--variant pixal3d-multi --image sheet.png` or `--views front,left,back,right` | `docs/3D-MODELS.md` |
| An existing `.glb` to an engine mesh | `TOOLS\game-ready.ps1 -Input model.glb -Budget B` (Asset Forge does the work) | `docs/GAME-READY.md` |
| Song or instrumental | `comfy-forge music check\|generate` | `docs/MUSIC.md` |
| Portrait to pose video or clip | `comfy-forge facevideo pose\|morph\|video` | `docs/FACE-VIDEO.md` |
| Repair or extend a large image window by window | `comfy-forge window crop\|sheet\|paste` around `generate` | `docs/IMAGES.md` |
| Tagged folder to training archive | `comfy-forge dataset inspect\|build\|validate` | `docs/DATASET.md` |
| Merge checkpoints | `comfy-forge merge -Donors a,b` | `docs/MERGE.md` |
| Install or repair models and node packs | `comfy-forge install`; other weights: `TOOLS\Install-*Models.ps1 -WhatIf`, then `-Set ...`; a workflow's: `workflow fetch` | `docs/UPDATING.md` |
| Work with Asset Forge / wire an agent to ComfyUI | see the guide / `comfy-forge mcp` | `docs/ASSETFORGE.md` / `README.md` |

Any input of a render can be set: `-Set key=value` for images (any SwarmUI parameter), `--set KEY=VALUE` in the workflow, 3D, music and face-video lanes (any node input). `key=@file` reads the value from a file, `key=@@text` is a text that starts with @.

Weights are opt-in downloads: never fetch them without the operator's go-ahead (`-WhatIf`, or `workflow fetch` without `--yes`, lists the files). Render time and what shortens it: `docs/SPEED.md`.

## Results

Every generating command ends stdout with one JSON line and writes a `.json` sidecar beside each file. Read the last line.

- `generate -Json`: `files`, `seeds`, `model`, `preset`, `width`, `height`. `workflow run`: `files`, `texts`, `seeds`. `music`: `files`, `seeds`, `takes`. `facevideo`: `files`, `mode`, `prompt_hint`. `model3d`: `model` (the `.glb`), `triangles`, `game_ready`, `game_ready_error`, `look`. All: `ok`, `warnings`.
- A failure is `{"ok": false, "error": {"message", "example"}}`, with `files` for what was already written. A usage error under `-Json` / `--json` is one JSON object, stderr empty, exit 2: the same `error`, plus `fix` and `next`, the command to run.
- Exit codes: `comfy-forge` 0 done, 1 refused or failed, 2 usage. The Python lanes 0 done, 1 failed, 2 bad arguments, 3 no backend. `model3d --game-ready` exits 1 when only that last step failed; `model` still names the sculpt.

Nobody looks at the picture, the mesh or the song for you: open the file before you call it good. For a mesh run the commands in `look`: they show every side, and the sides no picture showed are guessed. A structural check is not a render.

## Boundaries

- Source image folders are read-only. Never overwrite a model, merge or node pack the tool does not own.
- No training, no upload, no account action, no change to GPU clocks.

## Working on this repo

```text
comfy-forge verify -Quick -Json    fast loop, never a release verdict
comfy-forge verify -Only music     the checks whose name or file matches
comfy-forge verify -Json           every check; ends with `failures`: check, file, cause
```

The checks are the table in `TOOLS/preflight.ps1`; CI runs the same script, and a new suite goes into that table. UNVERIFIED means it could not run here (no backend, no network): not a pass, and it blocks a release. Real renders: `docs/TESTING.md`.

`STATE.md` has the next action, `PLAN.md` the open rows, `DECISIONS.md` the reasons, `config/dependencies.lock.json` the pins, `docs/MAINTAINERS.md` ("Releasing") the release. These and `TESTS/` and `lesson-inbox/` exist in the Git checkout only. Notes, scores and measurements here describe the version that was tested: re-check one before you rely on it, and replace it when a newer model or tool does better. Take each lesson in `lesson-inbox/` on its merits (reproduce and fix a defect, apply what holds, reject with a reason what does not) and close it with the bundle's `lesson.py done`. What you learn about another owner's tool goes to that owner with `lesson.py drop <owner>`, never as an edit to their tree.
