# Building an Anima LoRA dataset from a folder

`TOOLS/anima_dataset.py` turns a folder of images — usually an imgbrd-grabber export —
into a training dataset for Anima. It never trains and never uploads. Source images and
their `.txt` captions are **read-only**; everything it produces lands in a new folder.

## Rules for agents

1. `inspect` first. It is read-only and its last line is the build command that fits the folder.
2. Build with `--mode convert` when every image already has a `.txt`: no tagger, no model, deterministic text work. Existing tags are kept; nothing is replaced by generated prose.
3. Read the result (`--json`, or `_review.tsv`). Exit `2` means an image was left out for a problem or something failed; each has a status and a reason. An exact duplicate left out is expected and still exits `0`.
4. `validate` the archive before handing it over.

Call the Python tool directly, or `TOOLS\dataset.ps1` from PowerShell. Do not route dataset arguments through `image-stack.ps1`: PowerShell binds `--out` and `--mode` to that script's own parameters.

## Three commands

```
python TOOLS/anima_dataset.py inspect  --images <folder> [--json]
python TOOLS/anima_dataset.py [build]  --images <folder> [options]
python TOOLS/anima_dataset.py validate <folder-or-zip> [--trigger token] [--json]
```

`inspect` and `validate` change nothing. From PowerShell, `TOOLS\dataset.ps1` forwards its
arguments unchanged, empty ones (`--trigger ''`) and embedded quotes included, and passes the
exit code on.

### Exit codes and `--json`

| exit | build | inspect | validate |
|---|---|---|---|
| `0` | clean | the suggested build would leave nothing out | PASS |
| `1` | refused or failed: `--images` is not a folder, a bad `--out` or `--zip` target, resume under other settings or without a manifest, a `--limit` trial into a folder whose earlier pairs it would drop, an archive that does not verify, an unexpected error | `--images` is not a folder, an unexpected error | an unexpected error |
| `2` | a bad argument, an image was left out for a problem (the reason is printed and is in `_review.tsv`), or no image was exported at all | a bad argument, no usable image at all, or the build would leave an image out for a problem: an unreadable image, a broken caption file, or images with no caption while the tagger cannot run | a bad argument, or FAIL (every problem is listed) |

An exact duplicate that is left out is expected and does not change the exit code.
`--dry-run` exits as the real run would. A bad argument prints the fault and one command that works.

With `--json`, stdout ends with exactly one JSON document however the command ends. It carries
`"ok"` (true only for exit `0`) and `"exit"`; when `ok` is false it also carries
`"error": {"message": ..., "example": ...}`, where `example` is a command that works. A
refusal or a bad argument prints only that error document; a run that finished prints its
full report with the `error` added.

### Look before you build

`inspect` answers the questions that decide the build: how many images have a caption, which
have none, which captions have no image, which files do not decode, which images are
byte-identical, which are the same picture resized or re-encoded (a difference hash, within
4 bits of 64), how large the short sides are, which tags lead the counts and which sit in at
least 80% of captions. It ends with the build command that fits the folder, and lists what that
build would leave out for a problem (`problems` in the JSON). A subfolder that holds a
`dataset-manifest.json` is an earlier export, not source material: it is skipped by `inspect`
and by the build, and both say which ones (`skipped_exports`, and a line in the warnings).
`--no-near` skips the near-duplicate pass, which compares every pair; above 4000 images it is
skipped anyway.

### Check before you upload

`validate` reads a dataset folder or the archive itself. It fails when an image has no
caption, a caption is empty or has no image, two images would share a caption name, an image
does not decode, an image is no longer the file the manifest recorded, the trigger does not
lead a caption, or an upload archive spreads its pairs over several folders.

## The short version

```
python TOOLS/anima_dataset.py --images "shots" --out "shots-dataset" ^
  --trigger mychar --concept "an original anime illustration" --zip mychar.zip
```

