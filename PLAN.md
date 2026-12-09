# PLAN - 0.16.1: plain wording in the merge guide

Goal: a docs-only wording patch. One sentence in `docs/MERGE.md` described the
ComfyUI merge node's save step with a workflow-mode term; it now says plainly that
the step is inactive by default. No command, flag, preset, workflow or file format
changes. Public commands, flags, file formats, presets, prompts,
settings and model choices stay; a contract change is additive (Asset Forge reads the
`image-stack.ps1` parameter block as text, names only, and the closing JSON line of
each tool).

Evidence format: `cmd:<command> @ <sha> exit=<n>`. A row is `complete` only with it.
Earlier plans (U01-U27, 0.14.0 to 0.15.1, and A01-A32 for 0.16.0) are in Git history and CHANGELOG.md.

## Baseline (`f83a256`, before any change)

| Measure | Value |
|---|---|
| Gate (`image-stack.ps1 verify -Json`) | 30 passed, 0 failed, 2 unverified (face-video registration, MCP surface: no backend), 131.4 s |
| `--version` / `--help` / `presets -Json` | 0.40 s / 0.53 s / 0.48 s |
| `doctor` / `capabilities` / `status` / `route` | 3.23 s / 3.23 s / 3.62 s / 3.23 s |
| `facevideo.py check` (no backend) | 28.26 s, exit 3 |
| `music.py check` (no backend) | 0.67 s, exit 3 |
| `music.py --help`, `model3d.py variants`, `facevideo.py variants` | 0.16 s / 0.17 s / 0.15 s |
| stderr on success | 0 bytes for every command above |
| Tracked files | 124 |

Upstream bar (checked 2026-12-08, primary sources): ComfyUI 0.47.0 (this machine runs
0.45.0 through SwarmUI), SwarmUI 0.9.8-Beta (unchanged), `comfyui-mcp` 0.52.206 (= pin),
the four node-pack pins are each repo's head, `actions/checkout` v7.0.1,
`actions/setup-python` v7.1.0, `actions/attest` v4.2.2 (all = pins), Python 3.15.3 /
3.14.11 / 3.13.18 (3.13 is security-only), PowerShell 7.7.0. Anima-2.9B @ `9f9cb502`
and circlestone Anima @ `1bb9a04f`: all four manifest files match by size and SHA-256.

## Ranked fixes

Ranked by cost: can destroy or corrupt a file, then wrong or untrue, then fragile,
then slow, then missing from the standard, then untidy.

