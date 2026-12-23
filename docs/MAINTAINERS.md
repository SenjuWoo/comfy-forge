# Maintainer map

Short version: one owner per job, one source of truth per fact. If a change does
not fit one of these, it probably belongs in none of them.

## Who owns what

| Concern | File |
|---|---|
| User-facing CLI (every verb: `image-stack.ps1 --help`) | `TOOLS/image-stack.ps1` |
| Model download + frontend discovery | `TOOLS/Ensure-AnimaSwarmUI.ps1` |
| Model install transaction (stage → verify → publish → rollback) | `TOOLS/model-install-lib.ps1` |
| Any ComfyUI workflow: search, inputs, run, model fetch | `TOOLS/workflow.py`, conversion and graph edits in `TOOLS/workflow_graph.py` |
| Merge math, tensor roles, writer | `TOOLS/merge_anima.py` |
| Mirroring into ComfyUI by file identity | `TOOLS/mirror-lib.ps1` |
| Writing the MCP entry into an agent's JSON config | `TOOLS/mcp_config.py` |
| ComfyUI `models/` root for the weight installers | `TOOLS/comfy-root-lib.ps1` |
| Windows PowerShell 5.1 started from PowerShell 7 | `TOOLS/ps-env.ps1` |
| Dependency resolution (`requirements.txt` + `pyproject.toml`) | `TOOLS/check_deps.py` |
| Pinned third-party revisions | `config/dependencies.lock.json` |
| Lock validation | `TOOLS/validate-lock.py` |
| All local checks + release verdict | `TOOLS/preflight.ps1` |
| Release archive, checksums, manifest, receipt | `TOOLS/build_release.py` |
| Things written in two places stay equal; standard files exist | `TESTS/test_repo_contract.py` |
| Why it is built this way | `DECISIONS.md` |
| Live GPU proof | `TESTS/integration_live.py` |
| MCP proof | `TESTS/test_mcp_handshake.py` |

Versioning: `VERSION` is the only canonical version. `CHANGELOG.md` must have a
matching heading and `STATE.md` must name the same version — `TESTS/Test-Version.ps1`
fails otherwise.

## Rules that exist because they were violated

1. **Only diffusion tensors merge.** Encoder, VAE, adapters, `.scale_weight` and
   unknown keys are copied from the base. `tensor_role()` in `merge_anima.py` is
   the single classifier; do not add a second one.
2. **A merge may only delete the staging file it created.** Its name is unique per
   run. Never clean up `<output>.part` — that is somebody else's file.
3. **A download never overwrites a user's checkpoint without a backup**, and a
   failed publication restores the previous file.
4. **A lock pin must resolve in the repository the lock names.** `TOOLS/validate-lock.py`
   asks GitHub. This is how a ComfyUI commit was once recorded as a HaDeS pin.
5. **"The folder exists" is not installed, and "not the pinned commit" is not broken.** States are
   `locked | drift | dirty | foreign-repo | unverifiable | missing`; `Test-PackUsable` decides whether
   the pack can work. An edited, newer or foreign checkout is never moved.
6. **UNVERIFIED is not PASS.** Exit code 3 from any validator means the check
   could not run, and CI turns it into a warning rather than a green tick.
7. **The installer must not depend on helpers that may not exist.** The fallback
   path defines only `Write-UabsStep/Ok/Info/Warn/Bad`.
8. **A user's config file is never round-tripped through PowerShell 5.1's JSON
   cmdlets.** They read UTF-8 as ANSI and flatten anything nested past their
   depth limit. `mcp -Write` goes through `mcp_config.py`, which keeps a backup.
9. **A path probe never throws.** `Join-Path D:\ComfyUI` raises on a machine with
   no D: drive; candidate roots go through `Test-ComfyModelsRoot`.
10. **A list of known values is help, not a gate.** Models, samplers, languages, templates and sizes
   grow with every upstream release. Refuse only what cannot work whatever the model (a missing file, a
   path outside the folder, text where a number belongs); warn and pass on the rest, and let the backend answer.

## Full checkpoint vs diffusion-only

`merge_anima.py --report` writes a small JSON summary; `image-stack.ps1` uses
`full_checkpoint` to choose the model folder:

- `models/checkpoints` — has encoder + VAE, loadable by `CheckpointLoaderSimple`.
- `models/diffusion_models` — UNET only, needs a diffusion loader.

Putting a full checkpoint in `diffusion_models` makes it invisible to
`CheckpointLoaderSimple` while still "existing on disk".

## Verify before releasing

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 verify          # every check, one verdict
powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 verify -Quick   # while iterating; never a release verdict
```

`verify` is `TOOLS/preflight.ps1`; `-Json` ends with a `failures` list (check, file,
cause). It blocks on any UNVERIFIED check: a release is not eligible until every
check passed. That needs a backend for the MCP check, so start one first
(`image-stack.ps1 start`) and also run the live layer:

```powershell
$py = powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 python
& $py TESTS\integration_live.py
& $py TESTS\test_mcp_handshake.py --workflow
```

## Releasing

1. `VERSION`, the top `CHANGELOG.md` heading and `STATE.md` name the new version (`TESTS/Test-Release.ps1`).
2. Pull request to `main`; the `test` check and CodeQL must be green on the head commit;
   squash merge, then wait for CI and CodeQL on the merge commit.
3. Tag the merge commit `v<version>` and push the tag (never before CI is green; a
   published tag never moves and an asset is never replaced: a mistake is a new patch). `release-verify` runs the gate on
   the tagged tree, builds the archive twice (`TOOLS/build_release.py`), attests it and
   publishes it with `SHA256SUMS`, `MANIFEST.json` and `RECEIPT.json`.
4. Prove it: `python TOOLS/build_release.py v<version> --out release` locally gives the
   same archive hash as the published `SHA256SUMS`, and
   `gh attestation verify release/comfy-forge-<version>.zip -R SenjuWoo/comfy-forge` passes.
5. Dependabot, code-scanning and secret-scanning alerts are 0 on the new commit.
6. Install on this PC: the PATH commands run this checkout, so `git checkout main` and
   `git pull --ff-only` (now at the tag), then `comfy-forge --version` names the release
   and `comfy-forge doctor` reports `health.ok`. The forge ships no installed skill copy.

## Known limits

- The four-way merge graph is not executed end-to-end by CI; it needs the 5.6 GB
  donor set and minutes of GPU work.
- Standalone (non-SwarmUI) ComfyUI install has code paths but no clean-machine
  proof.
- The HaDeS save node is exercised through the CLI, not through the UI graph.