- If an image already has a `.txt` beside it (grabber output), that caption is converted.
- If it has none, the tagger writes one.
- Output: copies of the images, one converted `.txt` each, `_review.tsv`, and
  `dataset-manifest.json`. `--zip` adds a verified Civitai archive.

## Install the tagger (once, only needed for uncaptioned images)

```
powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1 -WhatIf      # what would be fetched
powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1              # eva02, best quality, ~1.2 GB
powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1 -Name swinv2  # half the download, slightly weaker
```

Apache-2.0 weights (SmilingWolf WD14 v3), stored in `%LOCALAPPDATA%\comfy-kit\taggers`
(`COMFY_KIT_TAGGER_DIR` moves them). Every file is pinned to a Hugging Face commit with its
byte count and SHA-256, and goes through the same download transaction as the other
installers: staged beside the destination, resumed after a dropped connection, checked, then
moved into place. A file already there at the published size is kept; one of another size is
fetched again; `-Force` hashes a present file and replaces it only when it does not verify.
A failure is one line naming the file and the reason, then the command that resumes (exit 1).

Inference also needs `onnxruntime` (`onnxruntime-gpu` for CUDA) and `numpy` in the Python that
runs the tool; nothing is installed for you. `python -m pip install onnxruntime numpy`, or set
`COMFY_FORGE_PYTHON` to a Python that already has them and run through `TOOLS\dataset.ps1`.
Without them, `auto` leaves the uncaptioned images out as `missing-caption`, names the
interpreter and the fix, and exits 2; `retag` refuses. **Convert mode needs none of this.**

## Modes

| mode | what it does | needs tagger |
|---|---|---|
| `auto` (default) | converts existing `.txt`; tags the images that have none | only if captions are missing |
| `convert` | existing captions only; reports every image that has none | no |
| `retag` | tagger adds to existing tags as a baseline; nothing is dropped silently | yes |

`retag` keeps your tags and appends new predictions, recording which ones it added. It never
replaces a tag you already have. `--max-tags` caps tagger predictions: a tagged caption holds at
most that many; in `retag` your tags plus the predictions fill up to it, but none of yours is
cut. A caption read from a `.txt` is never cut. `auto` and `convert` load no ONNX Runtime at all when every
image already has a caption - a pure grabber folder works on a machine with no tagger
installed.

## Concept types

`--type` changes which tags survive, because the four kinds of LoRA need different captions:

| type | caption policy |
|---|---|
| `character` (default) | trigger + every tag; anything that varies is still described |
| `style` | trigger + general tags; copyright and character tags are dropped when their category is known |
| `outfit` | trigger + every tag, so the outfit stays fixed while subject, pose and background stay described |
| `object` | same as outfit |

**The trigger is used for every type**, style included — a style token is exactly what a
style LoRA needs, so `--type style --trigger mystyle` keeps `mystyle`.

**Tags named by the concept move to the front** of the caption, after the trigger. If the
concept says "painterly fantasy", a `painterly` tag leads. That is the whole mechanism: the
tool matches words, it does not understand the concept and it invents nothing.

**Style filtering needs category data.** Categories come from a `character:` / `copyright:`
prefix in the source or the tagger's CSV, which is read without loading the model, so
`convert` mode can filter too. Every tag dropped this way is named in the notes column
(`style: dropped ...`). With no CSV at all nothing is
filtered — every tag is kept and listed in `_review.tsv` with a warning, because guessing
which tag is a character name corrupts captions silently.

The concept sentence is **not** pasted into every caption by default — that teaches the
LoRA that the sentence is part of every image. Add `--append-concept` if you really want it.

## Tag conversion

Booru tags become Anima caption text: `long_hair` → `long hair`, lowercased, whitespace
collapsed, duplicates removed after normalisation, and `score_7` keeps its underscore
because that is the exception Anima expects. Commas and newlines both split a caption file.
Caption files may be UTF-8 (with or without a BOM) or UTF-16, which is what Windows
PowerShell 5.1's `>` writes; anything else is read with the bad bytes replaced and reported.

