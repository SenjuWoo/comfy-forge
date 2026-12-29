"""Run any ComfyUI workflow: the templates ComfyUI ships, a workflow file, or the graph inside a PNG.

    python TOOLS/workflow.py templates "image to video" [--ready] [--media video]
    python TOOLS/workflow.py show NAME|FILE          what it needs, and every input you can set
    python TOOLS/workflow.py fetch NAME|FILE         its missing models: files and sizes; --yes downloads them
    python TOOLS/workflow.py run NAME|FILE --prompt "..." --input photo.png --set duration=5 --out out
    python TOOLS/workflow.py nodes "face detailer"   which nodes this backend has; `nodes KSampler` shows one
    python TOOLS/workflow.py models [loras]          which model files this backend sees
    python TOOLS/workflow.py build NAME|FILE --out graph.json   the API graph, not run

Nothing here is written for one model. The template list comes from the installed ComfyUI,
the inputs from its node catalog, so a model or node that arrives with a ComfyUI update is
usable the same day without a change to this tool.

--set takes KEY=VALUE, one or several. KEY is a name `show` prints ("duration", "57.text"), a node title or
class with an input ("KSampler.steps"), or an input name alone ("steps", every node that has
it). VALUE is read as the type the node declares; @file reads the text from a file; a local
picture, video, audio or model file is uploaded.

The backend is found on its own (--url, COMFYUI_URL, port 8188, 7820-7832) and is started
headless when none answers (--no-start refuses instead).
Exit codes: 0 done, 1 failed, 2 bad arguments, 3 no backend reachable.
"""
import argparse
import copy
import difflib
import glob
import hashlib
import json
import os
import random
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import music  # noqa: E402
import workflow_graph as wg  # noqa: E402
from music import (WARNINGS, BackendError, UsageError, ensure_backend, fail_line, http_bytes, http_json,  # noqa: E402
                   image_stack, no_backend_message, powershell, resolve_backend, save_bytes, slug, tool_version,
                   unexpected, unique_path, wait_for, warn, warnings_to)
from workflow_graph import ConvertError  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def state_folder():
    """comfy-forge's own folder, in the order of comfy-root-lib.ps1; the temp folder is cleaned by Windows."""
    if os.environ.get("COMFY_FORGE_STATE_DIR"):
        return os.environ["COMFY_FORGE_STATE_DIR"]
    local = os.path.join(os.environ.get("LOCALAPPDATA") or "", "comfy-kit")
    return local if os.environ.get("LOCALAPPDATA") and os.path.isdir(local) else os.path.join(os.path.expanduser("~"), ".comfy-kit")


CACHE = os.environ.get("COMFY_FORGE_CATALOG") or os.path.join(state_folder(), "object_info.json")
MEDIA_EXT = {
    "image": (".png", ".jpg", ".jpeg", ".webp", ".bmp", ".gif", ".tif", ".tiff", ".exr", ".avif"),
    "video": (".mp4", ".webm", ".mov", ".mkv", ".avi", ".m4v"),
    "audio": (".wav", ".mp3", ".flac", ".ogg", ".opus", ".m4a", ".aac"),
    "3d": (".glb", ".gltf", ".obj", ".fbx", ".stl", ".usdz", ".ply", ".spz", ".splat", ".ksplat"),
}
UPLOAD_FLAGS = {"image_upload": "image", "video_upload": "video", "audio_upload": "audio", "file_upload": "3d"}
# Loader input -> models subfolder, for a file whose workflow does not name the folder.
FOLDERS = {"ckpt_name": "checkpoints", "unet_name": "diffusion_models", "clip_name": "text_encoders", "vae_name": "vae",
           "lora_name": "loras", "control_net_name": "controlnet", "style_model_name": "style_models",
           "bg_removal_name": "background_removal", "audio_encoder_name": "audio_encoders", "gligen_name": "gligen"}
SEED_NAMES = ("seed", "noise_seed")
PICKLES = (".ckpt", ".pt", ".pth", ".bin")
EXAMPLE = 'comfy-forge workflow run image_z_image_turbo --prompt "a red fox in snow" --out out'


# ---------------------------------------------------------------------------
# Node catalog and template library
# ---------------------------------------------------------------------------
def load_catalog(args, log, live=False):
    """(base, stats, node catalog, where it came from).

    Reading about a workflow does not need a running backend: the last catalog seen is
    used, and only without one is a backend started. `live` insists on a backend."""
    base, stats = resolve_backend(args.url)
    if not stats and not live and os.path.isfile(CACHE):
        with open(CACHE, encoding="utf-8") as fh:
            saved = json.load(fh)
        if saved.get("url") == args.url:  # the catalog of another ComfyUI says nothing about this one
            return None, None, saved["info"], f"cached {saved.get('date')}, no backend running"
    if not stats:
        base, stats = ensure_backend(args.url, not getattr(args, "no_start", False), log)
    if not stats:
        return None, None, None, None
    info = http_json(base + "/api/object_info", timeout=180)
    try:
        os.makedirs(os.path.dirname(CACHE), exist_ok=True)
        part = f"{CACHE}.{os.getpid()}"
        with open(part, "w", encoding="utf-8") as fh:
            json.dump({"date": time.strftime("%Y-%m-%d %H:%M"), "url": args.url, "info": info}, fh)
        os.replace(part, CACHE)
    except OSError:
        pass  # the cache only saves a backend start
    return base, stats, info, "live"


def template_dirs():
    """The template folders of the installed ComfyUI."""
    given = os.environ.get("COMFY_FORGE_TEMPLATES")
    if given:
        return [given]
    code, lines = image_stack(["python"], timeout=120)
    root = os.path.dirname(lines[-1].strip()) if code == 0 and lines else ""
    if os.path.basename(root).lower() in ("scripts", "bin"):
        root = os.path.dirname(root)
    found = []
    for lib in ("Lib", os.path.join("lib", "python3*")):
        found += glob.glob(os.path.join(glob.escape(root), lib, "site-packages", "comfyui_workflow_templates*", "templates"))
    # Case-insensitive file systems find Lib twice; the package has split over folders before.
    folders = {os.path.normcase(d): d for d in found if glob.glob(os.path.join(glob.escape(d), "*.json"))}
    return list(folders.values())


