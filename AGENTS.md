# comfy-forge agent runbook

comfy-forge is the generative lane for an agent that can only write text and code: it turns a prompt into an image, a song, a 3D model or a portrait video through a local SwarmUI/ComfyUI, and hands the result to Asset Forge when it has to become a game asset. It also keeps that stack installed (Anima models, node packs), merges checkpoints into real files, and prepares tagged image folders for LoRA training elsewhere. It does not train and does not upload.

## Entry points

- `comfy-forge` on PATH runs `TOOLS\image-stack.ps1` in this checkout; `comfy-music`, `comfy-3d` and `comfy-dataset` run `TOOLS\music.ps1`, `TOOLS\model3d.ps1` and `TOOLS\dataset.ps1`. Without the PATH shims: `powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 <verb>`.
- `comfy-forge.cmd` in the repo root runs `TOOLS/comfy_forge.py`: `plan`, `doctor`, `capabilities`, and `image|model3d|music|facevideo|dataset|window <args>` passed through to the lane tool. `forge_mcp.py` drives it.

## Cold start

```text
comfy-forge plan "<request>"      which lane and command fit, as JSON; `next` is the command to run
comfy-forge doctor                every lane plus `health` (ok, each problem by cause with its fix); always exits 0
comfy-forge capabilities          the same report: one compact line under 8 KB; -Full adds keywords, missing files, all checkpoints
comfy-forge route -Prompt "..."   plan, with the request as -Prompt
comfy-forge status                the same for a person
comfy-forge --help                every verb and option
```

No server has to be running. `generate`, `model3d.py generate` and `music.py generate` start SwarmUI headless (no window, no browser) when nothing answers, and leave it running for the next job. `comfy-forge stop` ends a backend this tool started and never one a person started. `-NoStart` / `--no-start` turn the automatic start off.

## Jobs and their owners

Each guide opens with its "Rules for agents": read them before the first run of a lane.

| Job | Command | Guide |
|---|---|---|
| Image from text | `TOOLS\image-stack.ps1 generate -Prompt ... -Out DIR -Json` | `docs/IMAGES.md` |
| Edit an image, inpaint, LoRA, transparent sprite, tileable texture, upscale | the same verb with `-InitImage`, `-Mask`, `-Lora`, `-Transparent`, `-Tileable`, `-Upscale`, `-Set` | `docs/IMAGES.md` |
| Repair or extend a large image window by window | `python TOOLS/image_window.py crop\|sheet\|paste` around `generate -InitImage -Mask -NegativeAppend` | `docs/IMAGES.md` |
| 3D model from a picture or from text | `python TOOLS/model3d.py generate --image F` (or `--prompt "..."`) `--name N --out DIR --game-ready` | `docs/3D-MODELS.md` |
| Character mesh from a turnaround | `python TOOLS/model3d.py generate --variant pixal3d-multi --image sheet.png` or `--views front,left,back,right` | `docs/3D-MODELS.md` |
| Generated `.glb` to a mesh under the triangle budget | `--game-ready` above, or `TOOLS\game-ready.ps1 -Input model.glb` (Asset Forge does the work) | `docs/GAME-READY.md` |
| Song or instrumental | `python TOOLS/music.py check\|generate` (`TOOLS\music.ps1`) | `docs/MUSIC.md` |
| Portrait pose video / portrait to video | `python TOOLS/facevideo.py pose\|morph\|video` (`TOOLS\facevideo.ps1`) | `docs/FACE-VIDEO.md` |
| Start or stop the backend by hand | `TOOLS\image-stack.ps1 start` / `stop` | `README.md` |
| Tagged folder to training archive | `python TOOLS/anima_dataset.py inspect\|build\|validate` | `docs/DATASET.md` |
| Install or repair models and node packs | `TOOLS\image-stack.ps1 install` | `docs/UPDATING.md` |
| Fetch 3D, music or face-video weights | `TOOLS\Install-3DModels.ps1 -WhatIf`, `TOOLS\Install-MusicModels.ps1 -WhatIf`, `TOOLS\Install-FaceVideoModels.ps1 -WhatIf`, then `-Set ...` | the lane's guide |
| Merge checkpoints | `TOOLS\image-stack.ps1 merge -Donors a,b` | `docs/MERGE.md` |
| Wire an agent to ComfyUI | `TOOLS\image-stack.ps1 mcp` | `README.md` |
| Work with Asset Forge | `generate`, `music.py generate`, `game-ready.ps1` | `docs/ASSETFORGE.md` |

Weights are opt-in downloads: never download without the operator's go-ahead (`-WhatIf` lists the files). `comfy-forge python` prints the interpreter the stack uses.

## Reading results

Every generating command ends with one JSON line and writes a `.json` sidecar beside each file it saves. Read the last line of stdout; stderr is empty unless the command failed.

