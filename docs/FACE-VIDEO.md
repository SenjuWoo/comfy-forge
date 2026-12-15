# Face video: portrait pose video and portrait-to-video

comfy-forge animates a portrait's face in two steps. First a Sapiens2 pose
checkpoint finds 308 landmarks on the face (274 of them facial), and the
SYSTMS-Pose nodes turn those dots into motion: a FaceFX template choreographs
brows, eyelids and lips, or expression references are retargeted onto the
portrait and interpolated. That pose video (dots, plus an overlay preview) can
stand alone, or feed Wan 2.2 VACE to render the portrait itself moving. It does
not train anything and does not upload anything.

## Rules for agents

1. `check --variant all` first. It finds the backend itself (ports 8188 and 7820-7832); exit 3 means no backend, 1 names the missing node, pack or file. Weights are opt-in downloads (`pose` 1.6 GB, `video` ~43 GB); never download without the operator's go-ahead.
2. Feed one frontal face: crop a full scene to the face before `pose`/`video`. Read the overlay MP4's first frame before rendering video - if the dots are off the irises/lids/lips, fix the input image, not the prompt.
3. `pose` prints the template's `prompt_hint`; pass it to `video --hint` (the dots carry geometry, the hint carries deformation cues). `morph` retargets `--expression` faces onto `--image` and interpolates; the shipped template takes exactly 3 expressions.
4. What ran on this machine, with sizes, times and VRAM, is in "Verified and not verified" below. Odd pixel dimensions are refused up front (libx264 cannot encode them). The 1B checkpoint, the LTX/MiniMax lanes and full-frame crowd inputs are **not** verified.
5. Call `TOOLS\facevideo.ps1` or `facevideo.py` directly, never through `image-stack.ps1`. It shares music's backend helpers (parallel port probe, orphan skip, headless start, `.part` downloads); a bad command line on `pose`/`morph`/`video` is exit 2 with the JSON line, checked before the backend starts.
6. The graphs come from the `presets/facevideo/` templates (upstream SYSTMS-Pose examples, checkpoint swapped to the pinned 0.4B; `NOTICE.md` beside them). `TESTS/test_facevideo.py` fails if the conversion drifts.

## Quick start

```powershell
# 1. node packs are pinned in the lock; the weights are opt-in downloads
powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 install
powershell -ExecutionPolicy Bypass -File TOOLS\Install-FaceVideoModels.ps1 -WhatIf
powershell -ExecutionPolicy Bypass -File TOOLS\Install-FaceVideoModels.ps1 -Set pose

# 2. ask whether the backend is ready (a generate command starts it headless too)
powershell -ExecutionPolicy Bypass -File TOOLS\facevideo.ps1 check --variant all

# 3. pose video from a portrait: dots and an overlay preview, with its prompt_hint
powershell -ExecutionPolicy Bypass -File TOOLS\facevideo.ps1 pose --image portrait.png `
  --template eyebrow_wave_wink --out out\facevideo

# 4. the rendered video: same portrait, the template's motion, the hint appended
powershell -ExecutionPolicy Bypass -File TOOLS\facevideo.ps1 video --image portrait.png `
  --hint "playful rhythmic eyebrow wave rippling from side to side across the forehead, with each eye winking smoothly shut in sync as the eyebrow above it dips to its lowest point" `
  --out out\facevideo