class Library:
    """Every template: ComfyUI's own (on disk, else from the backend) and those of installed node packs."""

    def __init__(self, base=None):
        self.base, self.dirs, self.items = base, template_dirs(), {}
        index = None
        for folder in self.dirs:
            path = os.path.join(folder, "index.json")
            if index is None and os.path.isfile(path):
                with open(path, encoding="utf-8") as fh:
                    index = json.load(fh)
        if index is None and base:
            try:
                index = http_json(base + "/templates/index.json")
            except (OSError, ValueError):
                index = None
        for group in index or []:
            for item in group.get("templates") or []:
                self.items.setdefault(item["name"], dict(item, group=group.get("title"), type=group.get("type")))
        if base:
            try:
                packs = http_json(base + "/api/workflow_templates")
            except (OSError, ValueError):
                packs = {}
            for pack, names in packs.items() if isinstance(packs, dict) else []:
                for name in names:
                    key = f"{pack}/{name}"
                    self.items.setdefault(key, {"name": key, "title": name, "group": pack, "pack": pack,
                                                "description": f"example workflow of the node pack {pack}"})

    def load(self, name):
        item = self.items.get(name) or {}
        if item.get("pack"):
            pack, _, file = name.partition("/")
            url = f"{self.base}/api/workflow_templates/{urllib.parse.quote(pack)}/{urllib.parse.quote(file)}.json"
            return wg.unwrap(http_json(url), name)
        for folder in self.dirs:
            path = os.path.join(folder, name + ".json")
            if os.path.isfile(path):
                return wg.load_workflow(path)
        if self.base:
            return wg.unwrap(http_json(f"{self.base}/templates/{urllib.parse.quote(name)}.json"), name)
        raise UsageError(f"template {name} is listed but its file was not found")

    def search(self, words, media=None, paid=False):
        """[(score, item)], best first. Every word counts; none has to match."""
        wanted = [w for w in re.findall(r"[a-z0-9.]+", (words or "").lower()) if len(w) > 2 or w == "3d"]
        fields = (("title", 6), ("name", 5), ("models", 5), ("tags", 4), ("group", 3), ("description", 1))
        out = []
        for item in self.items.values():
            if (not paid and item.get("openSource") is False) or (media and media not in kinds_of(item)):
                continue
            score = 0
            for word in wanted:
                stem = word[:-1] if len(word) > 4 and word.endswith("s") else word
                score += max([weight for field, weight in fields if stem in str(item.get(field) or "").lower()] or [0])
            if score or not wanted:
                out.append((score, item))
        # Same score: the newer template first, so a new model is not buried under an old favourite.
        out.sort(key=lambda row: (row[0], str(row[1].get("date") or "")), reverse=True)
        return out


def kinds_of(item):
    """What a template makes: image, video, audio, 3d, text."""
    made = {str(o["mediaType"]).lower() for o in ((item.get("io") or {}).get("outputs") or []) if o.get("mediaType")}
    kind = {"llm": "text"}.get(item.get("type"), item.get("type"))
    return made | ({kind} if kind else set())


def open_workflow(ref, library):
    """(workflow, label, template entry or None) for a file path or a template name."""
    if os.path.isfile(ref):
        return wg.load_workflow(ref), os.path.splitext(os.path.basename(ref))[0], None
    lib = library()
    name = ref.removesuffix(".json")
    if name in lib.items:
        return lib.load(name), name.replace("/", "-"), lib.items[name]
    near = difflib.get_close_matches(name, lib.items, n=4, cutoff=0.4) or [i["name"] for _s, i in lib.search(name)[:4]]
    raise UsageError(f"no file and no template named {ref!r}" + (f"; close: {', '.join(near)}" if near else ""))


# ---------------------------------------------------------------------------
# Inputs
# ---------------------------------------------------------------------------
def settable(graph, info):
    """[(node id, input, spec, value)] of every input that holds a value rather than a link."""
    rows = []
    for nid, node in graph.items():
        known = info.get(node["class_type"])
        for name, value in node["inputs"].items():
            if not wg.is_link(value):
                rows.append((nid, name, (wg.find_spec(known, name) if known else None) or ["*"], value))
    return rows


def upload_kind(spec):
    options = spec[1] if len(spec) > 1 and isinstance(spec[1], dict) else {}
    return next((kind for flag, kind in UPLOAD_FLAGS.items() if options.get(flag)), None)


def media_of(path):
    ext = os.path.splitext(path)[1].lower()
    return next((kind for kind, exts in MEDIA_EXT.items() if ext in exts), None)


class Upload(str):
    """A local file the command line named, uploaded when the graph runs. A type of its own, so
    nothing written inside a workflow file can ask for a file of this PC."""


def typed(name):
    """The workflow as it goes into a suggested command. A file name is not ours: one a shell
    could read as more than a name is left for the caller to fill in."""
    if re.fullmatch(r"[\w./\\:~][\w./\\:~\-]*", name):
        return name
    return f'"{name}"' if re.fullmatch(r"[\w./\\:~\[(][\w./\\:~\-+,()\[\] ]*", name) and not name.endswith("\\") else "<the same workflow>"


