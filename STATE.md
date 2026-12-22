# STATE

**Version** - 0.19.0 (`VERSION`; the top `CHANGELOG.md` heading and the release tag
must match, `TESTS/Test-Release.ps1`).

**Goal** - the generative lane for an agent that writes only text and code: prompt to
image, to game-ready 3D model, to song, to a moving portrait, through a local SwarmUI/ComfyUI, with no
window or manual server start, and a clean hand-off to Asset Forge. It also keeps
that stack installed, merges checkpoints, and prepares LoRA datasets. No training,
no upload.

**NEXT ACTION** - release 0.19.0 (committed, not pushed): `docs/MAINTAINERS.md` ("Releasing").
Release Asset Forge 0.30.0 first: `docs/GAME-READY.md` states its budgets (0.29.1 still works, with its older rules).
Then, with the backend up, one wide render (`generate -Set aspectratio=16:9`) and
`TESTS/test_mcp_handshake.py --workflow`. After that the open `PLAN.md` rows, which need the operator.

**Last known-good** - v0.18.4, released 2026-12-18 (merge commit 14d77c7), is what is installed
elsewhere. 0.19.0 has passed the full gate without a backend; what was run and seen for it is in
`QUALITY.md`. The last real renders, songs and node-pack checks are 0.18.4's (SwarmUI 786a93a5,
ComfyUI 0.49.3) and, per model, 0.18.0's.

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
`TESTS/integration_music.py [--variant flash|aio]`. The two image tests default to
`woomixAnima_v180`; pass `--checkpoint` for another.

**Unverified** - stated, not claimed:
- A clean-machine install, and a standalone (non-SwarmUI) ComfyUI install from zero.
- PowerShell 7 outside CI (local runs use Windows PowerShell 5.1).
- Python 3.15 outside CI (no local 3.15; the `test-python-315` job is its only run). Python 3.14 is
  the other way round: the local gate runs on it, CI does not.
- `comfyui-mcp` 1.1.0 against a real backend, and `aspectratio` / `--budget character` on a real render.
- The five split ACE-Step 1.5 music variants, and the `trellis2` 3D variant (weights not installed).
- FLUX.3 Klein image edits with prompt images (text-to-image was run).
- The four-way merge graph end to end in CI (needs the donor set and a GPU).
- ComfyUI newer than the version in the lock (0.49.3).
- Face video beyond the tested paths: the 1B Sapiens2 checkpoint, crowd or
  strongly tilted full-frame inputs, and the upstream LTX 2.5 / MiniMax H3 workflows
  (`docs/FACE-VIDEO.md`, "Verified and not verified").

**Dead ends** - sanitizing only `/` in generated names: SwarmUI already strips `/` and
`\` from the prompt part, so the failing downloads came from `[ ]` (wildcards in
Windows PowerShell 5.1 `-OutFile`/`-Destination`) and path length, not from slashes.
Verifying a SwarmUI model by whole-file SHA-256 alone: SwarmUI re-saves headers with its
metadata, so the length changes; compare `tensor_sha256` instead. Hunting a separate Comfy
Desktop or ComfyUI install: comfy-forge uses SwarmUI's bundled ComfyUI, and Comfy Desktop was
only a Comfy Cloud shell (uninstalled 2026-12-17).

**Map** - `TOOLS/image-stack.ps1` (the `comfy-forge` CLI), `TOOLS/*.py` lane tools,
`TOOLS/preflight.ps1` (the gate), `TOOLS/build_release.py` (the archive), `presets/`
(templates locked by tests), `docs/` (guides; each opens with its rules for agents).