| ID | Task | Status | Depends on | Verify | Evidence |
|---|---|---|---|---|---|
| A01 | `anima_dataset.py build --limit N` into an existing `--out` deletes every earlier pair whose source was cut by the limit (DS1) | complete | - | `cmd:python TESTS/test_dataset_regressions.py` | cmd:python TESTS/test_dataset_regressions.py @ c2c4f04 exit=0 |
| A02 | `image_window.py crop` overwrites `init.png`/`mask.png`/`window.json` in `--out`, the source image included when it lives there; `paste`/`sheet` save straight to the final name (IW7) | complete | - | `cmd:python TESTS/test_image_window.py` | cmd:python TESTS/test_image_window.py @ c2c4f04 exit=0 |
| A03 | `build --resume` rewrites a hand-edited non-UTF-8 caption with U+FFFD and exits 0 (DS2) | complete | - | `cmd:python TESTS/test_dataset_regressions.py` | cmd:python TESTS/test_dataset_regressions.py @ c2c4f04 exit=0 |
| A04 | `Ensure-AnimaSwarmUI.ps1` replaces a differing file it does not own (hash mismatch -> swap, multi-GB `.replaced-*`), unlike the three weight installers; `-Force` help says otherwise (EA1) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-AnimaInstall.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-AnimaInstall.ps1 @ c2c4f04 exit=0 (help and warning text; replace kept, DECISIONS 0.16.0) |
| A05 | `Ensure-AnimaSwarmUI.ps1 -SwarmUIRoot X` rewrites the install record with only X; the 3D/music/face-video installers then target X (EA5) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-AnimaInstall.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-AnimaInstall.ps1 @ c2c4f04 exit=0 |
| A06 | `model-install-lib.ps1` adopts or deletes a `<dest>.part` it cannot prove it wrote (a browser download of the same name) (I7) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-ModelInstall.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-ModelInstall.ps1 @ c2c4f04 exit=0 |
| A07 | `merge_anima.py` never checks donor dtypes: an fp8 donor is blended as raw values (MG10) | complete | - | `cmd:python TESTS/test_merge.py` | cmd:python TESTS/test_merge.py @ c2c4f04 exit=0 (ComfyUI python, torch) |
| A08 | `mirror-lib.ps1` leaves `<dest>.staging-<guid>` behind when the copy or move throws (I6) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Mirror.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Mirror.ps1 @ c2c4f04 exit=0 |
| A09 | `model-install-lib.ps1` downloads the whole file again after a clean (not resumed) download fails its hash (I2) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-ModelInstall.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-ModelInstall.ps1 @ c2c4f04 exit=0 |
| A10 | `presets/anima-manifest.json` still points at mutable `resolve/main`: pin the two verified commits (I3) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-AnimaInstall.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-AnimaInstall.ps1 @ c2c4f04 exit=0 |
| A11 | `Install-Tagger.ps1`: unpinned, no SHA-256, no `-WhatIf`, no resume, failure is a throw; move it onto `Install-ModelFile` like the other installers (I4) | complete | A09 | `cmd:python TESTS/test_installers.py` | cmd:python TESTS/test_installers.py @ c2c4f04 exit=0; `Install-Tagger.ps1 -Force` on the 4 installed files: all verified by SHA-256, exit 0 |
| A12 | `build` that exports nothing (empty folder, `--min-side` above every image) exits 0 (DS5) | complete | - | `cmd:python TESTS/test_dataset_regressions.py` | cmd:python TESTS/test_dataset_regressions.py @ c2c4f04 exit=0 |
| A13 | `inspect` hides near-duplicates between two different exact-duplicate groups (DS6) | complete | - | `cmd:python TESTS/test_dataset_regressions.py` | cmd:python TESTS/test_dataset_regressions.py @ c2c4f04 exit=0 |
| A14 | `image_window.py sheet --image` accepts an image of another size and draws a wrong preview (IW8) | complete | - | `cmd:python TESTS/test_image_window.py` | cmd:python TESTS/test_image_window.py @ c2c4f04 exit=0 |
| A15 | Failure contract gaps: `facevideo.py` usage errors end without JSON; `model3d.py` conversion errors end without JSON; `music.py`/`model3d.py` print the orphaned-backend notice on stderr of a successful run | complete | - | `cmd:python TESTS/test_facevideo.py` | cmd:python TESTS/test_facevideo.py @ c2c4f04 exit=0 (backend up; offline run exit=3 = live part unverified) |
| A16 | `--zip` crashes on a source with an mtime before 1980 and leaves `X.zip.part` (DS3) | complete | - | `cmd:python TESTS/test_dataset_regressions.py` | cmd:python TESTS/test_dataset_regressions.py @ c2c4f04 exit=0 |
| A17 | `validate` on a corrupt zip dies with `zlib.error` instead of FAIL exit 2; the zip handle leaks (DS4) | complete | - | `cmd:python TESTS/test_dataset_regressions.py` | cmd:python TESTS/test_dataset_regressions.py @ c2c4f04 exit=0 |
| A18 | `image_window.py` dies with a raw `DecompressionBombError` on a 16k x 16k image, the size the tool is for (IW9) | complete | - | `cmd:python TESTS/test_image_window.py` | cmd:python TESTS/test_image_window.py @ c2c4f04 exit=0 |
| A19 | `merge_anima.py`: `--help` needs torch, `--weights "0.5,"` is a traceback, a new `--out` folder is not created (MG11) | complete | - | `cmd:python TESTS/test_merge.py` | cmd:python TESTS/test_merge.py @ c2c4f04 exit=0 |
| A20 | `image-stack.ps1 generate -Width abc -Json` is a raw PowerShell binding error with no JSON line and no example | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1 @ c2c4f04 exit=0; cmd:python TESTS/test_repo_contract.py @ c2c4f04 exit=0 (every parameter keeps its [type] for Asset Forge) |
| A21 | `py-launch.ps1` runs the Microsoft Store `python` stub and exits 0 when no interpreter started (I8) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1 @ c2c4f04 exit=0 |
| A22 | `validate-lock.py` decodes `gh` output with the locale codepage (I9); `check_deps.py` fails on a BOM and dies on bad TOML (I10) | complete | - | `cmd:python TOOLS/check_deps.py --self-test` | cmd:python TOOLS/check_deps.py --self-test @ c2c4f04 exit=0; validate-lock LOCK PASS under cp1252 |
| A23 | `facevideo.py` carries its own copy of backend discovery, download and arguments: sequential port probe, no orphan skip, `.part`-less download, no `ForgeParser`. Move it onto the shared `music.py`/`model3d.py` helpers and add an offline CLI test against the backend stub | complete | A15 | `cmd:python TESTS/test_facevideo.py` | cmd:python TESTS/test_facevideo.py @ c2c4f04 exit=0 (backend up); live `facevideo.py pose` 81 frames 768x768 in 6.0 s, overlay frames opened, stderr 0 bytes |
| A24 | `build_release.py` leaves `.second` in `release/` when the reproducibility check fails (I11); `model3d.py repair_glb_vectors` rewrites the `.glb` in place | complete | - | `cmd:python TESTS/test_release_build.py` | cmd:python TESTS/test_release_build.py @ c2c4f04 exit=0; cmd:python TESTS/test_model3d.py @ c2c4f04 exit=0 |
| A25 | `facevideo.py check` with no backend takes 28.3 s (music: 0.67 s) | complete | A23 | `cmd:python TOOLS/facevideo.py check` | cmd:python TOOLS/facevideo.py check @ c2c4f04 exit=3 (no backend): 28.26 s -> 1.15-2.85 s over 8 runs |
| A26 | `doctor`/`capabilities`/`route` take 3.2 s: node-pack git state and `git --version` are run uncached for every pack and every pass | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-NodePackState.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-NodePackState.ps1 @ c2c4f04 exit=0; doctor git processes 32 -> 13, median 4.10 s -> 2.79 s (5+5 interleaved), JSON identical |
| A27 | `image_window.py` copies the whole image once per take in `sheet`/`paste` (0.8 GB per take at 16k) | complete | A02 | `cmd:python TESTS/test_image_window.py` | cmd:python TESTS/test_image_window.py @ c2c4f04 exit=0; sheet 4 takes on 144 MP 0.85 s -> 0.51 s |
| A28 | CI: Python 3.13 is security-only and 3.15 is released; add a 3.15 job (required `test` name stays) | complete | - | `file:.github/workflows/ci.yml` | cmd:gh pr checks 66 @ 7f4c425 exit=0 (test, test-python-314, test-python-315 pass; CI on main @ 787bdbe success) |
| A29 | Dead code and comment drift: `Get-UabsPackRoot`, unused `-Frontend/-Root`, `import re` in `check_deps.py`, header lists in `py-launch.ps1`/`model-install-lib.ps1`, "kept as a backup" message | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-PsSyntax.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-PsSyntax.ps1 @ c2c4f04 exit=0 |
| A30 | Docs, VERSION 0.16.0, CHANGELOG, STATE, DECISIONS, QUALITY | complete | A01-A29 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Release.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Release.ps1 @ 23837a3 exit=0; quality_record.py check: current |
| A31 | Verifier pass and full gate on the final tree | complete | A30 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/image-stack.ps1 verify -Json` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/image-stack.ps1 verify -Json @ 19ae23a exit=0 (32 passed, 0 failed, 0 unverified, backend up); verifier PASS, its one finding (NaN/Infinity accepted) fixed in 19ae23a; live: integration_live, MCP workflow, integration_music, facevideo pose all exit 0 |
| A32 | Release v0.16.0: PR, `test` green, squash merge, tag, release workflow, asset hashes and attestation, alerts 0, checkout on the tag, doctor | complete | A31 | `cmd:gh release verify v0.16.0` | cmd:gh release verify v0.16.0 @ 787bdbe exit=0; PR #66 squash-merged as 787bdbe, release-verify run success, local `build_release.py v0.16.0` zip sha256 48a4d78d = published SHA256SUMS, `gh attestation verify` exit=0, Dependabot/code-scanning/secret-scanning open alerts 0, checkout on v0.16.0, `comfy-forge doctor` health.ok |

Not fixed, recorded: `Install-3DModels.ps1 -Set trellis2` also fetches the pixal3d
multiview model (design question, not a defect); `New-Item`/`Move-Item` with `[` `]`
in a parent path on PS 5.1 (unreproduced); `--dtype fp16` overflow on large weights
(no evidence such weights exist).

## Decisions

Findings, with where they were seen (`file:line` at `f83a256`) and how each was proven.

- DS1 `TOOLS/anima_dataset.py:780-783` cuts `images` before entries are built; `prune_stale` (`:1136`, called `:1928`) then treats every cut pair as a removed source. Repro: 6 pairs built, rerun `--force --limit 2` -> exit 0, 2 PNGs left.
- IW7 `TOOLS/image_window.py:125-132` saves `init.png`, `mask.png`, `window.json` with no `free_path`. Repro: `crop --image dir/init.png --out dir` -> exit 0, source shrank 512x512 -> 128x128.
- DS2 `anima_dataset.py:286-290,436,943-946,1085`: `kept_caption` decodes with `errors="replace"` and the resumed text is written back. Repro: cp1252 `caf\xe9` -> `caf\xef\xbf\xbd`, exit 0.
- EA1 `TOOLS/Ensure-AnimaSwarmUI.ps1:361-398` passes an existing differing file to `Install-ModelFile`; the three `Install-*Models.ps1` warn and keep it (`Install-3DModels.ps1:118-125`). Read.
- EA5 `Ensure-AnimaSwarmUI.ps1:477,564-574`: an explicit root replaces `$found.SwarmUI` and the state file is written from it. Read.
- I7 `TOOLS/model-install-lib.ps1:352-359` moves `<dest>.part` into staging or deletes it. Read.
- MG10 `TOOLS/merge_anima.py:357-359` checks only the base dtype; `merge_key` (`:141-146`) casts every donor to float32. Read.
- I6 `TOOLS/mirror-lib.ps1:101-107`: the catch at `:165` removes only `$dst`. Read.
- I2 `model-install-lib.ps1:403-416`: attempt 2 re-downloads even when attempt 1 was not resumed. Read.
- I3 `presets/anima-manifest.json:11,21,32,42` `resolve/main`. HF API: both commits above serve the manifest's size and LFS SHA-256 for all four files.
- I4 `TOOLS/Install-Tagger.ps1:67` `resolve/main`, `:75` throw, size/header check only. Read.
- DS5 `anima_dataset.py:1984-1989`. Repro: empty `--images` -> exit 0; `--min-side 5000` -> exit 0.
- DS6 `anima_dataset.py:1446` hides any pair whose two members are both in some exact group. Repro: {A1,A2},{B1,B2},C1 with A~B~C at distance 0 -> only C pairs reported, no A-B pair.
- IW8 `image_window.py:206-212` no size check (paste has one at `:176`). Repro: 120x120 `--image` for a 512x512 window -> exit 0.
- DS3 `anima_dataset.py:1081-1082` copies the source mtime, `export_zip` `:1336`. Repro: epoch-0 mtimes -> `ValueError: ZIP does not support timestamps before 1980`, exit 1, traceback.
- DS4 `anima_dataset.py:1547-1549,1571,1594,1638`. Repro: one flipped byte in a member -> `zlib.error`, traceback.
- IW9 `image_window.py:271` catches `OSError, ValueError, KeyError`. Repro: 16400x16400 PNG -> `PIL.Image.DecompressionBombError` traceback.
- MG11 `merge_anima.py:24` imports torch at module load (`--help` -> `ModuleNotFoundError` without torch, seen); `:307` `float(w)` on `"0.5,"`; `:227` opens a temp file in a folder never created. Read except `--help`.
- A20 `image-stack.ps1:72-131` typed `[int]`/`[double]` params. Repro: `generate -Prompt x -Width abc -Json` -> `ParameterArgumentTransformationError`, no JSON.
- I8 `TOOLS/py-launch.ps1:40-44,66`; I9 `TOOLS/validate-lock.py:37` `text=True`; I10 `TOOLS/check_deps.py:29,45`; I11 `TOOLS/build_release.py:92-95`. Read.
- FV `TOOLS/facevideo.py`: `resolve_backend` probes ports one by one with no orphan skip; `download()` writes the final name; `cmd_generate` returns 2 on `UsageError` without JSON. Measured: `check` 28.26 s vs `music.py check` 0.67 s with no backend.
- Doctor `TOOLS/node-pack-lib.ps1`: `Get-NodePackState` runs `git --version`, `remote get-url`, `rev-parse HEAD`, `status --porcelain` per pack per call; `Get-CapabilitiesReport` reaches it twice (lanes, then `Get-Health` drift). Measured ~0.83 s per pass.

## 0.16.1: plain wording

| ID | Task | Status | Depends on | Verify | Evidence |
|---|---|---|---|---|---|
| B01 | Wording scan over the agent-facing prose (`AGENTS.md`, `presets/` and `docs/` guides, README) and one plain-language fix in `docs/MERGE.md`; standard PowerShell flag lines, preset data and workflow files unchanged | complete | - | `scan: red-list words over 20 prose files, excluding the standard PowerShell flag lines` | 0 hits after the fix @ 91ba939 exit=0 (standard flag lines matched and excluded: 67) |
| B02 | Full gate with a backend up, plus doctor | complete | B01 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 verify -Json` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 verify -Json @ 91ba939 exit=0 (failures [], unverified [], skipped []); doctor health.ok true, version 0.16.1 |
| B03 | Release v0.16.1: PR, `test` green, squash merge, tag, release workflow, asset hashes and attestation, alerts 0, checkout on the tag, doctor | complete | B02 | `cmd:gh release verify v0.16.1` | cmd:gh release verify v0.16.1 @ f993b41 exit=0; PR #68 squash-merged as f993b41, release-verify run success, local `build_release.py v0.16.1` zip sha256 761a0805 = published SHA256SUMS (RECEIPT differs only by builder Python), `gh attestation verify` exit=0, Dependabot/code-scanning/secret-scanning open alerts 0, checkout on v0.16.1, doctor health.ok |