def parse_value(text, spec, key):
    """A command-line value as the type the node declares. A local file is marked for upload."""
    if upload_kind(spec) and os.path.isfile(text[text.startswith("@"):]):
        return Upload(os.path.abspath(text[text.startswith("@"):]))
    try:
        text = wg.read_value(text, key)
    except wg.ConvertError as e:
        raise UsageError(str(e))
    picks = wg.choices(spec)
    if picks is not None:
        for same in (lambda p: str(p) == text, lambda p: str(p).lower() == text.lower(),
                     lambda p: re.split(r"[\\/]", str(p))[-1].lower() == text.lower()):
            hits = [p for p in picks if same(p)]
            if hits:
                return hits[0]
        if upload_kind(spec):
            raise UsageError(f"--set {key}: {text} is neither a local file nor a file the backend has")
        near = difflib.get_close_matches(text, [str(p) for p in picks], n=6, cutoff=0.3) or [str(p) for p in picks[:6]]
        raise UsageError(f"--set {key}: this backend does not offer {text!r}" + (f"; it has {', '.join(near)}" if near else ""))
    try:
        if spec[0] == "INT":
            return int(float(text)) if re.fullmatch(r"-?\d+\.0*", text) else int(text)
        if spec[0] == "FLOAT":
            return float(text)
    except ValueError:
        raise UsageError(f"--set {key}: {text!r} is not a number")
    if spec[0] == "BOOLEAN":
        if text.lower() not in ("true", "1", "on", "yes", "false", "0", "off", "no"):
            raise UsageError(f"--set {key}: {text!r} is not true or false")
        return text.lower() in ("true", "1", "on", "yes")
    if spec[0] == "STRING":
        return text
    try:
        value = json.loads(text)
    except ValueError:
        return text
    return {"__value__": value} if isinstance(value, list) else value


def split_sets(pairs):
    out = []
    for pair in pairs or []:
        key, sep, value = pair.partition("=")
        if not sep or not key.strip():
            raise UsageError(f"--set takes KEY=VALUE, got {pair!r}")
        out.append((key.strip(), value))
    return out


def set_modes(doc, enable, bypass):
    """--enable / --bypass: switch on the nodes an author left off, or pass one by."""
    if not (enable or bypass):
        return
    if wg.is_api(doc):
        raise UsageError("--enable and --bypass need an editor workflow; an API graph has no switched-off nodes")
    nodes = list(doc["nodes"]) + [n for s in wg.all_subgraphs(doc).values() for n in s["nodes"]]
    for names, mode in ((enable, 0), (bypass, wg.BYPASSED)):
        for name in names or []:
            hits = [n for n in nodes if name in (str(n["id"]), n.get("title"), n.get("type"))]
            if not hits:
                raise UsageError(f"no node {name!r}; `show` lists the switched-off ones")
            for node in hits:
                node["mode"] = mode


def title_of(node):
    return str((node.get("_meta") or {}).get("title") or node["class_type"])


def apply_sets(graph, sets, info):
    """Apply KEY=VALUE pairs that name a node input; returns the keys that matched nothing."""
    rows, missed = settable(graph, info), []
    for key, text in sets:
        head, _, tail = key.partition(".")
        hits = [r for r in rows if f"{r[0]}.{r[1]}" == key]
        if not hits and tail:
            hits = [r for r in rows if r[1] == tail and head in (graph[r[0]]["class_type"], title_of(graph[r[0]]))]
        if not hits:
            hits = [r for r in rows if r[1] == key]
        if not hits:
            # An input the graph leaves out, or feeds by a link, can still be set by its full name.
            spec = wg.find_spec(info.get(graph[head]["class_type"]), tail) if head in graph and tail else None
            if spec is None:
                missed.append(key)
                continue
            hits = [(head, tail, spec, None)]
        for nid, name, spec, _value in hits:
            graph[nid]["inputs"][name] = parse_value(text, spec, key)
    return missed


def prompt_inputs(graph, info):
    """The text boxes that describe the result: [(node id, input)], negative prompts left out."""
    feeds = {}
    for nid, node in graph.items():
        for name, value in node["inputs"].items():
            if wg.is_link(value):
                feeds.setdefault(value[0], []).append((nid, name.lower()))

    def negative(nid, seen):
        roads = []
        for other, name in feeds.get(nid, []):
            if name.startswith("negative"):
                roads.append(True)
            elif name.startswith("positive") or other in seen:
                roads.append(False)
            else:
                roads.append(negative(other, seen | {nid}))
        return bool(roads) and all(roads)

    found = []
    for nid, name, spec, value in settable(graph, info):
        options = spec[1] if len(spec) > 1 and isinstance(spec[1], dict) else {}
        if spec[0] != "STRING" or not options.get("multiline") or not isinstance(value, str):
            continue
        said = f"{name} {title_of(graph[nid])}".lower()
        if "negative" not in said and "system" not in said and not negative(nid, {nid}):
            found.append((nid, name))
    return found


def seeds_of(graph, info):
    return [(nid, name) for nid, name, _spec, value in settable(graph, info)
            if isinstance(value, int) and not isinstance(value, bool) and (
                name in SEED_NAMES or (graph[nid]["class_type"] == "PrimitiveInt" and "seed" in title_of(graph[nid]).lower()))]


