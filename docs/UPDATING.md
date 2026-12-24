# Updating and uninstalling comfy-forge

## Updating comfy-forge itself

comfy-forge runs from its checkout; nothing is copied elsewhere. To update:

```powershell
git -C "<comfy-forge>" pull
powershell -NoProfile -ExecutionPolicy Bypass -File "<comfy-forge>\TOOLS\image-stack.ps1" install
powershell -NoProfile -ExecutionPolicy Bypass -File "<comfy-forge>\TOOLS\image-stack.ps1" doctor
```

`install` is safe to repeat: files already present with the right SHA-256 are not
downloaded again, a missing node pack is cloned, and a clean older checkout moves forward to the pinned commit. `doctor`
prints one JSON object of every lane and always exits 0. To go back, check out the
previous tag (`git checkout v<version>`) and run `install` again.

## Uninstalling

comfy-forge never removes a model, a node pack or a config entry on its own, so
uninstalling is by hand. What it can have put on a machine, and where:

| What | Where | Put there by |
|---|---|---|
| State: install record, backend record, logs, tagger weights (~1.8 GB) | `%LOCALAPPDATA%\comfy-kit\` (or `COMFY_FORGE_STATE_DIR`); `%USERPROFILE%\.comfy-kit\` when comfy-forge ran from a packaged (MSIX) app with no `%LOCALAPPDATA%\comfy-kit` yet, because such an app's new `%LOCALAPPDATA%` folders are redirected into its package; older installs also `%LOCALAPPDATA%\Ultimate-AI-Starter-Bundle\anima-swarmui.json` | every verb, `install`, `Install-Tagger.ps1` |
| Anima model files and presets | `<SwarmUI>\Models\...` and `<SwarmUI>\dlbackend\comfy\ComfyUI\models\...` (names in `presets/anima-manifest.json`) | `install` |
| A replaced checkpoint kept as backup | next to the model, `*.replaced-<date>-<id>` | `install` |
| Node packs `hades-anima-suite`, `RES4LYF` | `<ComfyUI>\custom_nodes\` | `install` |
| Node pack `comfyui-agent-panel` | `<ComfyUI>\custom_nodes\` | not comfy-forge: the ComfyUI MCP server installs it by itself when it starts, unless its `env` has `COMFYUI_MCP_PANEL_AUTOINSTALL=0`. The entry comfy-forge writes has that since 0.21.1; run `comfy-forge mcp -Write -Agent <config>` again to renew an older one. The setting also stops updates of a panel that is already there; remove the line to have the panel |
| Python modules for the merge and the node packs | the frontend's own python (`image-stack.ps1 python`) | `install` |
| 3D and music weights | `<ComfyUI>\models\...` (lists: `Install-3DModels.ps1 -WhatIf`, `Install-MusicModels.ps1 -WhatIf`); an interrupted download as `<file>.stage-<id>\` beside it | the weight installers with `-Set` |
| Merged checkpoints | `<SwarmUI>\Models\Stable-Diffusion\Anima\Anima-4way-*.safetensors`, linked or copied into ComfyUI's `checkpoints` or `diffusion_models` | `merge` |
| A `comfyui` MCP entry, plus a backup of the file | the agent config named with `mcp -Write -Agent` | `mcp -Write` |
| Renders | `<comfy-forge>\out\` and any `-Out` / `--out` folder | `generate`, `model3d.py`, `music.py` |

Stop a backend comfy-forge started first (`image-stack.ps1 stop`), then delete what
you no longer want from that table and finally the checkout. Restart SwarmUI after
removing node packs so its sampler list is read again.

# Updating comfy-forge's external dependencies

Every external node pack is pinned by commit in `config/dependencies.lock.json`.
That commit is what a fresh `install` gets. A pack that is newer, edited, or cloned from a fork is
left as it is and counts as ready as long as it has its nodes; `status` names the difference. The pin
is what was tested, not a ceiling.

## Check what is pinned vs installed

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 status
```

