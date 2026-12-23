# Decisions

Why comfy-forge is the way it is. Newest first. A decision stays until a later entry
replaces it; the code and tests named here are where it is enforced.

## 0.20.0

**One lane runs any ComfyUI workflow, and knows no model by name.** Every earlier lane was built around
the models of its day, so each new one needed a release here. `workflow` reads the template library and
the node catalog of the ComfyUI that is installed and converts editor files to API graphs from that
catalog. The dedicated lanes stay for what they add (model choice, game-ready meshes, silence checks).
The converter was compared with the editor's own export of 448 shipped templates; 13 differ, all from
nodes that were not installed or from behaviour only the editor has.

**A list of known values is help, not a gate.** Limits on duration, tempo, upscale, language, face
template and image family came from the documentation of one model version. They now warn, or are
dropped, and the backend answers. What still refuses: a file that is not there, text where a number
belongs, a path outside its folder, an odd frame size the video encoder cannot write.

**A node pack is judged by whether it can work, not by its commit.** The pin is what a fresh install
gets and what was tested. A newer, edited or forked checkout counts as ready and is never moved; a clean
older one is moved forward by `install`. Exact-commit equality marked working installs as broken.

**`plan` and `route` are a hint.** Keyword matching cannot judge a request better than the agent that
sends it. No match now gives a workflow search instead of the image lane, and `AGENTS.md` says to
override it.

**A preset you did not ask for never decides.** `-Model` alone picks a preset of that model's family, or
none, in which case SwarmUI's own defaults apply.

**The `comfy-forge` command hands lane arguments over from the raw command line.** PowerShell binds
`--out` and `--seed` to the script's own parameters before the script runs, which is why the lanes needed
commands of their own. The published launcher stays `TOOLS/image-stack.ps1`.

**Windows PowerShell 5.1 started from PowerShell 7 loses its own modules** (`Get-FileHash` is missing),
because it inherits `PSModulePath`. `TOOLS/ps-env.ps1` puts the 5.1 folders back for our processes only.

## 0.16.0

**A trial `--limit` never touches a built dataset.** `anima_dataset.py build --limit N`
into an `--out` that already holds pairs from images the limit would cut is refused
with a `--out "<out>-trial"` command. Carrying the cut entries forward would keep a
manifest that no longer matches what this run looked at; pruning them deleted real
work. `TESTS/test_dataset_regressions.py` (A01).

**Refuse, then `--force`; never rename.** `image_window.py crop` refuses an earlier
window in `--out` unless `--force`, and refuses its own source as a target even with
it. A renamed `init-1.png` would leave `paste` reading the wrong window. (A02)

**A `.part` nobody can prove we wrote is left alone.** `model-install-lib.ps1` adopts a
`<file>.part` only when it can show it is its own; anything else (a browser download
of the same name) is logged and kept, never deleted. (A06)

**A clean download with the wrong hash is not downloaded again.** The same bytes come
back; a second multi-GB pull only wastes the connection. A short download continues
once; a resumed or oversized one restarts fresh once. (A09)

**Existing checkpoints: documented replace, kept.** `Ensure-AnimaSwarmUI.ps1` replaces a
differing file at the manifest name and keeps it as `.replaced-<time>`; README and
CHANGELOG have said so since 0.14. The audit's finding was the help text and the
warning, which now say it; the behaviour stays. (A04)

**Numbers bind as `[object]` and are checked in the body.** A typed `[int]` fails in
PowerShell's binder, before `-Json` can answer. Every parameter keeps a `[type]`
because Asset Forge finds the options with a `[type]$Name` pattern;
`TESTS/test_repo_contract.py` holds both. (A20)

**Face video uses the music/3D helpers.** One parallel port probe with the orphan
skip, one headless start, `.part` downloads, one parser whose errors answer in JSON
on render commands. Progress goes to stdout so stderr is empty on success, as for
music and 3D. Its own template converter and odd-size guard stay. (A23)

**Read-only verbs ask about each node pack once per run.** `status`, `capabilities`,
`doctor` and `route` cache the pack state; `install` always asks again because it
changes packs. (A26)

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
was wired in, because it is the one that was run; other video models go through the
workflow lane (0.20.0). The pose lane alone (1.6 GB) is the default install set.

**V3 autogrow inputs are flat dotted keys in the API.** ComfyUI 0.45 assembles a
nested dict from `expression_images.image_0`-style keys; sending the nested dict
directly is accepted without error and the node sees no images (FaceBank reported
`poses=0` and the morph came back frozen). Reproduced live, pinned by
`TESTS/test_facevideo.py`.

**The default song model is ACE Music V1 Flash; ACE-Step 1.5 stays as variants (0.18.0).**
Flash is newer and scores highest of the open-weight song models on its vendor's WildSongBench. It renders
up to 10 min at 48 kHz stereo and fits a 16 GB card as int8. The operator chose it as the default.
Its BPM, key, time-signature and language flags are written into the caption, because Flash's
score writer has no inputs for them and plans them itself. Nothing was deleted: the six ACE-Step
templates and their weights stay valid, and `--variant aio` is one flag away.

**`COMFY_FORGE_MODEL` is a per-family default (0.18.0).** It used to override every preset. With
Z-Image and FLUX.3 presets beside the Anima ones, a single global model sent an Anima checkpoint
into a Z-Image preset, which renders noise. Now it applies only when it matches the preset's
family. `-Model` and a preset's own model still take precedence.

**FLUX.1 removed; FLUX.3 Klein covers edits, Z-Image covers photoreal (0.18.0).** SwarmUI's model
docs mark FLUX.1 as outdated. Deleting its weights freed about 48 GB on the maintainer PC. Klein runs
at bf16 (11 GB) on a 16 GB card. BFL's Qwen3.5 9B prompt upsampler is not wired into SwarmUI and
is larger than the card, so it is not used.

**`install` fetches the official Anima v1, and a SwarmUI-resaved file counts as present (0.18.0).**
The 40-block 2.9B preview was superseded by the official 28-block v1 line, which is the lineage of
the current fine-tunes. SwarmUI rewrites a safetensors header when it stores its metadata, so
the length and whole-file hash change while the tensors stay the same. The manifest pins
`tensor_sha256` (the hash of the bytes after the header), proven for each file. For
aesthetic-v1.1 and turbo-v1.2b, the proof was the original header fetched by range request plus
the local tensor bytes, which reproduced the published SHA-256. A file whose tensors differ is
still treated as different.

## Earlier

Earlier decisions are recorded where they were made: the rules in
`docs/MAINTAINERS.md` ("Rules that exist because they were violated") and the
entries in `CHANGELOG.md`.
