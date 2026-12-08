# Quality assessment

How good the current version really is, scored from evidence. "Done" means the
tasks are finished; this file says whether the result is good. Re-assess after
every release or any change that touches what is scored here.

Version: 0.15.1
Commit: 8ccad2c7a292
Date: 2026-12-08
Assessor: Hermes session (code profile), from the full gate run, live face-video renders (pose/morph/video opened and inspected frame by frame, Anima and photoreal) and the v0.15.0 release verification; not from reading the code alone
Verdict: usable-with-gaps
Bar: ComfyUI's own API scripts and SwarmUI's API as a driver for an agent: one call, a file and a JSON line back, no window

| Dimension | Score | Evidence |
|---|---|---|
| Works as asked (every requested feature, end to end) | 4 | run: face-video lane end to end on this machine - pose and morph pose videos in seconds, Wan 2.2 VACE portrait-to-video rendered on Anima and photoreal portraits (frontal, tilted, squinting crops); image, 3D (pixal3d) and music (aio) as before; trellis2, five music variants, the 1B pose checkpoint and the LTX/MiniMax lanes never ran (no weights) |
| Output quality (look, feel, sound, craft against the bar) | 3 | seen: Wan frames opened on Anima and photoreal - identity and composition held and the template's wink lands mid-cycle, but renders add painterly grain/freckling (Anima) and skin smoothing with a fading wink-side brow (photoreal); judged by eye on frames, no reference set |
| Robustness (errors, edge cases, bad input, other mods/apps) | 4 | run: full gate 32/32 with no unverified checks; the autogrow silent-drop trap was reproduced live (nested dict -> poses=0, frozen morph), fixed to flat dotted keys and pinned in TESTS/test_facevideo.py; typed-flag errors (`-Width abc`) still come from PowerShell with no JSON line |
| Code and data health (structure, no dead or copied leftovers) | 3 | file: image-stack.ps1 is one large script; backend discovery repeats per lane tool by design; the facevideo widget table is hand-verified against /object_info and count-checked on every conversion |
| Install, docs and packaging (a stranger can use it) | 3 | cmd: release archive built twice, attested and checksum-verified for 0.15.0 (PLAN.md U25); docs/FACE-VIDEO.md carries the verified/not-verified table; a clean-machine install was never run |
| Evidence (what was really run or seen, not assumed) | 4 | cmd: gate ELIGIBLE with zero unverified on this machine; run: live renders inspected frame by frame (dots on features, wink visible, frame-diff motion numbers); release hashes, attestation and zero alerts verified per release |

Scores: 1 broken, 2 works in part, 3 works with clear gaps, 4 good with small
gaps, 5 matches the bar. A 4 or 5 needs evidence from running, seeing or
comparing the result, not from reading the code. The verdict can be no better
than the lowest score allows.

## Weakest points
- A clean-machine install (SwarmUI from zero, or a standalone ComfyUI) has never been run.
- Face video is verified on face crops only (Anima plus photoreal frontal/tilted/squinting at pose level, video on Anima and one photoreal). Full-frame crowd or strongly tilted inputs, the 1B checkpoint and the LTX/MiniMax lanes are untested.
- Wrong-type flag values are reported by PowerShell itself, with no example and no JSON line.

## Not checked
- trellis2 and the music variants other than aio: weights not installed here.
- PowerShell 7 outside CI.
- The orphan check on a non-English Windows (netstat's state column is not read, but not run there).

## Next to raise the score
- Run `image-stack.ps1 install` on a clean Windows VM and record the result.
- Run one crowd/full-frame portrait through `facevideo.py pose` and record whether the right face is picked.
