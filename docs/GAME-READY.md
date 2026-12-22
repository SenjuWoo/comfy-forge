# Game-ready meshes

The 3D templates write a sculpt of about 700,000 triangles. `--game-ready` hands it to
Asset Forge, which collapses it in Blender under a triangle cap, resizes the textures,
validates the glTF and keeps the sculpt untouched beside the result. This repo ships no
optimizer of its own.

```powershell
# from a picture or a prompt, in one step
python TOOLS/model3d.py generate --image sword.png --name sword --game-ready
python TOOLS/model3d.py generate --image knight.png --name knight --game-ready --budget character --tris 60000

# a .glb you already have (writes model-gameready.glb beside it)
powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Input model.glb -Budget hero

# which budgets does the installed Asset Forge have, and is this one usable? no model needed
powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Check -Budget character -Tris 60000
```

## Pick the budget for the target

The budgets are Asset Forge's table, read from the installed copy at run time; a newer
Asset Forge may have more than these (seen in 0.29.1):

| Budget | Triangle cap | Texture cap | Where the number comes from |
| --- | ---: | ---: | --- |
| `game` (default) | 20,000 | 1024 | Roblox's hard limit for one mesh. The safe default when the engine is unknown |
| `hero` | 30,000 | 2048 | a close-up prop in Unity, Godot or Unreal. Over Roblox's mesh limit |
| `accessory` | 4,000 | 1024 | Roblox's hard limit for a worn accessory |
| `character` | 100,000 | 2048 | a full character in Unity, Godot or Unreal. Asset Forge's ceiling, not an engine limit |

Only the Roblox numbers are engine limits. Unity, Godot and Unreal publish no triangle
limit for a prop, so for those choose by how large the asset gets on screen: `--budget
character` with `--tris` gives any count up to 100,000 to a prop as well. For Nanite,
baking or offline rendering, leave `--game-ready` out and use the sculpt.

- `--tris N` / `-Tris N` asks for N triangles inside the budget; `0` asks for 85% of the
  cap, so a small overshoot still fits. A count over the cap is refused.
- `--texture N` / `-Texture N` sets the longest side inside the budget. Asset Forge cuts a
  larger request down to the budget's size, and the run says so in `warnings`.
- The written file is what is checked: over the cap fails, equal to it passes.
- The budget is checked before anything is rendered: a refused one is exit 2. Without
  Asset Forge the model is still made and kept, `game_ready_error` says why the last step
  did not run, and the exit code is 1.
- A `.spz` is a splat preview, not a mesh. Pass the `.glb`.

Do not shrink the generator's 700,000-triangle decimate widget instead: the 4096 textures
are baked from that sculpt, and `presets/3d/generation.json` locks it for that reason.

## Sources

Checked 2026-11-12: Roblox [general mesh specifications](https://create.roblox.com/docs/art/modeling/specifications)
(20,000 triangles per mesh) and [rigid accessory specifications](https://create.roblox.com/docs/art/accessories/specifications)
(4,000 triangles, textures up to 2048). Unity's modeling and mesh-LOD pages, Godot's 3D
performance pages and Unreal's LOD pages give no per-prop triangle number.
