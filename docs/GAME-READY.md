# Game-ready meshes

The 3D templates write a sculpt of about 700,000 triangles. `--game-ready` hands it to
Asset Forge, which collapses it in Blender to a triangle budget, fits the textures,
validates the glTF and keeps the sculpt untouched beside the result. This repo ships no
optimizer of its own.

```powershell
# from a picture or a prompt, in one step
python TOOLS/model3d.py generate --image sword.png --name sword --game-ready
python TOOLS/model3d.py generate --image knight.png --name knight --game-ready --budget character

# your own numbers instead of a budget's, or everything kept
python TOOLS/model3d.py generate --image statue.png --name statue --game-ready --tris 250000 --texture 4096
python TOOLS/model3d.py generate --image statue.png --name statue --game-ready --budget full

# a .glb you already have (writes model-gameready.glb beside it)
powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Input model.glb -Budget hero

# which budgets does the installed Asset Forge have, and is this one usable? no model needed
powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Check -Budget character -Tris 60000
```

## Pick the budget for the target

The budgets are Asset Forge's table, read from the installed copy at run time. These are the
budgets and rules of Asset Forge 0.30.0; `-Check` prints what yours does:

| Budget | Triangles | Texture | Where the number comes from |
| --- | ---: | ---: | --- |
| `game` (default) | 20,000 | 2048 | Roblox's hard limit for one mesh. The safe default when the engine is unknown |
| `hero` | 30,000 | 2048 | a close-up prop in Unity, Godot or Unreal. Over Roblox's mesh limit |
| `accessory` | 4,000 | 1024 | Roblox's hard limit for a worn accessory |
| `character` | 100,000 | 4096 | a full character in Unity, Godot or Unreal. Asset Forge's number, not an engine limit |
| `full` | all | all | nothing is collapsed or resized: Nanite, offline rendering, or a mesh that is already right |

Only the Roblox numbers are engine limits. Unity, Godot and Unreal publish no triangle
limit for a prop, so for those choose by how large the asset gets on screen and pass that
number as `--tris`. For baking, leave `--game-ready` out and use the sculpt.

- `--tris N` / `-Tris N` (50 or more) is your own count and is used as given. `0`, the
  default, asks for 85% of the budget, so a small overshoot still fits.
- A count over the budget replaces it: there is no cap left to fail, and textures keep their
  size unless you pass `--texture` too. For Roblox stay at 20,000 or under per mesh.
- `--texture N` / `-Texture N` (64 to 16384) is your own longest side, over the budget's too.
  Smaller textures are never enlarged.
- With a budget in force the written file is what is checked: over the cap fails, equal to
  it passes.
- Asset Forge 0.29.1 and older has no `full`, refuses a count over the budget (exit 2) and
  cuts a larger texture down to the budget's size, which the run reports in `warnings`.
- The numbers are checked before anything is rendered: an unknown budget, a count under 50 or
  a texture size out of range is exit 2. Without
  Asset Forge the model is still made and kept, `game_ready_error` says why the last step
  did not run, and the exit code is 1.
- A `.spz` is a splat preview, not a mesh. Pass the `.glb`.
- The checks measure the file, not its looks. Both commands end with how to see every side, and with
  the `assetforge review` command for the verdict when Asset Forge left that check open: [3D-MODELS.md](3D-MODELS.md).

The budget is the better way to a smaller file than the generator's 700,000-triangle decimate value:
the 4096 textures are baked from that sculpt.

## Sources

Checked 2026-12-22: Roblox [general mesh specifications](https://create.roblox.com/docs/art/modeling/specifications)
(20,000 triangles per mesh), [rigid accessory specifications](https://create.roblox.com/docs/avatar/rigid-accessories/specifications)
(4,000 triangles, Marketplace textures up to 2048) and [texture specifications](https://create.roblox.com/docs/art/modeling/texture-specifications)
(textures up to 4096). Checked 2026-11-12: Unity's modeling and mesh-LOD pages, Godot's 3D
performance pages and Unreal's LOD pages give no per-prop triangle number.
