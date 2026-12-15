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
| R01 | Release v0.17.0: full gate with a backend up (`image-stack.ps1 start` first) plus `integration_live.py` and `test_mcp_handshake.py --workflow`; PR to `main`, `test` and CodeQL green on the head, squash merge, tag the merge commit, release-verify publishes; local `build_release.py v0.17.0` hash = published SHA256SUMS, `gh attestation verify`, alerts 0; checkout on the tag, `comfy-forge doctor` health.ok | pending | - | `cmd:gh release verify v0.17.0` | - |
| O01 | `install` on a clean Windows machine or VM (SwarmUI from zero, and a standalone ComfyUI) | owner | a clean machine | `cmd:comfy-forge install` then `comfy-forge doctor` | - |
| O02 | Music variants other than `aio`, and the `trellis2` 3D variant, on real weights (opt-in downloads up to ~28 GB) | owner | operator go-ahead for the downloads | `cmd:python TOOLS/music.py check --variant all` ; `cmd:python TOOLS/model3d.py check --variant all` | - |
| O03 | Face video on a crowd or full-frame portrait and on the 1B Sapiens2 checkpoint | owner | the 1B download | `cmd:python TOOLS/facevideo.py pose --image <crowd.png> --out <dir>` | - |
| O04 | ComfyUI newer than 0.45 once SwarmUI bundles it: re-run the gate and the live layer, then update the lock | owner | a SwarmUI update | `cmd:comfy-forge verify -Json` | - |
| O05 | Decide whether `Install-3DModels.ps1 -Set trellis2` should keep fetching the pixal3d multiview model (design question, not a defect) | owner | - | `cmd:TOOLS\Install-3DModels.ps1 -Set trellis2 -WhatIf` | - |
| P01 | `model-install-lib.ps1` downloads with `Invoke-WebRequest -OutFile` into a staging path derived from the model folder: the same 5.1 wildcard trap as the 0.17.0 generate fix if that folder holds `[ ]`. Unreproduced (no model folder here has brackets); fix with the same literal-path download when it is touched next | pending | - | `cmd:python TESTS/test_installers.py` with a `[x]` model root | - |

Not fixed, recorded: `--dtype fp16` overflow on large merge weights (no evidence such
weights exist).
