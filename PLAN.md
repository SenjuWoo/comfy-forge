# PLAN - 0.14.0: owner upgrade

Goal: comfy-forge at the forge standard and above it - correct, current, fast, lean,
easy for the next model to continue. Fixes only where a defect or a measured gap was
found. Public commands, flags, file formats, presets, prompts, settings and model
choices stay; every change to a contract is additive (Asset Forge reads the
`image-stack.ps1` parameter block as text and the closing JSON line of each tool).

Evidence format: `cmd:<command> @ <sha> exit=<n>`. A row is `complete` only with it.
Earlier plans (0.11.2 to 0.13.0) are in Git history and CHANGELOG.md.

## Baseline (`267891b`, before any change)

| Measure | Value |
|---|---|
| Gate (`TOOLS/preflight.ps1`) | 27 passed, 0 failed, 1 unverified (MCP surface, no backend), 170.1 s |
| `image-stack.ps1 --help` / `--version` | 0.44 s / 0.32 s |
| `doctor` / `capabilities` / `status` | 5.88 s / 5.94 s / 4.94 s |
| `music.py --help` / `model3d.py --help` | 0.17 s / 0.18 s |
| `anima_dataset.py --help` / `image_window.py --help` | 0.14 s / 0.14 s |
| stderr on success | 0 bytes for every verb measured; `music.py generate` / `model3d.py generate` write warnings there |
| Tracked files | 107 files, 2,955,224 bytes |
| Workspace | 396.9 MB (393.4 MB is ignored `out/` renders) |
| Agent docs | AGENTS.md 10,239 B, README 27,424 B, STATE 17,262 B, PLAN 13,043 B, CHANGELOG 86,226 B |
| Release v0.13.0 | no assets, no checksums, no attestation |

## Ranked fixes

Ranked by cost: can destroy or corrupt a file, then wrong or untrue, then fragile,
then slow, then missing from the standard, then untidy.

