# PLAN

Open and active rows only. A row leaves at the release that finishes it; `CHANGELOG.md`
and Git history are the archive (A01-A32 for 0.16.0, B01-B03 for 0.16.1, the 0.17.0
build pass). Public commands, flags, file formats, presets, prompts, settings and model
choices stay; a contract change is additive (Asset Forge reads the `image-stack.ps1`
parameter block as text, names only, and the closing JSON line of each tool).

Evidence format: `cmd:<command> @ <sha> exit=<n>`. A row is `complete` only with it.
Status: `pending` (ready to do), `active`, `owner` (needs the operator: a download, a
machine or a decision).

| ID | Task | Status | Depends on | Verify | Evidence |
|---|---|---|---|---|---|
| O01 | `install` on a clean Windows machine or VM (SwarmUI from zero, and a standalone ComfyUI) | owner | a clean machine | `cmd:comfy-forge install` then `comfy-forge doctor` | - |
| O02 | The five split ACE-Step 1.5 music variants and the `trellis2` 3D variant on real weights (opt-in music downloads of about 45 GB here, `Install-MusicModels.ps1 -Set all -WhatIf` lists them); `flash` and `aio` are verified | owner | operator go-ahead for the downloads | `cmd:python TOOLS/music.py check --variant all` ; `cmd:python TOOLS/model3d.py check --variant all` | - |
| O03 | Face video on a crowd or full-frame portrait and on the 1B Sapiens2 checkpoint | owner | the 1B download | `cmd:python TOOLS/facevideo.py pose --image <crowd.png> --out <dir>` | - |
| O04 | ComfyUI newer than 0.45 once SwarmUI bundles it: re-run the gate and the live layer, then update the lock | active | a SwarmUI update | `cmd:comfy-forge verify -Json` | - |
| O05 | Decide whether `Install-3DModels.ps1 -Set trellis2` should keep fetching the pixal3d multiview model (design question, not a defect) | owner | - | `cmd:TOOLS\Install-3DModels.ps1 -Set trellis2 -WhatIf` | - |
| O06 | v0.17.0 with a backend up (`comfy-forge start` first): the full gate with no UNVERIFIED row, `integration_live.py --checkpoint <installed Anima checkpoint>`, `test_mcp_handshake.py --workflow`, and one `generate` whose prompt puts `[ ]` in the returned name (the field case behind the 0.17.0 download fix). The release went out without these: no backend or model load was allowed in the release pass | active | operator go-ahead to start the backend | `cmd:comfy-forge verify -Json` | - |
| O07 | The documented `install` on the maintainer PC: its offline check lists the Anima 2.9B checkpoint and the Qwen image VAE as missing, so the real run is a multi-GB download (the release pass ran `Ensure-AnimaSwarmUI.ps1 -CheckOnly` and `-Offline` under 5.1, both exit 0) | active | operator go-ahead for the downloads | `cmd:comfy-forge install` then `comfy-forge doctor` | - |
| P01 | `model-install-lib.ps1` downloads with `Invoke-WebRequest -OutFile` into a staging path derived from the model folder: the same 5.1 wildcard trap as the 0.17.0 generate fix if that folder holds `[ ]`. Unreproduced (no model folder here has brackets); fix with the same literal-path download when it is touched next | active | - | `cmd:python TESTS/test_installers.py` with a `[x]` model root | - |

Not fixed, recorded: `--dtype fp16` overflow on large merge weights (no evidence such
weights exist).
