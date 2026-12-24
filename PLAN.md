# PLAN

Open and active rows only. A row leaves at the release that finishes it; `CHANGELOG.md`
and Git history are the archive. Public commands, flags and file formats stay; a contract change is additive (Asset Forge reads the
`image-stack.ps1` parameter block as text, names only, and the closing JSON line of each tool).

Evidence format: `cmd:<command> @ <sha> exit=<n>`. A row is `complete` only with it.
Status: `pending` (ready to do), `active`, `owner` (needs the operator: a download, a
machine or a decision).

| ID | Task | Status | Depends on | Verify | Evidence |
|---|---|---|---|---|---|
| O01 | `install` on a clean Windows machine or VM (SwarmUI from zero, and a standalone ComfyUI) | owner | a clean machine | `cmd:comfy-forge install` then `comfy-forge doctor` | - |
| O02 | The five split ACE-Step 1.5 music variants and the `trellis2` 3D variant on real weights (opt-in music downloads of about 45 GB here, `Install-MusicModels.ps1 -Set all -WhatIf` lists them); `flash` and `aio` are verified | owner | operator go-ahead for the downloads | `cmd:python TOOLS/music.py check --variant all` ; `cmd:python TOOLS/model3d.py check --variant all` | - |
| O03 | Face video on a crowd or full-frame portrait and on the 1B Sapiens2 checkpoint (5.66 GiB) | owner | the 1B download | `cmd:python TOOLS/facevideo.py pose --image <crowd.png> --out <dir>` | - |
| O05 | A video workflow on real weights through `workflow` (image to video starts at about 13 GB; `comfy-forge workflow fetch <name>` lists it) | owner | operator go-ahead for the download | `cmd:comfy-forge workflow run <name> --input <picture> --prompt "..."` | - |
| O06 | Pin `hades-anima-suite` 0.5.0 (diff reviewed, `upstreams.json` hold): the nodes register and a merge and a preset render on a running ComfyUI | pending | a free GPU | `cmd:python TESTS/integration_live.py` ; `cmd:python TESTS/integration_merge_graph.py` with the pack at the new commit | - |
| O07 | A render through `comfyui-mcp` 1.2.5 (handshake and stats call done without a GPU) | pending | a free GPU | `cmd:python TESTS/test_mcp_handshake.py --workflow` | - |

Not fixed, recorded: `--dtype fp16` overflow on large merge weights (no evidence such
weights exist).