```

The backend is found on its own: `--url` if you pass it, else `COMFYUI_URL`, else the first of
port 8188 (standalone ComfyUI) and 7820-7832 (SwarmUI's ComfyUI backend) that answers. All
ports are asked at once (about 2 s with nothing running), and a ComfyUI that outlived the SwarmUI
that started it is skipped with a warning: it answers but cannot sample.
When none answers and you gave no address, a generate command starts the backend headless
(`image-stack.ps1 start`) and leaves it running; `--no-start` refuses instead, and an
explicit `--url` or `COMFYUI_URL` is never swapped for another server.
`check --variant all` lists which variants are installed. `image-stack.ps1 status` ends with a
`facevideo` line that lists the variants whose files are on disk.

Files land in `out\facevideo\` under the folder you run from (`--out` changes it). An existing file is
never overwritten; a clash gets a `-1` suffix, and a download is written under a `.part` name
and renamed when complete. Every run ends with one JSON line and writes a `<name>.json` sidecar
beside its files. Progress lines go to stdout ahead of that line, so stderr is empty on success.
A bad command line (a missing picture, an unknown flag) is exit 2 with the JSON line as well, and
every input is checked before the backend is started.

Use `TOOLS\facevideo.ps1` (or `python TOOLS/facevideo.py`) rather than `image-stack.ps1`: PowerShell
would bind `--out`, `--name` and `--seed` to that script's own parameters.

The weights come from Hugging Face (`facebook/sapiens2-pose-0.4b`,
`Comfy-Org/Wan_2.2_ComfyUI_Repackaged`, `Comfy-Org/Wan_2.1_ComfyUI_repackaged`), each pinned to
one commit. Every file carries the byte count and SHA-256 Hugging Face publishes for it: a download is
staged, checked against both, and only then moved into place, so a short or altered
file is never published. An interrupted download resumes on the next run; a partial
the server cannot resume is dropped once and fetched from zero. A file already
present at the published size is kept without re-hashing; `-Force` hashes it and
replaces it only when it differs (the old file is kept as `.replaced-*`).
`-BaseUrl` points at a mirror with the same layout.

Licences differ per file: the Sapiens2 checkpoint is under upstream's Sapiens2 License, the Wan 2.2
weights are Apache-2.0, and the SYSTMS-Pose pack is MIT. The installer header lists them; read the
upstream licences before redistributing weights.

## Commands

| command | what it makes |
|---|---|
| `pose --image P [--template T] [--frames N]` | pose video from a FaceFX template: a dots-only MP4 and an overlay MP4 over the portrait, plus the template's `prompt_hint` in the closing JSON and sidecar |
| `morph --image P --expression E [--expression E...] [--frames N]` | pose video interpolated between expressions retargeted onto the portrait (the shipped template takes 3 expression images) |
| `video --image P [--template T] [--prompt S] [--hint S] [--width W --height H --seed N]` | the portrait rendered moving by Wan 2.2 VACE FP8, driven by the same pose dots |

`python TOOLS/facevideo.py build --mode pose --image P --out graph.json` writes the ComfyUI API graph
without contacting anything, for an agent or script that submits it itself. The graph references the
uploaded image names the backend would use.

The 12 FaceFX templates are `eyebrow_wave_wink`, `mouth_wave`, `rodent_chew_circle`, `strong_wink`,
`soundwave_ripple`, `bass_shockwave`, `audio_eq_face`, `vocal_vibrato_trill`, `crossed_eyes_goofy`,
`wall_eyed_derp`, `rubber_vortex` and `inhale_squash_pop`.

## Variants

| `--variant` | files | notes |
|---|---|---|
| `pose` (default) | `sapiens2_0.4b_pose.safetensors`, 1.59 GiB | pose video only; no video model, runs in seconds |
| `video` | pose files + Wan 2.2 VACE high/low FP8 (16.15 GiB each), umt5 FP8 (6.27 GiB), LightX2V LoRAs (1.14 GiB each), `wan_2.1_vae` (0.24 GiB); 42.7 GiB with pose | portrait-to-video at 512x704, 81 frames |

Sizes are the byte counts published on the Hugging Face repos, in GiB. `python TOOLS/facevideo.py variants`
prints the exact file names. The pose checkpoint is shared, never downloaded twice.

The 1B pose checkpoint (5.66 GiB) is deliberately not offered: the 0.4B checkpoint passed the tracking
check below on the test portrait, so the larger file would be a download without evidence it is needed.
If a portrait tracks badly at 0.4B, that is the first thing to re-test.

## Writing a run

* **Feed it one frontal face.** Crop to the face first when the portrait is a full scene: the pose
  checkpoint is a top-down person model, and a crowd or a small tilted head is not what it is asked
  to find. The shipped template's `auto_pad_tight` crop mode helps on tight close-ups. Both eyes,
  nose and mouth should be in frame and unobstructed.
* **Even pixel dimensions only.** The video encoder (libx264/yuv420p) refuses odd widths or heights,
  and used to fail only at the save step, after the whole graph had run. The tool now refuses odd
  sizes up front and names the fix; resize the portrait to even dimensions first.
* **Read the overlay before rendering.** `pose` writes an overlay MP4 with the dots on the portrait;
  frame 0 should show dot rings on the irises and dots along the lids, brows, nose and lips. If the
  dots are off the features, fix the input image, not the video prompt: the video model follows the
  dots' geometry.
* **Carry the `prompt_hint` into `video`.** The dots drive positions, but skin deformation cues
  (a bunched cheek on a strong wink, a tongue) are not landmark positions. `pose` prints the
  template's hint; pass it as `--hint` so it is appended to the video prompt, as upstream recommends.
* **Anime and photoreal faces both work.** The 0.4B checkpoint tracked an Anima portrait (star-highlight eyes, small
  nose, wide grin) cleanly in the check below, including with the head tilted about 15 degrees.
  Three photoreal portraits (frontal, ~25 degree tilt, squinting smile) tracked the same way on
  2026-12-08, and the frontal one's Wan render held identity with the wink landing mid-cycle.
  Expect some skin smoothing on photoreal renders (a beauty-filter drift) and the winking side's
  brow can fade at the bottom of the wink; ear dots also sit loosely when hair hides the ears.

## What it does not do

* **General text-to-video.** There is no text-to-video command; every run starts from a portrait.
* **The LTX 2.5 and MiniMax H3 lanes.** Upstream ships example workflows for them (05 and 06); their
  weights are not installed or pinned here, and those templates are not shipped. Only the Wan 2.2
  VACE lane (04) is productized, because it is the one that was run.
* **Audio-driven motion.** The Music Band Drivers and head-motion nodes register with the pack but
  are not wired into the shipped templates or this tool; the interpolation between expressions
  (`morph`) and the FaceFX templates are the motion sources offered.
* **The 1B pose checkpoint** (see Variants).

## Verified and not verified

Checked on 2026-12-07 (Anima) and 2026-12-08 (photoreal) on an RTX 4080 SUPER (16 GB), ComfyUI 0.45.0 through SwarmUI's backend.

| claim | how it was checked |
|---|---|
| both packs register, all 9 SYSTMS-Pose nodes and `Sapiens2Loader` | cloned at the lock pins (`ComfyUI-Sapiens2` @ `50900030`, `ComfyUI-SYSTMS-Pose` @ `ccf6f4b`); `/object_info` lists every lock `provides` name; upstream engine tests 18/18 under the stack's Python |
| the 0.4B dots track an anime face | upstream workflow 03 (FaceFX) and 01 (keypose morph) run on a face crop of a real Anima portrait (woomixAnima_v180): overlay frames show iris rings, lid, brow, nose, lip and ear dots on the features at frame 0, at retargeted morph segments and mid-template. FaceBank reported mean confidence 0.891 on the portrait. This was the kill criterion for the lane, and it passed, so no 1B checkpoint was downloaded |
| a static morph means the expressions never arrived | reproduced live: with the autogrow images sent as a nested dict the backend dropped them and the bank returned `poses=0` (a frozen video). Flat dotted API keys (`expression_images.image_0`) are the format ComfyUI 0.45 expects; `TESTS/test_facevideo.py` pins it |
| Wan 2.2 VACE FP8 renders the portrait moving | upstream workflow 04 through `facevideo.py video`: 512x704, 81 frames at 16 fps, 95 s of render after model load (106 s wall including loads on the first run), 13,880 MiB peak VRAM sampled every 5 s. Identity holds (same character, hair and composition); the template's wink is visible asymmetrically mid-cycle. Style drifts: skin gains painterly grain and freckling and the lips go glossier than the source portrait |
| the template conversion, installer rows, lock pins and tool agree | `TESTS/test_facevideo.py` (graph shapes, flat autogrow keys, loader names against installer rows, lock SHAs) and `TESTS/test_nodepack_compat.py` (no removed-API calls in either pack) |
| download integrity | each file is checked against the byte count and SHA-256 Hugging Face publishes (pinned commit) before it is moved into place |
| the 1B pose checkpoint tracks better | **not run**: not downloaded; the 0.4B passed the tracking check |
| photoreal portraits track and render | pose runs on face crops of three photographs (frontal relaxed eyes, ~25 degree head tilt, squinting closed-eye smile): overlay frames show iris clusters, lid/brow/nose/lip dots on the features in all three (ear dots sit loosely where hair hides the ears). Video on the frontal portrait: identity held, the template's wink lands asymmetrically mid-cycle with forehead lines; skin is smoothed vs the source and the winking side's brow fades near the bottom of the wink. Render 138.6 s |
| odd pixel dimensions | refused up front (launch repro): 1347x1500 and 2419x3225 crops ran the pose graph, then failed inside SaveVideo (`avcodec_open2 libx264`). `facevideo.py` now refuses odd sizes in `check_image` with the resize fix (exit 2), pinned in `TESTS/test_facevideo.py` |
| crowd shots and strongly tilted full-frame portraits | **not run**: tests used face crops, Anima and photoreal; a tilted photoreal face crop (~25 degrees) tracked cleanly at pose level |
| LTX 2.5 / MiniMax H3 video lanes, music-band drivers, head motion | **not run**: weights not installed, templates not shipped |
