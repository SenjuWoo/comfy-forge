# Which tool for which job: AssetForge vs comfy-forge

Two separate tools, two separate approaches to "game assets". Both are installed for a
reason; using the wrong one for a job means fighting the workflow. This is the decision.

| | **AssetForge** | **comfy-forge** (this repo) |
|---|---|---|
| approach | deterministic pipelines: explicit parameters, presets, QA gates | generative AI: Anima/Flux renders, diffusion 3D, vision tagging |
| inputs | `.blend`, `.glb`, images, specs | images, tags, LoRA sources |
| outputs | game-ready files with QA evidence (reports, review sheets) | images, captions, datasets, raw `.glb`/`.spz` |
| failure mode | a job fails loudly with exit code 5, never silently ships | model output quality varies per prompt/seed; review is on you |
| best for | repetition, consistency, budgets, exports | novelty, speed, concept → first draft |
| audio | voice lines and sound effects (`audio-voice`, `audio-sfx`), finishing and engine export (`audio-process`, `export --target minecraft`) | music: songs and instrumentals (`TOOLS\music.ps1`, ACE-Step 1.5) |

AssetForge deliberately does **not** call image or 3D generative models except through comfy-forge
(`comfy-generate`, `comfy-import`); its own generative step is audio (voice lines and sound effects). It evaluates every result it produces: `blender-asset-qa`
fails a job on any error (warnings must be justified in writing), the Khronos glTF
Validator result is recorded in provenance, and QA review sheets are written even on
failure. That is the "more finetuned, less AI sloppy" path — for assets you ship
hundreds of times.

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
which **fails** the game-ready gate on its own, then calls Asset Forge `mesh-gameready`, which
ships 20,000 triangles or fewer. See [GAME-READY.md](GAME-READY.md).

**No concept image yet, only a description** → the same command with `--prompt "..."` instead
of `--image`: comfy-forge renders the picture first.

**Character with a turnaround sheet** → **comfy-forge**
(`model3d.py generate --variant pixal3d-multi --image sheet.png`, or `--views` with separate
pictures) then the same game-ready step. That cap is for one prop mesh. A full character is a different
budget, and this command does not guess one. The route is still the one in either tool
for a consistent character mesh.

**Sprites / icon atlases / UI textures for a 2D game** → **AssetForge**
(`sprite-atlas`, `image-prep`) — deterministic, hashed, capped, no AI at all.

**Exploring looks fast (concept art, moodboards, Anima renders, LoRA-ready captions)**
→ **comfy-forge**. Not AssetForge's job; nothing deterministic about art direction.

**A song or an instrumental from a text prompt** -> **comfy-forge** (`TOOLS\music.ps1`, ACE Music V1 Flash by default, ACE-Step 1.5 by --variant --
see [MUSIC.md](MUSIC.md)). Generative, so takes vary per seed; keep the seed. Sound effects, trimming,
loudness and packaging for a game are AssetForge's audio recipes, not this.

**Maximum-batch, repetitive export flows** (e.g. 40 prop variants off one preset)
→ **AssetForge**. A deterministic pipeline is the only sane way to batch; generative
pipelines drift per seed.

**QA'd deliverables with an audit trail** → **AssetForge**. It records budgets, QA
numbers, provenance and (optionally) `GLB-014` validation alongside the asset.

## The recommended pattern

```
Need an asset?
  ├── can a preset produce it?          → ASSETFORGE (blender-pipeline)
  ├── is it a texture/material look?     → comfy-forge generate → ASSETFORGE texture-pack → comfy-forge/AssetForge export
  ├── is it a mesh from a concept image? → comfy-forge model3d.py generate --game-ready (Pixal3D → Asset Forge mesh-gameready, 20000 triangles) → export
  ├── is it a mesh from a description?   → comfy-forge model3d.py generate --prompt "..." --game-ready → export
  └── is it sprites/UI/2D?               → ASSETFORGE sprite-atlas / image-prep
```

Neither tool replaces the other. AssetForge is the **production and QA lane**; comfy-forge
is the **generative AI lane**. In the asset's lifecycle, AssetForge is usually the last
word before the engine; comfy-forge is the first word after "I want".

## See also

- [ASSETFORGE.md](ASSETFORGE.md) — setting AssetForge up next to this repo
- [MUSIC.md](MUSIC.md) -- ACE-Step 1.5 text-to-music, variants, prompts and limits
- [3D-MODELS.md](3D-MODELS.md) — Idol / Pixal3D / single vs multi-view, verified on this machine
- AssetForge docs: `docs/RECIPES.md`, `docs/PROVIDERS.md`, `docs/UABS-INTEGRATION.md`
  (read in the AssetForge folder, or on its public repo)