# ---------------------------------------------------------------------------
# From a workflow and the command line to a graph
# ---------------------------------------------------------------------------
class Job:
    """One workflow with this command line applied: its graph, and what still stands in the way."""

    def __init__(self, doc, args, info):
        self.info, self.doc = info, copy.deepcopy(doc)
        self.links = wg.model_links(doc)
        set_modes(self.doc, getattr(args, "enable", None), getattr(args, "bypass", None))
        self.controls = self._controls()
        prompt, typed, rest = getattr(args, "prompt", None), {}, []
        if prompt is not None:
            named = [k for k, r in self.controls.items() if r["spec"][0] == "STRING"
                     and re.fullmatch(r"(positive[ _]?)?(prompt|text|caption)", str(r["label"]).lower())]
            if len(named) == 1:
                typed[named[0]], prompt = prompt, None
        for key, text in split_sets(getattr(args, "set", None)):
            hit = key if key in self.controls else next(
                (k for k, r in self.controls.items()
                 if key in (r["name"], f"{r['node']}.{r['name']}", f"{r['node']}.{r['label']}")), None)
            if hit:
                typed[hit] = text
            else:
                rest.append((key, text))
        values = {}
        for key, text in typed.items():
            row = self.controls[key]
            row["value"] = values[(str(row["node"]), row["name"])] = parse_value(text, row["spec"], key)
        self.graph = wg.fold_switches(wg.to_api(self.doc, info, values=values))
        if prompt is not None:
            self._prompt(prompt)
        missed = apply_sets(self.graph, rest, info)
        if missed:
            known = list(self.controls) + [f"{n}.{i}" for n, i, _s, _v in settable(self.graph, info)]
            near = difflib.get_close_matches(missed[0], known, n=6, cutoff=0.4)
            raise UsageError(f"--set {missed[0]}: no such input" + (f"; close: {', '.join(near)}" if near else "; `show` lists them"))
        roots = wg.output_nodes(self.graph, info)
        if roots:
            self.graph = wg.prune(self.graph, roots)
        self._assign(getattr(args, "input", None) or [])
        self.unknown, absent = wg.check(self.graph, info)
        self.absent, self.waiting = [], []
        for nid, name, value, picks in absent:
            kind = upload_kind(wg.find_spec(info[self.graph[nid]["class_type"]], name))
            if isinstance(value, Upload):
                continue
            if kind:
                self.waiting.append((f"{nid}.{name}", kind, value))
            else:
                self.absent.append((f"{nid}.{name}", value, picks))

    def _controls(self):
        """The inputs an author put on the outside of the subgraph boxes: {key: row}."""
        rows, seen = wg.box_inputs(self.doc, self.info), {}
        for row in rows:
            seen[row["label"]] = seen.get(row["label"], 0) + 1
        return {(r["label"] if seen[r["label"]] == 1 else f"{r['node']}.{r['label']}"): r for r in rows}

    def _prompt(self, text):
        found = prompt_inputs(self.graph, self.info)
        if len(found) != 1:
            names = ", ".join(f"{n}.{i}" for n, i in found[:8])
            raise UsageError("--prompt: this workflow has " + (f"{len(found)} text boxes; name one with --set: {names}"
                                                              if found else "no text box; `show` lists its inputs"))
        self.graph[found[0][0]]["inputs"][found[0][1]] = text

    def _assign(self, files):
        """--input: each file goes to the next loader of its kind, in the workflow's order."""
        slots = [(nid, name, upload_kind(spec)) for nid, name, spec, value in settable(self.graph, self.info)
                 if upload_kind(spec) and not isinstance(value, Upload)]
        for path in files:
            if not os.path.isfile(path):
                raise UsageError(f"--input not found: {path}")
            kind = media_of(path)
            hit = next((s for s in slots if s[2] == kind), None)
            if hit is None:
                raise UsageError(f"--input {path}: this workflow has no free {kind or 'matching'} loader")
            slots.remove(hit)
            self.graph[hit[0]]["inputs"][hit[1]] = Upload(os.path.abspath(path))

    def missing_models(self):
        """[{file, set, folder, url, installed_like}] of model files the backend does not have."""
        out = {}
        for key, value, picks in self.absent:
            if not str(value).lower().endswith(wg.MODEL_EXT) or value in out:
                continue
            link = self.links.get(value) or self.links.get(re.split(r"[\\/]", value)[-1]) or {}
            field = re.sub(r"_?\d+$", "", key.split(".")[-1])
            row = {"file": value, "set": key, "folder": link.get("directory") or FOLDERS.get(field) or "", "url": link.get("url")}
            like = difflib.get_close_matches(value, [str(p) for p in picks], n=3, cutoff=0.55)
            if like:
                row["installed_like"] = like
            out[value] = row
        return list(out.values())

    def paid(self):
        return sorted({n["class_type"] for n in self.graph.values() if (self.info.get(n["class_type"]) or {}).get("api_node")})

    def problems(self):
        out = [f"node {c} is not installed in this ComfyUI (update ComfyUI, or add the node pack that has it)" for c in self.unknown]
        out += [f"model {m['file']} is missing from models/{m['folder'] or '?'}" for m in self.missing_models()]
        out += [f"{key}: this backend does not offer {value!r}; it has {', '.join(str(p) for p in picks[:6]) or 'nothing to choose'}"
                for key, value, picks in self.absent if not str(value).lower().endswith(wg.MODEL_EXT)]
        out += [f"node {nid} ({title_of(self.graph[nid])}) has nothing connected to its input {name!r}"
                for nid, name in wg.unconnected(self.graph, self.info)]
        if not self.unknown and not wg.output_nodes(self.graph, self.info):
            out.append("the workflow has no node that saves or shows a result")
        return out


# ---------------------------------------------------------------------------
# Looking things up
# ---------------------------------------------------------------------------
def to_stderr(message):
    print(message, file=sys.stderr, flush=True)


def no_catalog(args):
    message = no_backend_message(args.url)
    if args.json:
        print(json.dumps({"ok": False, "error": {"message": message, "example": "comfy-forge start"}}))
    else:
        print(message)
    return 3


def cmd_templates(args):
    base, stats = resolve_backend(args.url)
    library = Library(base if stats else None)
    if not library.items:
        raise BackendError("no template library: this ComfyUI ships none, and no backend answered")
    hits = library.search(" ".join(args.words), args.media, args.paid)
    info = load_catalog(args, to_stderr)[2] if stats or os.path.isfile(CACHE) else None
    if args.ready and info is None:
        raise BackendError("which templates are ready is not known yet: the backend's node and model list was never read. "
                           "Run `comfy-forge start` once, or leave --ready out")
    rows = []
    for _score, item in hits:
        if len(rows) >= args.limit:
            break
        row = {"name": item["name"], "title": item.get("title"), "makes": sorted(kinds_of(item)), "date": item.get("date"),
               "models": item.get("models"), "size_gb": round(item["size"] / 1e9, 1) if item.get("size") else None,
               "paid": True if item.get("openSource") is False else None}
        if info:
            try:
                job = Job(library.load(item["name"]), argparse.Namespace(), info)
                row["ready"] = not job.problems() and not job.paid()
            except (ConvertError, UsageError, OSError, ValueError, KeyError):
                row["ready"] = False
        if args.ready and not row.get("ready"):
            continue
        row["about"] = str(item.get("description") or "")[:150]
        rows.append({k: v for k, v in row.items() if v is not None})
    if args.json:
        doc = {"ok": True, "matches": len(hits), "templates": rows, "next": "comfy-forge workflow show NAME --json"}
        if info is None:
            doc["note"] = "`ready` is unknown until a backend has run once: comfy-forge start"
        print(json.dumps(doc, ensure_ascii=False))
        return 0
    for row in rows:
        mark = {True: "ready", False: "needs files", None: "not checked"}[row.get("ready")]
        print(f"{row['name']}\n    {row['title']} [{', '.join(row['makes'])}] {row.get('date', '')} "
              f"{row.get('size_gb', '?')} GB, {mark}{', PAID API' if row.get('paid') else ''}")
    print(f"{len(rows)} of {len(hits)} shown" + ("" if info else "; `comfy-forge start` once to see which are ready"))
    return 0