**Prefixes.** An exporter can write what kind of tag each one is. Those prefixes are read and
never copied into a caption:

| in the source | in the caption |
|---|---|
| `artist:name`, `creator:name` | `@name` (dropped by `--drop-artists`) |
| `character:name` | `name`, placed in the character section |
| `copyright:name`, `series:name` | `name`, placed in the series section |
| `meta:name` | `name`, placed with the quality tags unless it is bookkeeping |
| `rating:g` / `s` / `q` / `e` (or the words) | `safe` / `sensitive` / `nsfw` / `explicit` (dropped by `--drop-rating`) |

A colon alone does not make a prefix: `:3`, `re:zero` and `nier:automata` stay whole. A
leading `@` makes an artist only when a letter or digit follows it, so the face tag `@_@`
stays a tag (`@ @`).

Every tag a setting removes - `--exclude`, bookkeeping, `--drop-rating`, `--drop-artists`,
`--type style` - is named in the notes column of `_review.tsv`.

**Bookkeeping tags.** Tags that describe the post rather than the picture are dropped:
`tagme`, `commentary`, anything ending in ` request` or ` commentary`, `translated`,
`bad id`, `bad pixiv id`, `md5 mismatch`, `duplicate`, reward and third-party source
markers, and similar. Each dropped tag is listed in the notes column of `_review.tsv`.
`--keep-bookkeeping` keeps them. `highres`, `absurdres` and `lowres` describe the picture
and are kept.

**Order.** `--order anima` (the default) arranges each caption the way the model was trained:
trigger, quality and meta (`score_N`, `masterpiece`, `highres`, `year NNNN`), safety, subject
count (`1girl`, `solo`, `no humans`), character, series, artist, then everything else. Inside
a section the source order is kept, and tags named by `--concept` still lead the general
section. Character and series placement needs either a prefix in the source or the tagger's
category file. `--order source` leaves the tags where they were.

## What gets left out, and why

Every image that is not exported has a status in the manifest and the review file:

| status | meaning |
|---|---|
| `duplicate` | byte-identical to another image; the copy whose caption keeps the most tags after the filters is kept (`--keep-duplicates` exports all) |
| `too-small` | short side under `--min-side` |
| `unreadable` | the file does not decode (every pixel is decoded, so a truncated JPEG counts) |
| `write-failed` | the image or caption could not be written to the output folder; left out of the manifest's pairs and the archive |
| `missing-caption` | no `.txt`, and the mode or the missing tagger means none is written |
| `empty-caption` | the caption ended up with no tags |
| `conflict` | you edited the caption and its source changed too (see below) |
| `caption-not-utf8` | `--resume` found your caption in the output folder saved in another code page; it is left byte-for-byte as it is and out of the archive until you save it as UTF-8 |

Near duplicates are reported by `inspect` and never removed for you: which of two crops is
the better one is a judgement.

## Review before you train

`_review.tsv` opens in any spreadsheet: image, where the caption came from (`grabber`,
`tagger`, `grabber+tagger`, `resumed`), tag count, the final caption, and notes. Edit the
caption in the output folder and re-run with `--resume` — your edit is kept exactly as you
wrote it, letter case included.

## Rerunning and changed inputs

Output is synchronised, not trusted. Every image is hashed against its source, so a `--force`
run after you edit or replace a picture writes the new bytes instead of leaving the old
picture beside the new caption. Captions, images, the manifest, `_review.tsv` and the archive
are written through a `.part` file and a rename, so an interrupted run cannot leave half a
file. A copy never inherits a read-only attribute from its source, and a read-only file the
tool wrote earlier is refreshed anyway.

