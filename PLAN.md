# PLAN - 0.11.2: maintainer audit (fixes, no new features)

Goal: everything comfy-forge claims is true, nothing is implemented twice, every
dependency is current, and the release is proven on its own commit. Behaviour,
names, formats and the `image-stack.ps1` parameter block (Asset Forge reads it as
text) stay as they are unless changing them is the fix.

Evidence format: `cmd:<command> @ <sha> exit=<n>`.

Baseline (before any change, `155e210`): `TOOLS/preflight.ps1` 26 passed, 0 failed,
1 unverified (MCP surface, no backend) - RELEASE: BLOCKED until the live layer runs.
GitHub: `ci` and `release-verify` green on `155e210`; Dependabot, code-scanning and
secret-scanning alerts 0 open; no open PRs or issues.

Ranked by cost: broken or untrue first, then overlap and fragile, then untidy.

| ID | Task | Status | Depends on | Verify | Evidence |
|---|---|---|---|---|---|
| F01 | An unreadable install record (`anima-swarmui.json`) crashes every verb with a PowerShell traceback, and `doctor` - documented "always exits 0" - exits 1. Read it tolerantly, say so in `status`, report it in the `capabilities`/`doctor` JSON, and make `doctor` exit 0 on any internal error (with an `error` field) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1 @ 1f3dc96 exit=0 (red before the fix: doctor exit=1, status exit=1) |
| F02 | `generate` overwrites an image and its `.json` sidecar that already exist in `-Out` under the same name (`model3d.py` and `music.py` never overwrite). Give each download a free name | complete | - | `cmd:python TESTS/test_generate.py` | cmd:python TESTS/test_generate.py @ 1f3dc96 exit=0 (red before); live: two seed-7 renders into one folder kept both files |
| F03 | `COMFY_FORGE_STATE_DIR` moves the state folder for `image-stack.ps1` only: `install` (`Ensure-AnimaSwarmUI.ps1`) and the 3D/music weight installers (`comfy-root-lib.ps1`) still read/write `%LOCALAPPDATA%`, so one run reads one install record and writes another | complete | - | `cmd:python TESTS/test_installers.py` | cmd:python TESTS/test_installers.py @ 1f3dc96 exit=0; cmd:powershell -File TESTS/Test-AnimaInstall.ps1 @ 1f3dc96 exit=0 (both red before) |
| F04 | Overlap: ComfyUI root discovery exists twice and has drifted (`image-stack.ps1` `Get-ComfyRoot` lacks the `~\ComfyUI_windows_portable\ComfyUI` candidate `comfy-root-lib.ps1` has). One candidate list in `comfy-root-lib.ps1`, used by both | complete | F03 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1 @ 1f3dc96 exit=0; test_installers static check exit=0 |
| F05 | Overlap: the Asset Forge locator exists twice (`image-stack.ps1` `Resolve-AssetForgeRoot`, `game-ready.ps1` `Resolve-AssetForge`). One function in `comfy-root-lib.ps1` | complete | F04 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1 @ 1f3dc96 exit=0; verifier: game-ready.ps1 without Asset Forge exits 1 with the named fix |
| F06 | Overlap: `music.ps1`, `model3d.ps1` and `dataset.ps1` carry the same Python-finding launcher body. One helper (`TOOLS/py-launch.ps1`), the three stay param-less entry points (the bundle registers them by path) | complete | - | `cmd:python TESTS/test_dataset_pipeline.py` | cmd:python TESTS/test_dataset_pipeline.py @ 1f3dc96 exit=0; Test-CliSurface launcher forwarding and exit 2 pass-through exit=0 |
| F07 | Fragile: `release-verify.yml` runs on the runner's default Python while `ci.yml` pins 3.13, so the tag gate can test a different interpreter than the PR gate | complete | - | `file:.github/workflows/release-verify.yml` | file:.github/workflows/release-verify.yml @ 1f3dc96 (setup-python v7.1.0, 3.13) |
| F08 | Untrue docs: STATE says last good is v0.11.0 (v0.11.1 is tagged and green), lists a fixed field report and a removed "unreachable branch" as open; `Ensure-AnimaSwarmUI.ps1` help names the old state folder; script help examples use plain `powershell -File` (refused by the default execution policy); the lock lists the npm `comfyui-mcp` under `python_packages`; WORKSPACE_OWNERSHIP repeats template lines (twice "Read-only inputs", twice "Recovery", Nexus/Skyrim text) | complete | F01-F07 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Release.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Release.ps1 @ 1f3dc96 exit=0 |
| F09 | Docs gap: no way to update comfy-forge itself or uninstall it is written down (what it puts on a machine: state folder, node packs, pip modules, model files, MCP entry) | complete | - | `file:docs/UPDATING.md` | file:docs/UPDATING.md @ 1f3dc96 |
| F10 | Version 0.11.2: VERSION, CHANGELOG, STATE, README | complete | F01-F09 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Release.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Release.ps1 @ 1f3dc96 exit=0 (0.11.2) |
| F11 | Live layer on this machine: backend started headless, `integration_live.py`, `test_mcp_handshake.py --workflow`, one `generate` opened and looked at, preflight RELEASE: ELIGIBLE, backend stopped | complete | F10 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/preflight.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/preflight.ps1 @ 1f3dc96 exit=0 (27 passed, 0 failed, 0 unverified, RELEASE: ELIGIBLE); integration_live.py --checkpoint woomixAnima_v180 PASS; test_mcp_handshake.py --workflow --checkpoint woomixAnima_v180 PASS; generate render opened and checked; music check aio ready; model3d check ready pixal3d, pixal3d-multi, idol; backend stopped |
| F12 | PR, `test` green on the head, squash, tag `v0.11.2` on the merge SHA, `release-verify` green, release, archive bytes vs blobs, alerts, local install = tagged tree, `comfy-forge doctor` | complete | F11 | `cmd:gh run list` | cmd:gh pr checks 50 @ f39c2d1 exit=0 (4/4); ci + Push on main @ c70be0c pass (3/3); tag v0.11.2 = c70be0c; release-verify @ c70be0c success; release published; source archive 104/104 files byte-identical to tagged blobs; alerts dependabot 0, code scanning 0, secret scanning 0; local checkout = v0.11.2, `comfy-forge doctor` exit 0, every lane ready |