def brief(value, size=160):
    if isinstance(value, dict):
        value = value.get("__value__", value)
    return value[:size] + "..." if isinstance(value, str) and len(value) > size else value


def describe(key, spec, value, **more):
    kind, picks = upload_kind(spec), wg.choices(spec)
    row = {"set": key, "type": f"{kind} file" if kind else "COMBO" if picks is not None else spec[0], "value": brief(value), **more}
    if picks is not None and not kind:
        row["choices"] = picks[:12] + ([f"... {len(picks) - 12} more"] if len(picks) > 12 else [])
    elif spec[0] in ("INT", "FLOAT") and len(spec) > 1:
        row.update({k: spec[1][k] for k in ("min", "max") if k in spec[1] and abs(spec[1][k]) < 1e9})
    return row


def cmd_show(args):
    base, _stats, info, source = load_catalog(args, to_stderr)
    if info is None:
        return no_catalog(args)
    doc, label, item = open_workflow(args.workflow, lambda: Library(base))
    job = Job(doc, args, info)
    outer = [describe(k, r["spec"], r["value"], box=r["box"]) for k, r in job.controls.items()]
    nodes = [describe(f"{n}.{i}", s, v, node=title_of(job.graph[n]))
             for n, i, s, v in settable(job.graph, info) if args.full or not (outer and ":" in n)]
    shown = nodes if args.full else nodes[:60]
    off = [] if wg.is_api(doc) else [f"{n['id']} {n.get('title') or n['type']}" for n in job.doc["nodes"]
                                     if n.get("mode") in (wg.MUTED, wg.BYPASSED) and n["type"] not in wg.NOTES]
    problems, missing = job.problems(), job.missing_models()
    out = {"ok": True, "workflow": label, "ready": not problems and not job.paid(), "catalog": source}
    if item:
        out.update({k: item[k] for k in ("title", "description", "models", "date", "tutorialUrl") if item.get(k)})
    out.update(problems=problems, missing_models=missing, paid_nodes=job.paid(),
               needs_input=[{"set": key, "type": f"{kind} file"} for key, kind, _v in job.waiting],
               inputs=outer, node_inputs=shown, switched_off=off)
    if len(nodes) > len(shown):
        out["more"] = f"{len(nodes) - len(shown)} further node inputs: --full"
    text = ' --prompt "..."' if prompt_inputs(job.graph, info) else ""
    out["next"] = (f"comfy-forge workflow fetch {typed(args.workflow)}" if missing else
                   f"comfy-forge workflow run {typed(args.workflow)}{text}{' --input FILE' * len(job.waiting)} --out out")
    if args.json:
        print(json.dumps(out, ensure_ascii=False))
        return 0
    print(f"{label}: {'ready' if out['ready'] else 'not ready'} (node catalog: {source})")
    lines = [f"needs  {p}" for p in problems] + [f"paid   {n} runs on a paid API, not on this PC" for n in job.paid()]
    lines += [f"input  {r['set']} takes a {r['type']}" for r in out["needs_input"]]
    lines += [f"{r['set']} = {json.dumps(r['value'], ensure_ascii=False)}  [{r['type']}] {r.get('node') or r.get('box') or ''}"
              for r in outer + shown]
    lines += [f"off    {name}  (--enable switches it on)" for name in off] + ([out["more"]] if out.get("more") else [])
    print("\n".join("  " + line for line in lines))
    print("next: " + out["next"])
    return 0


def cmd_nodes(args):
    _base, _stats, info, source = load_catalog(args, to_stderr)
    if info is None:
        return no_catalog(args)
    words = " ".join(args.words)
    if words in info:
        node = info[words]
        out = {"ok": True, "node": words, "title": node.get("display_name"), "about": node.get("description"),
               "category": node.get("category"), "outputs": node.get("output_name") or node.get("output"),
               "inputs": [dict(describe(n, s, wg.default_of(s)), required=r) if wg.is_widget(s) else
                          {"link": n, "type": s[0], "required": r} for n, s, r in wg.input_specs(node)]}
        print(json.dumps(out, ensure_ascii=False, indent=None if args.json else 1))
        return 0
    wanted, rows = re.findall(r"[a-z0-9]+", words.lower()), []
    for name, node in info.items():
        text = f"{name} {node.get('display_name')} {node.get('category')}".lower()
        about = str(node.get("description") or "").lower()
        score = sum(2 * (w in text) + (w in about) for w in wanted)
        if score or not wanted:
            rows.append((score, name, node))
    rows.sort(key=lambda r: (bool(r[2].get("api_node")), -r[0], r[1]))  # a paid API node after everything local
    found = [{"node": n, "title": d.get("display_name"), "category": d.get("category"),
              "about": str(d.get("description") or "")[:120], **({"paid": True} if d.get("api_node") else {})}
             for _s, n, d in rows[:args.limit]]
    if args.json:
        print(json.dumps({"ok": True, "catalog": source, "matches": len(rows), "of": len(info), "nodes": found}, ensure_ascii=False))
        return 0
    for row in found:
        print(f"{row['node']:40} {row['category']}")
    print(f"{len(found)} of {len(rows)} matches, {len(info)} nodes")
    return 0


def cmd_models(args):
    base, stats = ensure_backend(args.url, not args.no_start, to_stderr)
    if not stats:
        return no_catalog(args)
    names = [args.folder] if args.folder else [f for f in http_json(base + "/api/models") if f not in ("custom_nodes", "configs")]
    files = {}
    for folder in names:
        try:
            files[folder] = http_json(f"{base}/api/models/{urllib.parse.quote(folder)}")
        except urllib.error.HTTPError:
            raise UsageError(f"the backend has no model folder {folder!r}; `workflow models` lists them")
    files = {k: v for k, v in files.items() if v or args.folder}
    if args.json:
        print(json.dumps({"ok": True, "models": files}, ensure_ascii=False))
    else:
        print("\n".join(folder + "".join(f"\n    {n}" for n in found) for folder, found in files.items()))
    return 0


