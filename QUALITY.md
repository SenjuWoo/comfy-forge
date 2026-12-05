# Quality assessment

How good the current version really is, scored from evidence. "Done" means the
tasks are finished; this file says whether the result is good. Re-assess after
every release or any change that touches what is scored here.

Version: 0.14.1
Commit: 39911b684669
Date: 2026-12-04
Assessor: claude-opus-5-5, from the gate run, a live doctor/status run and the 0.14.0 render evidence in PLAN.md; not from reading the code alone
Verdict: usable-with-gaps
Bar: ComfyUI's own API scripts and SwarmUI's API as a driver for an agent: one call, a file and a JSON line back, no window

| Dimension | Score | Evidence |
|---|---|---|
| Works as asked (every requested feature, end to end) | 4 | run: image, 3D (pixal3d) and music (aio) rendered locally for 0.14.0 (PLAN.md U-rows); cmd: preflight -AllowUnverified 0 failures on this change; trellis2 and five music variants never ran (no weights) |
| Output quality (look, feel, sound, craft against the bar) | 3 | seen: Anima renders and the ACE-Step aio take were opened for 0.14.0; quality is the model's, the tool adds no judgment of its own and nobody scored outputs against a reference set |
| Robustness (errors, edge cases, bad input, other mods/apps) | 4 | run: test_orphaned_backend (detached stub reported and skipped, live stub kept); seen: doctor listed a real orphan on port 7822 under backend.orphaned on this machine; typed-flag errors (`-Width abc`) still come from PowerShell with no JSON line |
| Code and data health (structure, no dead or copied leftovers) | 3 | file: image-stack.ps1 is one large script; the orphan rule exists twice (PowerShell and music.py) by design, kept in step by comment only |
| Install, docs and packaging (a stranger can use it) | 3 | cmd: test_release_build PASS, release archive reproducible for 0.14.0; cmd: bundle companion_registry --verify accepts the manifest; a clean-machine install was never run |
| Evidence (what was really run or seen, not assumed) | 4 | cmd: gate JSON with no unverified checks; run: live orphan seen; the release hashes and attestation are verified per release (PLAN.md U19, U21) |

Scores: 1 broken, 2 works in part, 3 works with clear gaps, 4 good with small
gaps, 5 matches the bar. A 4 or 5 needs evidence from running, seeing or
comparing the result, not from reading the code. The verdict can be no better
than the lowest score allows.

## Weakest points
- A clean-machine install (SwarmUI from zero, or a standalone ComfyUI) has never been run.
- Wrong-type flag values are reported by PowerShell itself, with no example and no JSON line.

## Not checked
- trellis2 and the music variants other than aio: weights not installed here.
- PowerShell 7 outside CI.
- The orphan check on a non-English Windows (netstat's state column is not read, but not run there).

## Next to raise the score
- Run `image-stack.ps1 install` on a clean Windows VM and record the result.
