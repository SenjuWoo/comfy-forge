# STATE

Latest change, 0.22.0 (2026-12-29): see the top of `CHANGELOG.md`; evidence in `QUALITY.md`. The open rows of the audit of that day are in the bundle's `PLAN.md` (T01).

**Version** - 0.22.0 (`VERSION`; the top `CHANGELOG.md` heading and the release tag
must match, `TESTS/Test-Release.ps1`).

**Goal** - the generative lane for an agent that writes only text and code: whatever the local
SwarmUI/ComfyUI can make (image, video, song, 3D model, any workflow), with no window or manual server
start, and a clean hand-off to Asset Forge. It also keeps that stack installed, merges checkpoints, and
prepares LoRA datasets. No training, no upload. No list, preset or limit in it may stop a newer model.

**NEXT ACTION** - `PLAN.md` O06 with the graphics card free: load the newer
`hades-anima-suite` in a running ComfyUI, merge and render, then pin it. The other rows need the operator (a download or a clean machine). Before new work: `lesson-inbox/`, `comfy-forge doctor`, and whether
`upstreams.json` has moved.

**Last known-good** - the newest release tag (`v0.22.0` on `265b1d9`: CI 52640853299, CodeQL 52640852232, release-verify
52641978215, zip sha256 `b5ffd2b6…`, attested, rebuilt byte-identical). What was run and seen for this version is in `QUALITY.md`.

**How to continue** - `AGENTS.md` (commands and contracts), `PLAN.md` (open rows with
their verify command), `DECISIONS.md` (why), `docs/MAINTAINERS.md` (owners, rules,
release steps). Lessons from other sessions: `lesson-inbox/` (read first, fold in, close). The installed commands (`comfy-forge`, `comfy-3d`, `comfy-music`,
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
- PowerShell 7 as the host outside CI (local runs use Windows PowerShell 5.1); Python 3.15 outside CI.
- A general video template through `workflow` (no such weights here; the Wan face video is the only video run).
- The five split ACE-Step 1.5 music variants, and the `trellis2` 3D variant (weights not installed).
- The four-way merge graph end to end in CI (needs the donor set and a GPU).
- The printed look commands on a freshly generated mesh: they were tested against stand-ins for ComfyUI and
  Asset Forge, and `eyeproof model` needs a bundle version that has it.
- Face video with the 1B Sapiens2 checkpoint, crowds or strongly tilted full-frame inputs.

**Dead ends** - sanitizing only `/` in generated names: SwarmUI already strips `/` and
`\` from the prompt part, so the failing downloads came from `[ ]` (wildcards in
Windows PowerShell 5.1 `-OutFile`/`-Destination`) and path length, not from slashes.
Verifying a SwarmUI model by whole-file SHA-256 alone: SwarmUI re-saves headers with its
metadata, so the length changes; compare `tensor_sha256` instead. Hunting a separate Comfy
Desktop or ComfyUI install: comfy-forge uses SwarmUI's bundled ComfyUI. Passing `--option value` lanes
through PowerShell parameters: `-File` binds them to the script; the lanes read the raw command line.

**Map** - `TOOLS/image-stack.ps1` (the `comfy-forge` CLI, which hands the other lanes to their
scripts), `TOOLS/*.py` lane tools (`workflow_graph.py` is the workflow-to-API converter),
`TOOLS/preflight.ps1` (the gate), `TOOLS/build_release.py` (the archive), `presets/`
(templates locked by tests), `docs/` (guides; each opens with its rules for agents).