## Decisions

- Pins are current (checked 2026-12-01): HaDeS-Anima-Suite `3c0a603` and RES4LYF
  `cb2c312` are their repositories' heads; `comfyui-mcp` 0.52.206 is npm latest;
  `actions/checkout` v7.0.1 and `actions/setup-python` v7.1.0 are latest. No bump.
- ComfyUI 0.46.0 is out upstream; the reference backend here is SwarmUI's bundled
  ComfyUI 0.45.0. The installed backend is a read-only input of this repo, so it is
  not upgraded from here; 0.46 stays UNVERIFIED until the operator updates SwarmUI.
- Left on purpose: `TESTS/workflow_to_api.py` and `model3d.template_to_api` look like
  two converters, but the shipped merge/generate workflows (frontend 1.57.6) carry no
  widget metadata in `inputs`, so they need the explicit widget table; the 3D
  templates carry it. Different input formats, not duplication.
- Left on purpose: `model3d.py` imports its backend helpers from `music.py`. That is
  reuse of one implementation, not a second one; moving it is a taste refactor.
- Left on purpose: the PowerShell and Python backend probes both exist because the
  CLIs are in two languages; they share the port list contract
  (`COMFY_FORGE_PROBE_PORTS`, 8188 + 7820-7832) and both are tested.
- Suspected, not changed: `generate` without `-Out` writes to `<repo>\out`, while
  `model3d.py`/`music.py` without `--out` write to `.\out\<lane>` under the current
  folder. Documented as such; changing a default would move files callers expect.
- Coverage: `image-stack.ps1`, `model3d.py`, the backend half of `music.py`, the
  wrappers, `game-ready.ps1`, `comfy-root-lib.ps1`, the workflows/CI and the docs
  were read line by line. `anima_dataset.py`, `merge_anima.py`, `mirror-lib.ps1`,
  `model-install-lib.ps1`, `Ensure-AnimaSwarmUI.ps1` and the weight installers were
  read at their delete/overwrite paths only (`prune_stale`, the staged publish and
  rollback) and are otherwise covered by their own suites, which pass.

## Findings (evidence)

- F01: `TOOLS/image-stack.ps1:166` `Get-Content ... | ConvertFrom-Json` unguarded.
  Reproducer: state dir with `{not json` in `anima-swarmui.json` ->
  `image-stack.ps1 doctor` exit=1, `status` exit=1 (ConvertFromJsonCommand
  ArgumentException).
- F02: `TOOLS/image-stack.ps1:1371` `Join-Path $Out (Split-Path -Leaf $rel)` then
  `Invoke-WebRequest -OutFile` and `WriteAllText(.json)`: no existence check.
- F03: `TOOLS/Ensure-AnimaSwarmUI.ps1:51-61` state root from `-StateDir` or
  `%LOCALAPPDATA%` only, and `Invoke-Install` (`image-stack.ps1:1115`) passes no
  `-StateDir`; `TOOLS/comfy-root-lib.ps1:16-29` reads `%LOCALAPPDATA%` only.