**Where the output may go.** `--out` must not be `--images` (compared as the file system sees
it, so letter case and links do not fool it), and `--images` must not lie inside `--out`.
`--out` may lie inside `--images` (the default `<images>/anima-dataset` does) only while it is
empty or holds a dataset this tool wrote; any other folder there would be skipped as source
and then overwritten, so the run refuses, `--force` or not. A run cut off before it wrote
its manifest leaves exactly such a folder: delete or move it, or pick an `--out` outside
`--images`. Two images never share an output name, even when
names differ only in letter case, and no image takes the dataset's own `trigger.txt`: a
source `trigger.png` is exported as `trigger_png.png`.

A pair an earlier run exported is removed when its source is gone or it is now left out as a
duplicate or too small, so the folder still validates. Only files that still hold what the tool
wrote are removed, and never a file this run's pairs own (a source folder renamed only by
letter case, or a new `a.jpg` that now owns `a.txt`); a caption or image you changed by hand
is kept and reported. A failed regeneration (no tagger this time, say) keeps the previous pair
and exits non-zero.

`--resume` knows what the sources looked like last run, because the manifest records a hash
of every source image *and* every source caption:

- **image changed, caption untouched** — the caption is regenerated from the new source, so a
  green image never keeps `red hair`.
- **source `.txt` changed, image untouched** — the exported caption is regenerated too.
- **image changed, caption hand-edited** — your caption is kept, the entry is marked
  `conflict`, excluded from the archive, and the run exits non-zero.
- **caption emptied** — marked `empty-caption`, excluded from the archive, non-zero exit.
- **no readable manifest** — resume refuses to run, at any folder depth and even for a
  corrupt manifest file. Without history there is no way to tell your edit from a stale
  caption, so it stops before writing anything and asks for `--force` (rebuild from source)
  or a new `--out`. (An `--out` inside `--images` with no manifest is refused even with
  `--force`; see "Where the output may go".)
- **settings changed** — `--type`, `--trigger`, `--concept`, thresholds, `--max-tags`,
  `--exclude`, `--drop-artists`, `--order`, `--min-side`, the bookkeeping, rating and duplicate
  switches or the tagger are recorded in the manifest. Resume refuses to
  mix captions built under different ones. A manifest from before the settings block is
  compared on what it recorded (`mode`, `type`, `trigger`, `concept`, thresholds, `--max-tags`)
  plus the old defaults; one that records no settings at all is refused.
- **what counts as your edit** — the caption file is compared as written with the caption the
  manifest recorded, so a capitalised `--append-concept` sentence is not mistaken for an edit.

**Resolving a conflict** is deliberate, never automatic. Rerunning alone changes nothing: the
caption stays exactly as you left it and the run keeps exiting non-zero. Two ways out:

- edit that caption to what you actually want — the next `--resume` accepts it as yours,
  syncs the image, and clears the conflict;
- `--force` rebuilds the whole output from the sources, discarding the kept caption.

An entry that failed stays failed. It is marked in the manifest, and the next `--resume`
rebuilds it from source instead of treating it as done — so a run that could not regenerate a
caption keeps reporting the problem until it can, rather than quietly passing on a second try.

An archive is only called verified when it actually holds pairs.

## The archive

`--zip` writes images and their captions, `trigger.txt` (the trigger as the captions carry it,
`mira_oc` as `mira oc`), and the manifest. The default
layout is `flat`: every pair at the archive root, which is what an upload trainer expects,
with names kept unique when two source folders hold the same file name. `--zip-layout tree`
keeps the source folders; `--zip-layout kohya --repeats N` puts the pairs in one
`<repeats>_<trigger>` folder. The archive is written as `<name>.zip.part`,
**reopened and verified against the manifest** — every pair must exist and every caption
must match — and only then renamed to the name you gave. If it does not verify, the run exits
1 and the name you gave is left as it was.

`--zip` replaces an existing file only when it is an archive this tool wrote (it holds our
`dataset-manifest.json`) or `--force` is given; anything else is refused before the run starts.

## Options that matter

