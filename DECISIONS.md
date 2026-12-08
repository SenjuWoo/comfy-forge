# Decisions

Why comfy-forge is the way it is. Newest first. A decision stays until a later entry
replaces it; the code and tests named here are where it is enforced.

## 0.14.0

**One gate, one list.** `TOOLS/preflight.ps1` holds the only table of checks and CI
runs that script. Three hand-kept lists (preflight, `ci.yml`, `release-verify.yml`)
had already drifted. `TESTS/test_repo_contract.py` fails when a suite is missing from
the table or a workflow grows a list of its own. Checks run three at a time; each
suite uses its own temp folders and free ports.

**UNVERIFIED blocks a release, not CI.** A runner has no backend and no models, so CI
passes `-AllowUnverified`. Locally a release needs every check to have run, which
means a live backend for the MCP check.

**`doctor` always exits 0.** Asset Forge and the bundle call it as a probe and read
the JSON. The verdict is `health.ok`; each problem carries its cause (toolchain,
discovery, payload) and its fix. A backend that is not running is not a problem,
because every generating command starts it.

**Every contract change is additive.** Asset Forge reads the `image-stack.ps1`
parameter block as text, the last stdout line of a generating command as JSON, and
`FAIL` / `error` lines on failure. New keys (`ok`, `warnings`, `error`) and new
parameters are added; nothing is renamed or removed.

**Warnings ride in the JSON, not on stderr.** A successful `music.py generate` or
`model3d.py generate` leaves stderr empty, so a caller can treat any stderr as a
failure. The readable warning line still goes to the same stream as the progress.

**The backend start is serialised by a file lock in the state folder**, not by a
machine-wide GPU lock. Asset Forge already holds its own lock around the jobs it
sends; a second lock here would only add a way to deadlock.

**Downloads land under a `.part` name and are renamed when complete.** A file under
its final name is a whole file. Nothing the tool did not create is overwritten;
a name collision gets a new name.

**The release archive is `git archive` of a fixed payload, built twice.**
`TOOLS/build_release.py` is the only builder, for maintainers and for the release
workflow. `.gitattributes` fixes the line endings, so the bytes do not depend on the
machine. Tests, CI, state, plans and decisions do not ship; a zip install can run
every tool, and `verify` says which checks need a Git checkout.

**Installing stays a Git checkout.** The archive with `SHA256SUMS`, `MANIFEST.json`,
`RECEIPT.json` and an attestation is a verified download for people who want one;
`docs/UPDATING.md` still updates with `git pull`.

**ComfyUI is whatever SwarmUI bundles.** The lock records the versions the stack was
verified on, as the installs report them, not the newest upstream. Node packs are
pinned by commit and checked against their declared repository.

**Pack requirements are not pinned to exact versions.** They install into ComfyUI's
own Python, where ComfyUI and the other packs decide what is compatible;
`check_deps.py` reports conflicts instead of forcing a version that was only tested
on one machine. The pack code itself is pinned by commit.

**The MCP package version lives in the lock.** The CLI and the tests read it there;
the README copy is checked by the contract test.

**No training, no upload, no account action.** Unchanged. Dataset preparation ends
at a validated archive; publishing a model or a mod is somebody else's job.

**Face video is an optional lane, proven in order: pose first, video second.**
The Sapiens2 0.4B checkpoint had to pass a kill criterion (dots tracking an anime
face cleanly, read off overlay frames) before any video weights were downloaded;
it passed, so the 1B checkpoint is not pinned. Only the Wan 2.2 VACE FP8 template
was productized, because it is the one that was run (512x704, 81 frames, ~95 s,
13.9 GB peak VRAM on a 16 GB card); the upstream LTX 2.5 and MiniMax H3 templates
stay unshipped with their weights uninstalled, stated in `docs/FACE-VIDEO.md`
rather than implied. The pose lane alone (1.6 GB) is the default install set.

**V3 autogrow inputs are flat dotted keys in the API.** ComfyUI 0.45 assembles a
nested dict from `expression_images.image_0`-style keys; sending the nested dict
directly is accepted without error and the node sees no images (FaceBank reported
`poses=0` and the morph came back frozen). Reproduced live, pinned by
`TESTS/test_facevideo.py`.

## Earlier

Earlier decisions are recorded where they were made: the rules in
`docs/MAINTAINERS.md` ("Rules that exist because they were violated") and the
entries in `CHANGELOG.md`.
