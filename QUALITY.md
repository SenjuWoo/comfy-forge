# Quality assessment

How good the current version really is, scored from evidence. "Done" means the
tasks are finished; this file says whether the result is good. Re-assess after
every release or any change that touches what is scored here.

Version: 0.16.2
Commit: fbfe4e5
Date: 2026-12-11
Assessor: Hermes session (0.16.2 agent contract), from the PR #71 gate (preflight green incl. agent-contract + MCP handshake at fbfe4e5) and the 0.16.1 backend-up evidence at 91ba939; additive CLI surface only (comfy-forge entry point, lane passthrough unchanged, opt-in MCP bridge), so the 0.16.0 scores stand
Verdict: usable-with-gaps
Bar: ComfyUI's own API scripts and SwarmUI's API as a driver for an agent: one call, a file and a JSON line back, no window

| Dimension | Score | Evidence |
|---|---|---|
| Works as asked (every requested feature, end to end) | 4 | run: image (integration_live), MCP workflow, music aio (integration_music, same seed identical samples), face-video pose on a new Anima portrait (81 frames, 6.0 s) all on this machine; the Wan video render, trellis2, five music variants and the 1B pose checkpoint did not run this session |
| Output quality (look, feel, sound, craft against the bar) | 3 | seen: pose overlay frames 0/20/40 - dots on eyes, brows, nose, lips, mouth wave visible; Wan frames not re-judged this release (0.15.1 notes grain and skin smoothing stand) |
| Robustness (errors, edge cases, bad input, other mods/apps) | 4 | run: gate 30 pass / 0 fail on the code tree (2 unverified without a backend, both pass live); 0.16.0 regression cases each fail on the old code and pass on the new (dataset, image_window, merge, installers, mirror, py-launch, face-video CLI, number options) |
| Code and data health (structure, no dead or copied leftovers) | 3 | file: face video's copied backend layer removed (onto music's helpers), dead installer helpers gone; image-stack.ps1 is still one 2,100-line script |
| Install, docs and packaging (a stranger can use it) | 3 | cmd: Test-Release and the repository contract pass; docs updated for every changed behaviour; a clean-machine install was never run |
| Evidence (what was really run or seen, not assumed) | 4 | cmd: 0.16.1 full gate (`verify -Json`, backend up) exit 0 with failures/unverified/skipped empty at 91ba939, doctor health.ok; 0.16.0 rows each carry `cmd:... @ c2c4f04 exit=n` with before/after numbers measured interleaved on the same machine; Python 3.15 only in CI |

Scores: 1 broken, 2 works in part, 3 works with clear gaps, 4 good with small
gaps, 5 matches the bar. A 4 or 5 needs evidence from running, seeing or
comparing the result, not from reading the code. The verdict can be no better
than the lowest score allows.

## Weakest points
- A clean-machine install (SwarmUI from zero, or a standalone ComfyUI) has never been run.
- Face video is verified on face crops only; full-frame crowd or strongly tilted inputs, the 1B checkpoint and the LTX/MiniMax lanes are untested, and the Wan render was not re-run this release.
- image-stack.ps1 is one large script; a change there has a wide blast radius, held by Test-CliSurface and the repository contract.

## Not checked
- trellis2 and the music variants other than aio: weights not installed here.
- PowerShell 7 and Python 3.15 outside CI.
- The orphan check on a non-English Windows (netstat's state column is not read, but not run there).

## Next to raise the score
- Run `image-stack.ps1 install` on a clean Windows VM and record the result.
- Run one crowd/full-frame portrait through `facevideo.py pose` and record whether the right face is picked.
