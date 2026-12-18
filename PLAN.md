# PLAN

Open and active rows only. A row leaves at the release that finishes it; `CHANGELOG.md`
and Git history are the archive (A01-A32 for 0.16.0, B01-B03 for 0.16.1, the 0.17.0
build pass). Closed by 0.18.0, evidence on the release tree:
O04 and O06 `cmd:comfy-forge verify -Json @ 53ed92b exit=0` (backend up, 33 pass, 0 fail, 0 unverified) with
`cmd:integration_live.py @ 53ed92b exit=0`, `cmd:test_mcp_handshake.py --workflow @ 53ed92b exit=0`,
`cmd:integration_music.py --variant flash @ 53ed92b exit=0` and a `[ ]` prompt name rendered live;
O07 `cmd:Ensure-AnimaSwarmUI.ps1 -CheckOnly @ f32a351 exit=0` (the whole stack present, nothing to download);
P01 `cmd:python TESTS/test_installers.py @ 53ed92b exit=0` (it fails on 0.17.0).
0.18.1 (`comfyui-mcp` 0.52.214; the PR head 6e53f1b has the same tree as the merge commit 5beb385):
`cmd:comfy-forge verify -Json @ 6e53f1b exit=0` (backend up, 33 pass, 0 fail, 0 unverified) and
`cmd:test_mcp_handshake.py @ 6e53f1b exit=0` (live `get_system_stats`); no render.
0.18.2 (Node.js 22.14 in the doctor and MCP lane hints; the PR head 04d1da6 has the same tree as the merge commit 90c891e):
`cmd:comfy-forge verify -Json @ 04d1da6 exit=0` (backend up, 33 pass, 0 fail, 0 unverified),
`cmd:test_mcp_handshake.py @ 04d1da6 exit=0` and `cmd:python TESTS/test_repo_contract.py @ 04d1da6 exit=0`
(the new Node.js check fails on 0.18.1's CLI text); no render. Public commands, flags, file formats, presets, prompts, settings and model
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
| O05 | Decide whether `Install-3DModels.ps1 -Set trellis2` should keep fetching the pixal3d multiview model (design question, not a defect) | owner | - | `cmd:TOOLS\Install-3DModels.ps1 -Set trellis2 -WhatIf` | - |
| O08 | The maintainer PC's bundled ComfyUI left the 0.49.2 tag the lock was proven on: its checkout is on master at c6350a8 (reports 0.49.0, 26 commits after v0.49.0, including the switch from transformers to tokenizers), moved by a git pull outside comfy-forge. The 0.18.1 gate and the MCP check passed on it; no render was run. Either return it to the stable tag (`update.py ..\ComfyUI\ --stable`, `docs/UPDATING.md`) or run the live layer on it before pinning anything newer | owner | operator decision and a render pass | `cmd:comfy-forge verify -Json` with the backend up, then `integration_live.py` | - |

Not fixed, recorded: `--dtype fp16` overflow on large merge weights (no evidence such
weights exist).
