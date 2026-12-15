# STATE

**Version** - 0.17.0 (`VERSION`; the top `CHANGELOG.md` heading and the release tag
must match, `TESTS/Test-Release.ps1`).

**Goal** - the generative lane for an agent that writes only text and code: prompt to
image, to game-ready 3D model, to song, to a moving portrait, through a local SwarmUI/ComfyUI, with no
window or manual server start, and a clean hand-off to Asset Forge. It also keeps
that stack installed, merges checkpoints, and prepares LoRA datasets. No training,
no upload.

**NEXT ACTION** - with a backend up (`comfy-forge start`), run the full gate and the
live layer below on v0.17.0 (`PLAN.md` O06): the release went out with the two
backend checks UNVERIFIED because no backend was started. Then the next `PLAN.md` row.

**Last known-good** - v0.17.0 (2026-12-15, merge commit e606e17): `test`, CI and CodeQL
green on the PR head and on the merge commit; release-verify published the zip with
`SHA256SUMS`, `MANIFEST.json`, `RECEIPT.json`; the local `build_release.py v0.17.0`
hash equals the published one and `gh attestation verify` passes; Dependabot,
code-scanning and secret-scanning alerts 0; the installed commands run this checkout
at the tag and `comfy-forge doctor` reports `health.ok`. Local gate: see its output
(`comfy-forge verify -Json`; the two backend checks are UNVERIFIED without a backend).

**How to continue** - `AGENTS.md` (commands and contracts), `PLAN.md` (open rows with
their verify command), `DECISIONS.md` (why), `docs/MAINTAINERS.md` (owners, rules,
release steps). Lessons from other sessions: `lesson-inbox/` (read first, fold in,
close). The installed commands (`comfy-forge`, `comfy-3d`, `comfy-music`,
`comfy-dataset`) run this checkout: keep every commit runnable and end on `main` at
the release tag.

**Build/run** - no build step. Gate: `comfy-forge verify` (`-Quick` while iterating;
without the PATH shim `powershell -NoProfile -ExecutionPolicy Bypass -File
TOOLS\image-stack.ps1 verify`). Release archive: `python TOOLS/build_release.py v<version>`.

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
  strongly tilted full-frame inputs, and the upstream LTX 2.5 / MiniMax H3 workflows
  (`docs/FACE-VIDEO.md`, "Verified and not verified").
- The 0.17.0 generate download fix against a real SwarmUI: proven on the stand-in
  backend with a 200-character `[1]` name; the field run that failed was not repeated.

**Dead ends** - sanitizing only `/` in generated names: SwarmUI already strips `/` and
`\` from the prompt part, so the failing downloads came from `[ ]` (wildcards in
Windows PowerShell 5.1 `-OutFile`/`-Destination`) and path length, not from slashes.

**Map** - `TOOLS/image-stack.ps1` (the `comfy-forge` CLI), `TOOLS/*.py` lane tools,
`TOOLS/preflight.ps1` (the gate), `TOOLS/build_release.py` (the archive), `presets/`
(templates locked by tests), `docs/` (guides; each opens with its rules for agents).
