# Quality assessment

How good the current version really is, scored from evidence. "Done" means the
tasks are finished; this file says whether the result is good. Re-assess after
every release or any change that touches what is scored here.

Version: 0.17.0
Commit: e606e17
Date: 2026-12-15
Assessor: build-pass session (0.17.0: agent contract on the PATH command, generate download fix, records), from the local full gate on 1752513 with no backend, re-run by the release session on the same tree squash-merged as e606e17 (v0.17.0: 31 pass, 0 fail, 2 unverified; CI, CodeQL and release-verify green; published zip hash = local rebuild, attestation verified) (31 pass, 0 fail, 2 unverified that need a backend) and the 0.16.1 backend-up evidence at 91ba939; no backend, render or model load was run this pass
Verdict: usable-with-gaps
Bar: ComfyUI's own API scripts and SwarmUI's API as a driver for an agent: one call, a file and a JSON line back, no window

| Dimension | Score | Evidence |
|---|---|---|
| Works as asked (every requested feature, end to end) | 4 | run: image (integration_live), MCP workflow, music aio (integration_music, same seed identical samples), face-video pose on a new Anima portrait (81 frames, 6.0 s) all on this machine; the Wan video render, trellis2, five music variants and the 1B pose checkpoint did not run this session |
| Output quality (look, feel, sound, craft against the bar) | 3 | seen: pose overlay frames 0/20/40 - dots on eyes, brows, nose, lips, mouth wave visible; Wan frames not re-judged this release (0.15.1 notes grain and skin smoothing stand) |
| Robustness (errors, edge cases, bad input, other mods/apps) | 4 | run: gate 31 pass / 0 fail on 1752513 (2 unverified without a backend, both passed live at 91ba939); the 0.17.0 download case (200-character `[1]` name into an `-Out` with `[ ]` and spaces) fails on 0.16.4 (2 FAIL) and passes on 0.17.0; usage errors exit 2 with one JSON object and empty stderr on both entry points; 0.16.0 regression cases each fail on the old code and pass on the new |
| Code and data health (structure, no dead or copied leftovers) | 3 | file: face video's copied backend layer removed (onto music's helpers), dead installer helpers gone; image-stack.ps1 is still one 2,100-line script |
| Install, docs and packaging (a stranger can use it) | 3 | cmd: Test-Release, the repository contract and the release build pass; every tracked file AGENTS.md and README name is in the archive or checkout-only as AGENTS.md says; capabilities/doctor 6.6-7 KB compact (was 24 KB); a clean-machine install was never run |
| Evidence (what was really run or seen, not assumed) | 4 | cmd: 0.16.1 full gate (`verify -Json`, backend up) exit 0 with failures/unverified/skipped empty at 91ba939, doctor health.ok; 0.16.0 rows each carry `cmd:... @ c2c4f04 exit=n` with before/after numbers measured interleaved on the same machine; Python 3.15 only in CI |

Scores: 1 broken, 2 works in part, 3 works with clear gaps, 4 good with small
gaps, 5 matches the bar. A 4 or 5 needs evidence from running, seeing or
comparing the result, not from reading the code. The verdict can be no better
than the lowest score allows.

## Weakest points
- A clean-machine install (SwarmUI from zero, or a standalone ComfyUI) has never been run.
- Face video is verified on face crops only; full-frame crowd or strongly tilted inputs, the 1B checkpoint and the LTX/MiniMax lanes are untested, and the Wan render was not re-run this release.
- image-stack.ps1 is one large script (now ~2,200 lines); a change there has a wide blast radius, held by Test-CliSurface and the repository contract.
- The generate download fix is proven on the stand-in backend only; the field run that failed was not repeated against a real SwarmUI.

## Not checked
- trellis2 and the music variants other than aio: weights not installed here.
- PowerShell 7 and Python 3.15 outside CI.
- The orphan check on a non-English Windows (netstat's state column is not read, but not run there).

## Next to raise the score
- Run `image-stack.ps1 install` on a clean Windows VM and record the result.
- Run one crowd/full-frame portrait through `facevideo.py pose` and record whether the right face is picked.