# ---------------------------------------------------------------------------
# Running
# ---------------------------------------------------------------------------
def cmd_build(args):
    base, _stats, info, _source = load_catalog(args, to_stderr)
    if info is None:
        return no_catalog(args)
    doc, _label, _item = open_workflow(args.workflow, lambda: Library(base))
    job = Job(doc, args, info)
    for problem in job.problems():
        warn(problem)
    for node in job.graph.values():
        for name, value in node["inputs"].items():
            if isinstance(value, Upload):
                node["inputs"][name] = os.path.basename(value)
    text = json.dumps(job.graph, indent=2, ensure_ascii=False)
    if not args.out:
        print(text)
        return 0
    with open(args.out, "w", encoding="utf-8") as fh:
        fh.write(text + "\n")
    print(json.dumps({"ok": True, "files": [os.path.abspath(args.out)], "warnings": WARNINGS}))
    return 0


def upload(base, path):
    """Put a local file where the backend's loaders look; returns the name they use for it."""
    with open(path, "rb") as fh:
        data = fh.read()
    ext = os.path.splitext(path)[1].lower()
    boundary = uuid.uuid4().hex
    fields = {"overwrite": "true", "type": "input"}
    if media_of(path) == "3d":
        fields["subfolder"] = "3d"
    body = b"".join(f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode() for k, v in fields.items())
    body += (f'--{boundary}\r\nContent-Disposition: form-data; name="image"; '
             f'filename="comfy-forge-{hashlib.sha1(data).hexdigest()[:16]}{ext}"\r\n'
             "Content-Type: application/octet-stream\r\n\r\n").encode() + data + f"\r\n--{boundary}--\r\n".encode()
    req = urllib.request.Request(base + "/api/upload/image", data=body,
                                 headers={"Content-Type": f"multipart/form-data; boundary={boundary}"})
    try:
        with urllib.request.urlopen(req, timeout=600) as r:
            reply = json.loads(r.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        raise BackendError(f"the backend refused to take {os.path.basename(path)}: {e.read()[:300]!r}")
    return f"{reply['subfolder']}/{reply['name']}" if reply.get("subfolder") else reply["name"]


def node_errors(doc):
    return [f"node {nid} ({entry.get('class_type')}): {err.get('message')} {err.get('details') or ''}".strip()
            for nid, entry in (doc.get("node_errors") or {}).items() for err in entry.get("errors") or []]


def refusal(raw):
    """The reasons in a /prompt rejection, one line."""
    try:
        doc = json.loads(raw)
    except ValueError:
        return raw.decode("utf-8", "replace")[:900]
    error = doc.get("error")
    return "; ".join([str(error.get("message") if isinstance(error, dict) else error)] + node_errors(doc))


def execution_error(status):
    for kind, data in status.get("messages") or []:
        if kind == "execution_error":
            return (f"node {data.get('node_id')} ({data.get('node_type')}) failed: {data.get('exception_type', '')} "
                    f"{str(data.get('exception_message', '')).strip()}")
        if kind == "execution_interrupted":
            return "the run was interrupted"
    return "execution error: " + json.dumps(status.get("messages", ""))[:900]


def collect(entry):
    """(saved files, preview files, texts) of one finished run."""
    saved, previews, texts = [], [], []
    for output in (entry.get("outputs") or {}).values():
        for key, items in output.items():
            for item in items if isinstance(items, list) else []:
                if isinstance(item, dict) and item.get("filename"):
                    (saved if item.get("type", "output") == "output" else previews).append(item)
                elif isinstance(item, str) and key in ("text", "string"):
                    texts.append(item)
    return saved, previews, texts


def pick_seeds(given, doc, graph, info, count):
    """One seed per run, or None to leave the graph's own."""
    if given not in (None, "keep", "random") and not given.isdigit():
        raise UsageError("--seed takes a number from 0 up, `random` or `keep`")
    if not seeds_of(graph, info):
        return [None] * count
    if given is None:
        given = "keep" if wg.is_api(doc) and count == 1 else "random"
    if given == "keep":
        if count > 1:
            raise UsageError("--count needs different seeds: give --seed a number, or random")
        return [None]
    if given == "random":
        rng = random.SystemRandom()
        return [rng.randint(0, 2**32 - 1) for _ in range(count)]
    return [int(given) + i for i in range(count)]


def cmd_run(args):
    def log(message):
        print(message, flush=True)

    warnings_to(sys.stdout)
    # What can be refused without a backend is refused before one starts.
    if args.count < 1:
        raise UsageError("--count must be 1 or more")
    split_sets(args.set)
    if os.path.splitext(args.workflow)[1].lower() == ".png" and not os.path.isfile(args.workflow):
        raise UsageError(f"workflow file not found: {args.workflow}")
    for path in args.input or []:
        if not os.path.isfile(path):
            raise UsageError(f"--input not found: {path}")
    base, stats, info, _source = load_catalog(args, log, live=True)
    if not stats:
        return fail_line(log, no_backend_message(args.url), code=3, prefix="")
    version = stats.get("system", {}).get("comfyui_version", "?")
    log(f"ok   backend     ComfyUI {version} at {base}")
    doc, label, _item = open_workflow(args.workflow, lambda: Library(base))
    job = Job(doc, args, info)
    problems = job.problems()
    problems += [f"{key} wants a file: --input FILE or --set {key}=FILE ({kind}; the workflow's own {value!r} is a sample "
                 "this backend does not have)" for key, kind, value in job.waiting]
    paid, account = job.paid(), os.environ.get("COMFY_ORG_API_KEY", "")
    if paid and not (args.paid and account):
        problems.append(f"{', '.join(paid)} run on a paid API: --paid with COMFY_ORG_API_KEY set spends that account's credits")
    if problems:
        hint = f". `comfy-forge workflow fetch {typed(args.workflow)}` lists the downloads" if job.missing_models() else ""
        return fail_line(log, "; ".join(problems[:8]) + hint)
    seeds = pick_seeds(args.seed, doc, job.graph, info, args.count)
    written, texts, runs, sent = [], [], [], {}
    try:
        for node in job.graph.values():
            for name, value in node["inputs"].items():
                if isinstance(value, Upload):
                    path = str(value)
                    if path not in sent:
                        sent[path] = upload(base, path)
                    node["inputs"][name] = sent[path]
                elif name == "filename_prefix" and args.name and isinstance(value, str):
                    node["inputs"][name] = f"comfy-forge/{slug(args.name)}"
        for seed in seeds:
            graph = copy.deepcopy(job.graph)
            for nid, name in seeds_of(graph, info) if seed is not None else []:
                graph[nid]["inputs"][name] = seed
            payload = {"prompt": graph, "client_id": uuid.uuid4().hex}
            if paid:
                payload["extra_data"] = {"api_key_comfy_org": account}
            try:
                reply = http_json(base + "/api/prompt", payload)
            except urllib.error.HTTPError as e:
                return fail_line(log, "the backend rejected the graph: " + refusal(e.read()), written)
            for line in node_errors(reply):
                warn("left out: " + line)
            log(f"ok   queued      {reply['prompt_id']} ({len(graph)} nodes" + ("" if seed is None else f", seed {seed}") + ")")
            runs.append((seed, reply["prompt_id"], graph))
        os.makedirs(args.out, exist_ok=True)
        for seed, pid, graph in runs:
            entry, elapsed = wait_for(base, pid, args.timeout, log)
            status = entry.get("status") or {}
            if status.get("status_str") == "error":
                return fail_line(log, execution_error(status), written)
            saved, previews, words = collect(entry)
            record = {"tool": "comfy-forge workflow", "tool_version": tool_version(), "workflow": label, "seed": seed,
                      "inputs": {remote: local for local, remote in sent.items()}, "texts": words, "prompt_id": pid,
                      "comfyui_version": version, "render_seconds": round(elapsed, 1),
                      "created": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "prompt": graph}
            for item in saved or previews:
                query = urllib.parse.urlencode({"filename": item["filename"], "subfolder": item.get("subfolder", ""),
                                                "type": item.get("type", "output")})
                name = os.path.basename(item["filename"])
                if item.get("type") == "temp":  # a preview: ComfyUI's own name for it is random
                    name = slug(args.name or label) + os.path.splitext(name)[1]
                dest = os.path.abspath(unique_path(args.out, name))
                save_bytes(dest, http_bytes(f"{base}/api/view?{query}", timeout=900))
                with open(dest + ".json", "w", encoding="utf-8") as fh:
                    json.dump(record, fh, indent=1, ensure_ascii=False)
                    fh.write("\n")
                written.append(dest)
                log(f"ok   file        {dest} ({os.path.getsize(dest):,} bytes)")
            for line in words:
                log(f"ok   text        {line[:300]}")
            texts += words
            log(f"ok   rendered    in {elapsed:.0f}s")
    except BackendError as e:
        return fail_line(log, str(e), written)
    except (urllib.error.URLError, OSError) as e:
        return fail_line(log, f"backend connection: {e}", written)
    if not written and not texts:
        return fail_line(log, "the run finished but gave neither a file nor a text")
    log(json.dumps({"ok": True, "workflow": label, "files": written, "texts": texts, "seeds": [s for s in seeds if s is not None],
                    "prompt_ids": [r[1] for r in runs], "warnings": WARNINGS}, ensure_ascii=False))
    return 0


# ---------------------------------------------------------------------------
# Missing models
# ---------------------------------------------------------------------------
class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_args, **_kw):
        return None