| ID | Task | Status | Depends on | Verify | Evidence |
|---|---|---|---|---|---|
| U01 | Dataset build can overwrite or delete source and output files with exit 0: `--out` equal to `--images` by letter case, `--out` inside `--images`, `prune_stale` deleting the pair just written, two images mapped to one output name, `--zip` replacing a file that is not ours (D1-D5, D18) | complete | - | `cmd:python TESTS/test_dataset_regressions.py` | cmd:python TESTS/test_dataset_regressions.py @ fde5fa7 exit=0 |
| U02 | Dataset reports success for output that is wrong: a failed write stays `ok` and the zip is "verified", truncated JPEG exported and validated, the kept duplicate is the one with an empty caption, `@_@` turned into an artist tag, `--resume` rewrites hand edits and raises false conflicts, a manifest without `settings` mixes settings, `trigger.*` images break the archive (D4, D6, D8-D11, D16, D19, D20) | complete | U01 | `cmd:python TESTS/test_dataset_regressions.py` | cmd:python TESTS/test_dataset_regressions.py @ fde5fa7 exit=0 |
| U03 | `image_window.py paste` drops transparency, ignores EXIF orientation, and crashes on `--columns 0` (D12, D23, D26) | complete | - | `cmd:python TESTS/test_image_window.py` | cmd:python TESTS/test_image_window.py @ fde5fa7 exit=0 |
| U04 | Two `generate`/`start` calls at once both launch a backend: no lock around the start (I1) | complete | - | `cmd:python TESTS/test_generate.py` | cmd:python TESTS/test_generate.py @ fde5fa7 exit=0 (two starts at once: one launch, both exit 0) |
| U05 | A download that fails midway leaves a truncated image, song or `.glb` under its final name; `model3d --game-ready` overwrote an existing game-ready file (I2, M2) | complete | - | `cmd:python TESTS/test_music.py` | cmd:python TESTS/test_music.py @ fde5fa7 exit=0 |
| U06 | Failure contract: a bad verb or flag is a raw PowerShell binding error; `-Json` / `--json` runs end without JSON on failure; `music.py` and `model3d.py` print warnings to stderr on success; `game-ready.ps1` throws; the dataset tool dies with a traceback when onnxruntime is missing; `dataset.ps1` dies when the caller redirects stderr. Every failure names the fault and one working example, and a JSON run always ends with one JSON document carrying `ok` (I3, I4, M1, M3, D7, D14, D15) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1 @ fde5fa7 exit=0 |
| U07 | `presets -Json` and `mcp -Json` ignore `-Json`; `start`/`stop`/`status` have no JSON form (I5) | complete | U06 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1 @ fde5fa7 exit=0 |
| U08 | `doctor` gives lanes but no verdict: add `health` (`ok`, problems split by cause - toolchain, discovery, payload - each with the fix) and per-lane `guide`, `keywords`, `avoid`; new `route -Prompt` answers "which command for this job" as JSON (I6) | complete | U06 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1 @ fde5fa7 exit=0 |
| U09 | `doctor` takes 5.9 s: torch is imported twice to answer "is it installed", ports are probed once per section (I7) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-CliSurface.ps1 @ fde5fa7 exit=0; doctor 5.88 s -> 2.0 s, status 4.94 s -> 2.4 s |
| U10 | Gate: three hand-kept check lists (preflight, `ci.yml`, `release-verify.yml`) that drift (the lock self-test runs in CI only), serial 170 s, JSON only through an environment variable, no `failures` list, no quick mode, hardcoded `powershell`. One table in `preflight.ps1`, run in parallel, `-Quick`, `-Json` with `failures`, `verify` verb; CI runs the same script on Python 3.13 and 3.14 (G1-G4) | complete | - | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/preflight.ps1 -AllowUnverified` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/preflight.ps1 -AllowUnverified @ fde5fa7 exit=0; 31 checks, 170 s -> 59 s idle (95 s with other sessions loading the machine) |
| U11 | The `comfyui-mcp` version is written in the CLI, the lock, tests and README with nothing holding them together; the lock's SwarmUI version matches no upstream tag (I8, L1) | complete | U10 | `cmd:python TESTS/test_repo_contract.py` | cmd:python TESTS/test_repo_contract.py @ fde5fa7 exit=0 |
| U12 | Tagger and weight installers accept damaged files as present; findings of the installer/merge audit (D21, audit B) | complete | - | `cmd:python TESTS/test_installers.py` | cmd:python TESTS/test_installers.py @ fde5fa7 exit=0 |
| U13 | Dataset tool: read-only sources make output that cannot be refreshed; manifest, review file and zip written in place; skipped subfolders not reported; tagger weights hashed on every run; slow imports; docs and help drift (D13, D17, D22, D24, D25, D27-D29) | complete | U02 | `cmd:python TESTS/test_dataset_pipeline.py` | cmd:python TESTS/test_dataset_pipeline.py @ fde5fa7 exit=0 |
| U14 | Release is not reproducible evidence: no archive, checksums, manifest, receipt or attestation. `TOOLS/build_release.py` builds the archive twice and compares; a `release` workflow attests and publishes it (R1) | complete | U10 | `cmd:python TESTS/test_release_build.py` | cmd:python TESTS/test_release_build.py @ fde5fa7 exit=0 |
| U15 | Forge standard files missing: `SECURITY.md`, `DECISIONS.md`, `uabs-companion.json`, `.gitattributes`, `lessons/` (R2) | complete | - | `cmd:python TESTS/test_repo_contract.py` | cmd:python TESTS/test_repo_contract.py @ fde5fa7 exit=0 |
| U16 | Docs untrue or stale: STATE NEXT ACTION still at 0.11.2, MAINTAINERS verb list, TESTING fast-layer list, UPDATING example tag, DATASET exit codes and the ONNX Runtime claim; STATE and PLAN carry history that belongs to Git. Rewrite to current state; AGENTS.md covers the new contract without growing (X1) | complete | U01-U15 | `cmd:python TESTS/test_repo_contract.py` | cmd:python TESTS/test_repo_contract.py @ fde5fa7 exit=0 |
| U17 | Version 0.14.0: VERSION, CHANGELOG, STATE | complete | U16 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Release.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TESTS/Test-Release.ps1 @ fde5fa7 exit=0 |
| U18 | Live layer: backend started headless, one image looked at, `integration_live.py`, MCP handshake, music and 3D checks, game-ready hand-off and one real Asset Forge `comfy-generate` job against Asset Forge 0.11.0, full gate ELIGIBLE, backend stopped | complete | U17 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/preflight.ps1` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/preflight.ps1 @ fde5fa7 exit=0; 31 passed, 0 failed, 0 unverified, RELEASE: ELIGIBLE with a backend the tool started headless (43 s). Live: generate 1024x1024 opened and looked at; integration_live.py --checkpoint woomixAnima_v180 PASS; test_mcp_handshake.py --workflow PASS; integration_music.py PASS; model3d generate --prompt --game-ready 699,112 -> 17,000 triangles (concept picture looked at, mesh not rendered); Asset Forge 0.11.0 comfy-generate job exit 0, picture looked at; backend stopped |
| U19 | PR, `test` green on the head, squash merge, tag `v0.14.0` on the merge commit, release workflow green, asset hashes and attestation verified, alerts 0, local install on the tag, `comfy-forge doctor` | complete | U18 | `cmd:gh release verify v0.14.0` | cmd:gh pr checks 58 @ 7778e3e exit=0 (test, test-python-314, CodeQL green); squash merge 2624ba5; tag v0.14.0 = 2624ba5; release-verify @ 2624ba5 success; ci on main @ 2624ba5 success; cmd:gh attestation verify comfy-forge-0.14.0.zip -R SenjuWoo/comfy-forge exit=0; cmd:sha256sum -c SHA256SUMS exit=0 on the downloaded assets; a local rebuild of the tag gives the published archive hash faa9f9b2...4e85 (different git and Python than CI); release immutable; Dependabot, code-scanning, secret-scanning alerts 0 open; checkout on main, doctor health.ok true |
| U20 | Lessons: orphaned SwarmUI ComfyUI backend skipped by discovery and reported by status/doctor; companion manifest kind release_zip | complete | U19 | `cmd:python TESTS/test_music.py` | cmd:python TESTS/test_music.py exit=0 @ b3ba1f0 plus this change (test_orphaned_backend: detached stub reported, live stub not, discovery takes the live one); doctor on this machine listed a real orphan on 7822 under backend.orphaned; bundle companion_registry.py --verify accepts the manifest |
| U21 | v0.14.1: PR, `test` green, squash merge, tag on the merge commit, release workflow green, asset hashes and attestation verified, alerts 0 | complete | U20 | `cmd:gh release verify v0.14.1` | cmd:gh release verify v0.14.1 @ 363ee69 exit=0; PR #60 squash merge 363ee69 = tag v0.14.1; ci and CodeQL green @ 363ee69, alerts 0; cmd:sha256sum -c SHA256SUMS exit=0 on the downloaded assets; cmd:gh attestation verify comfy-forge-0.14.1.zip -R SenjuWoo/comfy-forge exit=0; local gate preflight -AllowUnverified @ 363ee69 exit=0 (30 passed, 0 failed, 1 unverified MCP surface, no backend) |
| U22 | Face-video Phase 0 (kill criterion): pin ComfyUI-Sapiens2 @ 50900030 and ComfyUI-SYSTMS-Pose @ ccf6f4b in the lock, install sapiens2-pose-0.4b (HF @ 73572e12, SHA-256 f1b7b0e5...29106) through the staged transaction, run upstream workflows 03 (FaceFX) and 01 (keypose morph) on a real Anima portrait; stop with a recorded dead end if the dots do not track | complete | - | `cmd:python TESTS/test_facevideo.py` | cmd:python TESTS/test_facevideo.py @ 80ec710 exit=0; upstream engine tests 18/18 under the ComfyUI python; FaceBank mean_conf=0.891 on the test portrait; overlay frames inspected at f0/morph segments/FaceFX mid-cycle: iris rings, lids, brows, nose, lips and ear dots on the features, so the criterion passed and no 1B checkpoint or video weights were downloaded for Phase 0. One converter trap found and pinned: autogrow images as a nested dict are silently dropped (poses=0, frozen morph); flat dotted keys work |
| U23 | Face-video Phase 1: workflow 04 Wan 2.2 VACE FP8 at 512x704 on the RTX 4080 SUPER (Comfy-Org repackaged experts @ 5df3a4a3, umt5/VAE @ d6258323), record VRAM, time, identity and prompt_hint survival; no LTX/MiniMax weights | complete | U22 | `cmd:python TOOLS/facevideo.py check --variant all` | cmd:python TOOLS/facevideo.py check --variant all @ 80ec710 exit=0; render 512x704, 81 frames at 16 fps: 106 s wall including model loads (95.2 s render via the tool), VRAM peak 13,880 MiB sampled every 5 s; identity held (same character/composition), the eyebrow_wave_wink template's wink lands visibly mid-cycle with the FaceFX prompt_hint appended; style drift noted (painterly grain/freckling, glossier lips) |
| U24 | Face-video Phase 2 productize only what U22/U23 proved: lock pins, `TOOLS/Install-FaceVideoModels.ps1` (pose/video sets, pinned commits, SHA-256), `TOOLS/facevideo.py` + shipped templates in `presets/facevideo/`, `facevideo` lane in capabilities/status/route, `TESTS/test_facevideo.py` in the gate, `docs/FACE-VIDEO.md`, AGENTS/README/STATE/DECISIONS updates; no 1B, LTX or MiniMax weights | complete | U23 | `cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/image-stack.ps1 verify` | cmd:powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS/image-stack.ps1 verify @ 80ec710 (32 passed, 0 failed, 0 unverified on this machine; verdict BLOCKED only on the then-uncommitted tree); live tool runs: pose 2.5 s and morph 1.5 s render waits with motion verified by frame diff, video via the tool exit=0; route -Prompt "animate this portrait face..." picks facevideo ready=true; test_nodepack_compat PASS over all 6 installed packs including both new ones; validate-lock PASS (4 pins resolve) |