| flag | why |
|---|---|
| `--out` | output folder; defaults to `<images>/anima-dataset`; see "Where the output may go" |
| `--mode` | `auto`, `convert`, `retag` |
| `--type` | `character`, `style`, `outfit`, `object` |
| `--tagger` | `eva02` (default, more accurate) or `swinv2` (faster, smaller) |
| `--threshold` | general tag cutoff, default 0.35 |
| `--character-threshold` | copyright/character cutoff, default 0.50 |
| `--max-tags` | cap on tagger predictions per caption, default 40; never cuts a tag from a `.txt` (see Modes) |
| `--exclude` | tags to strip, e.g. `watermark,signature`, from existing captions and tagger output alike; an artist name also removes its `@name` tag; each removal is noted in `_review.tsv` |
| `--drop-artists` | remove artist tags (artist LoRA bleed): `@name`, an `artist:` prefix, or the artist category |
| `--resume` | keep captions already in the output folder; regenerate any whose source image changed |
| `--force` | write into a non-empty output folder: pairs are refreshed from source and other files stay (nothing is wiped first); also lets `--zip` replace a file it did not write |
| `--dry-run` | print the plan, write nothing; exits as the real run would |
| `--limit N` | only the first N images in folder order (0, the default, is all); for a trial run. Refused into an `--out` holding pairs an earlier run made from images past the limit: a trial goes to its own folder |
| `--zip` | write and verify the upload archive |
| `--zip-layout` | `flat` (default), `tree`, `kohya` with `--repeats` |
| `--order` | `anima` (default) or `source` |
| `--min-side` | leave out images under this short side |
| `--keep-duplicates`, `--keep-bookkeeping`, `--drop-rating` | turn a default filter off, or the safety tag off |
| `--json` | one machine-readable result on stdout, also on failure (see Exit codes) |
| `inspect --no-near` | skip the near-duplicate pass |

`tagger_weights_sha256` in the manifest is the hash of the tagger weights when this run loaded
the tagger, and `null` when no image needed it (the 1.2 GB file is not hashed for nothing).

## What it warns you about

- **A tag in ~every caption** (`1girl`, `long hair`, the same background): training bakes
  it in and the LoRA stops responding to prompts. Fix the captions or `--exclude` it.
- **Captions with almost no tags** — usually a flat or cropped image.
- **Images with no confident tags** — probably not the image you thought.
- **Skipped images** — unreadable or missing captions; a partial run exits non-zero rather
  than claiming success.

## What is deterministic and what is a model

Three different things happen in this tool and they deserve separate names:

- **Tag conversion is deterministic text work.** Underscores, commas, duplicates, whitespace,
  `score_7`. Same input, same output, no model involved. This is what `--mode convert` does.
- **Tagging is a vision model reading booru vocabulary.** WD14 v3 looks at pixels and predicts
  danbooru tags with scores. It knows *what it sees*, not *what matters* - it will label a
  character `1girl, long hair` and never tell you who she is.
- **The concept is a word matcher, not understanding.** Tags containing a concept word move to
  the front; the sentence is otherwise stored and, if asked, appended. No tag is invented and
  no visual detail is inferred from the sentence. "Soft rim lighting" produces nothing unless
  the tagger already found lighting tags.

## Limits worth knowing

- The tagger is a **booru tagger**: it describes what it sees in danbooru vocabulary. It
  does not know your character's name or which details are the point. It gets you to 90%.
- WD14 v3 identifies style and content, not identity. Two different characters with the
  same tags get the same caption; add the distinguishing tags by hand.
- `style` mode can only drop character/copyright tags when category data exists: the
  tagger's `selected_tags.csv` (read without loading the model, so `convert` can use it) or
  a `character:` / `copyright:` prefix in the source. With neither, nothing is filtered by
  type and every kept tag is listed in `_review.tsv`.
- Near duplicates are reported by `inspect` and never removed for you. No cropping, no
  upscaling.
- `eva02` is more accurate and roughly 2× slower than `swinv2`; both are about a second
  per image on a 4080 and a few seconds on CPU.
