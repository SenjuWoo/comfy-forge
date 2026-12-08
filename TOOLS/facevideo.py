"""Face pose video and portrait-to-video through a running ComfyUI backend.

    python TOOLS/facevideo.py variants
    python TOOLS/facevideo.py check [--variant pose|video|all]
    python TOOLS/facevideo.py pose  --image portrait.png [--template eyebrow_wave_wink]
    python TOOLS/facevideo.py morph --image target.png --expression a.png [--expression b.png]
    python TOOLS/facevideo.py video --image portrait.png [--prompt "..."] [--hint "..."]

The graphs are the upstream SYSTMS-Pose example workflows shipped in
presets/facevideo/ (see the NOTICE.md beside them), converted from UI format
to API format at run time. TESTS/test_facevideo.py proves the conversion
against those files. The pose checkpoint, the two pinned node packs
(ComfyUI-Sapiens2 and ComfyUI-SYSTMS-Pose, config/dependencies.lock.json) and
the Wan 2.2 weights are installed by TOOLS/Install-FaceVideoModels.ps1 and
`image-stack.ps1 install`; this tool downloads no model.

The backend is found on its own: --url, else COMFYUI_URL, else the first of
port 8188 (standalone ComfyUI) and 7820-7832 (SwarmUI's ComfyUI backend) that
answers. When none answers and no address was given, a generate command
starts it headless (image-stack.ps1 start); --no-start refuses instead.

Every run ends with one JSON line and writes a <name>.json sidecar beside its
files. Exit codes: 0 done, 1 failed, 2 bad arguments, 3 no backend reachable.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PRESETS = os.path.join(REPO, "presets", "facevideo")

# The weight files each variant loads, as (models subfolder, file name). One
# table: Get-VariantReadiness in image-stack.ps1 reads it through
# `variants --json`, and TOOLS/Install-FaceVideoModels.ps1 carries the same
# paths with their byte counts and SHA-256 values.
POSE_FILES = [("sapiens2", "sapiens2_0.4b_pose.safetensors")]
WAN_FILES = [("diffusion_models", "Wan2.2-VACE-Fun-A14B-high-noise-fp8_scaled.safetensors"),
             ("diffusion_models", "Wan2.2-VACE-Fun-A14B-low-noise-fp8_scaled.safetensors"),
             ("text_encoders", "umt5_xxl_fp8_e4m3fn_scaled.safetensors"),
             ("vae", "wan_2.1_vae.safetensors"),
             ("loras", "wan2.2_t2v_lightx2v_4steps_lora_v1.1_high_noise.safetensors"),
             ("loras", "wan2.2_t2v_lightx2v_4steps_lora_v1.1_low_noise.safetensors")]
VARIANTS = {
    "pose": {"title": "Sapiens2 pose rig only (pose video, no video model)", "files": POSE_FILES,
             "template": "systms_pose_fx.json"},
    "video": {"title": "Pose rig + Wan 2.2 Fun VACE FP8 (portrait to video)", "files": POSE_FILES + WAN_FILES,
              "template": "systms_wan22_vace.json"},
}
DEFAULT_VARIANT = "pose"
MODES = {"pose": "systms_pose_fx.json", "morph": "systms_keypose_morph.json", "video": "systms_wan22_vace.json"}
# The 12 Face Motion FX templates upstream ships (workflow 03 note).
FACEFX_TEMPLATES = ["eyebrow_wave_wink", "mouth_wave", "rodent_chew_circle", "strong_wink",
                    "soundwave_ripple", "bass_shockwave", "audio_eq_face", "vocal_vibrato_trill",
                    "crossed_eyes_goofy", "wall_eyed_derp", "rubber_vortex", "inhale_squash_pop"]
EXAMPLE = 'python TOOLS/facevideo.py pose --image portrait.png --out out/facevideo'
IMAGE_EXT = (".png", ".jpg", ".jpeg", ".webp")
CHECKPOINT = "sapiens2_0.4b_pose.safetensors"

# Ordered widget names per node class, as the UI stores them in
# widgets_values. The SYSTMS workflows carry no widget flags on their inputs,
# so the table cannot be read from the JSON; it is verified against
# /object_info on ComfyUI 0.45.0 and every count is checked before conversion
# (TESTS/test_facevideo.py). A mismatch is a hard failure, never a guess.
WIDGETS = {
    "Sapiens2Loader": ["checkpoint"],
    "SystmsPoseFaceBank": ["crop_mode", "pupil_mode", "score_floor"],
    "SystmsPoseFaceMorph": ["total_frames", "include_target_as_first", "loop_mode", "ease",
        "hold_ratio", "speed", "adapt_mode", "expression_strength", "size_mode", "overshoot",
        "feature_lag_frames", "keep_ref_roll", "width", "height", "face_scale", "offset_x",
        "offset_y", "key_timing", "phase_mode", "start_frame", "custom_ease_curve"],
    "SystmsPoseFaceFX": ["motion", "total_frames", "direction", "playback", "cycle_frames",
        "bpm", "beats_per_cycle", "fps", "amplitude", "secondary", "phase_offset",
        "wave_cycles", "envelope_f0_lock", "mix", "start_frame"],
    "SystmsPoseDrawSapiens2": ["draw_region", "point_radius", "scale_radius_to_res",
        "score_threshold", "pupil_mode", "bg_opacity"],
    "CreateVideo": ["fps"],
    "SaveVideo": ["filename_prefix", "format", "codec"],
    "PreviewAny": [],
    "MarkdownNote": [],
    "UNETLoader": ["unet_name", "weight_dtype"],
    "LoraLoaderModelOnly": ["lora_name", "strength_model"],
    "ModelSamplingSD3": ["shift"],
    "CLIPLoader": ["clip_name", "type", "device"],
    "VAELoader": ["vae_name"],
    "CLIPTextEncode": ["text"],
    "WanVaceToVideo": ["width", "height", "length", "batch_size", "strength"],
    "TrimVideoLatent": ["trim_amount"],
    "VAEDecodeTiled": ["tile_size", "overlap", "temporal_size", "temporal_overlap"],
    "ImageScale": ["upscale_method", "width", "height", "crop"],
    # noise_seed carries a UI-only control_after_generate widget ('fixed' etc.)
    "KSamplerAdvanced": ["add_noise", "noise_seed", "steps", "cfg", "sampler_name",
        "scheduler", "start_at_step", "end_at_step", "return_with_leftover_noise"],
}
CONTROL_SKIP_AFTER = {"KSamplerAdvanced": {"noise_seed"}}
CONTROL = ("fixed", "randomize", "increment", "decrement")
# Loader node -> (input name, models subfolder) for the visibility preflight.
LOADERS = {"Sapiens2Loader": ("checkpoint", "sapiens2"),
           "UNETLoader": ("unet_name", "diffusion_models"),
           "LoraLoaderModelOnly": ("lora_name", "loras"),
           "CLIPLoader": ("clip_name", "text_encoders"),
           "VAELoader": ("vae_name", "vae")}


class UsageError(Exception):
    pass


class BackendError(Exception):
    pass


class ConvertError(Exception):
    """The template cannot be turned into an API graph without guessing."""


# ---------------------------------------------------------------------------
# Template -> API graph
# ---------------------------------------------------------------------------
def ui_to_api(workflow):
    """Convert an editor workflow to {node id: {class_type, inputs}}.

    Links become references; an autogrow input ('expression_images.image_0')
    stays a flat dotted key, which is the format ComfyUI's API expects for
    V3 autogrow inputs (the backend assembles the nested dict itself; a
    nested dict is silently dropped and the node sees no images).
    """
    links = {}
    for link in workflow.get("links", []):
        if isinstance(link, dict):
            links[link["id"]] = (link["origin_id"], link["origin_slot"])
        else:
            links[link[0]] = (link[1], link[2])
    prompt = {}
    for node in workflow.get("nodes", []):
        cls = node.get("type")
        if cls == "MarkdownNote":
            continue
        values = node.get("widgets_values") or []
        inputs = {}
        if cls == "LoadImage":
            if not values:
                raise ConvertError(f"node {node.get('id')} (LoadImage) has no image value")
            inputs["image"] = values[0]  # the second value is the editor's upload state
        elif cls in WIDGETS:
            names = WIDGETS[cls]
            widgets, vi = {}, 0
            for nm in names:
                if vi >= len(values):
                    break
                widgets[nm] = values[vi]
                vi += 1
                if nm in CONTROL_SKIP_AFTER.get(cls, ()) and vi < len(values) and values[vi] in CONTROL:
                    vi += 1
            if vi != len(values):
                raise ConvertError(f"node {node.get('id')} ({cls}) has {len(values)} widget values, "
                                   f"the table maps {vi}; refusing to guess the mapping")
            inputs.update(widgets)
        else:
            raise ConvertError(f"node {node.get('id')} has unknown class {cls!r}; add it to WIDGETS")
        for entry in node.get("inputs") or []:
            lid = entry.get("link")
            if lid is None:
                continue
            if lid not in links:
                raise ConvertError(f"node {node.get('id')} references missing link {lid}")
            src, slot = links[lid]
            inputs[entry["name"]] = [str(src), slot]
        prompt[str(node["id"])] = {"class_type": cls, "inputs": inputs}
    return prompt


def nodes_of(prompt, cls):
    """Node ids of one class, in numeric order."""
    ids = [nid for nid, n in prompt.items() if n["class_type"] == cls]
    return sorted(ids, key=lambda s: (len(s), s))


def ref_node(value):
    """The node id a link reference points at, or None."""
    return value[0] if isinstance(value, list) and value else None


def load_template(mode):
    path = os.path.join(PRESETS, MODES[mode])
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def build_graph(mode, images, *, template="eyebrow_wave_wink", frames=81, prompt_text=None,
                hint=None, width=512, height=704, seed=42, name="facevideo"):
    """The API graph for one mode. `images` maps role -> backend-side file name:
    pose/video want {"image": name}; morph wants {"image": target name,
    "expressions": [names in order]}."""
    prompt = ui_to_api(load_template(mode))
    for nid in nodes_of(prompt, "Sapiens2Loader"):
        prompt[nid]["inputs"]["checkpoint"] = CHECKPOINT
    if mode in ("pose", "video"):
        loads = nodes_of(prompt, "LoadImage")
        if len(loads) != 1:
            raise ConvertError(f"{mode} template has {len(loads)} LoadImage nodes, expected 1")
        prompt[loads[0]]["inputs"]["image"] = images["image"]
        bank = nodes_of(prompt, "SystmsPoseFaceBank")
        if bank:
            prompt[bank[0]]["inputs"]["target_image"] = [loads[0], 0]
    if mode == "pose":
        for nid in nodes_of(prompt, "SystmsPoseFaceFX"):
            prompt[nid]["inputs"]["motion"] = template
            prompt[nid]["inputs"]["total_frames"] = frames
        for nid, suffix in zip(nodes_of(prompt, "SaveVideo"), ("_dots", "_overlay")):
            prompt[nid]["inputs"]["filename_prefix"] = f"comfy-forge-facevideo/{name}{suffix}"
    if mode == "morph":
        bank = nodes_of(prompt, "SystmsPoseFaceBank")
        if not bank:
            raise ConvertError("morph template has no SystmsPoseFaceBank node")
        bank_inputs = prompt[bank[0]]["inputs"]
        target_ref = bank_inputs.get("target_image")
        if images.get("image") and target_ref:
            prompt[target_ref[0]]["inputs"]["image"] = images["image"]
        expr_refs = [(k, v) for k, v in bank_inputs.items() if k.startswith("expression_images.")]
        expr_refs.sort(key=lambda kv: (len(kv[0]), kv[0]))
        names = images.get("expressions") or []
        if len(names) != len(expr_refs):
            raise UsageError(f"morph template takes {len(expr_refs)} expression images, got {len(names)}; "
                             "pass --expression once per reference face")
        for (_key, ref), img in zip(expr_refs, names):
            prompt[ref[0]]["inputs"]["image"] = img
        for nid in nodes_of(prompt, "SystmsPoseFaceMorph"):
            prompt[nid]["inputs"]["total_frames"] = frames
        for nid, suffix in zip(nodes_of(prompt, "SaveVideo"), ("_dots", "_overlay")):
            prompt[nid]["inputs"]["filename_prefix"] = f"comfy-forge-facevideo/{name}{suffix}"
    if mode == "video":
        for nid in nodes_of(prompt, "SystmsPoseFaceFX"):
            prompt[nid]["inputs"]["motion"] = template
            prompt[nid]["inputs"]["total_frames"] = frames
        for nid in nodes_of(prompt, "WanVaceToVideo"):
            prompt[nid]["inputs"].update({"width": width, "height": height, "length": frames})
        for nid in nodes_of(prompt, "KSamplerAdvanced"):
            prompt[nid]["inputs"]["noise_seed"] = seed
        if prompt_text is not None:
            text = prompt_text + (f" {hint}" if hint else "")
            for nid in nodes_of(prompt, "WanVaceToVideo"):
                pos_ref = prompt[nid]["inputs"].get("positive")
                if pos_ref and pos_ref[0] in prompt:
                    prompt[pos_ref[0]]["inputs"]["text"] = text
        for nid in nodes_of(prompt, "SaveVideo"):
            prompt[nid]["inputs"]["filename_prefix"] = f"comfy-forge-facevideo/{name}"
    return prompt


# ---------------------------------------------------------------------------
# Backend
# ---------------------------------------------------------------------------
def http_json(url, payload=None, timeout=60):
    data = None
    headers = {}
    if payload is not None:
        data = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode("utf-8"))


def backend_up(base, timeout=10):
    try:
        return http_json(base + "/system_stats", timeout=timeout)
    except (urllib.error.URLError, OSError, ValueError):
        return None


def probe_ports():
    return [8188] + list(range(7820, 7833))


def resolve_backend(url):
    """(base url, system_stats) for --url, COMFYUI_URL, or the first port that answers."""
    if url:
        base = url.rstrip("/")
        return base, backend_up(base)
    env = os.environ.get("COMFYUI_URL", "")
    if env:
        base = env.rstrip("/")
        return base, backend_up(base)
    for port in probe_ports():
        base = f"http://127.0.0.1:{port}"
        stats = backend_up(base, timeout=2)
        if stats:
            return base, stats
    return None, None


def no_backend_message(url):
    given = url or os.environ.get("COMFYUI_URL", "")
    if given:
        return f"no ComfyUI answered at {given.rstrip('/')}. Start it, or fix --url / COMFYUI_URL."
    return ("no ComfyUI answered on port 8188 or 7820-7832. Start ComfyUI or SwarmUI "
            "(its backend is ComfyUI), or pass --url.")


def image_stack(arguments, timeout):
    shell = shutil.which("powershell") or shutil.which("pwsh")
    if not shell:
        return 127, ["PowerShell was not found"]
    cmd = [shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
           os.path.join(REPO, "TOOLS", "image-stack.ps1")] + list(arguments)
    try:
        run = subprocess.run(cmd, capture_output=True, text=True, errors="replace",
                             timeout=timeout, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return 124, [f"image-stack.ps1 {arguments[0]} did not finish within {timeout}s"]
    return run.returncode, [line for line in (run.stdout + run.stderr).splitlines() if line.strip()]


def ensure_backend(url, allow_start, log):
    """(base, stats) like resolve_backend, starting the backend headless when none answers.

    Only when the address was left to this tool: an explicit --url or
    COMFYUI_URL names a server the caller runs, and a second one would not be
    that server.
    """
    base, stats = resolve_backend(url)
    if stats or url or os.environ.get("COMFYUI_URL") or not allow_start or os.environ.get("COMFY_FORGE_NO_AUTOSTART"):
        return base, stats
    log("..   backend     none answering; starting it headless (image-stack.ps1 start)")
    code, lines = image_stack(["start"], timeout=900)
    if code != 0:
        log("..   backend     could not be started: " + (lines[-1] if lines else f"exit {code}"))
        return None, None
    return resolve_backend(url)


def visible_options(info, node, field):
    entry = info.get(node, {}).get("input", {})
    for section in ("required", "optional"):
        if field in entry.get(section, {}):
            spec = entry[section][field]
            if isinstance(spec[0], list):
                return spec[0]
            if len(spec) > 1 and isinstance(spec[1], dict) and isinstance(spec[1].get("options"), list):
                return spec[1]["options"]
            return []
    return []


def preflight(base, graph):
    """Problems that would make the backend reject this graph."""
    info = http_json(base + "/object_info", timeout=120)
    problems = []
    for cls in sorted({n["class_type"] for n in graph.values()}):
        if cls not in info:
            problems.append(f"node {cls} is not registered; the ComfyUI-Sapiens2 and "
                            "ComfyUI-SYSTMS-Pose packs may be missing (image-stack.ps1 install installs the pins)")
    for nid, node in graph.items():
        loader = LOADERS.get(node["class_type"])
        if not loader:
            continue
        field, folder = loader
        fname = node["inputs"].get(field)
        if fname and node["class_type"] in info and fname not in visible_options(info, node["class_type"], field):
            problems.append(f"{fname} is not visible to {node['class_type']} (models/{folder}); "
                            "run TOOLS\\Install-FaceVideoModels.ps1 -WhatIf for the file list")
    return problems


def upload_image(base, path):
    """Put a local image where the backend's LoadImage can open it; returns that name."""
    with open(path, "rb") as fh:
        data = fh.read()
    return upload_bytes(base, data, os.path.splitext(path)[1].lower())