| U25 | v0.15.0: PR #62, `test` green on the head, squash merge, tag `v0.15.0` on the merge commit, release workflow green, asset hashes and attestation verified, alerts 0, local checkout on the tag | complete | U24 | `cmd:gh release verify v0.15.0` | cmd:gh release verify v0.15.0 @ c39cae3 exit=0; PR #62 squash merge c39cae3 = tag v0.15.0; ci on main @ c39cae3 success; release-verify @ c39cae3 success (gate on the tagged tree, archive built twice and compared, attested, published); cmd:sha256sum -c SHA256SUMS exit=0 on the downloaded assets; cmd:gh attestation verify comfy-forge-0.15.0.zip -R SenjuWoo/comfy-forge exit=0; Dependabot, code-scanning and secret-scanning alerts 0 open; checkout on main at v0.15.0, doctor health.ok true with facevideo ready (pose, video); local gate ELIGIBLE @ 94606a0 (32 passed, 0 failed, 0 unverified) |
| U26 | Face-video photoreal verification + odd-dimension guard: run pose on three photoreal face crops (frontal, ~25 degree tilt, squinting) and video on the frontal one; refuse odd pixel dimensions in `facevideo.py check_image` (live repro: 1347x1500 and 2419x3225 crops failed inside SaveVideo libx264 only after the pose graph ran); update docs/STATE/AGENTS/QUALITY evidence; release 0.15.1 | complete | U25 | `cmd:python TESTS/test_facevideo.py` | cmd:python TESTS/test_facevideo.py @ 8ccad2c plus this change exit=0 (odd-size refusal pinned, live exit=2 on a 1161x1355 crop); photoreal pose overlays inspected frame 0 for all three crops: iris/lid/brow/nose/lip dots on the features (ear dots loose where hair hides ears); photoreal video 138.6 s, identity held, wink lands mid-cycle, skin smoothed and wink-side brow fades (recorded in docs/FACE-VIDEO.md) |