`packs hades-anima-suite locked` means the checkout matches the lock.
`drift` means it is on another commit: `install` moves a clean, older one forward and leaves the rest alone.

## Review an upstream change before pinning it

```powershell
cd "<SwarmUI>\dlbackend\comfy\ComfyUI\custom_nodes\hades-anima-suite"
git fetch --all
git log --oneline HEAD..origin/main
git diff HEAD origin/main -- pyproject.toml
```

Read the diff. Check for new Python requirements and renamed node classes.

## Try it out

```powershell
git checkout <candidate-sha>
```

Restart the backend, then confirm the nodes still register and that a real render
still works:

```powershell
& "<SwarmUI>\dlbackend\comfy\python_embeded\python.exe" TESTS\integration_live.py --url http://127.0.0.1:7822
```

## Pin it only after that passes

1. Put the new SHA in `config/dependencies.lock.json`, with the version, the node
   classes it provides and a note about what was verified.
2. Update `CHANGELOG.md` and `VERSION`.
3. Run the fast layer from `docs/TESTING.md`, then `python TOOLS\validate-lock.py`
   to prove every pin still resolves in its own repository.
4. Land it through a pull request; `main` does not accept direct pushes.

## Rolling back

```powershell
git -C "<custom_nodes>\<pack>" checkout <previous-sha>
```

and restore the previous lock entry. Models are not affected: their SHA-256
contract lives in `presets/anima-manifest.json` and is checked on every install.

## When ComfyUI removes an API a pack calls

Symptom: every generation fails at the sampler with
`AttributeError: module 'comfy.model_management' has no attribute '<name>'`, and the
error names a sampler node (SwarmKSampler), not the pack that raised it.

Real case (2026-11-14): ComfyUI 0.45 removed the DirectML helpers, and RES4LYF 1.2.1
called `comfy.model_management.is_directml_enabled` on every sample. Fixed in RES4LYF
1.2.2, which is what the lock pins now.

Check an install without rendering anything:

```powershell
python TESTS/test_nodepack_compat.py
```

It scans installed packs for calls to APIs ComfyUI no longer has. It fails loudly on
the offending file and line, and passes on a clean tree.

To fix: update the pack to a release that dropped the call, then re-pin:

```powershell
git -C "<custom_nodes>\<pack>" fetch --all
git -C "<custom_nodes>\<pack>" checkout <new-sha>
python TESTS/test_nodepack_compat.py
powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 status
```

Then restart SwarmUI (or just its ComfyUI backend) so the pack is re-imported, and
rerun the live test.

## ComfyUI's own upgrade

Upgrading ComfyUI can change the node API. After an upgrade, rerun the fast layer
and the live test. `.github/workflows/ci.yml` cannot cover this: it has no GPU and
no models, so those checks report UNVERIFIED there by design.

## Updating SwarmUI and its bundled ComfyUI

comfy-forge drives SwarmUI's own ComfyUI (`<SwarmUI>\dlbackend\comfy`); no separate
ComfyUI or Comfy Desktop install is used. With the backend stopped
(`image-stack.ps1 stop`), note the current commits for a rollback, then:

```powershell
git -C "<SwarmUI>" rev-parse HEAD
git -C "<SwarmUI>\dlbackend\comfy\ComfyUI" rev-parse HEAD
git -C "<SwarmUI>" pull --ff-only                       # launch-windows.bat rebuilds on the next start
cd "<SwarmUI>\dlbackend\comfy\update"
..\python_embeded\python.exe .\update.py ..\ComfyUI\ --stable   # latest stable tag + its requirements
python TESTS/test_nodepack_compat.py                     # removed-API calls in the node packs
```

Then `image-stack.ps1 start`, the full gate with the backend up
(`image-stack.ps1 verify -Json`), `integration_live.py`, `integration_music.py`, and pin
what passed in `config/dependencies.lock.json`. To roll back, check the noted commits out
again (`update.py` also leaves a `backup_branch_<date>` in the ComfyUI checkout).