- F04: `TOOLS/image-stack.ps1:183-189` vs `TOOLS/comfy-root-lib.ps1:43-46`.
- F05: `TOOLS/image-stack.ps1:641-654` vs `TOOLS/game-ready.ps1:23-36`.
- F06: `TOOLS/music.ps1`, `TOOLS/model3d.ps1`, `TOOLS/dataset.ps1`: identical
  12-line bodies after the help block.
- F07: `.github/workflows/release-verify.yml` has no `setup-python` step.
- F08: `STATE.md` "Last good release", "Open, owned elsewhere", "Next";
  `TOOLS/Ensure-AnimaSwarmUI.ps1:16`; `.EXAMPLE` blocks in `image-stack.ps1`,
  `music.ps1`, `model3d.ps1`, `dataset.ps1`, `game-ready.ps1`;
  `config/dependencies.lock.json` `python_packages`; `WORKSPACE_OWNERSHIP.md`.
- Remote branches left from merged work (`audit-0.10.0`, `forge-0.11.0`,
  `mcp-workflow-checkpoint`, `state-0.10.0-released`): each tip was its merged PR's
  head; deleted 2026-12-01 at the operator's request.

# PLAN - 0.12.0: speed (GPU-Forge integration)

| ID | Task | Status | Depends on | Verify | Evidence |
|---|---|---|---|---|---|
| S01 | Measure where image and music time goes (cold start, warm image, warm song with and without the LM pass, GPU power and use per phase) | complete | - | `file:docs/SPEED.md` | live runs 2026-12-01 on the reference card: start 49 s; image 13-16 s at ~290 W; song 10-45 s, 3.5-9 s with `--no-audio-codes`; LM pass ~140 W / 88 % |
| S02 | `capabilities`/`doctor` `gpu` object from `gpuforge oc status` (read-only), `status` line | complete | S01 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -File TESTS/Test-CliSurface.ps1 @ 8212e55 exit=0 (in preflight); live: gpu.available true on the reference card |
| S03 | `docs/SPEED.md`, links from README, MUSIC.md, AGENTS.md; field report to Asset Forge (per-job cold start) | complete | S01 | `file:docs/SPEED.md` | file:docs/SPEED.md @ 8212e55; field report in Asset Forge's FIELD-REPORTS.md |
| S04 | 0.12.0: VERSION, CHANGELOG, STATE; preflight; PR; tag; release-verify; release | complete | S02 S03 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/preflight.ps1` | cmd:powershell -File TOOLS/preflight.ps1 @ 8212e55 tree exit=0 (27/0/0, ELIGIBLE, live backend); PR #54 checks pass; tag v0.12.0 = 8212e55, release-verify success; archive 105/105 identical; alerts 0. Also tagged the untagged v0.11.3 = 676b369 (release-verify success, archive 104/104) |

Decisions: comfy-forge does not apply GPU presets or the unlock. A preset needs an
elevation prompt per write (bad for unattended jobs) and the `ai-image` preset is ~1.5 %
over the logon preset already applied; the unlock needs Secure Boot off and reboots,
the operator's decision. The probe is read-only and optional.

# PLAN - 0.13.0: lessons from a wallpaper session

| ID | Task | Status | Depends on | Verify | Evidence |
|---|---|---|---|---|---|
| L01 | `-NegativeAppend` (keep the preset negative, add yours) | complete | - | `cmd:python TESTS/test_generate.py` | cmd:python TESTS/test_generate.py exit=0 |
| L02 | Batch files named by seed so they sort in batch order | complete | - | `cmd:python TESTS/test_generate.py` | cmd:python TESTS/test_generate.py exit=0; live 3-take batch |
| L03 | `TOOLS/image_window.py` crop / sheet / paste | complete | - | `cmd:python TESTS/test_image_window.py` | cmd:python TESTS/test_image_window.py exit=0; live round trip on a real render |
| L04 | Lessons into `docs/IMAGES.md`, neutral public wording, inbox removed | complete | - | `file:docs/IMAGES.md` | file:docs/IMAGES.md |
| L05 | 0.13.0 release (preflight, PR, tag, release-verify, release, archive, alerts, doctor) | complete | L01-L04 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/preflight.ps1` | cmd:powershell -File TOOLS/preflight.ps1 @ 44c1008 exit=0 (28/0/0, ELIGIBLE); PR #56 checks pass; tag v0.13.0 = 21d3c62, release-verify success; archive 107/107 identical; alerts 0; `comfy-forge doctor` exit 0 |