| U27 | v0.15.1: PR #64, `test` green on the head, squash merge, tag `v0.15.1` on the merge commit, release workflow green, asset hashes and attestation verified, alerts 0, local checkout on the tag | complete | U26 | `cmd:gh release verify v0.15.1` | cmd:gh release verify v0.15.1 @ 09df700 exit=0; PR #64 squash merge 09df700 = tag v0.15.1; ci on main @ 09df700 success; release-verify @ 09df700 success (gate on the tagged tree, archive built twice and compared, attested, published); cmd:sha256sum -c SHA256SUMS exit=0 on the downloaded assets; cmd:gh attestation verify comfy-forge-0.15.1.zip -R SenjuWoo/comfy-forge exit=0; Dependabot, code-scanning and secret-scanning alerts 0 open; local gate ELIGIBLE @ cb007a5 (32 passed, 0 failed, 0 unverified) |

Done on the operator's word (2026-12-03): merged branch `release/0.11.3` deleted, "delete branch on merge" and immutable releases turned on. `out/` holds 393 MB of
local renders: reported only, never pruned by a tool.

## Decisions

Findings, with where they were seen (`file:line` at `267891b`).

Image CLI (I):
- I1 `TOOLS/image-stack.ps1:376` `Start-Backend`: probe, then launch, with no lock; two callers both see "nothing answers".
- I2 `TOOLS/image-stack.ps1:1448`: `Invoke-WebRequest -OutFile $file` writes the final name directly.
- I3 `TOOLS/image-stack.ps1:62`: `ValidateSet` on the verb and no catch-all parameter: a typo is a ParameterBindingException with no example.
- I4 `TOOLS/image-stack.ps1:147` `Fail`: text only; a `-Json` caller gets no JSON on failure.
- I5 `TOOLS/image-stack.ps1:1175` `Show-Presets`, `:1651` `mcp`: human text whatever `-Json` says.
- I6 `TOOLS/image-stack.ps1:702` `Show-Capabilities`: lanes only, no overall verdict, no routing.
- I7 `TOOLS/image-stack.ps1:1002` `Test-PythonDeps`: runs `import torch, safetensors, numpy` (1.9 s) per call, called twice.
- I8 `TOOLS/image-stack.ps1:1642`: `comfyui-mcp@0.52.206` hardcoded beside `config/dependencies.lock.json`.

