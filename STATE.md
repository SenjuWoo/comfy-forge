# STATE

**Version** - 0.18.4 (`VERSION`; the top `CHANGELOG.md` heading and the release tag
must match, `TESTS/Test-Release.ps1`).

**Goal** - the generative lane for an agent that writes only text and code: prompt to
image, to game-ready 3D model, to song, to a moving portrait, through a local SwarmUI/ComfyUI, with no
window or manual server start, and a clean hand-off to Asset Forge. It also keeps
that stack installed, merges checkpoints, and prepares LoRA datasets. No training,
no upload.

**NEXT ACTION** - after the v0.18.4 release: the open `PLAN.md` rows (O01-O03, O05, O08), each of
which needs the operator (a clean machine, downloads, a render pass or a design decision).

**0.18.4** - SwarmUI 0.9.8.4 at 786a93a5 (from 76a1f293: alpha on init images for alpha-capable
models, alpha in the masked recomposite step); ComfyUI stays on the 0.49.3 stable tag (still the newest).
Proven with the backend up: `test_nodepack_compat.py`, `image-stack.ps1 verify -Json` 33 of 33,
`integration_live.py` (woomixAnima v1.80, 512x512, looked at), `integration_music.py` (`aio`, same
seed identical) and `generate -InitImage -Mask` (looked at; mean pixel difference 0 outside the mask).

**0.18.3** - SwarmUI 0.9.8.4 at 76a1f293 and its ComfyUI on the 0.49.3 stable tag (the
checkout is back on a tag: `update.py --stable` left `backup_branch_2026-12-18_19_11_29`).
Proven with the backend up: `test_nodepack_compat.py`, `image-stack.ps1 verify -Json` 33 of 33,
`integration_live.py` (woomixAnima v1.80, 512x512, looked at) and `integration_music.py`
(`aio`, same seed identical). AGENTS.md carries the learning-loop rule.

**0.18.2** - the two Node.js hints 0.18.1 missed (`doctor` and the MCP lane's fix text) now say
22.14 or newer, as the README does; `TESTS/test_repo_contract.py` holds them to one minimum.

**0.18.1** - `comfyui-mcp` 0.52.214 (from 0.52.206) and `upstreams.json`, the declaration the
update watch reads. Proven with the backend up: `test_mcp_handshake.py` (initialize, the compact
meta-tools, a live `get_system_stats`) and the full gate. No render was run for this patch. The
maintainer PC's ComfyUI checkout is no longer on the 0.49.2 tag: it was moved to master
(c6350a8, which reports 0.49.0) outside comfy-forge; the 0.18.1 gate ran on that checkout
(`PLAN.md` O08). 0.18.3 put it back on a stable tag (0.49.3).

**Last known-good** - v0.18.2 (2026-12-18, merge commit 90c891e). `test`, CI and CodeQL are green on
the PR head and on the merge commit. release-verify published the zip with `SHA256SUMS`, `MANIFEST.json` and
`RECEIPT.json`; the downloaded assets match `SHA256SUMS`, the local `build_release.py v0.18.2` hash matches
the published one (9a9909b8...), and `gh attestation verify` passes (ref refs/tags/v0.18.2). Dependabot,
code-scanning and secret-scanning alerts are 0. `comfy-forge --version` reports 0.18.2 and `doctor` reports
`health.ok`; with node and npx off PATH, `doctor` and the MCP lane say "install Node.js 22.14 or newer".
The renders and the live layer below are the v0.18.0 evidence (merge commit 86b3bfb), on SwarmUI 0.9.8.4
at de0539df with its bundled ComfyUI 0.49.2 (torch 2.14.1+cu130). That evidence is
recorded in `PLAN.md`'s header and `QUALITY.md`: the full gate was run with the backend up, the
live layer ran (`integration_live.py`, `test_mcp_handshake.py --workflow`,
`integration_music.py` for `flash` and `aio`), and one render per new model (Anima
aesthetic-v1.1 and turbo-v1.2b, Z-Image Turbo int8, FLUX.3 Klein bf16) was opened and looked at.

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
- Python 3.15 outside CI (no local 3.15; the `test-python-315` job is its only run).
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
