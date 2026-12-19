# Quality assessment

How good the current version really is, scored from evidence. "Done" means the
tasks are finished; this file says whether the result is good. Re-assess after
every release or any change that touches what is scored here.

Version: 0.18.4
Commit: 2c241abc950f
Date: 2026-12-18
Assessor: 0.18.4 update session on the maintainer PC (SwarmUI 786a93a5, ComfyUI 0.49.3 unchanged; with the backend up: node-pack compat clean, `verify -Json` 33 of 33, `integration_live.py` render looked at, `integration_music.py` aio identical on a repeat, an inpaint through `generate -InitImage -Mask` looked at with the area outside the mask bit-identical to the input). Upstream-pin patch; the scores below are unchanged. 0.18.3 update session on the maintainer PC (SwarmUI 76a1f293, ComfyUI 0.49.3 stable tag, comfyui-mcp 1.0.0; with the backend up: node-pack compat clean, `verify -Json` 33 of 33, `integration_live.py` render looked at, `integration_music.py` aio identical on a repeat, `test_mcp_handshake.py --workflow` rendered through comfyui-mcp 1.0.0 in 10.8 s). 0.18.2 patch session on the maintainer PC (the two Node.js hints, doctor and the MCP lane fix text, now name 22.14 as the README does; the repository contract checks it). Text-only change to two hint strings; the evidence below is unchanged. 0.18.1 patch session on the maintainer PC (comfyui-mcp 0.52.206 to 0.52.214, upstreams.json). Backend up (SwarmUI de0539df, ComfyUI master c6350a8 reporting 0.49.0, see PLAN O08): full gate and test_mcp_handshake.py (live get_system_stats) run; no render this pass. The scores below carry the 0.18.0 evidence (renders and the live layer on ComfyUI 0.49.2), which this patch does not touch beyond the MCP pin
Verdict: usable-with-gaps
Bar: ComfyUI's own API scripts and SwarmUI's API as a driver for an agent: one call, a file and a JSON line back, no window

| Dimension | Score | Evidence |
|---|---|---|
| Works as asked (every requested feature, end to end) | 4 | run: `generate` with Anima aesthetic-v1.1 (32 s), turbo-v1.2b (12 s), Z-Image Turbo int8 (26 s), FLUX.3 Klein bf16 (40 s) and woomixAnima v1.80 as the per-family default, all 1024x1024; `integration_music.py` with `flash` and `aio` (same seed, identical samples); `facevideo.py pose` with 81 frames in 7.1 s on SYSTMS-Pose 0.2.0; `Ensure-AnimaSwarmUI.ps1 -CheckOnly` reports the stack present with no download. Not run: Klein edits, the five split ACE-Step variants, trellis2, the Wan video render |
| Output quality (look, feel, sound, craft against the bar) | 3 | seen: a contact sheet of 7 renders, all coherent and on-prompt (anime portraits, a photoreal face, a red car at sunset, a blacksmith); the pose overlay dots sit on the eyes, brows, nose and lips. Measured: a Flash vocal take at -13.8 LUFS integrated, peak -0.4 dBFS. Not listened to by a person |
| Robustness (errors, edge cases, bad input, other mods/apps) | 4 | run: the P01 no-curl download into a `[x]` folder fails on 0.17.0 (`Unable to find the specified file`) and passes on 0.18.0; a SwarmUI-resaved header is accepted while changed tensor bytes are refused; a `[ ]` prompt name downloads from a real SwarmUI; a non-family `COMFY_FORGE_MODEL` is skipped with a note |
| Code and data health (structure, no dead or copied leftovers) | 3 | file: FLUX.1 presets and weights removed, Comfy Desktop removed, duplicate encoder/VAE copies hardlinked or recognised instead of re-downloaded, unused agent-panel node pack removed; image-stack.ps1 is still one ~2,200-line script |
| Install, docs and packaging (a stranger can use it) | 3 | cmd: Test-Release, the repository contract, the release build and the lock validator pass; MUSIC/IMAGES/UPDATING/README describe the new defaults; a clean-machine install has never been run |
| Evidence (what was really run or seen, not assumed) | 4 | cmd: `comfy-forge verify -Json` with the backend up, plus integration_live, test_mcp_handshake --workflow and integration_music (flash, aio) on ComfyUI 0.49.2; the tensor hashes are proven by reproducing the published SHA-256 from the original header and the local tensor bytes |

Scores: 1 broken, 2 works in part, 3 works with clear gaps, 4 good with small
gaps, 5 matches the bar. A 4 or 5 needs evidence from running, seeing or
comparing the result, not from reading the code. The verdict can be no better
than the lowest score allows.

## Weakest points
- A clean-machine install (SwarmUI from zero, or a standalone ComfyUI) has never been run.
- Nobody has listened to the songs. Flash takes are checked only for level and silence.
- FLUX.3 Klein runs text-to-image only; edits with prompt images have not been run.
- image-stack.ps1 is one large script (~2,200 lines); a change there has a wide blast radius, held by Test-CliSurface and the repository contract.

## Not checked
- trellis2 and the five split ACE-Step 1.5 variants: weights not installed here.
- PowerShell 7 and Python 3.15 outside CI.
- Face video beyond the pose lane this release (the Wan render, the 1B checkpoint, crowd inputs).

## Next to raise the score
- Run `image-stack.ps1 install` on a clean Windows VM and record the result.
- Have a person listen to three Flash and three aio takes made from the same prompts, and record which is better.
