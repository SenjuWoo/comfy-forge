<div align="center">

![comfy-forge: two linked graph nodes feeding a spark, with the tagline 'Images, 3D models and music from the command line, through your local SwarmUI and ComfyUI' and the chips 42 presets, image to 3D, ACE-Step music and 4-way merge](docs/presentation/hero.png)

[![CI](https://github.com/SenjuWoo/comfy-forge/actions/workflows/ci.yml/badge.svg)](https://github.com/SenjuWoo/comfy-forge/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/SenjuWoo/comfy-forge?color=818cf8)](https://github.com/SenjuWoo/comfy-forge/releases)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE)](TOOLS/image-stack.ps1)
[![Backend](https://img.shields.io/badge/backend-SwarmUI%20%7C%20ComfyUI-f472b6)](https://github.com/mcmonkeyprojects/SwarmUI)
[![License: MIT](https://img.shields.io/badge/license-MIT-5eead4)](LICENSE)

**[Install](#install)** · **[Tour](#a-short-tour)** · **[Commands](#commands)** · **[Workflows](#any-comfyui-workflow)** · **[3D](#3d-image-or-text-to-a-model)** · **[Music](#music-ace-music-v1-flash-and-ace-step-15)** · **[Face video](#face-video-portrait-pose-video-and-clips)** · **[Merging](#merging-checkpoints)** · **[How it works](#how-it-works)** · **[Changelog](CHANGELOG.md)**

</div>

comfy-forge drives a local SwarmUI (and the ComfyUI inside it) from the command line.
It renders and edits images, turns a picture or a sentence into a textured 3D model and
then a game-ready mesh, writes songs, animates a portrait's face, and runs any other
ComfyUI workflow: a shipped template, your own graph, or the graph inside a PNG. It also
installs the Anima model stack, prepares tagged image folders for LoRA training, and
merges up to four checkpoints into one real file. It is built for people and for agents
that can only write text and code: no window has to be opened, the backend starts itself,
and every job ends with one JSON line and a sidecar beside each file.

## What you get

- **A render with no setup dance.** `generate` starts SwarmUI headless when nothing answers, picks a model that fits the preset's family, and saves each image with a `.json` sidecar holding its seed and settings, so any render can be repeated.
- **Image options in one verb.** Image to image, inpaint, LoRA, transparent background, tileable texture (UNet models), upscale, and any other SwarmUI parameter through `-Set key=value`. A model with no preset here runs on SwarmUI's own defaults.
- **Whatever ComfyUI can run.** `workflow` searches the template library of your own ComfyUI (video, speech, segmentation, image, 3D), shows what a workflow needs and every input it has, and runs it. Nothing in it is written for one model, so a model that arrives with a ComfyUI update works without waiting for this repo.
- **3D from a picture or a sentence.** Shipped Pixal3D, TRELLIS.2 and Idol templates run without the node editor. `--game-ready` hands the 700,000-triangle sculpt to [AssetForge](https://github.com/SenjuWoo/AssetForge), which brings it under the triangle budget you pick (default: Roblox's 20,000).
- **Songs that can be replayed.** ACE Music V1 Flash (default, up to 10 min) and ACE-Step 1.5 through ComfyUI's own nodes. Every take has a sidecar, `--from` renders it again sample for sample, and a take that goes silent before the end is flagged.
- **A portrait that moves.** Sapiens2 finds 308 landmarks on a face; SYSTMS-Pose turns them into a wink, a morph between expressions or a brow wave (pose video), and Wan 2.2 VACE renders the portrait performing it. The overlay preview shows the dots before you spend a video render.
- **Training data you can trust.** A folder of booru-tagged images becomes an Anima-style dataset and a verified upload archive. Existing tags are kept, duplicates and post-bookkeeping tags are dropped with a named reason, and the source folder is never written to.
- **Merges that refuse to make black images.** Task arithmetic over up to four checkpoints, with a lineage gate that catches the 40-block/28-block Anima mix-up before it wastes a render.
- **Facts for a program.** `capabilities` prints one JSON object: every lane, whether it is ready, the command that runs it and the command that fixes what is missing.

![Terminal: image-stack.ps1 status finds SwarmUI, 42 presets (10 Anima), two checkpoints, both node packs locked, the merge Python with torch, ACE-Step 1.5 ready with the aio variant and image-to-3D ready with pixal3d, pixal3d-multi and idol; then generate with seed 1 picks woomixAnima_v180 for the preset Anima - Author Daily (Euler + SGM) at 1024x1024 and writes the PNG plus its closing JSON line](docs/presentation/screenshot-status-render.png)

<p align="center">
  <img src="docs/presentation/render-blacksmith.jpg" alt="The image that run wrote: an anime-style fantasy blacksmith workshop at night, a glowing anvil throwing sparks under hanging lanterns, shelves of pots and a stone arched window" width="560">
  <br>
  <sub>The file written by the run above: preset <code>Anima - Author Daily (Euler + SGM)</code>, 28 steps, seed 1, 1024×1024 (shown as a JPEG). A second run with the same seed gave identical pixels.</sub>
</p>

## Install

**Windows 10/11.** comfy-forge is PowerShell plus a few Python scripts; it needs no build step and no virtualenv.

1. Install [SwarmUI](https://github.com/mcmonkeyprojects/SwarmUI) and open it once the normal way (`launch-windows.bat`) so it can build itself and install its ComfyUI backend. After that nothing needs a window.
2. Fetch comfy-forge and let it install what is missing:

```powershell
git clone https://github.com/SenjuWoo/comfy-forge
cd comfy-forge
powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 install
powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 status
```

`install` finds SwarmUI in the usual folders (your profile, Desktop, Downloads, `C:\SwarmUI`, `C:\AI\SwarmUI`, ...); anywhere else, set `SWARMUI_ROOT` (or `COMFYUI_ROOT` for a standalone ComfyUI). It downloads only what is missing, verifies every model file by SHA-256, clones the node packs at the commits they were tested at (a clean older copy moves forward; a newer, edited or forked one is left alone), and installs the merge modules into ComfyUI's own Python, so nothing is installed globally. It is safe to re-run. **Restart SwarmUI afterwards** so it picks up the new samplers.

`-ExecutionPolicy Bypass` is there because Windows blocks local scripts by default; every command in these docs uses it.

Where render time goes, and what speeds it up (including GPU-Forge), is in [docs/SPEED.md](docs/SPEED.md). Updating is `git pull` plus `install` again; what comfy-forge puts on a machine, and how to remove it, is in [docs/UPDATING.md](docs/UPDATING.md).

| Need | Detail |
|---|---|
| Windows PowerShell | 5.1 (built in); PowerShell 7 runs in CI |
| SwarmUI | [mcmonkeyprojects/SwarmUI](https://github.com/mcmonkeyprojects/SwarmUI), opened once with `launch-windows.bat` |
| GPU | ~10 GB free VRAM for 1024×1024; less works, slower |
| Disk | ~5.6 GB for the Anima stack; 3D, music and face-video weights are separate, opt-in downloads |
| Python 3 on PATH | for the 3D, music and dataset tools (CI uses 3.13; the dataset tool needs Pillow) |
| Node.js 22.14+ | only for the MCP server |

## A short tour

```powershell
powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 capabilities      # every lane as JSON, ready or not
powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 generate -Prompt "a neon alley at night, rain, reflections"
python TOOLS/workflow.py templates "image to video"                                # any ComfyUI workflow: search, show, run
python TOOLS/model3d.py generate --prompt "a viking axe with a wolf-head pommel" --name axe --game-ready
python TOOLS/music.py generate --tags "lo-fi hip hop, mellow rhodes, vinyl crackle" --instrumental --duration 90
python TOOLS/anima_dataset.py inspect --images shots
powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 stop              # ends only a backend comfy-forge started
```

![Terminal: model3d.py check --variant all finds ComfyUI 0.45.0 on port 7821 and reports pixal3d (48 nodes), pixal3d-multi (57 nodes) and idol (20 nodes) ready and trellis2 missing one file with the installer command to fix it; music.py generate queues an aio take with seed 21, saves a 30-second FLAC at 48 kHz and warns that the music stops at 25.98 s](docs/presentation/screenshot-3d-music.png)

## Commands

`TOOLS\image-stack.ps1 <verb>` is the main CLI. `--help` lists every verb and option.

| Verb | What it does |
|---|---|
| `status` | Frontend, models, server, ComfyUI port, node packs, music, 3D and face-video lanes, each with a fix line |
| `capabilities` | The same as one compact JSON object, for a program to read (brief, under 8 KB; `-Full` for everything) |
| `doctor` | A short health check: `health.ok`, which lanes are ready, and every problem by cause (toolchain, discovery, payload) with the command that fixes it. Always exits 0 |
| `plan "<request>"` / `route -Prompt "<request>"` | Which lane and command fit a request, with its guide, as JSON |
| `verify` | Every local check with one verdict; `-Quick`, `-Only <pattern>`, `-Json` (ends with a `failures` list) |
| `start` / `stop` | Start SwarmUI headless and wait until its ComfyUI backend can render / stop the backend `start` launched (never one you started, never one mid-render without `-Force`) |
| `install` | Models, the pinned node packs (HaDeS, RES4LYF, Sapiens2, SYSTMS-Pose) and the Python merge modules: whatever is missing |
| `presets` | List the presets; `-Name "<preset>"` prints one preset's settings |
| `generate` | Render through SwarmUI's API into `out\`: text to image, image to image, inpaint, LoRA, transparent background, tileable, upscale. [docs/IMAGES.md](docs/IMAGES.md) |
| `workflow`, `model3d`, `music`, `facevideo`, `dataset`, `window` | The lanes below, with their own options: `image-stack.ps1 music generate --tags ...` |
| `merge` | Write a merged `.safetensors` and refresh SwarmUI's model list. [docs/MERGE.md](docs/MERGE.md) |
| `mcp` | Print a ready client config for the ComfyUI MCP server; `-Write -Agent claude` (or a path) adds it to a JSON agent config, keeping everything else and a backup |
| `python` | Print the interpreter the stack uses (the one with torch) |

With `-Json`, a command that fails still ends with one JSON object (`"ok": false`, the
message and one working example), and a mistyped verb or flag is a usage error (exit 2)
named with an example and the next command to run.

The other lanes are Python tools with `variants`, `check`, `build` and `generate` subcommands:

| Tool | Does | Guide |
|---|---|---|
| `TOOLS/workflow.py` | `templates`, `show`, `fetch`, `run`, `build`, `nodes`, `models`: any ComfyUI workflow | [docs/WORKFLOWS.md](docs/WORKFLOWS.md) |
| `TOOLS/model3d.py` | image, turnaround sheet or text to a `.glb`; `--game-ready` for a game mesh | [docs/3D-MODELS.md](docs/3D-MODELS.md) |
| `TOOLS/game-ready.ps1 -Input model.glb` | a `.glb` you already have to a mesh under the triangle budget (AssetForge does the work) | [docs/GAME-READY.md](docs/GAME-READY.md) |
| `TOOLS/music.py` | a song or instrumental from a style caption and optional lyrics | [docs/MUSIC.md](docs/MUSIC.md) |
| `TOOLS/facevideo.py` | a portrait's face as pose video, a keypose morph, or a Wan 2.2 VACE clip | [docs/FACE-VIDEO.md](docs/FACE-VIDEO.md) |
| `TOOLS/anima_dataset.py` | `inspect`, build, `validate` a LoRA training dataset | [docs/DATASET.md](docs/DATASET.md) |
| `TOOLS/image_window.py` | repair or extend a large image window by window: `crop` (feathered mask), `sheet` (takes shown in place), `paste` | [docs/IMAGES.md](docs/IMAGES.md) |
| `TOOLS/Install-3DModels.ps1`, `TOOLS/Install-MusicModels.ps1`, `TOOLS/Install-FaceVideoModels.ps1` | opt-in weight downloads; `-WhatIf` lists the exact files first | [docs/UPDATING.md](docs/UPDATING.md) |

Every lane but `image_window.py` has a `.ps1` beside it (`TOOLS\music.ps1`, ...) that passes its arguments through untouched; use that, or the Python file, from inside a PowerShell session. In the lanes that run a graph (workflow, 3D, music, face video) `--set KEY=VALUE` changes any of its inputs.

## For agents

```powershell
powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 capabilities
```

prints one JSON object: every lane (image, workflow, 3D, music, face video, dataset, merge, MCP), whether it is
ready on this machine, the command that runs it and the command that fixes what is
missing. Every generating command ends with one JSON line and writes a `.json` sidecar
beside each file. Exit codes: `image-stack.ps1` 0 done, 1 refused or failed, 2 usage; `workflow.py`,
`model3d.py`, `music.py` and `facevideo.py` 0 done, 1 failed, 2 bad arguments, 3 no backend. The runbook is
[AGENTS.md](AGENTS.md).

## Any ComfyUI workflow

```powershell
python TOOLS/workflow.py templates "image to video"            # search your ComfyUI's template library
python TOOLS/workflow.py show video_wan2_2_14B_i2v             # missing models, and every input you can set
python TOOLS/workflow.py fetch video_wan2_2_14B_i2v            # what it would download; --yes does it
python TOOLS/workflow.py run video_wan2_2_14B_i2v --prompt "she turns and smiles" --input portrait.png
python TOOLS/workflow.py run my-graph.json --set KSampler.steps=30 --count 3
```

A workflow is a template name, a `.json` from the editor or the API, or a PNG that ComfyUI saved. The list comes from the installed ComfyUI and the inputs from its node catalog. Templates that run on a paid API stay hidden unless you ask for them. Guide: [docs/WORKFLOWS.md](docs/WORKFLOWS.md).

## 3D: image or text to a model

Three image-to-3D ComfyUI templates ship in `presets/3d/` (MIT, from the Comfy-Org workflow templates library), plus stock TRELLIS.2:

| | **Idol** (fine-tuned TripoSplat) | **Pixal3D single image** | **Pixal3D multi-view** |
|---|---|---|---|
| Output | Gaussian splat (`.spz`) + optional `.glb` + orbit video | Textured `.glb` with full PBR maps + UVs | Same, consistent all around the mesh |
| Input | 1 image | 1 image | turnaround sheet (4 views) |
| Download | ~3.5 GB | ~9.8 GB | ~8 GB |
| Best for | quick concept/AR previews | **game props and items** | **characters built from a turnaround sheet** |

**Props → Pixal3D single image; characters → turnaround sheet → Pixal3D multi-view; previews → Idol.** Idol does not produce an unwrapped, PBR-textured mesh. Full comparison and failure modes: [docs/3D-MODELS.md](docs/3D-MODELS.md).

```powershell
python TOOLS/model3d.py generate --image sword.png --name sword --game-ready      # a picture
python TOOLS/model3d.py generate --prompt "a wooden treasure chest" --game-ready  # or a description
python TOOLS/model3d.py generate --variant pixal3d-multi --views front.png,left.png,back.png,right.png
powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Input model.glb   # a .glb you already have
```

The tool uploads the picture, runs the shipped template itself, saves the `.glb` with a sidecar and ends with one JSON line. The GLB is a sculpt of about 700,000 triangles; `--game-ready` hands it to AssetForge, which brings it under the budget you pick ([docs/GAME-READY.md](docs/GAME-READY.md)). The run ends with the commands that show the model from every side, and says when the back and the sides were guessed from one picture.

Weights are separate downloads; none are in this repo:

```powershell
powershell -ExecutionPolicy Bypass -File TOOLS\Install-3DModels.ps1 -WhatIf   # the exact list first
powershell -ExecutionPolicy Bypass -File TOOLS\Install-3DModels.ps1 -Set pixal3d
```

All three templates have been run end to end on an RTX 4080 SUPER, about a minute each.

## Music: ACE Music V1 Flash and ACE-Step 1.5

Text to music through ComfyUI's built-in support: a style description and optional lyrics in, a FLAC, MP3 or Opus file out. ACE Music V1 Flash is the default (a score writer plans the song, then the model renders up to 600 s at 48 kHz stereo); six ACE-Step 1.5 variants (all-in-one turbo, split turbo, XL turbo/SFT/base) stay available with `--variant`. All seven ship as the stock Comfy-Org templates in `presets/music/`, and `TOOLS/music.py` builds the same graph from the command line.

```powershell
powershell -ExecutionPolicy Bypass -File TOOLS\Install-MusicModels.ps1 -WhatIf     # exact file list and sizes first
powershell -ExecutionPolicy Bypass -File TOOLS\Install-MusicModels.ps1 -Set flash  # one ~6.9 GB file
python TOOLS/music.py check                                                        # finds SwarmUI's or ComfyUI's port itself
python TOOLS/music.py generate --tags "lo-fi hip hop, mellow rhodes, vinyl crackle" --instrumental --duration 90 --count 3
python TOOLS/music.py generate --from out\music\comfy-forge_00002.flac.json --duration 150   # same take, longer
```

Graph, templates and installer are tested against each other without a GPU, and `python TESTS/integration_music.py` renders and decodes a real song (on an RTX 4080 SUPER 30 s of music takes about 10 to 20 s). A cover of a song is a ComfyUI template (`comfy-forge workflow templates "music cover"`); repaint, extend and stems are Asset Forge's `audio-music-edit`. Prompts and limits: [docs/MUSIC.md](docs/MUSIC.md).

## Face video: portrait pose video and clips

A portrait in, a face that moves out. Sapiens2 finds 308 landmarks on the face; the SYSTMS-Pose nodes drive them with a FaceFX template (a brow wave with synced winks, a chew, a wink) or retarget expression references onto the portrait and interpolate. `pose` and `morph` write the pose video itself (dots, and an overlay on the portrait); `video` feeds the same dots to Wan 2.2 VACE FP8 and renders the portrait performing them at 512x704.

```powershell
powershell -ExecutionPolicy Bypass -File TOOLS\Install-FaceVideoModels.ps1 -WhatIf     # exact file list and sizes first
powershell -ExecutionPolicy Bypass -File TOOLS\Install-FaceVideoModels.ps1 -Set pose   # one 1.6 GB checkpoint
python TOOLS/facevideo.py check                                                        # finds SwarmUI's or ComfyUI's port itself
python TOOLS/facevideo.py pose --image portrait.png --template eyebrow_wave_wink        # dots + overlay + prompt_hint
python TOOLS/facevideo.py video --image portrait.png --hint "<the prompt_hint from pose>" # the portrait, moving
```

Verified on an RTX 4080 SUPER: the 0.4B pose checkpoint tracks anime and photoreal portraits, and the Wan render (512x704, 81 frames) took about 95 s at 13.9 GB peak VRAM with the portrait's identity held. Details and limits: [docs/FACE-VIDEO.md](docs/FACE-VIDEO.md).

## Preparing a training dataset

Point it at a folder of images that already have matching `.txt` files of booru tags (an imgbrd-grabber export, for example) and it writes a new dataset folder plus a verified upload archive. Training happens elsewhere; this is the front half.

```powershell
python TOOLS/anima_dataset.py inspect --images shots
python TOOLS/anima_dataset.py --images shots --out shots-dataset --mode convert --trigger mychar --zip mychar.zip
python TOOLS/anima_dataset.py validate mychar.zip
```

1. `inspect` reports pairs, missing captions, broken files, exact and near duplicates, sizes and the most common tags, then prints the build command that fits. It writes nothing.
2. The build converts each caption to Anima's conventions (spaces, lowercase, `@artist`, safety tag from `rating:`, section order), drops post-bookkeeping tags and says which, leaves out duplicates and unreadable files with a named reason, and writes a flat archive that is reopened and checked.
3. `validate` checks the folder or the archive again before you upload it.

Existing tags are kept: nothing is replaced by a generated description. Only images with no caption are tagged, and only in `--mode auto` (`powershell -ExecutionPolicy Bypass -File TOOLS\Install-Tagger.ps1` once, ~1.2 GB, Apache-2.0 weights). `--mode convert` never loads a tagger. `_review.tsv` shows every caption and every dropped tag; `--json` gives a machine-readable result. Exit `2` means a file was left out for a problem or something failed; an exact duplicate left out is the tool doing its job and does not count. Full options: [docs/DATASET.md](docs/DATASET.md).

![Terminal: anima_dataset.py inspect on four test images reports 4 usable and captioned, 1 exact duplicate group, 15 unique tags and that the post-bookkeeping tag 'commentary request' will be dropped, then prints the build command; the build exports 3 of 4, leaves the byte-identical copy out as a duplicate and verifies mychar.zip; validate reports PASS with 3 pairs](docs/presentation/screenshot-dataset.png)

## Merging checkpoints

```powershell
powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 merge `
  -Donors "Versetility - Diving-Anima_v9.0.safetensors",
          "Details - Terra Rising Unity 3.0 - Turbo.safetensors",
          "Composition - studio_quality-000008.safetensors",
          "Consistensy - One obsession_animaV5turbo.safetensors" `
  -Weights 0.85,0.75,0.60,0.50 `
  -AcceptFallbackAnchor
```

A bare file name is found in the SwarmUI and ComfyUI model folders; a full path works
from anywhere. `-Base` names the shared ancestor. When the true ancestor is not on disk,
the CLI refuses rather than silently changing your recipe; `-AcceptFallbackAnchor` then
uses the first donor as the computational anchor and keeps it in the donor list with its
weight, so the blend still sums to your intended 31.5/27.8/22.2/18.5.

The finished file lands in **both** model trees (SwarmUI's `Models\Stable-Diffusion\Anima\`
and ComfyUI's `models\diffusion_models\`), linked, not copied, so it costs no extra disk and
shows up in the node editor and the MCP too. The formula matches the ComfyUI node:

```text
out = anchor + scale · Σ wᵢ(θᵢ − anchor) / Σ wᵢ
```

<p align="center">
  <img src="docs/sample-4way.png" alt="A 1024x1024 anime-style render from a four-way Anima merge made with this tool" width="420">
  <br>
  <sub>1024×1024, rendered from a four-way merge made with this tool, preset <code>Anima - Official Best (ER-SDE + SGM)</code>.</sub>
</p>

**The anchor matters more than the weights.** Anima ships in two generations that look interchangeable and are not:

| Checkpoint | Blocks | A blend of the two |
|---|---|---|
| `Anima-2.9B-preview-v1` | **40** (layer-expanded) | with 28-block fine-tunes → **renders pure black** |
| the four fine-tunes above | **28** | anchored on one of their own → **renders correctly** |
| official v1 (`anima-base-v1.0`, `anima-aesthetic-v1.1`, `anima-turbo-v1.2b`) | **28** | same lineage as the 28-block fine-tunes (block count read from the files) |

Pairing block *N* of a 40-block model with block *N* of a 28-block model mixes unrelated
layers: the file loads, the sampler runs, and you get a black PNG with no error anywhere.
`merge_anima.py` counts the blocks and refuses. An explicit `-Base` is never overridden.

A merge of a **full checkpoint** (UNET + encoder + VAE) keeps everything the base carries
and blends only the UNET, so the result loads in `CheckpointLoaderSimple` as well as
`UNETLoader`. Weights, scale, methods, compatibility rules and how to check a merge:
[docs/MERGE.md](docs/MERGE.md).

### Samplers and schedulers from RES4LYF

`beta57`, `bong_tangent`, `res_2s`, `res_2m` and `rk_beta` are not in SwarmUI or ComfyUI
out of the box. `install` clones **RES4LYF** into `custom_nodes`, which registers them with
ComfyUI, and SwarmUI merges that list into its own dropdown when its backend connects, so
**restart SwarmUI after installing**. Measured: schedulers 9 → 11, samplers 45 → 64.
`anima_beta57` in the HaDeS graph is the same schedule as RES4LYF's `beta57`
(`beta_scheduler(alpha=0.5, beta=0.7)`); use `beta57` in SwarmUI.

## Working with AssetForge

comfy-forge renders; [AssetForge](https://github.com/SenjuWoo/AssetForge) turns the result
into a validated, engine-exportable game asset. AssetForge delegates its `comfy-generate`
and `audio-music` recipes to this repo; point it at this folder with `COMFY_FORGE_ROOT` and
renders land inside your asset project. In the other direction, `model3d.py --game-ready`
and `TOOLS\game-ready.ps1` hand a generated mesh to AssetForge. The two are separate
installs. Setup and the command contract both sides rely on: [docs/ASSETFORGE.md](docs/ASSETFORGE.md).

## How it works

```mermaid
flowchart TD
  CLI["image-stack.ps1 · workflow.py · model3d.py · music.py"] -->|"nothing answers?"| START["start SwarmUI headless"]
  START --> SWARM["SwarmUI API"]
  CLI --> SWARM
  SWARM --> COMFY["its ComfyUI backend"]
  PRESETS[("42 presets")] --> CLI
  TEMPLATES[("presets/3d · presets/music · ComfyUI's own templates · your graph")] -->|"converted to API graphs at run time"| COMFY
  COMFY --> OUT["file + .json sidecar + one JSON line"]
  OUT -->|"--game-ready"| AF["AssetForge mesh-gameready"]
  INSTALL["install"] -->|"SHA-256 pinned models, pinned node packs"| SWARM
  MERGE["merge_anima.py"] -->|"lineage gate, streamed write"| MODELS[("both model trees")]
```

- **Thin orchestrator.** `image-stack.ps1` finds what is installed and calls the owner: model download is `Ensure-AnimaSwarmUI.ps1`, merge math is `merge_anima.py`, mesh optimisation is AssetForge. [docs/MAINTAINERS.md](docs/MAINTAINERS.md) maps who owns what.
- **The templates are what runs.** A graph is a template file, converted to API format at run time with the installed ComfyUI's own node catalog.
- **Pinned bytes.** Model files are pinned by size and SHA-256, node packs by commit (`config/dependencies.lock.json`). A pin is what was tested, not a ceiling: a newer pack is used as it is.
- **Owned writes only.** A merge never overwrites a model it did not create and removes everything it made on failure; a download keeps a replaced checkpoint as a backup; `mcp -Write` keeps the rest of your agent config; `generate`, `model3d.py` and `music.py` never overwrite an earlier result in the output folder.

## What's in the box

| | |
|---|---|
| **42 presets** | Anima, FLUX.2, FLUX.3 Klein, Krea 2, SDXL, Z-Image: shot parameters only, no workflow graph |
| **3D templates** | `presets/3d/`: Idol (fine-tuned TripoSplat, Apache-2.0) and Pixal3D single-image/multi-view (MIT); TRELLIS.2 as a variant |
| **7 music templates** | `presets/music/`: ACE Music V1 Flash (community licence) and ACE-Step 1.5 (turbo, XL turbo/SFT/base, Apache-2.0), per the model cards |
| **Workflow lane** | every template the installed ComfyUI ships, your own graphs, and the graph inside a ComfyUI PNG |
| **Headless backend** | `start` / `stop`, and every generating command starts SwarmUI itself when it is down |
| **Anima installer** | official Anima aesthetic-v1.1 + Qwen3 0.6B encoder + Qwen Image VAE, pinned by hash; turbo-v1.2b and the older 40-block 2.9B preview (bf16, int8) as optional pins. A copy whose header SwarmUI rewrote with its metadata is recognised by its tensor hash, not downloaded again |
| **Merge tool** | Task arithmetic over up to four checkpoints, streamed write, provenance in metadata |
| **ComfyUI graphs** | `workflows/anima-4way-merge.json` and `workflows/anima-generate.json` for the node editor |
| **MCP config** | `comfyui-mcp@1.3.3` pinned, compact tool mode, pointed at the port that is actually listening; the server's browser panel is not installed into your ComfyUI |

## Verified, and not

Tested on Windows 11 with SwarmUI 0.9.8.4 at 2ee59f98 (its bundled ComfyUI 0.50.0 and embedded
Python 3.13, torch 2.14.1+cu130), an RTX 4080 SUPER. On these two versions an image, a render through the MCP
server, the shipped test graph and the node pack for the pose lane were run again; the other rows are from
SwarmUI 8cc46249 and ComfyUI 0.49.3. `TOOLS/preflight.ps1` runs every local check and blocks a release
on anything unverified.

| Check | Result |
|---|---|
| Model install | 5.84 GB checkpoint downloaded, SHA-256 verified |
| Preset render | real 1024×1024 PNG; the same seed twice gives identical pixels (the render at the top) |
| Headless start | SwarmUI started by the tool itself: web server in 3 s, its ComfyUI ready in about 45 s |
| Image options | a wide frame (1344×768), a Klein edit of a reference picture in its own shape, image to image, transparent background (alpha channel), LoRA, upscale (768 → 1152), a Japanese prompt; `-Tileable` on a transformer model is refused before anything is sent |
| Four-way merge | merged and rendered (the merge sample above); a self-merge is bit-identical to the base |
| Merge math | weights, scale, dtype policy, topology, metadata, writer rollback, encoder/VAE protection |
| Lineage gate | 40-block base + 28-block donor refused, never silently blended |
| Text → 3D → game-ready | prompt → concept picture → Pixal3D textured `.glb` (423,436 triangles) → AssetForge 25,498 triangles with `--budget hero`; looked at from two sides in Blender |
| 3D variants | Pixal3D single (58 s), Pixal3D multi-view (64 s), Idol splat + mesh + orbit video (50 s) |
| Workflow lane | background removal, depth map, photo to mesh, text generation and the shipped `workflows/anima-generate.json`, each run through `workflow run` on a real backend; the conversion compared with the editor's own export on 448 shipped templates (13 differ: nodes that were not installed, or editor-only behaviour) |
| Music | `flash` and `aio`: 30 s takes decoded, same seed gives identical samples; `--from` replay bit-identical |
| Current image models | Anima aesthetic-v1.1 and turbo-v1.2b, woomixAnima v1.80, Z-Image Turbo int8 and FLUX.3 Klein bf16 each rendered through `generate` |
| MCP | `comfyui-mcp@1.3.3` (handshake and tool list; 1.3.0 for the rest): the same 41 tools and catalog as 1.2.7, a stats call and a picture rendered through it on a real ComfyUI 0.50.0 (`test_mcp_handshake.py --workflow`) |
| AssetForge `comfy-generate` | run end to end through this repo |

Not verified: hosts other than Windows, standalone ComfyUI installs on a clean machine (the
standalone start path is covered by the test suite only), `-Tileable` with an SDXL model,
the `trellis2` variant and the five split ACE-Step music variants (weights not installed), and a video workflow other than the Wan face video (weights not installed).

## Troubleshooting

| Symptom | Fix |
|---|---|
| `running scripts is disabled on this system` | Call the script as `powershell -ExecutionPolicy Bypass -File ...` |
| `SwarmUI is not running` | Only with `-NoStart` or `-Port`: run `image-stack.ps1 start`. If `start` fails it prints the log; open SwarmUI once with `launch-windows.bat` |
| `model '...' is not in SwarmUI's list` | The message lists what is installed; pass one with `-Model`, or leave `-Model` out |
| `--game-ready` fails, the `.glb` is fine | The last step is AssetForge's; the JSON line's `game_ready_error` says why. The raw model is kept |
| A merged model renders black | The blend paired different layer counts: merge within one lineage |
| `Invalid value for parameter VAE` | Presets carry `Automatic`; the CLI strips it, the UI needs a real VAE |
| New checkpoint missing from the UI | `status`, then restart SwarmUI: its model list is cached at startup |
| `missing hades nodes` | `install` clones the pack into `custom_nodes` |
| Merge says `nothing to merge` | Run `TOOLS/merge_anima.py` with the same `--base`/`--donor` arguments and `--dry-run` (stack Python from `image-stack.ps1 python`) for the per-tensor breakdown |

## Tests

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 verify
```

(`-Quick` for the fast loop, `-Json` for a result that ends in a `failures` list) runs every local suite: PowerShell parse gate, installers, CLI surface, mirror, model
install transactions, node-pack state, merge math and artifacts, 3D and music generators
against their templates and a stand-in backend, the dataset pipeline, the dependency lock
and the MCP surface. With a backend running, `TESTS/integration_live.py`,
`TESTS/integration_music.py` and `TESTS/test_mcp_handshake.py --workflow` prove real renders.
More in [docs/TESTING.md](docs/TESTING.md).

## Layout

```text
TOOLS/image-stack.ps1            the CLI: doctor, plan, route, status, capabilities, start, stop, install, presets, generate, merge, mcp, verify, and the lanes
TOOLS/workflow.py, workflow.ps1  any ComfyUI workflow: search, show, fetch, run
TOOLS/model3d.py, model3d.ps1    image or text to a 3D model through the shipped templates
TOOLS/game-ready.ps1             a generated .glb to a game-ready mesh (AssetForge does the work)
TOOLS/music.py, music.ps1        song generation (ACE Music V1 Flash, ACE-Step 1.5) through ComfyUI
TOOLS/anima_dataset.py           dataset inspect, build and validate (dataset.ps1 from PowerShell)
TOOLS/merge_anima.py             the merge engine
TOOLS/Ensure-AnimaSwarmUI.ps1    model download and verification
TOOLS/Install-*.ps1              opt-in 3D, music and tagger weight downloads
presets/                         42 presets, hash-pinned manifest, 3D and music templates
workflows/                       ComfyUI merge and generate graphs
docs/                            guides per lane, maintainer map, images
TESTS/                           every suite; TOOLS/preflight.ps1 runs them all
TOOLS/build_release.py           the release archive, built twice, with checksums, manifest and receipt
```

## Licence

MIT for the scripts and docs ([LICENSE](LICENSE)). The Anima, 3D and music weights are
third-party and keep their own licences; this repo only pins their bytes. The 3D and music
templates come from the Comfy-Org workflow templates library (see the `NOTICE.md` files
beside them). `comfyui-mcp` and the HaDeS Anima Suite are separate projects used as
dependencies, not vendored here.
