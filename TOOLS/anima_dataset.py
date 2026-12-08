"""Build an Anima LoRA dataset from a folder, with or without an image tagger.

Input is a folder, usually an imgbrd-grabber export: images plus optional matching
.txt files of booru tags. Output is a new folder holding copies of the images with one
converted caption each, a review file, and a manifest. Source images and captions are
never modified.

Three modes:
  auto     use an existing .txt when there is one, tag the image when there is not
  convert  existing captions only - no tagger, no ONNX Runtime, no weights needed
  retag    tagger first, existing tags as the baseline; nothing is dropped silently

Commands:
  build     (default) write the dataset; every flag below belongs to it
  inspect   read-only report on a source folder: pairs, sizes, duplicates, tags
  validate  check a finished dataset folder or archive before it is uploaded

Nothing here trains a LoRA or uploads anything.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import os
import re
import stat
import sys

# shutil and zipfile are imported where they are used: --help and inspect start faster.

IMAGE_EXT = {".png", ".jpg", ".jpeg", ".webp", ".bmp"}
# WD14 v3 category column: 0 general, 1 artist, 3 copyright, 4 character, 9 rating.
CAT_GENERAL, CAT_ARTIST, CAT_COPYRIGHT, CAT_CHARACTER, CAT_RATING = 0, 1, 3, 4, 9
MODES = ("auto", "convert", "retag")
TYPES = ("character", "style", "outfit", "object")
MODELS = {
    "eva02": ("SmilingWolf/wd-eva02-large-tagger-v3", 448),
    "swinv2": ("SmilingWolf/wd-swinv2-tagger-v3", 448),
}
SCORE_TAG = re.compile(r"^score_\d+$")
ORDERS = ("anima", "source")
ZIP_LAYOUTS = ("flat", "tree", "kohya")

# `artist:name` style prefixes that booru exporters can write in front of a tag.
NAMESPACES = {
    "artist": "artist", "creator": "artist",
    "character": "character", "char": "character",
    "copyright": "copyright", "series": "copyright", "parody": "copyright",
    "meta": "meta", "metadata": "meta",
    "general": "", "tag": "", "species": "",
    "rating": "rating",
}
# Booru ratings to the safety tags Anima was trained with.
RATINGS = {"g": "safe", "general": "safe", "safe": "safe",
           "s": "sensitive", "sensitive": "sensitive",
           "q": "nsfw", "questionable": "nsfw",
           "e": "explicit", "explicit": "explicit"}
SAFETY_TAGS = {"safe", "sensitive", "nsfw", "explicit"}
# Tags that describe the post or the upload, not the picture. They carry no visual
# signal, so a caption is better without them.
BOOKKEEPING = {
    "tagme", "commentary", "commentary request", "english commentary", "chinese commentary",
    "korean commentary", "japanese commentary", "symbol-only commentary", "partial commentary",
    "mixed-language commentary", "commentary typo", "translated", "translation request",
    "partially translated", "check translation", "hard-translated", "bad id", "bad pixiv id",
    "bad twitter id", "bad link", "bad source", "md5 mismatch", "duplicate", "revision",
    "resized", "upscaled", "image sample", "paid reward", "paid reward available",
    "patreon reward", "fanbox reward", "fantia reward", "gumroad reward", "skeb commission",
    "commission", "third-party edit", "third-party source", "second-party source",
    "non-web source", "source request", "artist request", "character request",
    "copyright request", "annotation request", "source larger", "source smaller",
    "variant set", "making-of available", "video available", "has bad revision",
    "has downscaled revision", "has cropped revision", "has glazed revision",
}
QUALITY_HEAD = {"masterpiece", "best quality", "good quality", "normal quality", "low quality",
                "worst quality", "highres", "absurdres", "incredibly absurdres", "lowres"}
YEAR_TAG = re.compile(r"^year \d{4}$")
COUNT_TAG = re.compile(r"^(?:\d\+?(?:girl|boy|other)s?|solo|solo focus|multiple girls|"
                       r"multiple boys|no humans)$")
# What a manifest written before these settings existed was built with.
LEGACY_SETTINGS = {"order": "source", "keep_bookkeeping": True, "drop_rating": False,
                   "min_side": 0, "keep_duplicates": True}
TOOL_NAME = "comfy-forge anima_dataset"
# Manifests this tool wrote, under every name it has had (0.5.9 was comfy-kit).
OUR_TOOL_NAMES = (TOOL_NAME, "comfy-kit anima_dataset")
# Root names the dataset itself uses: an image named trigger.png would want the
# archive's trigger.txt as its caption.
RESERVED_STEMS = ("trigger", "dataset-manifest")
EXAMPLES = {
    "build": 'python TOOLS/anima_dataset.py --images "<folder>" --mode convert --trigger <token> --zip <name>.zip',
    "inspect": 'python TOOLS/anima_dataset.py inspect --images "<folder>"',
    "validate": 'python TOOLS/anima_dataset.py validate "<folder-or-zip>"',
}


class Refused(SystemExit):
    """The run refuses to start or to go on. Exit 1; `str(exc)` is the reason.

    A SystemExit, so a caller that imports `main` sees the same exception as before.
    """

    def __init__(self, message: str, example: str | None = None):
        super().__init__(message)
        self.example = example


class UsageFault(Exception):
    """A bad argument. Exit 2, with one command that works."""

    def __init__(self, parser, message: str):
        super().__init__(message)
        self.parser = parser


class Parser(argparse.ArgumentParser):
    """argparse that hands a bad argument back to `run_command` instead of exiting,
    so a --json caller still gets a JSON document."""

    def error(self, message):  # noqa: D401 - argparse API
        raise UsageFault(self, message)


def tagger_dir() -> str:
    root = os.environ.get("COMFY_KIT_TAGGER_DIR")
    if root:
        return root
    # The same order as Get-ComfyForgeStateRoot in comfy-root-lib.ps1, which is where
    # Install-Tagger.ps1 puts the weights.
    state = os.environ.get("COMFY_FORGE_STATE_DIR")
    if state:
        return os.path.join(state, "taggers")
    base = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
    local = os.path.join(base, "comfy-kit")
    profile = os.path.join(os.path.expanduser("~"), ".comfy-kit")
    if not os.path.isdir(local) and os.path.isdir(profile):
        return os.path.join(profile, "taggers")
    return os.path.join(local, "taggers")


def find_model_files(name: str) -> tuple[str, str]:
    repo, _ = MODELS[name]
    d = os.path.join(tagger_dir(), repo)
    return os.path.join(d, "model.onnx"), os.path.join(d, "selected_tags.csv")


def tagger_unavailable(name: str = "eva02") -> str:
    """Why `Tagger(name)` would fail, without loading it ("" when it should load)."""
    import importlib.util

    onnx_path, csv_path = find_model_files(name)
    if not (os.path.isfile(onnx_path) and os.path.isfile(csv_path)):
        return "weights not installed: TOOLS/Install-Tagger.ps1 -Name %s" % name
    missing = [m for m in ("onnxruntime", "numpy") if importlib.util.find_spec(m) is None]
    if missing:
        return "%s not installed for %s" % (" and ".join(missing), sys.executable)
    return ""


class Tagger:
    """WD14 v3 on ONNX Runtime. Imported lazily so convert mode needs nothing."""

    def __init__(self, name: str = "eva02"):
        # Every failure here is a SystemExit with a fix in it: auto mode turns it into
        # `missing-caption` for the images that needed the tagger, retag stops.
        onnx_path, csv_path = find_model_files(name)
        if not os.path.isfile(onnx_path) or not os.path.isfile(csv_path):
            raise SystemExit(
                "tagger weights not found: %s\nrun: powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1 -Name %s"
                % (onnx_path if not os.path.isfile(onnx_path) else csv_path, name))
        try:
            import numpy  # noqa: F401 - predict() needs it; fail here, before any image
            import onnxruntime as ort
        except ImportError as exc:
            raise SystemExit(
                "the tagger needs onnxruntime and numpy in the Python that runs this tool "
                "(%s), and it has none: %s\nfix: %s -m pip install onnxruntime numpy "
                "(onnxruntime-gpu for CUDA), or set COMFY_FORGE_PYTHON to a Python that has "
                "them and run through TOOLS\\dataset.ps1"
                % (sys.executable, exc, sys.executable)) from None
        self.name = name
        try:
            self.session = ort.InferenceSession(
                onnx_path, providers=["CUDAExecutionProvider", "CPUExecutionProvider"])
        except Exception as exc:  # noqa: BLE001 - onnxruntime raises its own types
            raise SystemExit(
                "tagger model %s does not load (%s: %s)\nrun: powershell -ExecutionPolicy Bypass "
                "-File TOOLS/Install-Tagger.ps1 -Name %s -Force"
                % (onnx_path, type(exc).__name__, exc, name)) from None
        self.input_name = self.session.get_inputs()[0].name
        shape = self.session.get_inputs()[0].shape
        self.side = int(shape[1]) if isinstance(shape[1], int) else MODELS[name][1]
        self.tags = []
        with open(csv_path, newline="", encoding="utf-8") as f:
            for row in csv.DictReader(f):
                self.tags.append((row["name"], int(row["category"])))

    def predict(self, path: str) -> dict[str, float]:
        import numpy as np
        from PIL import Image, ImageOps

        img = ImageOps.exif_transpose(Image.open(path))
        if img.mode in ("RGBA", "LA", "P"):
            img = img.convert("RGBA")
            flat = Image.new("RGB", img.size, (255, 255, 255))
            flat.paste(img, mask=img.split()[-1])
            img = flat
        else:
            img = img.convert("RGB")
        w, h = img.size
        side = max(w, h)
        canvas = Image.new("RGB", (side, side), (255, 255, 255))
        canvas.paste(img, ((side - w) // 2, (side - h) // 2))
        canvas = canvas.resize((self.side, self.side), Image.BICUBIC)
        pixels = np.asarray(canvas, dtype="uint8")[:, :, ::-1]  # WD14 reads BGR
        batch = pixels[None, ...]
        # The value range stays 0-255; normalising makes this model answer
        # "monochrome, no humans" for a colour image.
        if "float" in self.session.get_inputs()[0].type:
            batch = batch.astype("float32")
        scores = self.session.run(None, {self.input_name: batch})[0][0]
        return {name: float(score) for (name, _), score in zip(self.tags, scores)}


# ---------------------------------------------------------------- tag handling

def normalize_tag(raw: str) -> str:
    """Booru tag to Anima caption text: spaces, lowercase, score_7 left alone."""
    tag = raw.strip().strip(",").strip()
    if not tag:
        return ""
    tag = re.sub(r"\s+", " ", tag)
    if SCORE_TAG.match(tag):
        return tag
    return re.sub(r"\s+", " ", tag.replace("_", " ")).strip().lower()


def normalize_tags(raw_tags: list[str]) -> list[str]:
    """Normalise, drop empties, dedupe case-insensitively, keep first-seen order."""
    seen = set()
    out = []
    for raw in raw_tags:
        tag = normalize_tag(raw)
        if not tag or tag in seen:
            continue
        seen.add(tag)
        out.append(tag)
    return out


def split_namespace(raw: str) -> tuple[str, str]:
    """`artist:foo` to ("artist", "foo"). A tag with no known prefix is returned whole,
    so `:3`, `re:zero` and `nier:automata` stay ordinary tags."""
    text = raw.strip().strip(",").strip()
    head, sep, rest = text.partition(":")
    key = head.strip().lower()
    if sep and rest.strip() and key in NAMESPACES:
        return NAMESPACES[key], rest.strip()
    return "", text


def read_caption_text(path: str) -> tuple[str, str]:
    """A caption file's text and a problem note ("" when there is none).

    UTF-8 is the norm, but Windows PowerShell 5.1's `>` and `Out-File` write UTF-16,
    and reading those bytes as UTF-8 turned every caption into NUL-separated
    letters that still counted as tags. UTF-16 is recognised by its BOM, or by the
    NUL bytes ASCII text has in every other position when there is no BOM.
    """
    with open(path, "rb") as f:
        raw = f.read()
    if raw.startswith(b"\xef\xbb\xbf"):
        raw = raw[3:]
    elif raw.startswith((b"\xff\xfe", b"\xfe\xff")):
        try:
            return raw.decode("utf-16"), ""
        except UnicodeDecodeError:
            pass
    elif len(raw) >= 4 and raw.count(b"\x00") >= len(raw) // 4:
        nul_odd = raw[1::2].count(0) > raw[0::2].count(0)
        try:
            return raw.decode("utf-16-le" if nul_odd else "utf-16-be"), ""
        except UnicodeDecodeError:
            pass
    try:
        return raw.decode("utf-8"), ""
    except UnicodeDecodeError:
        return (raw.decode("utf-8", errors="replace"),
                "caption was not valid UTF-8; unreadable bytes replaced")


def read_caption_detail(path: str) -> tuple[list[str], list[str], dict[str, str]]:
    """Booru caption file to tags, plus what each prefixed tag was declared to be.

    Returns (tags, problems, kinds). `kinds` maps a tag to artist, character,
    copyright, meta or safety when the source said so. Artists come out as `@name`,
    the form Anima reads, and a rating becomes its safety tag.
    """
    tags, problems = [], []
    kinds: dict[str, str] = {}
    text, problem = read_caption_text(path)
    if problem:
        problems.append(problem)
    if not text.strip():
        return [], ["caption file is empty"], {}
    raw_tags = []
    for raw in re.split(r"[,\n]", text):
        if not raw.strip():
            continue
        kind, body = split_namespace(raw)
        tag = normalize_tag(body)
        if not tag:
            continue
        if kind == "rating":
            tag = RATINGS.get(tag)
            if not tag:
                continue
            kind = "safety"
        elif kind == "artist" or is_artist_tag(tag):
            tag = "@" + tag.lstrip("@ ").strip()
            kind = "artist"
        if kind:
            kinds.setdefault(tag, kind)
        raw_tags.append(tag)
    tags = normalize_tags(raw_tags)
    if not tags:
        problems.append("caption produced no usable tags")
    return tags, problems, kinds


def is_bookkeeping(tag: str) -> bool:
    return tag in BOOKKEEPING or tag.endswith(" request") or tag.endswith(" commentary")


def is_artist_tag(tag: str) -> bool:
    """`@name` is how Anima reads an artist. A leading @ counts only when a letter or
    digit follows it: the danbooru face tag `@_@` (`@ @`) is not the artist `@`."""
    return len(tag) > 1 and tag[0] == "@" and tag[1].isalnum()


def order_tags(tags: list[str], kinds: dict[str, str], categories: dict[str, int]) -> list[str]:
    """Anima's caption order: quality and meta, safety, subject count, character,
    series, artist, then everything else. The sort is stable, so tags keep their
    relative order inside a section."""
    def section(tag: str) -> int:
        kind = kinds.get(tag, "")
        category = categories.get(tag.replace(" ", "_"), CAT_GENERAL) if categories else CAT_GENERAL
        if SCORE_TAG.match(tag) or tag in QUALITY_HEAD or YEAR_TAG.match(tag) or kind == "meta":
            return 0
        if kind == "safety":
            return 1
        if COUNT_TAG.match(tag):
            return 2
        if kind == "character" or category == CAT_CHARACTER:
            return 3
        if kind == "copyright" or category == CAT_COPYRIGHT:
            return 4
        if kind == "artist" or category == CAT_ARTIST or is_artist_tag(tag):
            return 5
        return 6
    return sorted(tags, key=section)


def identity_reason(tag: str, kinds: dict[str, str], categories: dict[str, int],
                    concept_type: str, drop_artists: bool) -> str:
    """Why the concept type or --drop-artists removes a tag ("" to keep it).

    A tag counts as an artist, character or series when the source declared it so
    (`artist:`, `character:` ...) or the tagger's category table says so.
    """
    kind = kinds.get(tag, "")
    category = categories.get(tag.replace(" ", "_"), CAT_GENERAL) if categories else CAT_GENERAL
    if drop_artists and (kind == "artist" or category == CAT_ARTIST):
        return "artist"
    if concept_type == "style" and (kind in ("character", "copyright")
                                    or category in (CAT_COPYRIGHT, CAT_CHARACTER)):
        return "style"
    return ""


def refine_tags(tags: list[str], kinds: dict[str, str], args,
                categories: dict[str, int] | None = None) -> tuple[list[str], list[str]]:
    """Drop what the settings say to drop, in one pass, before the caption is put together.

    Returns (kept, notes). Every removal is written down: nothing leaves a caption
    without a line in the review file saying so. The first matching reason wins, in
    this order: --exclude, bookkeeping, --drop-rating, --drop-artists, --type style.
    """
    categories = categories or {}
    gone: dict[str, list[str]] = {"exclude": [], "bookkeeping": [], "rating": [],
                                  "artist": [], "style": []}
    kept = []
    for tag in tags:
        # An existing caption is filtered too: inspect tells you to --exclude a tag
        # that sits in most captions. `some_painter` also removes `@some painter`.
        if args.exclude and (tag in args.exclude or tag.lstrip("@") in args.exclude):
            reason = "exclude"
        elif not args.keep_bookkeeping and is_bookkeeping(tag):
            reason = "bookkeeping"
        elif args.drop_rating and kinds.get(tag) == "safety":
            reason = "rating"
        else:
            reason = identity_reason(tag, kinds, categories, args.type, args.drop_artists)
        if reason:
            gone[reason].append(tag)
        else:
            kept.append(tag)
    notes = []
    if gone["exclude"]:
        notes.append("excluded %s" % ", ".join(gone["exclude"]))
    if gone["bookkeeping"]:
        notes.append("dropped %d post-bookkeeping tag(s): %s"
                     % (len(gone["bookkeeping"]), ", ".join(gone["bookkeeping"])))
    if gone["rating"]:
        notes.append("dropped safety tag(s): %s" % ", ".join(gone["rating"]))
    if gone["artist"]:
        notes.append("dropped artist tag(s): %s" % ", ".join(gone["artist"]))
    if gone["style"]:
        notes.append("style: dropped %s" % ", ".join(gone["style"]))
    return kept, notes


def read_caption_file(path: str) -> tuple[list[str], list[str]]:
    """Booru caption file to tags. Returns (tags, problems)."""
    tags, problems, _kinds = read_caption_detail(path)
    return tags, problems


def kept_caption(path: str) -> tuple[str, list[str], list[str]]:
    """A caption already in the output folder: (text as written, its tags, problems).

    The text is what gets kept and written back; it is never re-normalised, so a hand
    edit keeps its letter case and a capitalised concept sentence stays as it was.
    """
    text = read_caption_text(path)[0].strip()
    tags, problems, _kinds = read_caption_detail(path)
    return text, tags, problems


def tags_from_scores(scores: dict[str, float], categories: dict[str, int],
                     threshold: float, character_threshold: float,
                     exclude: set[str], max_tags: int) -> list[str]:
    keep = []
    for name, score in scores.items():
        category = categories.get(name, CAT_GENERAL)
        if category == CAT_RATING:
            continue
        limit = character_threshold if category in (CAT_COPYRIGHT, CAT_CHARACTER) else threshold
        if score < limit:
            continue
        tag = normalize_tag(name)
        if tag in exclude or name in exclude:
            continue
        keep.append((tag, score))
    keep.sort(key=lambda item: item[1], reverse=True)
    return [tag for tag, _ in keep[:max_tags]]


# ------------------------------------------------------------ caption policies

def load_categories(name: str = "eva02") -> dict[str, int]:
    """Tag categories from the tagger's CSV, without loading any model.

    Convert mode has no ONNX Runtime and no weights, but the CSV alone is enough to
    know that `hatsune_miku` is a character tag and `1girl` is not.
    """
    _, csv_path = find_model_files(name)
    if not os.path.isfile(csv_path):
        return {}
    out = {}
    try:
        with open(csv_path, newline="", encoding="utf-8") as f:
            for row in csv.DictReader(f):
                out[row["name"]] = int(row["category"])
    except (OSError, ValueError, KeyError):
        return {}
    return out


STOPWORDS = {"a", "an", "the", "of", "and", "or", "with", "in", "on", "for", "to",
             "art", "style", "image", "illustration", "original", "clean"}


def concept_words(concept: str) -> list[str]:
    """Words from the concept sentence that can be matched against tags."""
    words = re.findall(r"[a-z0-9]+", concept.lower())
    return [w for w in words if len(w) >= 3 and w not in STOPWORDS]


def apply_policy(tags: list[str], categories: dict[str, int], concept_type: str,
                 trigger: str, drop_artists: bool, concept: str = "") -> tuple[list[str], list[str]]:
    """Tags kept for this kind of LoRA, and tags whose category could not be checked.

    character - everything is signal.
    style     - copyright/character tags force an identity onto every image, so they
                go when their category is known. Unknown categories are returned as
                `unclassified` so the caller can warn instead of pretending.
    outfit/   - the subject varies, the concept does not: keep everything.
    object

    Tags matching a word from the concept are moved to the front: the concept says
    what this LoRA is about, so what it names matters more than the rest.

    The category filter is `identity_reason`, the same rule `refine_tags` applies
    (with a note) in a build; a build calls `policy_tail` after it.
    """
    out = [t for t in tags if not identity_reason(t, {}, categories, concept_type, drop_artists)]
    return policy_tail(out, categories, concept_type, trigger, concept)


def policy_tail(tags: list[str], categories: dict[str, int], concept_type: str,
                trigger: str, concept: str = "") -> tuple[list[str], list[str]]:
    """What the caption policy does after filtering: drop the trigger (it leads the
    caption anyway), list unclassifiable tags for a style LoRA, move concept words up."""
    out = [t for t in tags if not trigger or t != normalize_tag(trigger)]
    unclassified: list[str] = []
    if concept_type == "style" and not categories:
        # No category table at all: we cannot tell a character name from a pose.
        # Keep everything and say so, rather than claiming a filter we did not do.
        unclassified = list(out)
    words = set(concept_words(concept))
    if words:
        named = [t for t in out if words & set(re.findall(r"[a-z0-9]+", t))]
        rest = [t for t in out if t not in named]
        out = named + rest
    return out, unclassified


def compose_caption(tags: list[str], concept_type: str, trigger: str, concept: str,
                    append_concept: bool) -> str:
    """Trigger first, then the concept if asked, then tags.

    The trigger is used for every concept type: a style LoRA wants its trigger word
    exactly as much as a character LoRA does.
    """
    parts = []
    if trigger:
        parts.append(normalize_tag(trigger))
    if append_concept and concept:
        parts.append(concept.strip().rstrip(","))
    parts.extend(tags)
    if not parts and concept:
        parts.append(concept.strip().rstrip(","))
    return ", ".join(parts)


# --------------------------------------------------------------- dataset build

def path_key(path: str) -> str:
    """One spelling per file: resolved, and case-folded where the file system is."""
    return os.path.normcase(os.path.realpath(path))


def same_path(a: str, b: str) -> bool:
    if os.path.exists(a) and os.path.exists(b):
        try:
            return os.path.samefile(a, b)
        except OSError:
            pass
    return path_key(a) == path_key(b)


def is_inside(child: str, parent: str) -> bool:
    """True when `child` lies strictly below `parent`."""
    c, p = path_key(child), path_key(parent)
    return c != p and c.startswith(p.rstrip(os.sep) + os.sep)


def is_our_manifest(path: str) -> bool:
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f).get("tool") in OUR_TOOL_NAMES
    except (OSError, ValueError, AttributeError):
        return False


def list_images(folder: str, skip: str | None = None,
                skipped: list[str] | None = None) -> list[str]:
    """Every image under `folder`, never descending into the output dataset.

    A subfolder holding a dataset-manifest.json is an earlier export, not source
    material; its path relative to `folder` goes into `skipped` so the caller can say so.
    """
    skip_key = path_key(skip) if skip else None
    found = []
    for root, dirs, files in os.walk(folder):
        if skip_key:
            dirs[:] = [d for d in dirs if path_key(os.path.join(root, d)) != skip_key]
        exports = [d for d in dirs if os.path.isfile(os.path.join(root, d, "dataset-manifest.json"))]
        if exports:
            if skipped is not None:
                skipped.extend(os.path.relpath(os.path.join(root, d), folder) for d in exports)
            dirs[:] = [d for d in dirs if d not in exports]
        for name in sorted(files):
            if os.path.splitext(name)[1].lower() in IMAGE_EXT:
                found.append(os.path.join(root, name))
    return found


def fold(rel: str) -> str:
    """Case-folded relative name: NTFS and the upload trainer treat A.txt and a.txt as one."""
    return rel.replace("\\", "/").casefold()


def reserved_names() -> set[str]:
    """Root names the dataset writes itself, so no image may claim them."""
    return {fold(stem + ".txt") for stem in RESERVED_STEMS}


def out_rel_for(source: str, root: str, taken: set[str]) -> str:
    """Relative output path, disambiguated when two images would share one caption.

    `same.png` and `same.jpg` are different images but both want `same.txt`, so the
    second one is renamed to `same_png.png` - the pairing has to stay 1:1. The new name
    is checked too (`A_png.png` may already exist), with a counter until both the image
    and the caption name are free. `taken` holds case-folded names; seed it with
    `reserved_names()`.
    """
    rel_dir = os.path.relpath(os.path.dirname(source), root)
    rel_dir = "" if rel_dir == "." else rel_dir
    stem, ext = os.path.splitext(os.path.basename(source))
    tag = ext.lstrip(".").lower()
    candidate = os.path.join(rel_dir, stem + ext)
    caption = os.path.join(rel_dir, stem + ".txt")
    counter = 1
    while fold(candidate) in taken or fold(caption) in taken:
        suffix = "_%s" % tag if counter == 1 else "_%s_%d" % (tag, counter)
        candidate = os.path.join(rel_dir, stem + suffix + ext)
        caption = os.path.join(rel_dir, stem + suffix + ".txt")
        counter += 1
    taken.add(fold(candidate))
    taken.add(fold(caption))
    return candidate


def image_is_readable(path: str) -> tuple[bool, str]:
    """Decode the whole image. `verify()` alone checks structure and passes a JPEG
    cut off half way, so the pixels are loaded too."""
    try:
        from PIL import Image
        with Image.open(path) as im:
            im.verify()
        with Image.open(path) as im:
            im.load()
        return True, ""
    except Exception as exc:  # noqa: BLE001
        return False, "%s: %s" % (type(exc).__name__, exc)


def image_dimensions(path: str) -> tuple[int, int]:
    """Pixel size from the header, with the EXIF rotation applied. (0, 0) if unknown."""
    try:
        from PIL import Image
        with Image.open(path) as im:
            width, height = im.size
            orientation = 1
            try:
                orientation = int(im.getexif().get(0x0112, 1) or 1)
            except Exception:  # noqa: BLE001 - a broken EXIF block is not a broken image
                orientation = 1
            if orientation in (5, 6, 7, 8):
                width, height = height, width
            return int(width), int(height)
    except Exception:  # noqa: BLE001
        return 0, 0


def dhash(path: str) -> int | None:
    """64-bit difference hash: the same picture re-encoded or resized lands within a
    few bits. None when Pillow is missing or the file does not decode."""
    try:
        from PIL import Image
        with Image.open(path) as im:
            small = im.convert("L").resize((9, 8), Image.BILINEAR)
            pixels = small.tobytes()
    except Exception:  # noqa: BLE001
        return None
    value = 0
    for row in range(8):
        for col in range(8):
            value = (value << 1) | (pixels[row * 9 + col] > pixels[row * 9 + col + 1])
    return value


def flat_names(rels: list[str], prefix: str = "") -> dict[str, str]:
    """Archive names with no folders. A name used twice gets its folder path folded in,
    so `a/x.png` and `b/x.png` stay two files."""
    out: dict[str, str] = {}
    # At the archive root, trigger.txt and the manifest are the dataset's own files.
    taken: set[str] = set() if prefix else {s.lower() for s in RESERVED_STEMS}
    for rel in rels:
        stem, ext = os.path.splitext(os.path.basename(rel))
        name = stem
        if name.lower() in taken:
            folder = re.sub(r"[\\/]+", "_", os.path.dirname(rel)).strip("_")
            name = "%s_%s" % (folder, stem) if folder else stem
        base, counter = name, 2
        while name.lower() in taken:
            name = "%s_%d" % (base, counter)
            counter += 1
        taken.add(name.lower())
        out[rel] = prefix + name + ext
    return out


def load_previous(out: str) -> tuple[dict[str, dict], dict]:
    """Entries and settings from the last run in this output folder.

    Resume uses these to tell "already done" apart from "the input changed under us".
    An unreadable or missing manifest returns nothing, which resume treats as untrusted.
    """
    path = os.path.join(out, "dataset-manifest.json")
    if not os.path.isfile(path):
        return {}, {}
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        entries = {e["out_image"]: e for e in data.get("entries", []) if e.get("out_image")}
        return entries, data.get("settings") or legacy_settings(data)
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return {}, {}


def legacy_settings(data: dict) -> dict:
    """Settings of a manifest written before the `settings` block existed.

    Only what such a manifest recorded at the top level is returned (plus
    LEGACY_SETTINGS, what the tool did then), and `_partial` tells the comparison to
    look at these keys alone. A manifest with no `mode` either records nothing to
    compare, so resume refuses it.
    """
    if "mode" not in data:
        return {"_unknown": True}
    out = {"_partial": True, **LEGACY_SETTINGS}
    for key in ("mode", "type", "concept", "append_concept", "threshold",
                "character_threshold", "max_tags"):
        if key in data:
            out[key] = data[key]
    if "trigger" in data:
        out["trigger"] = normalize_tag(data.get("trigger") or "")
    if "concept" in out:
        out["concept"] = (out["concept"] or "").strip()
    if data.get("tagger"):
        out["tagger"] = data["tagger"]
    return out


def config_signature(args) -> dict:
    """Everything that changes what a caption says.

    Resume refuses to mix captions built under different settings, because a caption
    from another `--type` or `--threshold` is not the caption this run would produce.
    """
    return {"mode": args.mode, "type": args.type, "trigger": normalize_tag(args.trigger),
            "concept": args.concept.strip(), "append_concept": args.append_concept,
            "threshold": args.threshold, "character_threshold": args.character_threshold,
            "max_tags": args.max_tags, "exclude": sorted(args.exclude),
            "drop_artists": args.drop_artists, "tagger": args.tagger,
            "order": args.order, "keep_bookkeeping": args.keep_bookkeeping,
            "drop_rating": args.drop_rating, "min_side": args.min_side,
            "keep_duplicates": args.keep_duplicates}


def refuse_limit_over_dataset(args, images: list[str]) -> None:
    """Refuse a `--limit` trial that would cost pairs an earlier run exported.

    The limit cuts the source list, so every pair an earlier full run made from an
    image past the limit looks like a removed source: `prune_stale` deleted it, and
    the manifest and zip shrank to the trial. Names are worked out over the whole
    list exactly as the build does (the limit keeps a prefix, so the kept images get
    the same names), and only pairs whose source is still there count. A dry run
    writes nothing and is never refused.
    """
    if args.dry_run:
        return
    previous, _ = load_previous(args.out)
    if not previous:
        return
    exported = {path_key(os.path.join(args.out, rel))
                for rel, old in previous.items() if old.get("status") == "ok"}
    taken = reserved_names()
    cut = [rel for i, rel in enumerate(out_rel_for(p, args.images, taken) for p in images)
           if i >= args.limit and path_key(os.path.join(args.out, rel)) in exported]
    if cut:
        raise Refused(
            "--limit %d would drop %d pair(s) an earlier run exported to %s (%s) from its "
            "folder, manifest and archive: their sources are only past the limit. Run the "
            "trial into its own folder, or leave --limit out."
            % (args.limit, len(cut), args.out, ", ".join(cut[:3]) + (" ..." if len(cut) > 3 else "")),
            'python TOOLS/anima_dataset.py --images "%s" --out "%s-trial" --limit %d ...'
            % (args.images, args.out.rstrip("\\/"), args.limit))


def build_entries(args, tagger_factory=None) -> tuple[list[dict], list[str]]:
    """One entry per image: where its caption came from and what it says.

    The output folder, the review file, the manifest and the zip all read this list,
    so a caption in the archive can never disagree with the caption on disk.

    Resume is only trusted when the previous manifest exists, matches the current
    settings, and recorded a successful entry whose source image *and* source caption
    are unchanged. Anything else is recomputed from the source, and a caption the user
    edited by hand is kept but reported as a conflict.

    The tagger is initialised only when at least one image actually needs inference,
    after every kind is known - including images that only need it because they changed.
    """
    skipped: list[str] = []
    images = list_images(args.images, skip=args.out, skipped=skipped)
    args.skipped_exports = skipped
    args.tagger_loaded = False
    if args.limit and len(images) > args.limit:
        refuse_limit_over_dataset(args, images)
        images = images[: args.limit]
    problems: list[str] = []

    # Decode each source once, up front: the tagger would otherwise raise on a corrupt
    # file before anything had a chance to report it.
    readable = {path: image_is_readable(path) for path in images}

    prev, prev_settings = ({}, {})
    if args.resume:
        prev, prev_settings = load_previous(args.out)
        existing = []
        if os.path.isdir(args.out):
            existing = [f for _root, _dirs, files in os.walk(args.out)
                        for f in files if f.lower().endswith(".txt")]
        if existing and not prev:
            raise SystemExit(
                "--resume needs a readable dataset-manifest.json in %s; without it there is no "
                "way to tell an edited caption from a stale one. Rerun with --force to rebuild "
                "from the sources, or --out to a new folder." % args.out)
        signature = config_signature(args)
        if prev_settings.get("_unknown"):
            raise Refused(
                "the manifest in %s records no settings, so resume cannot tell whether its captions "
                "match this run; rerun with --force to rebuild them." % args.out)
        if prev_settings.get("_partial"):
            # Written before the settings block: compare only what it recorded.
            prev_settings = {k: v for k, v in prev_settings.items() if k != "_partial"}
            keys = set(prev_settings)
        elif prev_settings:
            # A manifest from before a setting existed was built with the old behaviour.
            prev_settings = {**LEGACY_SETTINGS, **prev_settings}
            keys = set(prev_settings) | set(signature)
        else:
            keys = set()
        changed = sorted(k for k in keys if prev_settings.get(k) != signature.get(k))
        if changed:
            raise Refused(
                "the captions in %s were built with different settings (%s); rerun with --force "
                "to rebuild them under the current settings." % (args.out, ", ".join(changed)))

    # Category data from the tagger's CSV, without loading the model; a loaded tagger
    # replaces it below.
    categories = load_categories(args.tagger)
    taken: set[str] = reserved_names()
    plan = []
    # Of several byte-identical images, export the one whose caption says the most -
    # counted after the filters, so five bookkeeping tags do not beat two real ones.
    digests = {path: sha256_of(path) for path in images}
    keeper: dict[str, str] = {}
    richness: dict[str, int] = {}
    for path in images:
        if not readable[path][0]:
            continue
        txt = os.path.splitext(path)[0] + ".txt"
        tags = -1
        if os.path.isfile(txt):
            raw, _, kinds = read_caption_detail(txt)
            tags = len(refine_tags(raw, kinds, args, categories)[0])
        if digests[path] not in keeper or tags > richness[digests[path]]:
            keeper[digests[path]] = path
            richness[digests[path]] = tags
    for path in images:
        rel = out_rel_for(path, args.images, taken)
        txt = os.path.splitext(path)[0] + ".txt"
        out_caption_rel = os.path.splitext(rel)[0] + ".txt"
        has_txt = os.path.isfile(txt)
        digest = digests[path]
        caption_digest = sha256_of(txt) if has_txt else None
        if args.mode == "convert":
            base = "grabber" if has_txt else "missing-caption"
        elif args.mode == "retag":
            base = "tag"
        else:  # auto
            base = "grabber" if has_txt else "tag"

        previous = prev.get(rel)
        out_caption_path = os.path.join(args.out, out_caption_rel)
        kind = base
        if args.resume and os.path.isfile(out_caption_path) and previous:
            unchanged = (previous.get("source_sha256") == digest
                         and previous.get("source_caption_sha256") == caption_digest)
            status = previous.get("status")
            # The caption file is compared as written, not re-normalised: a capitalised
            # --append-concept is not an edit, and a lowercase rewrite of yours is.
            written = read_caption_text(out_caption_path)[0].strip()
            recorded = (previous.get("caption") or "").strip()
            if status == "conflict":
                # Unresolved stays unresolved: rerunning must not overwrite the caption you
                # kept. Only editing that caption settles it; --force rebuilds from source.
                kind = "conflict" if written and written == recorded else "resolved"
            elif status != "ok":
                kind = base          # a failed entry is never reused, however often it is rerun
            elif unchanged:
                kind = "resumed"
            elif written and written != recorded:
                kind = "conflict"
            else:
                kind = base
        size = image_dimensions(path) if readable[path][0] else (0, 0)
        skip = ""
        if readable[path][0]:
            if keeper.get(digest) != path and not args.keep_duplicates:
                skip = "duplicate"
            elif args.min_side and size != (0, 0) and min(size) < args.min_side:
                skip = "too-small"
        plan.append({"path": path, "rel": rel, "txt": txt, "has_txt": has_txt,
                     "out_caption": out_caption_rel, "kind": "skip" if skip else kind,
                     "sha": digest, "caption_sha": caption_digest, "previous": previous,
                     "readable": readable[path], "size": size, "skip": skip,
                     "duplicate_of": os.path.relpath(keeper.get(digest, path), args.images)})

    needs_inference = any(item["kind"] == "tag" for item in plan)
    tagger = None
    if needs_inference:
        factory = tagger_factory or Tagger
        try:
            tagger = factory(args.tagger)
            args.tagger_loaded = True
            categories = {name: cat for name, cat in getattr(tagger, "tags", [])} or categories
        except SystemExit as exc:
            if args.mode == "retag":
                raise
            problems.append("tagger unavailable (%s); those images were left uncaptioned" % exc)
            for item in plan:
                if item["kind"] == "tag":
                    item["kind"] = "missing-caption"

    entries: list[dict] = []
    unclassified_seen: set[str] = set()
    for item in plan:
        path, rel = item["path"], item["rel"]
        previous = item["previous"] or {}
        entry = {"image": os.path.basename(path), "source_path": path,
                 "out_rel": rel, "out_caption": item["out_caption"],
                 "caption": "", "tags": [], "origin": "", "notes": [],
                 "status": "ok", "source_sha256": item["sha"],
                 "source_caption_sha256": item["caption_sha"], "unclassified": [],
                 "width": item["size"][0], "height": item["size"][1]}

        if not item["readable"][0]:
            entry["status"] = "unreadable"
            entry["notes"].append(item["readable"][1])
            problems.append("%s: %s" % (entry["image"], item["readable"][1]))
            entries.append(entry)
            continue

        if item["skip"] == "duplicate":
            entry["status"] = "duplicate"
            entry["notes"].append("same bytes as %s" % item["duplicate_of"])
            entries.append(entry)
            continue
        if item["skip"] == "too-small":
            entry["status"] = "too-small"
            entry["notes"].append("%dx%d is under --min-side %d" % (item["size"] + (args.min_side,)))
            entries.append(entry)
            continue

        # A caption already in the output folder is kept as written: the file text is
        # the caption, its parsed tags only feed the counts and warnings.
        if item["kind"] == "resumed":
            kept_path = os.path.join(args.out, item["out_caption"])
            if read_caption_text(kept_path)[1]:
                # Not UTF-8 (a hand edit saved in a legacy code page): writing the decoded
                # text back would turn every unreadable byte into U+FFFD for good. The
                # file is left exactly as it is, out of the archive, and the run says so.
                entry.update({"origin": "resumed", "status": "caption-not-utf8"})
                entry["notes"].append("the caption in the output folder is not UTF-8; left as it is")
                problems.append("%s: %s is not UTF-8 (a hand edit in another code page?); it was "
                                "left untouched and out of the dataset - save it as UTF-8 and "
                                "run --resume again" % (entry["image"], item["out_caption"]))
                entries.append(entry)
                continue
            text, tags, cap_problems = kept_caption(kept_path)
            entry.update({"tags": tags, "origin": "resumed", "notes": cap_problems,
                          "caption": text if tags else ""})
            if not tags:
                entry["status"] = "empty-caption"
                problems.append("%s: the resumed caption in the output folder is empty" % entry["image"])
            entries.append(entry)
            continue

        if item["kind"] == "conflict":
            # Your caption, a source that moved under it: keep the work, say so, ship nothing.
            text, kept_tags, _ = kept_caption(os.path.join(args.out, item["out_caption"]))
            entry.update({"tags": kept_tags, "origin": "grabber",
                          "caption": text, "status": "conflict"})
            entry["notes"].append("you edited this caption and its source changed too")
            problems.append(
                "%s: you edited this caption and its source changed too; kept your caption, "
                "excluded from the archive - resolve and rerun" % entry["image"])
            entries.append(entry)
            continue

        if item["kind"] == "resolved":
            # You edited a conflicted caption, which is the one way to settle it by hand.
            text, tags, _ = kept_caption(os.path.join(args.out, item["out_caption"]))
            entry.update({"tags": tags, "origin": "manual", "caption": text if tags else ""})
            entry["notes"].append("you resolved an earlier conflict")
            entries.append(entry)
            continue

        if previous:
            if previous.get("source_sha256") != item["sha"]:
                entry["notes"].append("source image changed since the last run")
            if previous.get("source_caption_sha256") != item["caption_sha"]:
                entry["notes"].append("source caption changed since the last run")
            if previous.get("status") != "ok":
                entry["notes"].append("rebuilt after an earlier failure (%s)"
                                      % previous.get("status"))

        existing_tags: list[str] = []
        kinds: dict[str, str] = {}
        if item["has_txt"]:
            existing_tags, cap_problems, kinds = read_caption_detail(item["txt"])
            entry["notes"].extend(cap_problems)
            problems.extend("%s: %s" % (os.path.basename(item["txt"]), p) for p in cap_problems)

        if item["kind"] == "missing-caption":
            entry["status"] = "missing-caption"
            problems.append("%s: no caption (convert mode does not invent one)" % entry["image"])
            entries.append(entry)
            continue

        if item["kind"] == "tag" and tagger is None:
            entry["status"] = "missing-caption"
            problems.append("%s: caption needs regenerating but no tagger is loaded" % entry["image"])
            entries.append(entry)
            continue

        if item["kind"] == "tag":
            predicted = tags_from_scores(tagger.predict(path), categories, args.threshold,
                                         args.character_threshold, args.exclude, args.max_tags)
            if existing_tags:
                # --max-tags never cuts a tag you have; predictions fill what room is left.
                # The note lists exactly the predictions that made it into the caption.
                room = max(0, args.max_tags - len(existing_tags))
                kept_predictions = predicted[:room]
                added = [t for t in kept_predictions if t not in existing_tags]
                entry["notes"].append("added %d tag(s): %s" % (len(added), ", ".join(added) or "none"))
                tags = normalize_tags(existing_tags + kept_predictions)
                origin = "grabber+tagger"
            else:
                tags, origin = predicted, "tagger"
        else:
            tags, origin = existing_tags, "grabber"

        tags, refine_notes = refine_tags(tags, kinds, args, categories)
        entry["notes"].extend(refine_notes)
        tags, unclassified = policy_tail(tags, categories, args.type, args.trigger, args.concept)
        if args.order == "anima":
            tags = order_tags(tags, kinds, categories)
        entry["unclassified"] = unclassified
        if unclassified:
            unclassified_seen.update(unclassified)
        caption = compose_caption(tags, args.type, args.trigger, args.concept, args.append_concept)
        entry.update({"tags": tags, "caption": caption, "origin": origin})
        if not caption:
            entry["status"] = "empty-caption"
            problems.append("%s: caption ended up empty" % entry["image"])
        entries.append(entry)

    # Every entry that claims success is checked here, once. Images were decoded up
    # front; a manually resolved conflict is not proof that its caption is usable.
    for entry in entries:
        if entry["status"] != "ok":
            continue
        if not entry["caption"].strip():
            entry["status"] = "empty-caption"
            problems.append("%s: caption is empty" % entry["image"])

    if unclassified_seen:
        problems.append(
            "style mode could not classify %d tag(s) (%s); they were kept and listed in the review file"
            % (len(unclassified_seen), ", ".join(sorted(unclassified_seen)[:8])))
    return entries, problems


def write_dataset(entries: list[dict], args) -> tuple[list[str], list[str]]:
    """Copy images and write converted captions into the output folder.

    A destination is refreshed whenever its bytes no longer match the source, so
    `--force` after editing an image cannot leave the old picture next to the new
    caption. Writes go through a temporary file and a replace, so an interrupted run
    never leaves a half-written pair behind.
    """
    import shutil

    written, problems = [], []
    for entry in entries:
        if entry["status"] != "ok":
            continue
        image_out = os.path.join(args.out, entry["out_rel"])
        caption_out = os.path.join(args.out, entry["out_caption"])
        try:
            os.makedirs(os.path.dirname(image_out) or args.out, exist_ok=True)
            stale = True
            if os.path.exists(image_out):
                try:
                    stale = sha256_of(image_out) != entry["source_sha256"]
                except OSError:
                    stale = True
            if stale:
                if os.path.exists(image_out):
                    entry["notes"].append("image refreshed from source")
                # copyfile, not copy2: copy2 carries a read-only source attribute over,
                # and the next refresh of that copy then fails to replace it.
                part = image_out + ".part"
                make_writable(part)
                shutil.copyfile(entry["source_path"], part)
                st = os.stat(entry["source_path"])
                os.utime(part, ns=(st.st_atime_ns, st.st_mtime_ns))
                make_writable(image_out)
                os.replace(part, image_out)
            atomic_write(caption_out, entry["caption"] + "\n")
            written.append(entry["out_rel"])
        except OSError as exc:
            # The folder no longer holds what the entry says: it is not ok, it is not
            # archived, and the run exits 2.
            for part in (image_out + ".part", caption_out + ".part"):
                remove_quietly(part)
            entry["status"] = "write-failed"
            entry["notes"].append("could not write: %s" % exc)
            problems.append("%s: could not write: %s" % (entry["out_rel"], exc))
    return written, problems


def make_writable(path: str) -> None:
    """Clear the read-only attribute of one of our own output files, if it has one."""
    try:
        mode = os.stat(path).st_mode
        if not mode & stat.S_IWRITE:
            os.chmod(path, mode | stat.S_IWRITE)
    except OSError:
        pass


def remove_quietly(path: str) -> None:
    try:
        if os.path.isfile(path):
            make_writable(path)
            os.remove(path)
    except OSError:
        pass


def atomic_write(path: str, data: str | bytes) -> None:
    """Write `path` through `path.part` and a replace: a reader sees the old file or
    the new one, never half of it. Text is UTF-8 with the newlines given."""
    part = path + ".part"
    make_writable(part)
    try:
        if isinstance(data, str):
            with open(part, "w", encoding="utf-8", newline="") as f:
                f.write(data)
        else:
            with open(part, "wb") as f:
                f.write(data)
        make_writable(path)
        os.replace(part, path)
    except OSError:
        remove_quietly(part)
        raise


def prune_stale(previous: dict[str, dict], entries: list[dict], out_dir: str) -> tuple[list[str], list[str]]:
    """Remove pairs an earlier run exported that this run no longer exports.

    Without this, a rebuild after a source image was deleted (or became a duplicate,
    or too small) left the old pair in the folder, and `validate` failed the
    dataset the tool had just written. Only files the previous manifest recorded
    are touched, and only while they still hold what that run wrote: an image with
    the recorded hash, a caption with the recorded text. Anything changed by hand is
    kept and reported.

    Only two cases prune: the source is gone, or this run deliberately leaves the
    image out (duplicate, too small). A failure - no tagger this time, an unreadable
    source, an empty caption - keeps the previous pair: the run already exits non-zero,
    and a transient outage must not cost the work. A conflict keeps its caption.

    A path this run's entries own is never removed, compared as the file system sees
    it: a source folder renamed by case (`Sub` to `sub`), or a new `a.jpg` that takes
    `a.txt` and moves the old pair to `a_png.png`, must not cost the pair just written.

    Returns (removed relative paths, problems).
    """
    owned = set()
    for e in entries:
        if e["status"] in ("duplicate", "too-small"):
            continue
        owned.add(path_key(os.path.join(out_dir, e["out_rel"])))
        owned.add(path_key(os.path.join(out_dir, e["out_caption"])))
    removed, problems = [], []
    for rel, old in previous.items():
        if old.get("status") != "ok":
            continue
        image = os.path.join(out_dir, rel)
        caption_rel = old.get("out_caption") or (os.path.splitext(rel)[0] + ".txt")
        caption = os.path.join(out_dir, caption_rel)
        for path, rel_path, ours in (
                (image, rel, lambda p: sha256_of(p) == old.get("source_sha256")),
                (caption, caption_rel,
                 lambda p: read_caption_text(p)[0].strip() == (old.get("caption") or "").strip())):
            if path_key(path) in owned or not os.path.isfile(path):
                continue
            try:
                if ours(path):
                    make_writable(path)
                    os.remove(path)
                    removed.append(rel_path)
                else:
                    problems.append("%s is no longer part of the dataset but was changed by hand, so it "
                                    "was kept; move or delete it yourself" % rel_path)
            except OSError as exc:
                problems.append("%s: could not remove a stale file: %s" % (rel_path, exc))
    return removed, problems


def review_rows(entries: list[dict]) -> list[dict]:
    return [{"image": e["out_rel"], "origin": e["origin"] or e["status"],
             "tags": len(e["tags"]), "caption": e["caption"],
             "notes": "; ".join(e["notes"]) or (e["status"] if e["status"] != "ok" else "")}
            for e in entries]


def write_review(entries: list[dict], out_dir: str) -> str:
    import io

    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, "_review.tsv")
    buffer = io.StringIO(newline="")
    writer = csv.DictWriter(buffer, fieldnames=["image", "origin", "tags", "caption", "notes"],
                            delimiter="\t")
    writer.writeheader()
    for row in review_rows(entries):
        writer.writerow(row)
    atomic_write(path, buffer.getvalue())
    return path


def skipped_warning(skipped: list[str]) -> str:
    """One line for source subfolders left out because they hold an earlier export."""
    if not skipped:
        return ""
    return ("skipped %d subfolder(s) holding a dataset-manifest.json (an earlier export, not "
            "source material): %s" % (len(skipped), ", ".join(skipped[:6]) + (" ..." if len(skipped) > 6 else "")))


def dataset_warnings(entries: list[dict], skipped: list[str] | None = None) -> list[str]:
    """Tags that get baked in, thin captions, images and folders that were left out."""
    warnings = [skipped_warning(skipped)] if skipped else []
    ok = [e for e in entries if e["status"] == "ok"]
    counts: dict[str, int] = {}
    for entry in ok:
        for tag in entry["tags"]:
            counts[tag] = counts.get(tag, 0) + 1
    for tag, count in sorted(counts.items(), key=lambda kv: kv[1], reverse=True)[:5]:
        if count >= max(5, int(len(ok) * 0.8)):
            warnings.append("tag '%s' appears in %d of %d captions - if that is not always true, "
                            "it teaches the LoRA to bake it in" % (tag, count, len(ok)))
    for entry in ok:
        if not entry["tags"]:
            warnings.append("%s got no tags - caption it by hand" % entry["out_rel"])
        elif len(entry["tags"]) < 4:
            warnings.append("%s has only %d tags - check it by eye" % (entry["out_rel"], len(entry["tags"])))
    for entry in entries:
        if entry["status"] != "ok":
            warnings.append("%s was not included (%s)" % (entry["image"], entry["status"]))
    small = [e for e in ok if e.get("width") and min(e["width"], e["height"]) < 768]
    if small:
        warnings.append("%d image(s) are under 768 px on the short side; they train soft "
                        "(pass --min-side 768 to leave them out)" % len(small))
    return warnings


def size_summary(entries: list[dict]) -> dict:
    sides = sorted(min(e["width"], e["height"]) for e in entries if e.get("width"))
    if not sides:
        return {}
    shape = {"portrait": 0, "square": 0, "landscape": 0}
    for e in entries:
        if not e.get("width"):
            continue
        ratio = e["width"] / e["height"]
        shape["square" if 0.9 <= ratio <= 1.1 else "portrait" if ratio < 0.9 else "landscape"] += 1
    return {"short_side_min": sides[0], "short_side_median": sides[len(sides) // 2],
            "short_side_max": sides[-1], "under_768": sum(1 for v in sides if v < 768),
            "under_1024": sum(1 for v in sides if v < 1024), "shape": shape}


def build_manifest(args, entries: list[dict], weights_sha: str | None = None) -> dict:
    ok = [e for e in entries if e["status"] == "ok"]
    layout = getattr(args, "zip_layout", "flat")
    prefix = ""
    if layout == "kohya":
        prefix = "%d_%s/" % (max(1, int(getattr(args, "repeats", 1))),
                             re.sub(r"[^A-Za-z0-9 _-]+", "", normalize_tag(args.trigger) or "concept"))
    names = {} if layout == "tree" else flat_names([e["out_rel"] for e in ok], prefix)
    for entry in entries:
        zip_image = names.get(entry["out_rel"], entry["out_rel"]).replace(os.sep, "/")
        entry["zip_image"] = zip_image
        entry["zip_caption"] = os.path.splitext(zip_image)[0] + ".txt"
    excluded: dict[str, int] = {}
    for entry in entries:
        if entry["status"] != "ok":
            excluded[entry["status"]] = excluded.get(entry["status"], 0) + 1
    return {
        "tool": TOOL_NAME,
        "manifest_version": 2,
        "zip_layout": layout,
        "excluded": excluded,
        "sizes": size_summary(ok),
        "mode": args.mode,
        "type": args.type,
        # The trigger as the captions carry it, so trigger.txt and validate agree with them.
        "trigger": normalize_tag(args.trigger),
        "concept": args.concept,
        "append_concept": bool(args.append_concept),
        "tagger": args.tagger if args.mode in ("auto", "retag") else None,
        "tagger_weights_sha256": weights_sha,
        "settings": config_signature(args),
        "threshold": args.threshold,
        "character_threshold": args.character_threshold,
        "max_tags": args.max_tags,
        "images_seen": len(entries),
        "images_exported": len(ok),
        "sources": {s: sum(1 for e in ok if e["origin"] == s)
                    for s in ("grabber", "tagger", "grabber+tagger", "resumed", "manual")},
        "entries": [{"image": e["image"], "out_image": e["out_rel"],
                     "out_caption": e["out_caption"], "caption": e["caption"],
                     "tags": e["tags"], "origin": e["origin"], "status": e["status"],
                     "notes": e["notes"], "source_sha256": e["source_sha256"],
                     "source_caption_sha256": e["source_caption_sha256"],
                     "unclassified": e.get("unclassified", []),
                     "width": e.get("width", 0), "height": e.get("height", 0),
                     "zip_image": e["zip_image"], "zip_caption": e["zip_caption"]}
                    for e in entries],
        "warnings": dataset_warnings(entries, getattr(args, "skipped_exports", None)),
    }


def is_our_archive(path: str) -> bool:
    """A zip that holds a dataset-manifest.json this tool wrote."""
    import zipfile

    try:
        with zipfile.ZipFile(path) as zf:
            data = json.loads(zf.read("dataset-manifest.json").decode("utf-8"))
        return isinstance(data, dict) and data.get("tool") in OUR_TOOL_NAMES
    except (OSError, KeyError, ValueError, zipfile.BadZipFile):
        return False


def export_zip(out_dir: str, manifest: dict, zip_path: str) -> str:
    """Archive each image with the caption the manifest says belongs to it.

    Writes `zip_path` as given; the build writes to a `.part` and replaces the real
    name only after `verify_zip` passed.
    """
    import zipfile

    # strict_timestamps=False: a source dated before 1980 (some extractors write
    # epoch 0) or after 2107 is stored as the nearest date a zip can hold, instead
    # of ZipFile.write raising half-way through the archive.
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED, strict_timestamps=False) as zf:
        for entry in manifest["entries"]:
            if entry["status"] != "ok":
                continue
            zf.write(os.path.join(out_dir, entry["out_image"]),
                     entry.get("zip_image") or entry["out_image"])
            zf.writestr(entry.get("zip_caption") or entry["out_caption"], entry["caption"] + "\n")
        if manifest.get("trigger"):
            zf.writestr("trigger.txt", manifest["trigger"] + "\n")
        zf.writestr("dataset-manifest.json", json.dumps(manifest, indent=2))
    return zip_path


def verify_zip(zip_path: str, manifest: dict) -> list[str]:
    """Reopen the archive and check every pair against the manifest.

    Captions are compared as text and images by hash: a file with the right name and
    the wrong bytes is exactly the failure a name check cannot see.
    """
    import zipfile

    problems = []
    with zipfile.ZipFile(zip_path) as zf:
        names = set(zf.namelist())
        for entry in manifest["entries"]:
            if entry["status"] != "ok":
                continue
            image_name = (entry.get("zip_image") or entry["out_image"]).replace("\\", "/")
            caption_name = (entry.get("zip_caption") or entry["out_caption"]).replace("\\", "/")
            if image_name not in names:
                problems.append("missing image in archive: " + image_name)
            else:
                digest = hashlib.sha256(zf.read(image_name)).hexdigest()
                if digest != entry["source_sha256"]:
                    problems.append("image bytes differ from the source: " + image_name)
            if caption_name not in names:
                problems.append("missing caption in archive: " + caption_name)
                continue
            body = zf.read(caption_name).decode("utf-8").strip()
            if body != entry["caption"].strip():
                problems.append("caption mismatch in archive: " + caption_name)
    return problems


def sha256_of(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(4 * 1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


# ------------------------------------------------------------------ inspect

def inspect_folder(folder: str, near: bool = True, near_limit: int = 4000) -> dict:
    """Read-only report on a source folder. Decides nothing and writes nothing."""
    skipped: list[str] = []
    images = list_images(folder, skipped=skipped)
    by_hash: dict[str, list[str]] = {}
    unreadable, missing_caption, sizes = [], [], []
    tag_counts: dict[str, int] = {}
    namespaces: dict[str, int] = {}
    bookkeeping: dict[str, int] = {}
    caption_problems, thin = [], []
    hashes: list[tuple[str, int]] = []
    captioned = 0
    for path in images:
        rel = os.path.relpath(path, folder)
        ok, why = image_is_readable(path)
        if not ok:
            unreadable.append({"image": rel, "error": why})
            continue
        by_hash.setdefault(sha256_of(path), []).append(rel)
        width, height = image_dimensions(path)
        if width:
            sizes.append({"image": rel, "width": width, "height": height})
        if near and len(images) <= near_limit:
            value = dhash(path)
            if value is not None:
                hashes.append((rel, value))
        txt = os.path.splitext(path)[0] + ".txt"
        if not os.path.isfile(txt):
            missing_caption.append(rel)
            continue
        captioned += 1
        tags, problems, kinds = read_caption_detail(txt)
        for problem in problems:
            caption_problems.append({"caption": os.path.relpath(txt, folder), "problem": problem})
        if 0 < len(tags) < 4:
            thin.append(rel)
        for kind in kinds.values():
            namespaces[kind] = namespaces.get(kind, 0) + 1
        for tag in tags:
            tag_counts[tag] = tag_counts.get(tag, 0) + 1
            if is_bookkeeping(tag):
                bookkeeping[tag] = bookkeeping.get(tag, 0) + 1

    image_stems = {os.path.splitext(path)[0].lower() for path in images}
    orphans = []
    for root, dirs, files in os.walk(folder):
        dirs[:] = [d for d in dirs if not os.path.isfile(os.path.join(root, d, "dataset-manifest.json"))]
        for name in sorted(files):
            if name.lower().endswith(".txt"):
                full = os.path.join(root, name)
                if os.path.splitext(full)[0].lower() not in image_stems:
                    orphans.append(os.path.relpath(full, folder))

    duplicates = [group for group in by_hash.values() if len(group) > 1]
    # Two copies of one file are already an exact duplicate; only that pair is left
    # out of the near list. Members of two different exact groups can still be near
    # each other, and that is the pair the near list exists to show.
    group_of = {name: index for index, group in enumerate(duplicates) for name in group}
    near_pairs = []
    if hashes:
        for i in range(len(hashes)):
            for j in range(i + 1, len(hashes)):
                distance = (hashes[i][1] ^ hashes[j][1]).bit_count()
                same_group = (hashes[i][0] in group_of
                              and group_of.get(hashes[j][0]) == group_of[hashes[i][0]])
                if distance <= 4 and not same_group:
                    near_pairs.append({"a": hashes[i][0], "b": hashes[j][0], "distance": distance})
    entries = [{"width": s["width"], "height": s["height"]} for s in sizes]
    usable = len(images) - len(unreadable)
    common = sorted(tag_counts.items(), key=lambda kv: (-kv[1], kv[0]))
    baked = [tag for tag, count in common if captioned >= 5 and count >= captioned * 0.8]

    mode = "convert" if not missing_caption else "auto"
    command = 'python TOOLS/anima_dataset.py --images "%s" --mode %s --trigger <token> --zip <name>.zip' % (folder, mode)
    advice = []
    if missing_caption:
        advice.append("%d image(s) have no caption: --mode auto tags them (needs the tagger), "
                      "--mode convert leaves them out and says so" % len(missing_caption))
    if duplicates:
        advice.append("%d exact duplicate group(s) are left out automatically" % len(duplicates))
    if near_pairs:
        advice.append("%d near-duplicate pair(s): keep the better of each by hand" % len(near_pairs))
    small = sum(1 for s in sizes if min(s["width"], s["height"]) < 768)
    if small:
        advice.append("%d image(s) are under 768 px on the short side: add --min-side 768 to leave them out" % small)
    if bookkeeping:
        advice.append("post-bookkeeping tags (%s) are dropped automatically" % ", ".join(sorted(bookkeeping)[:6]))
    if baked:
        advice.append("in at least 80%% of captions: %s. If one of these is the concept itself, "
                      "leave it; if not, --exclude it or it gets baked in" % ", ".join(baked[:8]))
    if skipped:
        advice.append(skipped_warning(skipped))

    # What the suggested build would leave out for a problem (exit 2 there, so exit 2 here).
    problems = [] if usable else ["no usable image in the folder"]
    problems += ["%s does not decode" % u["image"] for u in unreadable]
    problems += ["%s: %s" % (c["caption"], c["problem"]) for c in caption_problems]
    if missing_caption:
        why = tagger_unavailable()
        if why:
            problems.append("%d image(s) have no caption and the tagger cannot run (%s)"
                            % (len(missing_caption), why))
    return {
        "schema": 1, "folder": os.path.abspath(folder),
        "problems": problems, "skipped_exports": skipped,
        "images": len(images), "usable": usable, "captioned": captioned,
        "missing_caption": missing_caption, "orphan_captions": orphans,
        "unreadable": unreadable, "caption_problems": caption_problems,
        "exact_duplicates": duplicates,
        "near_duplicates": near_pairs if hashes else None,
        "sizes": size_summary(entries), "thin_captions": thin,
        "tags": {"unique": len(tag_counts), "top": [{"tag": t, "count": c} for t, c in common[:30]],
                 "in_most_captions": baked, "declared_kinds": namespaces,
                 "bookkeeping": bookkeeping},
        "advice": advice, "next": command,
    }


def print_inspect(report: dict) -> None:
    print("%s" % report["folder"])
    print("  images %d, usable %d, captioned %d, no caption %d, unreadable %d"
          % (report["images"], report["usable"], report["captioned"],
             len(report["missing_caption"]), len(report["unreadable"])))
    if report["orphan_captions"]:
        print("  captions with no image: %d" % len(report["orphan_captions"]))
    sizes = report["sizes"]
    if sizes:
        print("  short side min/median/max %d/%d/%d, under 768: %d, under 1024: %d"
              % (sizes["short_side_min"], sizes["short_side_median"], sizes["short_side_max"],
                 sizes["under_768"], sizes["under_1024"]))
        print("  shape " + ", ".join("%s %d" % kv for kv in sizes["shape"].items()))
    print("  exact duplicate groups %d, near-duplicate pairs %s"
          % (len(report["exact_duplicates"]),
             "not checked" if report["near_duplicates"] is None else len(report["near_duplicates"])))
    print("  unique tags %d; top: %s" % (report["tags"]["unique"],
          ", ".join("%s (%d)" % (t["tag"], t["count"]) for t in report["tags"]["top"][:10])))
    for line in report["advice"]:
        print("  - " + line)
    if report["problems"]:
        print("  the build would leave these out (exit 2):")
        for line in report["problems"][:20]:
            print("    " + line)
    print("next: " + report["next"])


# ----------------------------------------------------------------- validate

def validate_dataset(path: str, trigger: str = "") -> dict:
    """Check a finished dataset, as a folder or as the archive that gets uploaded.

    Every image needs one non-empty caption with the same name, every caption needs
    its image, and when a manifest is present every image must still be the file the
    manifest recorded. Nothing is repaired.
    """
    import io
    import zipfile
    import zlib

    problems: list[str] = []
    files: dict[str, object] = {}
    is_zip = os.path.isfile(path)
    if is_zip:
        try:
            archive = zipfile.ZipFile(path)
        except (zipfile.BadZipFile, OSError) as exc:
            return {"schema": 1, "path": os.path.abspath(path), "kind": "archive", "pairs": 0,
                    "status": "FAIL", "problems": ["not a readable zip: %s" % exc]}
        try:
            bad = archive.testzip()
        except (zipfile.BadZipFile, zlib.error, EOFError, OSError) as exc:
            # testzip() catches only a CRC mismatch; a member that does not inflate
            # raises here. The per-member reads below name every bad one.
            bad = None
            problems.append("archive does not decompress cleanly: %s" % exc)
        if bad:
            problems.append("corrupt member in archive: " + bad)
        for name in archive.namelist():
            if not name.endswith("/"):
                files[name] = name

        def read(key):
            # A member that fails its CRC or does not inflate is a FAIL with its name,
            # not a traceback: testzip() above only reports the first bad one.
            try:
                return archive.read(key)
            except (zipfile.BadZipFile, zlib.error, EOFError, OSError) as exc:
                problems.append("cannot read %s from the archive: %s" % (key, exc))
                return None
    elif os.path.isdir(path):
        archive = None
        for root, _dirs, names in os.walk(path):
            for name in names:
                full = os.path.join(root, name)
                files[os.path.relpath(full, path).replace(os.sep, "/")] = full

        def read(key):
            with open(files[key], "rb") as handle:
                return handle.read()
    else:
        return {"schema": 1, "path": os.path.abspath(path), "kind": "missing", "pairs": 0,
                "status": "FAIL", "problems": ["no such folder or archive"]}

    manifest = None
    if "dataset-manifest.json" in files:
        blob = read("dataset-manifest.json")
        try:
            manifest = json.loads(blob.decode("utf-8")) if blob is not None else None
        except (ValueError, UnicodeDecodeError) as exc:
            problems.append("dataset-manifest.json does not parse: %s" % exc)
    trigger = normalize_tag(trigger or (manifest or {}).get("trigger") or "")

    images = sorted(n for n in files if os.path.splitext(n)[1].lower() in IMAGE_EXT)
    # A root trigger.txt is the archive's own file - unless a root image is named
    # trigger, in which case it is that image's caption.
    root_stems = {os.path.splitext(n)[0].lower() for n in images if "/" not in n}
    captions = {n for n in files if n.lower().endswith(".txt")
                and not (n.lower() == "trigger.txt" and "trigger" not in root_stems)}
    folders = {os.path.dirname(n) for n in images}
    if is_zip and len(folders) > 1:
        problems.append("images sit in %d different folders; an upload trainer expects the pairs "
                        "together" % len(folders))
    seen_stems: dict[str, str] = {}
    hashes: dict[str, str] = {}
    digests: dict[str, str] = {}
    pairs = 0
    for name in images:
        stem = os.path.splitext(name)[0]
        if stem.lower() in seen_stems:
            problems.append("%s and %s share one caption name" % (seen_stems[stem.lower()], name))
        seen_stems[stem.lower()] = name
        data = read(name)
        if data is None:
            continue
        digest = hashlib.sha256(data).hexdigest()
        digests[name] = digest
        if digest in hashes:
            problems.append("%s is a byte-for-byte duplicate of %s" % (name, hashes[digest]))
        hashes.setdefault(digest, name)
        try:
            from PIL import Image
            with Image.open(io.BytesIO(data)) as im:
                im.verify()
            # verify() passes a truncated JPEG; decoding the pixels does not.
            with Image.open(io.BytesIO(data)) as im:
                im.load()
        except ImportError:
            pass
        except Exception as exc:  # noqa: BLE001
            problems.append("%s does not decode: %s" % (name, exc))
        caption_name = stem + ".txt"
        if caption_name not in captions:
            problems.append("%s has no caption" % name)
            continue
        blob = read(caption_name)
        if blob is None:
            continue
        text = blob.decode("utf-8", errors="replace").strip()
        if not text:
            problems.append("%s is empty" % caption_name)
            continue
        if trigger and normalize_tag(text.split(",")[0]) != trigger:
            problems.append("%s does not start with the trigger '%s'" % (caption_name, trigger))
        pairs += 1
    stems = {os.path.splitext(n)[0] for n in images}
    for name in sorted(captions):
        if os.path.splitext(name)[0] not in stems and os.path.basename(name) != "_review.tsv":
            problems.append("%s has no image" % name)

    if manifest:
        key = "zip_image" if is_zip else "out_image"
        recorded = [e for e in manifest.get("entries", []) if e.get("status") == "ok"]
        # In a folder on a case-blind file system, `sub/x.png` in the manifest is the
        # `Sub/x.png` on disk; an archive's names are exact.
        folded = {} if is_zip else {fold(n): n for n in files}
        for entry in recorded:
            name = (entry.get(key) or entry.get("out_image") or "").replace("\\", "/")
            if name not in files and fold(name) in folded and os.path.exists(os.path.join(path, name)):
                name = folded[fold(name)]
            if name not in files:
                problems.append("manifest lists %s but it is not here" % name)
            else:
                # Hashed once above for every image; read again only for a name the
                # image pass did not cover.
                digest = digests.get(name)
                if digest is None and name not in images:
                    blob = read(name)
                    digest = hashlib.sha256(blob).hexdigest() if blob is not None else None
                if digest is not None and digest != entry.get("source_sha256"):
                    problems.append("%s is not the image the manifest recorded" % name)
        if len(recorded) != len(images):
            problems.append("manifest records %d pair(s), found %d image(s)" % (len(recorded), len(images)))
    if not images:
        problems.append("no images found")
    if archive is not None:
        archive.close()
    return {"schema": 1, "path": os.path.abspath(path), "kind": "archive" if is_zip else "folder",
            "pairs": pairs, "images": len(images), "trigger": trigger or None,
            "manifest": bool(manifest), "status": "FAIL" if problems else "PASS",
            "problems": problems}


# --------------------------------------------------------------------- main

def error_document(command: str, code: int, message: str, example: str | None) -> dict:
    """What --json prints when there is no report to print: ok false, the reason, and
    one command that works."""
    return {"schema": 1, "ok": False, "exit": code, "command": command,
            "error": {"message": message, "example": example or EXAMPLES[command]}}


def print_json(document: dict) -> None:
    print(json.dumps(document, indent=2, ensure_ascii=False))


def run_command(command: str, body, argv: list[str]) -> int:
    """Run one command so that every way it can end has the documented exit code and,
    with --json, stdout ends with exactly one JSON document.

    0 done and clean; 1 refused or failed (a Refused/SystemExit with a message, an
    unexpected exception, an archive that does not verify); 2 bad arguments, or the
    command ran and something was left out or did not pass.

    Without --json a refusal is re-raised as the SystemExit it is, so a caller that
    imports `main` still catches it and reads the message from `str(exc)`.
    """
    json_mode = "--json" in argv
    try:
        return body(argv)
    except UsageFault as exc:
        exc.parser.print_usage(sys.stderr)
        print("%s: error: %s" % (exc.parser.prog, exc), file=sys.stderr)
        print("example: " + EXAMPLES[command], file=sys.stderr)
        if json_mode:
            print_json(error_document(command, 2, str(exc), EXAMPLES[command]))
            return 2
        raise SystemExit(2) from None
    except SystemExit as exc:
        if json_mode and isinstance(exc.code, str):
            print(exc.code, file=sys.stderr)
            print_json(error_document(command, 1, exc.code, getattr(exc, "example", None)))
            return 1
        raise
    except Exception as exc:  # noqa: BLE001 - the last line of defence for --json callers
        if not json_mode:
            raise
        import traceback

        traceback.print_exc()
        print_json(error_document(command, 1, "%s: %s" % (type(exc).__name__, exc), None))
        return 1


def main_inspect(argv: list[str]) -> int:
    ap = Parser(prog="anima_dataset.py inspect",
                description="Report on a source folder. Writes nothing.",
                epilog="Exit codes: 0 the suggested build would leave nothing out for a problem; "
                       "2 it would (unreadable image, broken caption, no caption and no tagger), "
                       "or a bad argument; 1 refused (not a folder).")
    ap.add_argument("--images", required=True, help="source folder (read-only)")
    ap.add_argument("--no-near", action="store_true",
                    help="skip the near-duplicate pass (it compares every pair; slow past a few "
                         "thousand images, and skipped by itself above 4000)")
    ap.add_argument("--json", action="store_true", help="print the report as one JSON document")
    args = ap.parse_args(argv)
    if not os.path.isdir(args.images):
        raise Refused("not a folder: " + args.images)
    report = inspect_folder(args.images, near=not args.no_near)
    code = 0 if report["usable"] and not report["problems"] else 2
    if args.json:
        doc = {"ok": code == 0, **report, "exit": code}
        if code:
            doc["error"] = {"message": "%d problem(s) the build would leave out"
                                       % max(1, len(report["problems"])),
                            "example": report["next"]}
        print_json(doc)
    else:
        print_inspect(report)
    return code


def main_validate(argv: list[str]) -> int:
    ap = Parser(prog="anima_dataset.py validate",
                description="Check a dataset folder or archive. Changes nothing.",
                epilog="Exit codes: 0 PASS; 2 FAIL (each problem is listed) or a bad argument; "
                       "1 an unexpected error.")
    ap.add_argument("path", help="dataset folder or .zip")
    ap.add_argument("--trigger", default="", help="expect every caption to start with this")
    ap.add_argument("--json", action="store_true", help="print the report as one JSON document")
    args = ap.parse_args(argv)
    report = validate_dataset(args.path, args.trigger)
    code = 0 if report["status"] == "PASS" else 2
    if args.json:
        doc = {"ok": code == 0, **report, "exit": code}
        if code:
            doc["error"] = {"message": "validation failed: %d problem(s)" % len(report["problems"]),
                            "example": EXAMPLES["validate"]}
        print_json(doc)
    else:
        print("%s  %s  %d pair(s)" % (report["status"], report["path"], report["pairs"]))
        for problem in report["problems"]:
            print("  - " + problem)
    return code


def tool_version() -> str:
    try:
        root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        with open(os.path.join(root, "VERSION"), encoding="utf-8") as fh:
            return fh.read().strip()
    except OSError:
        return "unknown"


def main(argv: list[str] | None = None, tagger_factory=None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    # A file name or tag the console code page cannot show must not end the run.
    for stream in (sys.stdout, sys.stderr):
        try:
            if "--json" in argv and stream is sys.stdout:
                stream.reconfigure(encoding="utf-8", errors="backslashreplace")
            else:
                stream.reconfigure(errors="backslashreplace")
        except (AttributeError, ValueError):
            pass
    if argv and argv[0] == "inspect":
        return run_command("inspect", main_inspect, argv[1:])
    if argv and argv[0] == "validate":
        return run_command("validate", main_validate, argv[1:])
    if argv and argv[0] == "build":
        argv = argv[1:]
    return run_command("build", lambda a: main_build(a, tagger_factory), argv)


def check_paths(args) -> None:
    """Refuse, before anything is read or written, every --out and --zip that would put
    a source file or a file this tool did not write at risk."""
    images, out = args.images, args.out
    example = 'python TOOLS/anima_dataset.py --images "%s" --out "<new folder>" ...' % images
    if same_path(out, images):
        raise Refused("--out must differ from --images; sources are read-only", example)
    if is_inside(images, out):
        raise Refused("--images (%s) is inside --out (%s); the dataset would be written over its "
                      "own sources. Pick an --out outside the source folder." % (images, out), example)
    occupied = os.path.isdir(out) and bool(os.listdir(out))
    if occupied and is_inside(out, images) and not is_our_manifest(os.path.join(out, "dataset-manifest.json")):
        # Its images would be skipped as the output folder, then overwritten.
        # --force does not override this: it cannot tell your files from a run that was
        # cut off before its manifest was written.
        raise Refused("--out (%s) is inside --images and holds files but no dataset-manifest.json "
                      "from this tool; they would be skipped as source and then overwritten. "
                      "If it is a dataset an interrupted run left behind, delete or move that "
                      "folder; otherwise pick an --out outside --images." % out, example)
    if occupied and not args.force and not args.resume and not args.dry_run:
        raise Refused("output folder is not empty: %s (pass --force to write into it - pairs are "
                      "refreshed from source and other files stay - or --resume to keep existing "
                      "captions)" % out)
    zip_path = args.zip_path
    if zip_path and not args.dry_run and os.path.exists(zip_path):
        if os.path.isdir(zip_path):
            raise Refused("--zip names a folder: %s" % zip_path)
        if not args.force and not is_our_archive(zip_path):
            raise Refused("--zip %s already exists and is not an archive this tool wrote; pass "
                          "--force to replace it, or name a new file" % zip_path)


def main_build(argv: list[str], tagger_factory=None) -> int:
    ap = Parser(
        description="Build an Anima LoRA dataset from a folder.",
        epilog="Other commands: `inspect --images DIR` reports on a source folder; "
               "`validate PATH` checks a finished folder or archive. "
               "Exit codes: 0 clean; 1 refused or failed (output folder, resume settings, "
               "--zip target, a --limit trial that would drop earlier pairs, archive that does not "
               "verify); 2 a bad argument, an image left out for a problem (an exact duplicate "
               "left out does not count), or nothing exported. "
               "--dry-run exits as the real run would.")
    ap.add_argument("--version", action="version", version="comfy-forge " + tool_version())
    ap.add_argument("--images", required=True, help="source folder (read-only)")
    ap.add_argument("--out", default=None,
                    help="output dataset folder (default: <images>/anima-dataset)")
    ap.add_argument("--mode", default="auto", choices=MODES,
                    help="auto: use existing .txt, tag what has none; convert: existing only; "
                         "retag: tagger merges into existing tags")
    ap.add_argument("--type", default="character", choices=TYPES,
                    help="kind of LoRA: style drops character and series tags (by prefix or "
                         "category); character, outfit and object keep every tag")
    ap.add_argument("--trigger", default="",
                    help="caption token for the concept; used for every --type, style included")
    ap.add_argument("--concept", default="", help="one sentence describing the shared idea")
    ap.add_argument("--append-concept", action="store_true",
                    help="add the concept sentence to every caption")
    ap.add_argument("--tagger", default="eva02", choices=sorted(MODELS),
                    help="WD14 v3 tagger: eva02 (more accurate) or swinv2 (faster, smaller)")
    ap.add_argument("--threshold", type=float, default=0.35,
                    help="tagger score a general tag needs (default 0.35)")
    ap.add_argument("--character-threshold", type=float, default=0.50,
                    help="tagger score a character or series tag needs (default 0.50)")
    ap.add_argument("--max-tags", type=int, default=40,
                    help="cap on tagger predictions per caption (default 40); in retag it caps "
                         "your tags plus predictions but never cuts one of yours; a caption read "
                         "from a .txt is not cut")
    ap.add_argument("--exclude", default="", help="comma-separated tags to drop")
    ap.add_argument("--drop-artists", action="store_true",
                    help="drop artist tags (@name, artist: prefix, artist category)")
    ap.add_argument("--order", default="anima", choices=ORDERS,
                    help="anima: quality, safety, count, character, series, artist, general; "
                         "source: keep the order the tags came in")
    ap.add_argument("--keep-bookkeeping", action="store_true",
                    help="keep post-bookkeeping tags such as 'commentary request' and 'bad id'")
    ap.add_argument("--drop-rating", action="store_true",
                    help="drop the safety tag made from a rating: prefix")
    ap.add_argument("--min-side", type=int, default=0,
                    help="leave out images whose short side is under this many pixels")
    ap.add_argument("--keep-duplicates", action="store_true",
                    help="keep byte-identical images instead of exporting only the one whose "
                         "caption keeps the most tags")
    ap.add_argument("--resume", action="store_true", help="keep captions already in --out")
    ap.add_argument("--dry-run", action="store_true",
                    help="print the plan, write nothing; exits as the real run would")
    ap.add_argument("--force", action="store_true",
                    help="write into a non-empty --out (files are refreshed from source, other "
                         "files stay); also lets --zip replace a file it did not write")
    ap.add_argument("--limit", type=int, default=0,
                    help="only the first N images, in folder order (0 = all); for a trial run")
    ap.add_argument("--zip", dest="zip_path", default=None, help="write and verify an upload archive")
    ap.add_argument("--zip-layout", default="flat", choices=ZIP_LAYOUTS,
                    help="flat: every pair at the archive root (Civitai upload); tree: keep source "
                         "folders; kohya: one '<repeats>_<trigger>' folder")
    ap.add_argument("--repeats", type=int, default=10, help="repeat count for --zip-layout kohya")
    ap.add_argument("--json", action="store_true",
                    help="print one JSON result on stdout; the readable report goes to stderr")
    args = ap.parse_args(argv)
    args.exclude = {normalize_tag(t) for t in args.exclude.split(",") if t.strip()}
    say = (lambda *a: print(*a, file=sys.stderr)) if args.json else print

    if not os.path.isdir(args.images):
        raise Refused("not a folder: " + args.images)
    args.out = args.out or os.path.join(args.images, "anima-dataset")
    check_paths(args)

    entries, problems = build_entries(args, tagger_factory)
    # The weights are hashed only when this run loaded the tagger: hashing 1.2 GB for a
    # folder that needed no inference cost every run several seconds.
    weights_sha = None
    if getattr(args, "tagger_loaded", False) and not args.dry_run:
        onnx_path, _ = find_model_files(args.tagger)
        weights_sha = sha256_of(onnx_path) if os.path.isfile(onnx_path) else None
    manifest = build_manifest(args, entries, weights_sha)
    if not manifest["images_exported"]:
        # A dataset with no pair is not a result: `inspect` already calls this exit 2,
        # and a build that "succeeds" with an empty manifest and zip hid it.
        problems.append("no image was exported (%d seen in %s)%s" % (
            len(entries), args.images,
            "; see the statuses in _review.tsv" if entries else ": the folder holds no image"))

    def result(code: int, error: str = "", **extra) -> int:
        if args.json:
            doc = {
                "schema": 1, "ok": code == 0, "exit": code, "out": os.path.abspath(args.out),
                "dry_run": bool(args.dry_run), "images_seen": manifest["images_seen"],
                "images_exported": manifest["images_exported"], "excluded": manifest["excluded"],
                "sources": manifest["sources"], "sizes": manifest["sizes"],
                "warnings": manifest["warnings"], "problems": problems, **extra,
            }
            if code:
                doc["error"] = {"message": error or "%d problem(s); see problems" % len(problems),
                                "example": EXAMPLES["build"]}
            print_json(doc)
        return code

    if args.dry_run:
        for entry in entries:
            say("%-44s %-16s %s" % (entry["out_rel"], entry["status"], entry["caption"][:70]))
        say("\n%d seen, %d exportable, nothing written (--dry-run)"
            % (len(entries), manifest["images_exported"]))
        for problem in problems[:20]:
            say("  -", problem)
        # Exits as the real run would: 2 when it would leave an image out for a problem.
        return result(2 if problems else 0,
                      captions=[{"image": e["out_rel"], "status": e["status"],
                                 "caption": e["caption"]} for e in entries])

    previous_entries, _ = load_previous(args.out)
    written, write_problems = write_dataset(entries, args)
    problems.extend(write_problems)
    stale, stale_problems = prune_stale(previous_entries, entries, args.out)
    problems.extend(stale_problems)
    if stale:
        say("removed %d file(s) a previous run exported that are no longer in the dataset: %s"
            % (len(stale), ", ".join(stale[:6]) + (" ..." if len(stale) > 6 else "")))
    # Built again after the write: an entry whose write failed is no longer ok, and the
    # manifest and the archive must say what the folder really holds.
    manifest = build_manifest(args, entries, weights_sha)
    os.makedirs(args.out, exist_ok=True)
    manifest_path = os.path.join(args.out, "dataset-manifest.json")
    atomic_write(manifest_path, json.dumps(manifest, indent=2))
    review_path = write_review(entries, args.out)

    if manifest["warnings"]:
        say("Warnings:")
        for warning in manifest["warnings"]:
            say("  -", warning)

    archive = None
    if args.zip_path:
        import zipfile

        # Written beside the target and moved over it only once it verified: a failed
        # run never leaves a broken archive under the name you asked for.
        part = args.zip_path + ".part"
        try:
            make_writable(part)
            export_zip(args.out, manifest, part)
            zip_problems = verify_zip(part, manifest)
            if not zip_problems:
                make_writable(args.zip_path)
                os.replace(part, args.zip_path)
        except (OSError, ValueError, zipfile.BadZipFile) as exc:
            zip_problems = ["could not write the archive: %s" % exc]
        if zip_problems:
            remove_quietly(part)
            say("archive does NOT match the dataset; %s was not written:" % args.zip_path)
            for problem in zip_problems:
                say("  -", problem)
            problems.extend(zip_problems)
            return result(1, error="archive does not match the dataset",
                          archive={"path": os.path.abspath(args.zip_path), "verified": False})
        archive = {"path": os.path.abspath(args.zip_path), "layout": args.zip_layout,
                   "verified": bool(manifest["images_exported"]),
                   "pairs": manifest["images_exported"]}
        if manifest["images_exported"]:
            say("archive verified:", args.zip_path)
        else:
            say("archive written but holds no usable pairs:", args.zip_path)

    say("\n%d seen, %d exported to %s" % (len(entries), len(written), args.out))
    if manifest["excluded"]:
        say("left out: " + ", ".join("%s %d" % kv for kv in sorted(manifest["excluded"].items())))
    say("review:", review_path)
    extra = {"manifest": manifest_path, "review": review_path, "archive": archive}
    # An exact duplicate that was left out is the tool doing its job, not a failure.
    if problems:
        say("\n%d problem(s):" % len(problems))
        for problem in problems[:20]:
            say("  -", problem)
        return result(2, **extra)
    return result(0, **extra)


if __name__ == "__main__":
    sys.exit(main())