def published(url):
    """(bytes, sha256) Hugging Face states for a file before it redirects to its CDN; (None, None) elsewhere."""
    for _hop in range(4):  # a renamed repository answers with its new address first
        if urllib.parse.urlparse(url)[:2] != ("https", "huggingface.co"):
            return None, None
        req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "comfy-forge"})
        try:
            headers = urllib.request.build_opener(_NoRedirect).open(req, timeout=30).headers
        except urllib.error.HTTPError as e:
            if not 300 <= e.code < 400:
                return None, None
            headers = e.headers
        except OSError:
            return None, None
        if headers.get("X-Linked-Etag") or not headers.get("Location"):
            break
        url = urllib.parse.urljoin(url, headers["Location"])
    digest, size = str(headers.get("X-Linked-Etag") or "").strip('"'), str(headers.get("X-Linked-Size") or "")
    return (int(size) if size.isdigit() else None), (digest if re.fullmatch(r"[0-9a-f]{64}", digest) else None)


def cmd_fetch(args):
    base, _stats, info, _source = load_catalog(args, to_stderr)
    if info is None:
        return no_catalog(args)
    doc, label, _item = open_workflow(args.workflow, lambda: Library(base))
    rows, plan = [], []
    for model in Job(doc, args, info).missing_models():
        url = urllib.parse.quote((model["url"] or "").split("?")[0], safe=":/%+@,()~")
        size, digest = published(url) if url else (None, None)
        file, folder = re.split(r"[\\/]", model["file"])[-1], model["folder"].replace("\\", "/").strip("/")
        row = {"file": file, "folder": folder, "url": url or None, "gb": round(size / 1e9, 2) if size else None}
        if not url:
            row["problem"] = "the workflow names no download; put the file there by hand, or --set another model"
        elif not digest or not size:
            row["problem"] = "no published SHA-256 to check a download against (gated, moved, or not on Hugging Face); get it by hand"
        elif not re.fullmatch(r"[\w\-]+(/[\w\-]+)*", folder) or not re.fullmatch(r"[\w\-.+() ]+", file):
            row["problem"] = "the workflow gives no usable models folder and file name for it"
        else:
            if file.lower().endswith(PICKLES):
                row["note"] = "a pickle file can run code when it is loaded; make sure you trust where it comes from"
            plan.append({"Rel": f"{folder}/{file}", "Url": url, "Bytes": size, "Sha256": digest})
        rows.append(row)
    total = round(sum(p["Bytes"] for p in plan) / 1e9, 2)
    out = {"ok": True, "workflow": label, "missing": rows, "download_gb": total, "downloaded": False}
    if plan and not args.yes:
        out["next"] = f"once the owner of this PC agrees to {total} GB: comfy-forge workflow fetch {typed(args.workflow)} --yes"
    elif plan:
        shell = powershell()
        if not shell:
            raise BackendError("PowerShell was not found; the verified installer needs it")
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "plan.json")
            with open(path, "w", encoding="utf-8") as fh:
                json.dump({"files": plan}, fh)
            code = subprocess.call([shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                                    os.path.join(REPO, "TOOLS", "Install-WorkflowModels.ps1"), "-Plan", path],
                                   stdout=sys.stderr if args.json else None, stdin=subprocess.DEVNULL)
        out["ok"] = out["downloaded"] = code == 0
        if code:
            out["error"] = {"message": "a download did not finish; run the same command again to resume it"}
    if args.json:
        print(json.dumps(out, ensure_ascii=False))
        return 0 if out["ok"] else 1
    for row in rows:
        print(f"{row['file']}  ->  models/{row['folder'] or '?'}  {str(row['gb']) + ' GB' if row['gb'] else ''}"
              + "".join(f"\n    {row[k]}" for k in ("url", "problem", "note") if row.get(k)))
    print(f"{len(rows)} missing, {total} GB to download" if rows else "every model is here")
    if out.get("next"):
        print("next: " + out["next"])
    return 0 if out["ok"] else 1


