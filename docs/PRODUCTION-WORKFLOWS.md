# Which tool for which job: AssetForge vs comfy-forge

Two separate tools, two separate approaches to "game assets". Both are installed for a
reason; using the wrong one for a job means fighting the workflow. This is the decision.

| | **AssetForge** | **comfy-forge** (this repo) |
|---|---|---|
| approach | deterministic pipelines: explicit parameters, presets, QA gates | generative AI: any image, video, audio or 3D model the local ComfyUI runs |
| inputs | `.blend`, `.glb`, images, specs | images, tags, LoRA sources |
| outputs | game-ready files with QA evidence (reports, review sheets) | images, captions, datasets, raw `.glb`/`.spz` |
| failure mode | a job fails loudly with exit code 5, never silently ships | model output quality varies per prompt/seed; review is on you |
| best for | repetition, consistency, budgets, exports | novelty, speed, concept → first draft |
| audio | voice lines and sound effects (`audio-voice`, `audio-sfx`), finishing and engine export (`audio-process`, `export --target minecraft`) | music: songs and instrumentals (`comfy-forge music`) |

AssetForge deliberately does **not** call image or 3D generative models except through comfy-forge
(`comfy-generate`, `comfy-import`); its own generative step is audio (voice lines and sound effects). It evaluates every result it produces: `blender-asset-qa`
fails a job on any error (warnings must be justified in writing), the Khronos glTF
Validator result is recorded in provenance, and QA review sheets are written even on
failure.

## Recommended by workflow

**Roblox / low-poly props (crates, barrels, fences, emblems, kit pieces)** → **AssetForge**
(`blender-pipeline`, `blender-optimize --set budget=roblox`, `blender-retopo-uv`).
Parametric, consistent silhouettes, deterministic, LODs built by the pipeline.
*Use comfy-forge only for the texture sources it cannot invent (see below).*

**Stylized/painterly textures and material maps (albedo, ORM)** → **comfy-forge**
(`image-stack.ps1 generate`, Anima presets) to produce the renders, then **AssetForge**
(`texture-pack` for ORM, `image-prep` for sizing/webp, `glb-optimize` to pack it into the
asset). comfy-forge owns generation; AssetForge packages and validates it.

**One concept image → a game asset (hero rock, statue, sword, axe)** → **comfy-forge**, one command:
`python TOOLS/model3d.py generate --image concept.png --name sword --game-ready`
(Pixal3D — see [3D-MODELS.md](3D-MODELS.md)). It makes the raw mesh, about 700,000 triangles,
then calls Asset Forge `mesh-gameready`, which brings it under the budget you pick (default:
Roblox's 20,000 triangles). See [GAME-READY.md](GAME-READY.md).

**No concept image yet, only a description** → the same command with `--prompt "..."` instead
of `--image`: comfy-forge renders the picture first.

**Character with a turnaround sheet** → **comfy-forge**
(`model3d.py generate --variant pixal3d-multi --image sheet.png`, or `--views` with separate
pictures) with `--game-ready --budget character` (100,000 triangles; `--tris` for any other count).
It is the route in either tool for a consistent character mesh.

**Sprites / icon atlases / UI textures for a 2D game** → **AssetForge**
(`sprite-atlas`, `image-prep`) — deterministic, hashed, capped, no AI at all.

**Exploring looks fast (concept art, moodboards, Anima renders, LoRA-ready captions)**
→ **comfy-forge**. Not AssetForge's job; nothing deterministic about art direction.

**A song or an instrumental from a text prompt** → **comfy-forge** (`comfy-forge music`, see
[MUSIC.md](MUSIC.md)). Takes vary per seed; keep the seed. Trimming, loudness and packaging for a game are
AssetForge's audio recipes.

**Video, or anything else a ComfyUI workflow makes** → **comfy-forge** (`comfy-forge workflow`, see
[WORKFLOWS.md](WORKFLOWS.md)).

**Maximum-batch, repetitive export flows** (e.g. 40 prop variants off one preset)
→ **AssetForge**. A deterministic pipeline gives the same result every time; generative
pipelines vary per seed.

**QA'd deliverables with an audit trail** → **AssetForge**. It records budgets, QA
numbers, provenance and (optionally) `GLB-014` validation alongside the asset.

## The recommended pattern

```
Need an asset?
  ├── can a preset produce it?          → ASSETFORGE (blender-pipeline)
  ├── is it a texture/material look?     → comfy-forge generate → ASSETFORGE texture-pack → comfy-forge/AssetForge export
  ├── is it a mesh from a concept image? → comfy-forge model3d.py generate --game-ready (Pixal3D → Asset Forge mesh-gameready) → export
  ├── is it a mesh from a description?   → comfy-forge model3d.py generate --prompt "..." --game-ready → export
  └── is it sprites/UI/2D?               → ASSETFORGE sprite-atlas / image-prep
```

Neither tool replaces the other. AssetForge is the **production and QA lane**; comfy-forge
is the **generative AI lane**. In the asset's lifecycle, AssetForge is usually the last
word before the engine; comfy-forge is the first word after "I want".

## See also

- [ASSETFORGE.md](ASSETFORGE.md) — setting AssetForge up next to this repo
- [WORKFLOWS.md](WORKFLOWS.md) — any ComfyUI workflow
- [MUSIC.md](MUSIC.md) — text to music, variants, prompts and limits
- [3D-MODELS.md](3D-MODELS.md) — picture or text to a mesh
- AssetForge docs: `docs/RECIPES.md`, `docs/PROVIDERS.md`, `docs/UABS-INTEGRATION.md`
  (read in the AssetForge folder, or on its public repo)