Music and 3D (M):
- M1 `TOOLS/music.py:553` `warn`: stderr during a successful `generate`; no JSON on failure (`:816`).
- M2 `TOOLS/music.py:631`, `TOOLS/model3d.py:673`, `:807`: downloads written under the final name; `model3d.py:710` `game_ready` replaced an existing file.
- M3 `TOOLS/game-ready.ps1:27-38`: `throw`, so the caller sees a PowerShell error record.

Gate and CI (G):
- G1 `TOOLS/preflight.ps1:48` onward and `.github/workflows/ci.yml:33-144`: the same list kept by hand twice; `ci.yml:125` (lock self-test) is not in preflight.
- G2 `TOOLS/preflight.ps1:42,48`: `powershell` by name; a PowerShell 7 host still spawns 5.1.
- G3 `TOOLS/preflight.ps1:45`: machine output only via `COMFY_PREFLIGHT_JSON`, no failures list.
- G4 `.github/workflows/ci.yml:22`: Python 3.13 only (security-only since October); the machines that run this use 3.14.

Lock (L):
- L1 `config/dependencies.lock.json:8`: `"swarmui": "0.9.8.4"` matches no upstream tag; it is what the install reports. Kept, labelled as observed.

Release and repository (R):
- R1 release `v0.13.0`: zero assets; `release-verify.yml` checks the tag but publishes nothing.
- R2 repository root: no `SECURITY.md`, `DECISIONS.md`, `uabs-companion.json`, `.gitattributes`, `lessons/`.

Docs (X):
- X1 `STATE.md:10`, `docs/UPDATING.md:16`, `docs/MAINTAINERS.md`, `docs/TESTING.md`, `docs/DATASET.md:54`.

