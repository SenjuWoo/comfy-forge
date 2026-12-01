# Workspace ownership

- Project root: `.` (this file's directory; one owner shared by every agent).
- Project name: `comfy-forge` (formerly `comfy-kit`, formerly `uabs-image-stack`).
- Layout note: the `%LOCALAPPDATA%\comfy-kit\` state folder keeps its old name on purpose — tagger weights (~1.8 GB) and the install-state record live there; renaming it would force re-downloads. `COMFY_FORGE_STATE_DIR` moves it for every script.
- Active source: `.` — the repo root is the source. No version-stamped snapshots; Git tags carry releases.
- Installed copy: the bundle's `comfy-forge`, `comfy-3d`, `comfy-music` and `comfy-dataset` commands run the scripts in this checkout, so the working tree is the installed version. Keep it runnable and back on `main` at the release tag when work ends.
- Versioning: SemVer tags (`v0.x.y`); `VERSION`, the top `CHANGELOG.md` heading and `STATE.md` agree exactly (`TESTS/Test-Release.ps1`).
- Repository: `https://github.com/SenjuWoo/comfy-forge` (public, MIT). `main` is protected: every change lands through a pull request with the `test` check green; force pushes and deletions are blocked. Preserve its remote and visibility.
- Read-only inputs: the installed frontend (SwarmUI / ComfyUI) and its Models folder, and any source image folder. This repo writes into the frontend only when explicitly asked (`install`, `merge` output, `mcp -Write`, the weight installers with `-Set`).
- State/output: `out/` and `artifacts/` are local and git-ignored; model weights are never committed.
- Release content: the source tree as tagged; `out/`, `FIELD-REPORTS.md` (local inbox, listed in `.git/info/exclude`) and caches are not part of it.
- Recovery: `git log` plus the last green tag; `TOOLS/image-stack.ps1 status` reports the installed state; read `STATE.md` before continuing.