def upload_name(path):
    """The backend-side name upload_image would use, without uploading (for `build`)."""
    with open(path, "rb") as fh:
        data = fh.read()
    ext = os.path.splitext(path)[1].lower()
    return f"comfy-forge-{hashlib.sha1(data).hexdigest()[:16]}{ext}"


def upload_bytes(base, data, ext):
    name = f"comfy-forge-{hashlib.sha1(data).hexdigest()[:16]}{ext}"
    boundary = uuid.uuid4().hex
    mime = {".png": "image/png", ".webp": "image/webp"}.get(ext, "image/jpeg")
    parts = [
        f'--{boundary}\r\nContent-Disposition: form-data; name="image"; filename="{name}"\r\n'
        f"Content-Type: {mime}\r\n\r\n".encode() + data + b"\r\n",
        f'--{boundary}\r\nContent-Disposition: form-data; name="overwrite"\r\n\r\ntrue\r\n'.encode(),
        f"--{boundary}--\r\n".encode(),
    ]
    req = urllib.request.Request(base + "/upload/image", data=b"".join(parts),
                                 headers={"Content-Type": f"multipart/form-data; boundary={boundary}"})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            reply = json.loads(r.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        raise BackendError(f"the backend refused the image upload: {e.read()[:300]!r}")
    sub = reply.get("subfolder") or ""
    return f"{sub}/{reply['name']}" if sub else reply["name"]


def wait_for(base, prompt_id, timeout, log):
    start = time.time()
    last_note = start
    failures = 0
    while time.time() - start < timeout:
        try:
            history = http_json(f"{base}/history/{prompt_id}", timeout=30)
            failures = 0
        except (urllib.error.URLError, OSError) as e:
            failures += 1
            refused = isinstance(getattr(e, "reason", e), ConnectionRefusedError)
            if failures >= (5 if refused else 20):
                raise BackendError(f"lost the backend while waiting: {e}")
            time.sleep(2)
            continue
        if prompt_id in history:
            return history[prompt_id], time.time() - start
        if time.time() - last_note >= 15:
            log(f"..   waiting     {time.time() - start:.0f}s")
            last_note = time.time()
        time.sleep(0.5)
    raise BackendError(f"no completion within {timeout}s (raise --timeout)")


def collect_files(entry):
    files = []
    for output in entry.get("outputs", {}).values():
        for items in output.values():
            if not isinstance(items, list):
                continue
            for item in items:
                if isinstance(item, dict) and item.get("filename") and item.get("type", "output") == "output":
                    files.append(item)
    return files


def collect_text(entry):
    texts = []
    for output in entry.get("outputs", {}).values():
        for key in ("text", "result"):
            val = output.get(key)
            if isinstance(val, list):
                texts.extend(str(v) for v in val)
            elif isinstance(val, str):
                texts.append(val)
    return texts


def download(base, item, dest):
    q = urllib.parse.urlencode({"filename": item["filename"],
                                 "subfolder": item.get("subfolder", ""),
                                 "type": item.get("type", "output")})
    with urllib.request.urlopen(f"{base}/view?{q}", timeout=300) as r:
        data = r.read()
    with open(dest, "wb") as fh:
        fh.write(data)
    return len(data)


def unique_path(folder, name):
    """`name` in folder, or name-1, name-2... when taken. Never overwrites."""
    stem, ext = os.path.splitext(name)
    dest = os.path.join(folder, name)
    n = 0
    while os.path.exists(dest):
        n += 1
        dest = os.path.join(folder, f"{stem}-{n}{ext}")
    return dest


def log_to_stderr(message):
    print(message, file=sys.stderr)


def image_size(path):
    """(width, height) of a PNG, JPEG or WebP, read from its header."""
    with open(path, "rb") as fh:
        head = fh.read(32)
        if head[:8] == b"\x89PNG\r\n\x1a\n":
            return struct.unpack(">II", head[16:24])
        if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
            kind = head[12:16]
            if kind == b"VP8X":
                return (int.from_bytes(head[24:27], "little") + 1, int.from_bytes(head[27:30], "little") + 1)
            if kind == b"VP8L":
                bits = int.from_bytes(head[21:25], "little")
                return ((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1)
            if kind == b"VP8 ":
                return (struct.unpack("<H", head[26:28])[0] & 0x3FFF, struct.unpack("<H", head[28:30])[0] & 0x3FFF)
        if head[:2] == b"\xff\xd8":
            fh.seek(2)
            while True:
                marker = fh.read(2)
                if len(marker) < 2 or marker[0] != 0xFF:
                    break
                if marker[1] in (0xD8, 0x01) or 0xD0 <= marker[1] <= 0xD7:
                    continue
                size = struct.unpack(">H", fh.read(2))[0]
                if 0xC0 <= marker[1] <= 0xCF and marker[1] not in (0xC4, 0xC8, 0xCC):
                    height, width = struct.unpack(">HH", fh.read(5)[1:5])
                    return (width, height)
                fh.seek(size - 2, 1)
    raise UsageError(f"{path} is not a PNG, JPEG or WebP image this tool can read")


def check_image(path, what):
    if not path:
        raise UsageError(f"--image is required for this command")
    if not os.path.isfile(path):
        raise UsageError(f"{what} not found: {path}")
    if os.path.splitext(path)[1].lower() not in IMAGE_EXT:
        raise UsageError(f"{what} must be a .png, .jpg or .webp file: {path}")
    width, height = image_size(path)
    if width % 2 or height % 2:
        # SaveVideo's libx264/yuv420p rejects odd dimensions, but only after the whole
        # graph has run; fail here instead, where the fix is obvious.
        raise UsageError(f"{what} is {width}x{height}: odd dimensions fail the video encoder "
                         "(libx264/yuv420p); resize it to even width and height first")
    return path


def fail_json(message, example=EXAMPLE, files=None):
    print(json.dumps({"ok": False, "files": files or [],
                      "error": {"message": message, "example": example}}))
    return 1


# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------
def cmd_variants(args):
    if args.json:
        print(json.dumps({key: {"title": spec["title"], "files": [list(f) for f in spec["files"]]}
                          for key, spec in VARIANTS.items()}, indent=2))
        return 0
    for key, spec in VARIANTS.items():
        names = ", ".join(name for _folder, name in spec["files"])
        print(f"{key:6} {spec['title']}")
        print(f"       {names}")
    print(f"default: {DEFAULT_VARIANT}")
    return 0


def _dummy_graph(variant):
    mode = "video" if variant == "video" else "pose"
    images = {"image": "comfy-forge-check.png"}
    return build_graph(mode, images)


def cmd_check(args):
    base, stats = resolve_backend(args.url)
    names = list(VARIANTS) if args.variant == "all" else [args.variant or DEFAULT_VARIANT]
    if not stats:
        if args.json:
            print(json.dumps({"ok": False, "backend": None,
                              "error": {"message": no_backend_message(args.url)}}))
        else:
            print("UNVERIFIED: " + no_backend_message(args.url))
        return 3
    problems = {}
    for name in names:
        try:
            problems[name] = preflight(base, _dummy_graph(name))
        except (ConvertError, OSError, urllib.error.URLError) as e:
            problems[name] = [str(e)]
    ready = [n for n, p in problems.items() if not p]
    if args.json:
        print(json.dumps({"ok": base is not None and bool(ready), "backend": base,
                          "comfyui_version": stats.get("system", {}).get("comfyui_version"),
                          "ready": ready,
                          "variants": {n: {"ready": not p, "problems": p} for n, p in problems.items()}}))
        return 0 if ready else 1
    print(f"ok   backend     ComfyUI {stats.get('system', {}).get('comfyui_version', '?')} at {base}")
    for name in names:
        if not problems[name]:
            print(f"ok   variant     {name}: nodes registered and model files visible")
        elif args.variant == "all":
            print(f"..   variant     {name}: not ready ({len(problems[name])} problem(s))")
            for p in problems[name]:
                print(f"       {p}")
        else:
            for p in problems[name]:
                print(f"FAIL {p}")
    return 0 if ready else 1


def _graph_for_args(args, upload):
    """Build this command's graph; `upload(path) -> backend name` abstracts the backend."""
    mode = args.mode if args.command == "build" else args.command
    if mode == "morph":
        images = {"image": upload(check_image(args.image, "target image")),
                  "expressions": [upload(check_image(p, "expression image")) for p in (args.expression or [])]}
        if not images["expressions"]:
            raise UsageError("morph needs at least one --expression image")
        return build_graph("morph", images, frames=args.frames, name=args.name)
    images = {"image": upload(check_image(args.image, "portrait image"))}
    if mode == "pose":
        return build_graph("pose", images, template=args.template, frames=args.frames, name=args.name)
    return build_graph("video", images, template=args.template, frames=args.frames,
                       prompt_text=args.prompt, hint=args.hint, width=args.width,
                       height=args.height, seed=args.seed, name=args.name)


def cmd_build(args):
    try:
        graph = _graph_for_args(args, lambda p: upload_name(p))
    except (UsageError, ConvertError) as e:
        print(f"error  {e}\n       example: {EXAMPLE}", file=sys.stderr)
        return 2
    text = json.dumps(graph, indent=2)
    if args.out_file:
        with open(args.out_file, "w", encoding="utf-8") as fh:
            fh.write(text + "\n")
        print(f"wrote {args.out_file}")
    else:
        print(text)
    return 0


def cmd_generate(args):
    mode = args.command
    timeout = args.timeout or (1800 if mode == "video" else 600)
    base, stats = ensure_backend(args.url, not args.no_start, log_to_stderr)
    if not stats:
        print(f"error  {no_backend_message(args.url)}\n       example: {EXAMPLE}", file=sys.stderr)
        fail_json(no_backend_message(args.url))
        return 3
    try:
        graph = _graph_for_args(args, lambda p: upload_image(base, p))
    except UsageError as e:
        print(f"error  {e}\n       example: {EXAMPLE}", file=sys.stderr)
        return 2
    except ConvertError as e:
        return fail_json(str(e))
    problems = preflight(base, graph)
    if problems:
        for p in problems:
            print(f"error  {p}", file=sys.stderr)
        return fail_json(problems[0])
    try:
        res = http_json(base + "/prompt", {"prompt": graph, "client_id": uuid.uuid4().hex}, timeout=60)
    except (urllib.error.URLError, OSError) as e:
        return fail_json(f"the backend refused the graph: {e}")
    pid = res.get("prompt_id")
    if not pid:
        return fail_json(f"the backend returned no prompt_id: {str(res)[:300]}")
    try:
        entry, seconds = wait_for(base, pid, timeout, log_to_stderr)
    except BackendError as e:
        return fail_json(str(e))
    status = entry.get("status", {})
    if status.get("status_str") == "error":
        msgs = [str(m)[:300] for m in status.get("messages", [])[-3:]]
        return fail_json("the run failed: " + " | ".join(msgs))
    items = collect_files(entry)
    if not items:
        return fail_json("the run produced no file")
    os.makedirs(args.out, exist_ok=True)
    written = []
    for item in items:
        dest = unique_path(args.out, os.path.basename(item["filename"]))
        try:
            nbytes = download(base, item, dest)
        except (urllib.error.URLError, OSError) as e:
            return fail_json(f"could not download {item['filename']}: {e}", files=written)
        written.append({"path": dest, "bytes": nbytes})
    hint = None
    texts = collect_text(entry)
    if mode == "pose" and texts:
        hint = texts[0]
    record = {
        "mode": mode,
        "ok": True,
        "prompt_id": pid,
        "comfyui_version": stats.get("system", {}).get("comfyui_version"),
        "seconds": round(seconds, 1),
        "frames": args.frames,
        "template": getattr(args, "template", None) if mode in ("pose", "video") else None,
        "prompt_hint": hint,
        "prompt": (args.prompt if mode == "video" else None),
        "hint_appended": (args.hint if mode == "video" else None),
        "image": os.path.abspath(args.image),
        "expressions": [os.path.abspath(p) for p in (getattr(args, "expression", None) or [])],
        "files": written,
    }
    sidecar = unique_path(args.out, f"{args.name}.json")
    with open(sidecar, "w", encoding="utf-8") as fh:
        json.dump(record, fh, indent=2, ensure_ascii=False)
        fh.write("\n")
    record["sidecar"] = sidecar
    record["warnings"] = []
    print(json.dumps(record))
    return 0


def add_common(sp):
    sp.add_argument("--image", required=True, help="portrait image (the face to animate)")
    sp.add_argument("--out", default=os.path.join("out", "facevideo"), help="output folder")
    sp.add_argument("--name", default=None, help="file-name stem for the outputs and sidecar")
    sp.add_argument("--url", default=None, help="ComfyUI base URL (else COMFYUI_URL or a known port)")
    sp.add_argument("--no-start", action="store_true", help="refuse instead of starting the backend headless")
    sp.add_argument("--timeout", type=int, default=0, help="seconds to wait for the render (0 = mode default)")


def main(argv=None):
    ap = argparse.ArgumentParser(description="Face pose video and portrait-to-video (SYSTMS-Pose, Sapiens2, Wan 2.2 VACE).")
    sub = ap.add_subparsers(dest="command")

    v = sub.add_parser("variants", help="list the model variants and their files")
    v.add_argument("--json", action="store_true")

    c = sub.add_parser("check", help="is the backend ready for a variant")
    c.add_argument("--variant", default=None, choices=list(VARIANTS) + ["all"])
    c.add_argument("--url", default=None)
    c.add_argument("--json", action="store_true")

    for mode in ("pose", "morph", "video"):
        sp = sub.add_parser(mode, help=f"render a {mode} (see docs/FACE-VIDEO.md)")
        add_common(sp)
        sp.add_argument("--frames", type=int, default=81, help="output frames (81 = the upstream workflows)")
        if mode in ("pose", "video"):
            sp.add_argument("--template", default="eyebrow_wave_wink", choices=FACEFX_TEMPLATES,
                            help="Face Motion FX template (default eyebrow_wave_wink)")
        if mode == "morph":
            sp.add_argument("--expression", action="append", default=None,
                            help="expression reference image; repeatable (the morph template takes 3)")
        if mode == "video":
            sp.add_argument("--prompt", default=None, help="positive prompt (default: the template's text)")
            sp.add_argument("--hint", default=None, help="FaceFX prompt_hint text appended to --prompt")
            sp.add_argument("--width", type=int, default=512)
            sp.add_argument("--height", type=int, default=704)
            sp.add_argument("--seed", type=int, default=42)

    b = sub.add_parser("build", help="write the API graph for a mode, no backend")
    b.add_argument("--mode", required=True, choices=list(MODES))
    b.add_argument("--image", required=True)
    b.add_argument("--expression", action="append", default=None)
    b.add_argument("--frames", type=int, default=81)
    b.add_argument("--template", default="eyebrow_wave_wink", choices=FACEFX_TEMPLATES)
    b.add_argument("--prompt", default=None)
    b.add_argument("--hint", default=None)
    b.add_argument("--width", type=int, default=512)
    b.add_argument("--height", type=int, default=704)
    b.add_argument("--seed", type=int, default=42)
    b.add_argument("--name", default="facevideo")
    b.add_argument("--out", dest="out_file", default=None, help="graph file (default: stdout)")

    args = ap.parse_args(argv)
    if not args.command:
        ap.print_help()
        return 2
    if args.command in ("pose", "morph", "video") and not args.name:
        args.name = args.command
    handler = {"variants": cmd_variants, "check": cmd_check, "build": cmd_build}.get(args.command, cmd_generate)
    return handler(args)


if __name__ == "__main__":
    sys.exit(main())