Dataset and image window (D), from the dataset audit, each reproduced before the fix:
- D1 `TOOLS/anima_dataset.py:1417` out vs images compared as strings. D2 `:434` out inside images. D3 `:875` prune removes current files. D4 `:853` failed write stays `ok`. D5 `:456` two images, one output name. D6 `:463`, `:1257` `verify()` passes a truncated JPEG. D7 `:104` onnxruntime import before the weights check. D8 `:1021` `trigger.*` collides with the archive's `trigger.txt`. D9 `:614` keeper ranked before refinement. D10 `:243` `@_@`. D11 `:647` resume re-normalises. D13 `:847` `copy2` carries read-only. D15 `:1410` exit codes vs docs. D16 `:598` manifest without settings. D17 `:1460`, `:911`, `:1014` in-place writes. D18 `:1014` zip overwrite. D19 `:986` raw trigger. D20 `:780` retag note. D22 `:437` silent skip. D24 `:1426` weights hashed every run. D25 help and docs. D27 imports. D28 `:1124` bit count. D29 duplicate filtering.
- D12 `TOOLS/image_window.py:146` RGB convert. D23 `:84` EXIF. D26 `:209` zero division.
- D14 `TOOLS/py-launch.ps1:22`, `TOOLS/dataset.ps1:23`: `Stop` turns the child's first stderr line into a terminating error.
- D21 `TOOLS/Install-Tagger.ps1:37`: existing files accepted on size alone.

Installers, libraries, merge (B), from the installer audit, each reproduced before the fix:
- B1 `TOOLS/Ensure-AnimaSwarmUI.ps1:468` empty grandparent throws for a ComfyUI one level under a drive root. B4 `:392` an invalid explicit root is silently ignored. B5 `:189` `StartsWith` drops a sibling folder as nested. B10 `:319` stale hash cache never refreshed, every install re-hashes every model. B12 `:213` `Join-Path` throws on an unmounted model drive. B15 help text untrue. B20 `:361`, `:448` dead code and wrong status words.
- B2 `TOOLS/comfy-root-lib.ps1:57` (and `TOOLS/image-stack.ps1:209`): UTF-8 record read as ANSI, a non-ASCII root is lost.
- B3 `TOOLS/node-pack-lib.ps1:93`: a parked pack keeps a name ComfyUI still loads.
- B6 `TOOLS/Install-3DModels.ps1:97`, `TOOLS/Install-MusicModels.ps1:141`: no hash check, mutable `resolve/main`, stale `.part` resumed (curl exits 0 on 416). B7 `:103`, `:122` curl exit 33 never recovers. B22 `Install-MusicModels.ps1:45` renamed upstream repo.
- B8 `TOOLS/model-install-lib.ps1:122` zero-byte `id` blocks the install. B9 `:109` crash recovery orphans the old model. B11 `:125` stage folders pile up. B16 `:163` junk in the curl error text. B23 `:185` progress bar on the fallback download.
- B13 state folder created by a packaged host is redirected and invisible elsewhere (`Ensure-AnimaSwarmUI.ps1:61`, `image-stack.ps1:413`, `Install-Tagger.ps1:23`).
- B14 `TOOLS/image-stack.ps1:1130,1260,1856`: pack requirements installed unpinned; the lock's `python_requirements` and `npm_packages` are read by nothing.
- B17 `TOOLS/mirror-lib.ps1:13,73`: paths concatenated into a `cmd /c` string, English-only `fsutil` parse.
- B18 `TOOLS/validate-lock.py:112` inconclusive lookup reported as FAIL. B19 `TOOLS/check_deps.py:116` self-test leaves a temp folder. B21 `TOOLS/merge_anima.py:498,443,411` `full_checkpoint` means OR, wrong dry-run label, text path compare.

Design decisions:
- One gate script is the single list of checks; CI calls it. A check that cannot run is UNVERIFIED and blocks a release locally; CI passes `-AllowUnverified` because it has no backend or models.
- No machine-wide GPU lock here: Asset Forge holds its own lock around the jobs it sends; comfy-forge only serialises its own backend start.
- `doctor` keeps exit 0 always (Asset Forge and the bundle rely on it); the verdict is `health.ok` in the JSON.
- ComfyUI stays at the version SwarmUI bundles on the operator's machine; the lock records what was verified, not what is newest.
