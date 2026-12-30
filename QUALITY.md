# Quality assessment

How good the current version really is, scored from evidence. "Done" means the
tasks are finished; this file says whether the result is good. Re-assess after
every release or any change that touches what is scored here.

Version: 0.22.0
Commit: 265b1d9413a7
Date: 2026-12-29
Assessor: 0.21.3 only moves the MCP pin to 1.3.0 (gate, a render through it, an independent check); before that the session that built 0.21.2 (ComfyUI routes under `/api`, MCP pin) for what changed in it, with an independent review whose finding is fixed; the wider renders and measurements below are from 0.20.0 and were not repeated
Verdict: usable-with-gaps
Bar: ComfyUI's own editor and API scripts, and SwarmUI's API, as a driver for an agent: everything the installed ComfyUI can run, one call, a file and a JSON line back, no window

| Dimension | Score | Evidence |
|---|---|---|
| Edits by instruction and model discovery (0.22.0) | 4 | cmd: against the stand-in backend `-Edit` sends the picture to the FLUX.3 Klein model and no init image; run: `plan` for six requests, `capabilities` lists the models in `diffusion_models`, `doctor` 767 bytes instead of 7,467. Not checked: a real edit render on this version. |
| Works as asked (every requested feature, end to end) | 4 | run: through the installed `comfy-forge` command on SwarmUI 8cc46249 and ComfyUI 0.49.3: a 1344x768 Anima image, a Z-Image render with no preset named, a FLUX.3 Klein edit of a reference picture, a 30 s song, prompt to 3D to a 25,498-triangle mesh, face pose video and a Wan 2.2 face clip (81 frames), a multi-view mesh and an Idol splat with its orbit video; `workflow run` on five templates or files (cut-out, depth, photo to mesh, text, the shipped Anima graph). compare: 448 shipped templates converted against the editor's own export, 13 differ (nodes not installed, editor-only behaviour). For 0.21.2 on SwarmUI 2ee59f98 and ComfyUI 0.50.0: start, a 1024x1024 image through `generate`, the shipped test graph, `facevideo` with registration, `workflow templates --ready`. Not run: a general video template; music, 3D and a face clip on ComfyUI 0.50.0 |
| Output quality (look, feel, sound, craft against the bar) | 3 | seen: fox, blacksmith, scarf edit, cut-out, depth map and axe mesh from two sides, all coherent and on-prompt; the landmark dots sit on eyes, brows, nose and lips and one eye closes mid-wink. Measured: the song at -14.1 LUFS, true peak -0.2 dBFS, no silence. Not listened to by a person |
| Robustness (errors, edge cases, bad input, other mods/apps) | 4 | cmd: an agent that had only the guides tried to break it and found 8 defects (a workflow file could upload a local file, a repeated `--set` crashed, a typo hint that failed, and five smaller); all fixed, each with a regression test that fails on the old code where the old code was wrong. cmd: `doctor` health ok; the node packs, checksum and lineage gates in the suite |
| Code and data health (structure, no dead or copied leftovers) | 3 | file: conversion and graph edits live once in `workflow_graph.py` and all lanes use them; `image-stack.ps1` is still one script of about 2,500 lines |
| Install, docs and packaging (a stranger can use it) | 3 | cmd: release build, repository contract and lock validator pass; guides rewritten against the code. A clean-machine install has never been run |
| Evidence (what was really run or seen, not assumed) | 4 | cmd (0.21.3): `comfy-forge verify -Json` with the backend up: 33 of 34, none unverified, the one failure was this file still naming 0.21.2; `test_mcp_handshake.py --workflow` rendered a picture through comfyui-mcp 1.3.0 on ComfyUI 0.50.0. cmd (0.21.2): `comfy-forge verify -Json` with the backend up: 33 of 34, none unverified, the one failure was this file still naming 0.21.1; after it was updated the contract, workflow and music suites ran again and pass; an MCP render through comfyui-mcp 1.2.7. cmd (0.20.0): `comfy-forge verify -Json` with the backend up: 34 of 34, none unverified; `integration_live.py`, `integration_music.py` (flash, aio: same seed, identical samples), `test_mcp_handshake.py --workflow` on comfyui-mcp 1.2.0, all with 0.20.0. For 0.21.1: the real `comfyui-mcp` 1.2.5, started with the printed entry against the stand-in for ComfyUI and an empty ComfyUI folder, logs "Panel auto-install: disabled" and leaves `custom_nodes` empty; `Test-CliSurface.ps1` passes. For 0.21.0: `test_model3d.py` (look commands, guessed sides, record command, each against stand-ins), the comfyui-mcp 1.2.5 handshake without a GPU, and the full gate on GitHub CI |

Scores: 1 broken, 2 works in part, 3 works with clear gaps, 4 good with small
gaps, 5 matches the bar. A 4 or 5 needs evidence from running, seeing or
comparing the result, not from reading the code. The verdict can be no better
than the lowest score allows.

## Weakest points
- A clean-machine install (SwarmUI from zero, or a standalone ComfyUI) has never been run.
- The look commands are proven as text and against stand-ins; no mesh was generated and judged with them.
- No general video template has been run through `workflow`: the weights are not on this PC.
- Nobody has listened to the songs; they are checked for level and silence only.
- `image-stack.ps1` is one large script; a change there has a wide blast radius, held by the CLI and contract suites.

## Not checked
- hades-anima-suite 0.5.0 in a running ComfyUI (its changes were only read).
- Music, 3D, the merge lane and a face clip on ComfyUI 0.50.0: their calls were checked against stand-ins that refuse the old addresses, not rendered.
- trellis2 and the five split ACE-Step 1.5 variants: weights not installed here.
- PowerShell 7 as the host, and Python 3.15, outside CI.
- Workflows that use node packs which are not installed here: only their conversion was compared.

## Next to raise the score
- Run `comfy-forge install` on a clean Windows VM and record the result.
- Fetch one image-to-video template's weights, render a clip, and watch it.