- `generate -Json`: `files`, `seed`, `seeds`, `model`, `preset`, `width`, `height`.
- `model3d.py generate`: `ok`, `model` (the `.glb`), `splat`, `files`, `triangles`, `game_ready`, `game_ready_triangles`, `game_ready_error`, `image`, `warnings`.
- `music.py generate`: `ok`, `files`, `seeds`, `takes`, `warnings`.
- `facevideo.py pose|morph|video`: `ok`, `mode`, `files`, `prompt_hint` (pose), `seconds`, `warnings`.
- A failure ends with `{"ok": false, "error": {"message", "example"}}` (`-Json` / `--json` runs, and every `music.py` / `model3d.py generate`), after a line that names the fault and one command that works. `files` lists what was already written.
- `presets -Json`, `mcp -Json`, `start -Json`, `stop -Json`, `merge -Json`, `verify -Json`, `music.py check --json`, `model3d.py check --json` are JSON too.

Exit codes: `comfy-forge` (`image-stack.ps1`) 0 done, 1 refused or failed, 2 usage (unknown verb or argument, a missing request). `model3d.py`, `music.py` and `facevideo.py` 0 done, 1 failed, 2 bad arguments, 3 no backend. `model3d.py --game-ready` exits 1 when only the game-ready step failed; the closing line still names the model that was made.

`capabilities.gpu` is GPU-Forge's read-only view of the card; comfy-forge never changes clocks. Time budget and speed levers: `docs/SPEED.md`.

Nobody looks at the picture, the mesh or the song for you. Open the file before you call it good.

## Agent contract

- `-Json` / `--json` on `plan`, `route`, `doctor`, `capabilities`, `status`, `generate`, `start`, `stop`, `merge`, `presets`, `mcp`, `verify`. A usage error under it is one JSON object on stdout, stderr empty, exit 2: `ok:false`, `usage:true`, `error`, `fix`, and `next`, the one command to run (the verb a typo was close to, else `plan`). `comfy-forge.cmd` answers the same way.
- `capabilities` and `doctor` are brief by default (one line, under 8 KB); `-Full` / `--full` gives the whole report.
- `--version` exits 0 with the version; `--help` prints the help. Neither starts a backend, loads a model or waits for input.
- MCP: `python forge_mcp.py` is an opt-in stdio server (tools `comfyforge_plan`, `_capabilities`, `_doctor`, `_run`), never started automatically. `comfy-forge mcp` prints a config for the separate ComfyUI MCP server.
- `TESTS/test_agent_contract.py` holds both entry points to this (the PATH launcher is read from `uabs-companion.json`).

## Sources of truth

- Version: `VERSION`. The top `CHANGELOG.md` heading, `STATE.md` and the release tag must match exactly (`TESTS/Test-Release.ps1`).
- Node-pack pins: `config/dependencies.lock.json` (`TOOLS/validate-lock.py`). 3D settings: `presets/3d/generation.json`; the templates beside it are what runs.
- Progress, the next action and what is unverified: `STATE.md`; open work: `PLAN.md`; why: `DECISIONS.md`.

## Boundaries

- Source image folders are read-only; output goes to a new folder.
- Models, merges and node packs: never overwrite a file the tool does not own; `status` reports drift and resets nothing.
- No training, no upload, no account action.
- A structural check is not a render. Say which tests ran and which need a running backend.

## Tests

```text
comfy-forge verify -Quick -Json    fast loop (about 45 s), never a release verdict
comfy-forge verify -Only music     the checks whose name or file matches
comfy-forge verify -Json           every check (about 150 s); ends with `failures`: check, file, cause
```

The list of checks is the table in `TOOLS/preflight.ps1`; CI runs the same script. A check that cannot run here (no backend, no network) is UNVERIFIED, which blocks a release and is not a pass. A new suite goes into that table (`TESTS/test_repo_contract.py` fails when one is left out). `python TESTS/integration_music.py` and `integration_live.py` need a backend and the weights; exit 3 = unverified.

## Continuing

`STATE.md` has the next action, `PLAN.md` the open rows. Lessons left by other sessions land in `lesson-inbox/`: read them first and treat each on its merits (reproduce and fix a defect, apply anything else that holds, reject with a reason what does not), then close it with the bundle's `lesson.py done`. Anything you learn about another owner's tool, forge or skill that the next agent should not have to rediscover goes to that owner with the bundle's `lesson.py drop <owner>`, never as an edit to their tree. Release: `docs/MAINTAINERS.md` ("Releasing"). `TESTS/`, `STATE.md`, `PLAN.md`, `DECISIONS.md` and `lesson-inbox/` exist in the Git checkout only; the release zip carries the runtime, and `verify` there names the checks it cannot run.
