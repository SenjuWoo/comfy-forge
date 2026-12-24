# 3D models: picture or text to a mesh

`model3d.py` runs image-to-3D templates through ComfyUI without the node editor and hands the result to Asset Forge when it has to become a game mesh.

## Rules for agents

1. `check --variant all` says which variants have their weights. Weights are opt-in downloads: ask before fetching (`Install-3DModels.ps1 -WhatIf` lists the files).
2. The `.glb` a template writes is a sculpt of about 700,000 triangles. `--game-ready` (or `TOOLS\game-ready.ps1`) makes it a game mesh. The budget is yours to pick for the target (`--budget`, `--tris`, `--texture`): [GAME-READY.md](GAME-READY.md).
3. `--set KEY=VALUE` changes any input of the graph for one run (`--set KSampler.steps=30`); a wrong key lists the ones there are. For a smaller file use the budget instead of the template's decimate value: the textures are baked from that sculpt.
4. `--prompt` renders one picture first and adds framing words for a single object on a plain background; `--raw-prompt` sends the text as written.
5. A model that is newer than these variants runs through the workflow lane: `comfy-forge workflow templates "image to 3d" --media 3d`, then `game-ready.ps1` on its `.glb`.
6. Rigging and animation are not here.
7. A model is not finished until somebody has seen every side of it. Each run ends with the commands for that (`look` in the JSON line); open the pictures they write. With one picture the back and the sides are the model's guess, and the run says so: they are where a mesh goes wrong while its front looks right.

## One command

```powershell
# a picture to a model, then to a game-ready mesh (default budget: Roblox's 20,000 triangles)
python TOOLS/model3d.py generate --image sword.png --name sword --game-ready

# text to a picture to a model
python TOOLS/model3d.py generate --prompt "a wooden treasure chest with iron bands" --name chest --game-ready

# a character from a turnaround: one sheet (front, left, back, right side by side) or separate pictures
python TOOLS/model3d.py generate --variant pixal3d-multi --image sheet.png --name knight --game-ready --budget character
python TOOLS/model3d.py generate --variant pixal3d-multi --views front.png,left.png,back.png,right.png --name knight

python TOOLS/model3d.py check --variant all     # which variants have their weights
python TOOLS/model3d.py variants                # what each variant needs
```

From PowerShell use `TOOLS\model3d.ps1` or `comfy-forge model3d`, which pass the arguments through untouched.

| variant | template in `presets/3d/` | input | output | weights | licence |
|---|---|---|---|---|---|
| `pixal3d` (default) | `3d_pixal3d_trellis2_image_to_model.json` | one picture | textured `.glb`: UVs, base colour, normal, metallic, roughness, AO | ~9.8 GB | MIT |
| `pixal3d-multi` | `3d_pixal3d_multi_views.json` | a four-view sheet, or one to four views | the same | ~8 GB | MIT |
| `trellis2` | the single-image template with its switch set to stock TRELLIS.2 | one picture | the same | the pixal3d files + ~4.9 GB | MIT |
| `idol` | `3d_idol_image_to_gaussian_splat.json` | one picture | `.spz` splat, untextured `.glb`, orbit video | ~3.5 GB | Apache-2.0 |

Where the templates come from: `presets/3d/NOTICE.md`.

## Which one

| You have / want | Use |
|---|---|
| one concept picture, a prop, item, statue or furniture | `pixal3d` |
| a character, or anything whose back matters | a turnaround sheet with `pixal3d-multi`; one view makes the model guess the back |
| no turnaround sheet yet | make one first: `comfy-forge workflow templates "turnaround"`, or the image lane |
| a quick orbit preview, or a Gaussian-splat pipeline | `idol`; its mesh has no UVs and no textures |
| hard surfaces with tight tolerances (vehicles, machines) | model it in Blender, or `pixal3d-multi` and a remesh after |

## What the command does

1. Finds the ComfyUI backend (`--url`, `COMFYUI_URL`, port 8188, 7820-7832) and starts it headless when none answers (`--no-start` refuses instead).
2. Uploads the picture and runs the template file, converted to ComfyUI's API format. The branch a template switch does not take is removed, so Pixal3D never asks for the TRELLIS.2 file. Preview nodes are not run.
3. Saves the `.glb` to `--out` (default `out/3d`) with a `.json` sidecar, and repairs the few zero-length normals the mesh nodes leave on degenerate triangles, so the file is valid glTF.
4. With `--game-ready`, runs Asset Forge's `mesh-gameready` on it. An unknown budget or an impossible number stops the run before anything is rendered.
5. Says how to look at the result, as text and as `look` in the JSON line and the sidecar:
   - `commands`: `assetforge look FILE --views q34,front,side,back,q34back,top,bottom` draws the sides (Asset Forge), and `eyeproof model FILE --reference PICTURE` measures what the front view hides: a projected picture, smears, holes, parts through parts (the Ultimate AI Starter Bundle; its older versions have no `model` command). A turnaround sheet is not passed as a reference, because it shows four sides at once.
   - `guessed` and `note`: the sides no picture showed.
   - `record`: the `assetforge review` command that stores the verdict, and the folder to run it in. It is `null` when Asset Forge keeps no open look check for the file: without `--game-ready`, or with a version that asks for none after `mesh-gameready`. Then write down what you saw where the model is used.
6. Ends with one JSON line: `model`, `triangles`, `game_ready`, `game_ready_triangles`, `game_ready_error`, `look`, `files`.

`--preset`, `--image-model`, `--negative` and `--image-seed` go to the picture that `--prompt` renders. `--seed N` replaces every sampler seed of the 3D run; without it the template's fixed seeds are used and the same picture gives the same mesh.

A turnaround sheet is cut into four equal columns, in the order front, left, back, right; each column is then cropped to its subject by the template's background removal. If your sheet is laid out differently, cut it yourself and pass `--views`.

## Installing the weights

```powershell
powershell -ExecutionPolicy Bypass -File TOOLS\Install-3DModels.ps1 -Set all -WhatIf   # what, how much, where
powershell -ExecutionPolicy Bypass -File TOOLS\Install-3DModels.ps1 -Set pixal3d
```

`-Set` accepts `idol`, `pixal3d`, `trellis2` or `all` (the default, `idol` + `pixal3d`). Files land in the `models` folder of your ComfyUI (found through comfy-forge's install record, `SWARMUI_ROOT`, `COMFYUI_ROOT`, then the usual folders; `-ComfyRoot` or `-SwarmRoot` override).

Every file is pinned to a Hugging Face commit with its byte count and SHA-256. A download is staged beside the destination, checked against both, and only then moved into place; a file that does not verify is never published and the run exits 1. An interrupted download resumes on the next run. A connection that stays slow is dropped and resumed on a new one (`-MinSpeedMB`, `-SlowSeconds`, `-Reconnects`).

A file already present at the published size is kept without re-hashing; one with another size is left alone with a warning (exit 1). `-Force` hashes a present file, keeps it when it verifies, and otherwise replaces it, keeping the old one as `<name>.replaced-<date>-<id>`. `COMFY_FORGE_WEIGHTS_OVERRIDE` can name a JSON list of `{rel, path, bytes, sha256}` rows that replace built-in rows (a mirror with other files).

## What has been run

`pixal3d`, `pixal3d-multi` and `idol` were run end to end on an RTX 4080 SUPER (16 GB): about a minute each through this tool, about 700,000 triangles for both Pixal3D variants with 4096 base colour and normal maps, an orbit video and a splat for Idol. `trellis2` has not been run: its weights are not installed on that machine.

The templates are ordinary ComfyUI workflows, so they can also be dropped onto the editor's canvas.
