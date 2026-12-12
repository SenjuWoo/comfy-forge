# STATE

- **Version**: 0.16.3 (2026-12-11): AI-first contract — `comfy-forge plan|doctor|capabilities`, per-lane passthrough, opt-in MCP bridge (`forge_mcp.py`), agent-contract test in preflight.

**Goal** - the generative lane for an agent that writes only text and code: prompt to
image, to game-ready 3D model, to song, to a moving portrait, through a local SwarmUI/ComfyUI, with no
window or manual server start, and a clean hand-off to Asset Forge. It also keeps
that stack installed, merges checkpoints, and prepares LoRA datasets. No training,
no upload.

**Version** - 0.16.1 (`VERSION`; the top `CHANGELOG.md` heading and the release tag
must match, `TESTS/Test-Release.ps1`).

**NEXT ACTION** - v0.16.1 released and verified (`PLAN.md` B01-B03 complete with evidence).
Nothing from the 0.16.0 audit is open. Still open after 0.16.1: ComfyUI newer than 0.45 once SwarmUI bundles it; `install`
on a clean machine; the five music variants and `trellis2` not installed here.

**How to continue** - `AGENTS.md` (commands and contracts), `PLAN.md` (rows with their
verify command and evidence), `DECISIONS.md` (why), `docs/MAINTAINERS.md` (owners,
rules, release steps). Lessons from other sessions: `lesson-inbox/` (read first, fold in,
delete). The installed commands (`comfy-forge`, `comfy-3d`, `comfy-music`,
`comfy-dataset`) run this checkout: keep every commit runnable and end on `main` at
the release tag.

**Build/run** - no build step. Gate: `powershell -NoProfile -ExecutionPolicy Bypass
-File TOOLS\image-stack.ps1 verify` (`-Quick` while iterating). Release archive:
`python TOOLS/build_release.py v<version>`.

**Logs** - a backend started by comfy-forge writes `logs\backend-*.log` in the state
folder (last 10 kept) and is recorded in `backend.json` there. The state folder is
`%LOCALAPPDATA%\comfy-kit`, or what `COMFY_FORGE_STATE_DIR` names.

**Live layer** - needs a backend and the weights:
`image-stack.ps1 start`, then with the interpreter `image-stack.ps1 python` prints:
`TESTS/integration_live.py --checkpoint <an installed Anima checkpoint>`,
`TESTS/test_mcp_handshake.py --workflow --checkpoint <the same>`,
`TESTS/integration_music.py`. The default checkpoint name in those two tests may not
be installed; pass `--checkpoint`.

**Unverified** - stated, not claimed:
- A clean-machine install, and a standalone (non-SwarmUI) ComfyUI install from zero.
- PowerShell 7 outside CI (local runs use Windows PowerShell 5.1).
- Python 3.15 outside CI (no local 3.15; the `test-python-315` job is its only run).
- Music variants other than `aio`, and the `trellis2` 3D variant (weights not installed).
- The four-way merge graph end to end in CI (needs the donor set and a GPU).
- ComfyUI newer than the version in the lock.
- Face video beyond the tested paths: the 1B Sapiens2 checkpoint, crowd or
  strongly tilted full-frame inputs (face crops tested), and the upstream LTX 2.5 /
  MiniMax H3 workflows (weights not installed, templates not shipped). Verified:
  0.4B on an Anima face crop and three photoreal face crops (frontal, tilted,
  squinting), Wan 2.2 VACE FP8 at 512x704 on Anima and on one photoreal portrait
  (`docs/FACE-VIDEO.md`).

**Last release and its evidence** - recorded in `PLAN.md` (rows B01-B03 for 0.16.1,
A01-A32 for 0.16.0; earlier
releases in Git history) and in the
release itself (`SHA256SUMS`, `RECEIPT.json`, attestation).
