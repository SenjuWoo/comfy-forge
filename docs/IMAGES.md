# Images: `generate`

One verb renders through SwarmUI's API: text to image, image to image, inpainting, LoRAs, transparent cut-outs, tileable textures and an upscale pass. SwarmUI builds the right graph for each model family, so one command line works for every model SwarmUI can load, including ones newer than this page.

```powershell
powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 generate -Prompt "a lighthouse on a basalt cliff at dawn" -Out out\shots -Json
```

Nothing has to be running first. When SwarmUI does not answer, `generate` starts it headless (no window, no browser), waits until its ComfyUI backend has loaded (about 45 seconds on the reference machine) and leaves it running for the next render. `image-stack.ps1 stop` ends it. `-NoStart` refuses instead of starting.

## Rules for agents

1. `generate` picks the model: `-Model` (a full name or a bare file name), else the preset's own, else `COMFY_FORGE_MODEL` when it is of the preset's family, else the first model SwarmUI lists for that family. It prints the choice. A name that fits two files is refused.
2. A preset is sampler settings for one family: Anima settings on an SDXL model give noise. `-Model` without `-Preset` picks a preset of that model's family, and SwarmUI's own defaults when there is none; `-Preset none` asks for those defaults.
3. `-Set key=value` sends any SwarmUI parameter by its id (`ListT2IParams` in SwarmUI's API lists them); `key=@file` sends a picture or a text file, `promptimages=@a.png|@b.png` several pictures. `aspectratio=16:9` (any `W:H`) becomes the matching width and height at the area of `-Width` x `-Height`; the closing line says the size.
4. To change something in a picture ("make the jacket red", "remove the sign") use `-Edit <file>`: it goes to an instruction-edit model. `-InitImage` repaints the whole picture and is for restyles, rough paint-overs and masked repairs.
5. A control picture (pose, lines, depth) goes in with `-Set controlnetmodel=<name>,controlnetstrength=0.8,controlnetimageinput=@pose.png`; `ListModels` with subtype `ControlNet` names the installed ones. For Anima that is `anima-lllite-any-test-like-v2`, and `anima-lllite-inpainting-v2` with `-InitImage` and `-Mask` helps it fill a masked hole.
6. A job this verb has no option for (a segmentation, a video, a model SwarmUI does not load) is a ComfyUI workflow: [WORKFLOWS.md](WORKFLOWS.md).
7. The presets and the model table are what was tested, not a ranking to keep: when a newer model does the job better, use it.

## Options

| Option | What it does | SwarmUI parameter |
|---|---|---|
| `-Prompt "<text>"` | what to draw | `prompt` |
| `-Negative "<text>"` | what to avoid; replaces the preset's negative prompt | `negativeprompt` |
| `-NegativeAppend "<text>"` | what to avoid, added to the preset's negative (or to `-Negative`) instead of replacing it | `negativeprompt` |
| `-Preset "<name>"` | sampler, scheduler, steps, CFG (`presets` lists them); `none` for SwarmUI's defaults | several |
| `-Model <name>` | checkpoint: full name or a bare file name | `model` |
| `-Width` `-Height` | size in pixels (default: the preset's, else the size the model was made for, else 1024 x 1024; one `promptimages` picture gives its shape) | `width`, `height` |
| `-Seed n` | repeat a render; default picks one and reports it | `seed` |
| `-Count n` | images in the batch; seeds count up from the first | `images` |
| `-Steps n` `-Cfg n` | override the preset | `steps`, `cfgscale` |
| `-InitImage <file>` | start from this picture (image to image) | `initimage` |
| `-Creativity 0..1` | how far to move away from it (SwarmUI's default is 0.6) | `initimagecreativity` |
| `-Mask <file>` | repaint only the white area of the mask (needs `-InitImage`) | `maskimage` |
| `-Lora name[:weight],...` | add LoRAs; names resolve like `-Model` | `loras`, `loraweights` |
| `-Transparent` | remove the background; the PNG has an alpha channel | `removebackground` |
| `-Tileable` | make the image repeat without a seam (see the limit below) | `seamlesstileable` |
| `-Upscale 1.5` | a second pass at a larger size | `refinerupscale` |
| `-Set key=value,...` | any other SwarmUI parameter by its id; `key=@file` reads the value from a file, `key=@@text` is a text that starts with @; may be repeated | as given |
| `-Out <folder>` | where the files go (default `out\`) | |
| `-Json` | end the output with one JSON line | |
| `-NoStart` | do not start the backend | |
| `-Port n` | a SwarmUI the caller started; never starts another | |

A number option given something that is not a number (`-Width abc`, `-Cfg 1,5`, `-Seed 1.5`)
is refused with the option named and an example, and `-Json` still ends with the JSON line.
Numbers are read with a dot as the decimal mark whatever the Windows language.

## Which model is used

1. `-Model`, when given. A bare name such as `woomixAnima_v180` is matched against SwarmUI's list; a name that fits two files is refused with both paths.
2. The preset's own model, when the preset names one. If that file is not installed the render is refused: a preset is tuned for its model.
3. `COMFY_FORGE_MODEL`, when set and of the preset's family: it is a per-family default, so `COMFY_FORGE_MODEL=woomixAnima_v180` makes every Anima preset use that model while a Z-Image or FLUX.3 preset still gets a model of its own family (the skip is printed). A preset with no known family takes it as given.
4. Otherwise the first model SwarmUI lists for the preset's family (an Anima preset gets an Anima checkpoint), shallowest folder first, then by name. The choice is printed. With no model of that family, and no preset named, any image model SwarmUI lists is used with settings of its own family; a preset you named is refused instead, because a model of another family renders noise.

### Models that were run on a 16 GB card

| Job | Model | File (SwarmUI `Models\`) | Preset |
|---|---|---|---|
| Anime, final | Anima aesthetic-v1.1 (official) or woomixAnima v1.80 | `Stable-Diffusion\Anima\anima-aesthetic-v1.1.safetensors` | `Anima - Official Best (ER-SDE + SGM)` |
| Anime, drafts | Anima turbo-v1.2b (official, distilled) | `Stable-Diffusion\Anima\anima-turbo-v1.2b.safetensors` | `Anima Turbo - Native Fast` |
| Photoreal | Z-Image Turbo int8 (Apache-2.0) | `diffusion_models\z_image_turbo_int8_convrot.safetensors` | `Z-Image Turbo - Official Native` |
| Edit, multi-reference, text-to-image | FLUX.3 Image Klein (distilled) bf16 | `diffusion_models\flux3-image-klein-bf16.safetensors` | `FLUX3 Klein - Official (ER-SDE, 16 steps)`, `- Edit 1.5MP` |

Text encoders and VAEs sit at the names SwarmUI looks for (`text_encoders\qwen_3_600m`, `qwen_3_4b`,
`qwen3vl_4b`; `VAE\Flux\ae`, `VAE\Flux\flux2-vae`), so it never downloads a second copy.
nvfp4 files need a Blackwell card; on an RTX 40 card use int8 or bf16.

## What comes back

Each image is saved to `-Out` with a `.json` sidecar (with `-Count` above 1 each file name ends in `-s<seed>`, so a batch sorts in order; an existing file is never overwritten): preset, model, prompt, negative prompt, size, steps, CFG, sampler, scheduler, the seed of that image and every option used. `-Json` adds one closing line:

```json
{"files":["...png"],"seed":1067814254,"seeds":[1067814254],"model":"Anima/Anime/woomixAnima_v180.safetensors","preset":"Anima - Author Daily (Euler + SGM)","width":1024,"height":1024}
```

To repeat a render, pass the sidecar's `seed`, `preset` and `model` back.

## Recipes

```powershell
# a sprite or icon with a transparent background
image-stack.ps1 generate -Prompt "a red health potion, game icon, centered" -Transparent -Out out\icons

# change an existing picture, keeping its composition
image-stack.ps1 generate -Prompt "the same axe, golden blade" -InitImage axe.png -Creativity 0.5

# repaint one area: white in the mask is repainted
image-stack.ps1 generate -Prompt "a glowing rune" -InitImage shield.png -Mask rune-area.png -Creativity 0.8

# a character LoRA at 0.8 and a style LoRA at full weight
image-stack.ps1 generate -Prompt "..." -Lora "mychar:0.8,inkstyle"

# a larger final image from the same composition
image-stack.ps1 generate -Prompt "..." -Upscale 1.5

# a wide frame (1344 x 768), 16-bit output: any SwarmUI parameter
image-stack.ps1 generate -Prompt "..." -Set "aspectratio=16:9,colordepth=16bit"
```

An image made here goes straight into the 3D tool (`python TOOLS/model3d.py generate --image <file>`), or `model3d.py generate --prompt "..."` does both steps.

## Repairing or extending a large image

A wallpaper or a wide outpaint is too big to repaint in one pass. Work in windows with
`TOOLS/image_window.py` (Pillow only):

```powershell
python TOOLS/image_window.py crop --image full.png --box 1200,600,640,640 --out win1 --mask area.png
image-stack.ps1 generate -InitImage win1\init.png -Mask win1\mask.png -Width 640 -Height 640 -Count 3 `
  -Creativity 0.4 -NegativeAppend "people, figures, hands" -Prompt "..." -Out win1\takes -Json
python TOOLS/image_window.py sheet --window win1\window.json --takes win1\takes\*.png --out win1\sheet.png
python TOOLS/image_window.py paste --window win1\window.json --take win1\takes\<chosen>.png --out full-fixed.png
```

- `crop` feathers the mask (48 px by default) along the window edges that lie inside the
  image, and `paste` uses the same mask, so a take, and overlapping windows, blend
  without a visible cut. `paste` never overwrites a file, and a base image with
  transparency keeps it (save the result as `.png`; a `.jpg` target drops the alpha).
- Every image is read upright: an EXIF rotation (a phone photo) is applied before the box
  is measured, so `--box` is in the picture as you see it.
- One window per folder: `crop` refuses an `--out` that already holds `init.png`,
  `mask.png` or `window.json` (`--force` replaces that earlier window) and never writes
  over its own `--image` or `--mask`. `sheet --image` must be the size the window was
  cut from, as for `paste`. Files are written under a temporary name and renamed when
  complete. Images up to about one gigapixel open (16384 x 16384 is fine).
- `sheet --columns` and `--tile` take a whole number of 1 or more; anything else is a bad
  argument (exit 2).
- Judge takes on the `sheet`: each take is shown pasted into its surroundings with its
  file name under it. A take that looks fine on its own can be wrong in place. Pick by
  file name, not by position in a list.
- `-NegativeAppend` keeps the preset's quality negative; `-Negative` replaces it, and
  then it has to be pasted back by hand.

What worked on an anime model (woomixAnima, ER-SDE preset) for sand, water and props:

| Creativity | Result |
|---|---|
| 0.30-0.45 | keeps the guide's layout, fixes texture and edges; best for seams and shorelines |
| 0.45-0.55 | turns a crude colour guide into believable material |
| 0.65 and up, on an empty area | starts inventing figures and objects that were not asked for, negatives or not |

- **Guides beat prompts.** At low creativity the model keeps what is in the init, so draw
  the answer crudely first: flat material colour plus a little noise, a foam line where a
  shore must be, the unwanted object painted out.
- Paint out by copying material from elsewhere in the same image; a generic inpaint
  smears neighbouring colours in. Blur a repeating pattern in the guide, or it survives
  every take.
- **Keep masks narrow.** A wide mask over hand-drawn texture lets the model smear the line
  work and add things; mask only what must change, and keep line art out of the mask.
- Generated areas come back cleaner and brighter than the original, which shows more
  than any seam. Finish with a low-frequency colour blend across the old border, a pull
  of each material's colour toward the original, the original's grain restored, then one
  global finishing pass over the whole image.
- Measure the original's geometry (horizon, shoreline, light direction) before
  outpainting. Two sides outpainted separately can disagree, and fixing that afterwards
  costs more than everything else.

## Limits

- `-Tileable` is SwarmUI's seamless mode, which works with UNet models (SDXL, SD 1.5). With a transformer model (Anima, FLUX, Z-Image, Krea) the backend fails, so `generate` refuses before sending anything; make the texture tile in Asset Forge (`texture-tileable`) instead. Not rendered live: no SDXL model was installed on the reference machine.
- `-Upscale` runs SwarmUI's refiner stage with `PostApply` and a lanczos resize; it is a second sampling pass, so it takes about as long again as the first render.
- `-Transparent` uses SwarmUI's background removal, which downloads its model the first time it is used.
- Presets carry settings, not prompts (four pose and inpaint presets carry a prompt of their own, used when `-Prompt` is not given).
- Text in the prompt is sent as UTF-8; names and tags in any script arrive intact.
- Quality is not checked. Look at the image.