# ---------------------------------------------------------------------------
class WorkflowParser(music.ForgeParser):
    example = EXAMPLE
    json_commands = ("run",)


def make_parser():
    p = WorkflowParser(description="Run any ComfyUI workflow: shipped templates, workflow files, PNGs with a graph inside")
    p.add_argument("--version", action="version", version="comfy-forge " + tool_version())
    sub = p.add_subparsers(dest="command", required=True)

    def common(sp, start=True):
        sp.add_argument("--url", default=os.environ.get("COMFYUI_URL"),
                        help="ComfyUI address; default: COMFYUI_URL, else the first of 8188 and 7820-7832 that answers")
        sp.add_argument("--json", action="store_true", help="one JSON object on stdout")
        if start:
            sp.add_argument("--no-start", action="store_true", help="do not start a backend when none answers")

    def source(sp):
        sp.add_argument("workflow", help="a template name, a workflow .json (editor or API format), or a .png ComfyUI saved")
        sp.add_argument("--set", action="extend", nargs="+", metavar="KEY=VALUE",
                        help="set inputs; `show` prints the keys; several after one --set, or repeat it")
        sp.add_argument("--prompt", help="the text that describes the result, when the workflow has one such box")
        sp.add_argument("--input", action="extend", nargs="+", metavar="FILE",
                        help="pictures, videos, sounds or models, each for the next loader of its kind")
        sp.add_argument("--enable", action="append", metavar="NODE", help="switch on a node the workflow has switched off (id or title)")
        sp.add_argument("--bypass", action="append", metavar="NODE", help="pass a node by (id or title)")

    t = sub.add_parser("templates", help="search the template library of the installed ComfyUI")
    t.add_argument("words", nargs="*", help="what it should do, or a model name; none lists the newest")
    t.add_argument("--media", choices=("image", "video", "audio", "3d", "text"), help="only templates that make this")
    t.add_argument("--ready", action="store_true", help="only those whose nodes and models are all installed")
    t.add_argument("--paid", action="store_true", help="include templates that run on a paid API")
    t.add_argument("--limit", type=int, default=12)
    common(t, start=False)
    s = sub.add_parser("show", help="what a workflow needs and every input you can set")
    source(s)
    s.add_argument("--full", action="store_true", help="also the inputs inside subgraphs, without a limit")
    common(s)
    f = sub.add_parser("fetch", help="list a workflow's missing models with sizes; --yes downloads them, SHA-256 verified")
    source(f)
    f.add_argument("--yes", action="store_true", help="download now")
    common(f)
    r = sub.add_parser("run", help="run a workflow and save everything it makes")
    source(r)
    r.add_argument("--seed", help="a number, `random` (default) or `keep` (default for an API graph or a sidecar)")
    r.add_argument("--count", type=int, default=1, help="runs; seeds count up from --seed")
    r.add_argument("--name", default="", help="file name stem for the results")
    r.add_argument("--out", default=os.path.join("out", "workflow"), help="folder for the files (default out/workflow)")
    r.add_argument("--timeout", type=int, default=7200, help="seconds to wait for each run")
    r.add_argument("--paid", action="store_true", help="allow nodes that spend credits of the COMFY_ORG_API_KEY account")
    common(r)
    b = sub.add_parser("build", help="write the API graph without running it")
    source(b)
    b.add_argument("--out", default="", help="file to write (default: stdout)")
    common(b)
    n = sub.add_parser("nodes", help="search the installed nodes, or show one node's inputs")
    n.add_argument("words", nargs="*")
    n.add_argument("--limit", type=int, default=30)
    common(n)
    m = sub.add_parser("models", help="the model files the backend sees, by folder")
    m.add_argument("folder", nargs="?")
    common(m)
    return p


def main(argv=None):
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except (AttributeError, ValueError):
            pass
    args = make_parser().parse_args(argv)
    commands = {"templates": cmd_templates, "show": cmd_show, "fetch": cmd_fetch, "run": cmd_run, "build": cmd_build,
                "nodes": cmd_nodes, "models": cmd_models}
    try:
        return commands[args.command](args)
    except UsageError as e:
        return music.usage_fail(e, EXAMPLE, args.command == "run" or args.json)
    except (ConvertError, BackendError) as e:
        if args.command == "run" or args.json:
            print(json.dumps({"ok": False, "error": {"message": str(e)}, "files": [], "warnings": WARNINGS}))
        else:
            print(f"error  {e}", file=sys.stderr)
        return 1
    except Exception as e:  # noqa: BLE001 - one FAIL line and one JSON line instead of a traceback
        return unexpected(e)


if __name__ == "__main__":
    sys.exit(main())
