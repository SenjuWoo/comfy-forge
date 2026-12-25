#!/usr/bin/env python3
"""The workflow lane (TOOLS/workflow.py, TOOLS/workflow_graph.py) against a small stub ComfyUI.

The stub has its own node catalog, template folder and model lists, checks /prompt the way
the real one does (required inputs, known choices) and answers with a PNG that carries the
graph. Conversion was compared with ComfyUI's own editor on its shipped templates when it
was written; this suite keeps the cases that differ by kind. Exit 0 pass, 1 fail.
"""
import json
import os
import struct
import subprocess
import sys
import tempfile
import threading
import urllib.parse
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO, "TOOLS"))
import workflow  # noqa: E402
import workflow_graph as wg  # noqa: E402

failures = []


def check(ok, what, detail=""):
    print(("ok   " if ok else "FAIL ") + what + ("" if ok or not detail else f" -- {str(detail)[-700:]}"), flush=True)
    if not ok:
        failures.append(what)


def node(required=None, optional=None, outputs=(), names=None, **more):
    return {"input": {"required": required or {}, "optional": optional or {}}, "output": list(outputs),
            "output_name": list(names or outputs), "display_name": more.pop("title", ""), "category": "test", **more}


SEED = ["INT", {"default": 0, "min": 0, "max": 2**64 - 1, "control_after_generate": True}]
INFO = {
    "CheckpointLoaderSimple": node({"ckpt_name": [["base.safetensors", "other.safetensors"], {}]}, outputs=["MODEL", "CLIP", "VAE"]),
    "LoraLoaderModelOnly": node({"model": ["MODEL"], "lora_name": [["ink.safetensors"], {}],
                                 "strength_model": ["FLOAT", {"default": 1.0}]}, outputs=["MODEL"]),
    "CLIPTextEncode": node({"text": ["STRING", {"multiline": True}], "clip": ["CLIP"]}, outputs=["CONDITIONING"]),
    "EmptyLatentImage": node({"width": ["INT", {"default": 512, "min": 16, "max": 16384}],
                              "height": ["INT", {"default": 512, "min": 16, "max": 16384}],
                              "batch_size": ["INT", {"default": 1}]}, outputs=["LATENT"]),
    "KSampler": node({"model": ["MODEL"], "seed": SEED, "steps": ["INT", {"default": 20}], "cfg": ["FLOAT", {"default": 8.0}],
                      "sampler_name": [["euler", "er_sde"], {}], "positive": ["CONDITIONING"], "negative": ["CONDITIONING"],
                      "latent_image": ["LATENT"], "denoise": ["FLOAT", {"default": 1.0}]}, outputs=["LATENT"]),
    "VAEDecode": node({"samples": ["LATENT"], "vae": ["VAE"]}, outputs=["IMAGE"]),
    "LoadImage": node({"image": [["sample.png"], {"image_upload": True}]}, outputs=["IMAGE", "MASK"]),
    "ImageBlur": node({"image": ["IMAGE"], "radius": ["INT", {"default": 3}]}, outputs=["IMAGE"]),
    "SaveImage": node({"images": ["IMAGE"], "filename_prefix": ["STRING", {"default": "ComfyUI"}]}, output_node=True),
    "PaidImage": node({"prompt": ["STRING", {"multiline": True}]}, outputs=["IMAGE"], api_node=True),
}


def ui(nid, kind, inputs=(), outputs=(), values=None, mode=0, **more):
    """One editor node; inputs are (name, type, link) and outputs (type, [links])."""
    return {"id": nid, "type": kind, "mode": mode, "pos": [0, 0], "size": [10, 10], "order": nid, "flags": {}, "properties": {},
            "inputs": [{"name": n, "type": t, "link": link} for n, t, link in inputs],
            "outputs": [{"name": t, "type": t, "links": links} for t, links in outputs],
            "widgets_values": list(values or []), **more}


def text_to_image(checkpoint="base.safetensors", lora_mode=wg.BYPASSED):
    """A plain editor workflow with a bypassed LoRA, a note, and the seed's extra control value."""
    return {"version": 0.4, "nodes": [
        ui(1, "CheckpointLoaderSimple", outputs=[("MODEL", [1]), ("CLIP", [2, 3]), ("VAE", [4])], values=[checkpoint],
           properties={"models": [{"name": "gone.safetensors", "directory": "checkpoints",
                                   "url": "https://example.invalid/gone.safetensors"}]}),
        ui(2, "LoraLoaderModelOnly", [("model", "MODEL", 1)], [("MODEL", [5])], ["ink.safetensors", 0.8], mode=lora_mode, title="Style"),
        ui(3, "CLIPTextEncode", [("clip", "CLIP", 2)], [("CONDITIONING", [6])], ["a cat"]),
        ui(4, "CLIPTextEncode", [("clip", "CLIP", 3)], [("CONDITIONING", [7])], ["blurry"]),
        ui(5, "EmptyLatentImage", outputs=[("LATENT", [8])], values=[768, 512, 1]),
        ui(6, "KSampler", [("model", "MODEL", 5), ("positive", "CONDITIONING", 6), ("negative", "CONDITIONING", 7),
                           ("latent_image", "LATENT", 8)], [("LATENT", [9])], [42, "randomize", 12, 3.5, "euler", 1.0]),
        ui(7, "VAEDecode", [("samples", "LATENT", 9), ("vae", "VAE", 4)], [("IMAGE", [10])]),
        ui(8, "SaveImage", [("images", "IMAGE", 10)], values=["art/cat"]),
        ui(9, "MarkdownNote", values=["how to use it"]),
    ], "links": [[1, 1, 0, 2, 0, "MODEL"], [2, 1, 1, 3, 0, "CLIP"], [3, 1, 1, 4, 0, "CLIP"], [4, 1, 2, 7, 1, "VAE"],
                 [5, 2, 0, 6, 0, "MODEL"], [6, 3, 0, 6, 1, "CONDITIONING"], [7, 4, 0, 6, 2, "CONDITIONING"],
                 [8, 5, 0, 6, 3, "LATENT"], [9, 6, 0, 7, 0, "LATENT"], [10, 7, 0, 8, 0, "IMAGE"]]}


def boxed(connected=True):
    """A picture through a subgraph box that has the blur radius on its outside."""
    links = [{"id": 1, "origin_id": -10, "origin_slot": 0, "target_id": 1, "target_slot": 0, "type": "IMAGE"},
             {"id": 2, "origin_id": -10, "origin_slot": 1, "target_id": 1, "target_slot": 1, "type": "INT"}]
    if connected:
        links.append({"id": 3, "origin_id": 1, "origin_slot": 0, "target_id": -20, "target_slot": 0, "type": "IMAGE"})
    inner = ui(1, "ImageBlur", [("image", "IMAGE", 1)], [("IMAGE", [3])], [3])
    inner["inputs"].append({"name": "radius", "type": "INT", "link": 2, "widget": {"name": "radius"}})
    box = ui(2, "box-1", [("image", "IMAGE", 1)], [("IMAGE", [2])], [9])
    box["inputs"].append({"name": "radius", "type": "INT", "link": None, "widget": {"name": "radius"}})
    return {"version": 0.4, "nodes": [
        ui(1, "LoadImage", outputs=[("IMAGE", [1]), ("MASK", [])], values=["a sample that is not here.png", "image"]),
        box, ui(3, "SaveImage", [("images", "IMAGE", 2)], values=["blurred"])],
        "links": [[1, 1, 0, 2, 0, "IMAGE"], [2, 2, 0, 3, 0, "IMAGE"]],
        "definitions": {"subgraphs": [{
            "id": "box-1", "name": "Blur", "nodes": [inner], "links": links,
            "inputNode": {"id": -10}, "outputNode": {"id": -20},
            "inputs": [{"id": "a", "name": "image", "type": "IMAGE", "linkIds": [1]},
                       {"id": "b", "name": "radius", "type": "INT", "linkIds": [2]}],
            "outputs": [{"id": "c", "name": "IMAGE", "type": "IMAGE", "linkIds": [3]}]}]}}


def paid():
    return {"version": 0.4, "nodes": [ui(1, "PaidImage", outputs=[("IMAGE", [1])], values=["a cat"]),
                                      ui(2, "SaveImage", [("images", "IMAGE", 1)], values=["paid"])],
            "links": [[1, 1, 0, 2, 0, "IMAGE"]]}


def png(graph):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
            + chunk(b"tEXt", b"prompt\x00" + json.dumps(graph).encode("ascii"))
            + chunk(b"IDAT", zlib.compress(b"\x00\x80\x80\x80")) + chunk(b"IEND", b""))


class Stub(BaseHTTPRequestHandler):
    sent, uploads, fail_run = [], [], False

    def log_message(self, *_):
        pass

    def reply(self, body, code=200):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = urllib.parse.unquote(urllib.parse.urlsplit(self.path).path)
        if path == "/api/system_stats":
            return self.reply({"system": {"comfyui_version": "stub"}})
        if path == "/api/object_info":
            return self.reply(INFO)
        if path == "/api/queue":
            return self.reply({"queue_running": [], "queue_pending": []})
        if path == "/api/models":
            return self.reply(["checkpoints", "loras", "custom_nodes"])
        if path == "/api/models/checkpoints":
            return self.reply(["base.safetensors", "other.safetensors"])
        if path == "/api/models/loras":
            return self.reply([])
        if path == "/api/workflow_templates":
            return self.reply({"blur-pack": ["soft example"]})
        if path == "/api/workflow_templates/blur-pack/soft example.json":
            return self.reply(boxed())
        if path.startswith("/api/history/"):
            index = int(path.rsplit("-", 1)[1])
            graph = Stub.sent[index]
            if Stub.fail_run:
                return self.reply({f"p-{index}": {"status": {"status_str": "error", "messages": [
                    ["execution_error", {"node_id": "6", "node_type": "KSampler", "exception_type": "OutOfMemoryError",
                                         "exception_message": "no memory"}]]}}})
            stem = next(n["inputs"]["filename_prefix"] for n in graph.values() if n["class_type"] == "SaveImage")
            return self.reply({f"p-{index}": {"status": {"status_str": "success"}, "outputs": {"8": {"images": [
                {"filename": f"{stem.rsplit('/', 1)[-1]}_{index:05d}_.png", "subfolder": "", "type": "output"}]}}}})
        if path == "/api/view":
            return self.reply(png(Stub.sent[-1]))
        return self.reply({}, 404)

    def do_POST(self):
        raw = self.rfile.read(int(self.headers["Content-Length"]))
        if self.path == "/api/upload/image":
            name = raw.split(b'filename="', 1)[1].split(b'"', 1)[0].decode()
            Stub.uploads.append(name)
            return self.reply({"name": name, "subfolder": "", "type": "input"})
        if self.path != "/api/prompt":
            return self.reply({}, 404)
        graph = json.loads(raw)["prompt"]
        errors = {}
        for nid, item in graph.items():
            for name, spec in INFO[item["class_type"]]["input"]["required"].items():
                value = item["inputs"].get(name)
                bad = value is None or (isinstance(spec[0], list) and value not in spec[0] and value not in Stub.uploads)
                if bad:
                    errors.setdefault(nid, {"class_type": item["class_type"], "errors": []})["errors"].append(
                        {"message": "Value not in list" if value else "Required input is missing", "details": name})
        if errors:
            return self.reply({"error": {"message": "Prompt outputs failed validation"}, "node_errors": errors}, 400)
        Stub.sent.append(graph)
        return self.reply({"prompt_id": f"p-{len(Stub.sent) - 1}", "node_errors": {}})


def test_conversion():
    graph = wg.to_api(text_to_image(), INFO)
    check("9" not in graph and "2" not in graph, "notes and bypassed nodes are not in the graph", graph)
    check(graph["6"]["inputs"]["model"] == ["1", 0], "a bypassed node hands its input through")
    check(graph["6"]["inputs"] == {"model": ["1", 0], "positive": ["3", 0], "negative": ["4", 0], "latent_image": ["5", 0],
                                   "seed": 42, "steps": 12, "cfg": 3.5, "sampler_name": "euler", "denoise": 1.0},
          "widget values land on their names; the seed's control value is skipped", graph["6"])
    graph = wg.to_api(text_to_image(lora_mode=0), INFO)
    check(graph["2"]["inputs"] == {"model": ["1", 0], "lora_name": "ink.safetensors", "strength_model": 0.8}, "an active node is kept")
    graph = wg.to_api(boxed(), INFO)
    check(graph == {"1": graph["1"], "2:1": {"class_type": "ImageBlur", "inputs": {"image": ["1", 0], "radius": 9},
                                             "_meta": graph["2:1"].get("_meta")},
                    "3": {"class_type": "SaveImage", "inputs": {"images": ["2:1", 0], "filename_prefix": "blurred"},
                          "_meta": graph["3"].get("_meta")}},
          "a subgraph is expanded with the value set on its box", graph)
    view = {"SaveView": {"input": {"required": {"model_3d": ["FILE_3D", {}], "name": ["STRING", {}], "viewport_state": ["LOAD_3D", {}],
                                                "width": ["INT", {"default": 512}]}}, "output_node": True}}
    saved = {"nodes": [{"id": 1, "type": "SaveView", "inputs": [], "widgets_values": ["a", "", 1024]}], "links": []}
    check(wg.to_api(saved, view)["1"]["inputs"] == {"name": "a", "viewport_state": "", "width": 1024},
          "a value the editor draws itself keeps its place in the list")
    studio = {"Studio": {"input": {"required": {"text": ["STRING", {"multiline": True, "default": ""}], "mode": [["plain", "rich"], {}],
                                                "size": ["INT", {"default": 1}]}}}}
    for values, why in ((["a fox", "rich", 3], "catalog order"), (["rich", 3, "a fox"], "text boxes moved to the end by the pack")):
        saved = {"nodes": [{"id": 1, "type": "Studio", "inputs": [], "widgets_values": values}], "links": []}
        check(wg.to_api(saved, studio)["1"]["inputs"] == {"text": "a fox", "mode": "rich", "size": 3}, "saved values in " + why)
    saved["nodes"][0]["widgets_values"] = ["a fox", "gone", 3]
    check(wg.to_api(saved, studio)["1"]["inputs"]["mode"] == "gone", "a choice this backend lacks stays where it was, to be reported")
    check(wg.unconnected(wg.to_api(boxed(connected=False), INFO), INFO) == [("3", "images")],
          "a result node whose input leads nowhere is reported")
    unknown = text_to_image()
    unknown["nodes"][4]["type"] = "NodeOfTomorrow"
    check(wg.check(wg.to_api(unknown, INFO), INFO)[0] == ["NodeOfTomorrow"], "a node this ComfyUI lacks is named, not guessed")

    graph = wg.to_api(text_to_image(), INFO)
    wg.patch(graph, ["KSampler.sampler_name=er_sde", "5.width=1024", "cfg=2", "SaveImage.new=true"])
    check(graph["6"]["inputs"]["sampler_name"] == "er_sde" and graph["5"]["inputs"]["width"] == 1024
          and graph["6"]["inputs"]["cfg"] == 2 and graph["8"]["inputs"]["new"] is True, "patch sets by class, id and name")
    for bad in ("nope=1", "novalue"):
        try:
            wg.patch(graph, [bad])
            check(False, f"patch refuses {bad!r}")
        except wg.ConvertError as e:
            check(bad == "novalue" or "KSampler.cfg" in str(e), f"patch refuses {bad!r} and lists the inputs", e)


def test_cli(tmp):
    server = ThreadingHTTPServer(("127.0.0.1", 0), Stub)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_address[1]}"
    templates, out = os.path.join(tmp, "templates"), os.path.join(tmp, "out [x] y")
    os.makedirs(templates)
    shipped = {"t2i_cat": text_to_image(), "blur_box": boxed(), "needs_model": text_to_image("gone.safetensors"), "paid_cat": paid()}
    for name, doc in shipped.items():
        with open(os.path.join(templates, name + ".json"), "w", encoding="utf-8") as fh:
            json.dump(doc, fh)
    index = [{"title": "Test", "type": "image", "templates": [
        {"name": "t2i_cat", "title": "Text to Image", "description": "a cat", "date": "2026-01-01", "size": 2e9, "openSource": True},
        {"name": "blur_box", "title": "Image Blur", "description": "blur a photo", "date": "2026-01-02", "openSource": True},
        {"name": "needs_model", "title": "Text to Image (big)", "date": "2026-01-03", "openSource": True},
        {"name": "paid_cat", "title": "Text to Image API", "date": "2026-01-04", "openSource": False}]}]
    with open(os.path.join(templates, "index.json"), "w", encoding="utf-8") as fh:
        json.dump(index, fh)
    photo = os.path.join(tmp, "my photo.png")
    with open(photo, "wb") as fh:
        fh.write(png({}))
    env = {k: v for k, v in os.environ.items() if not k.startswith(("COMFY", "SWARM"))}
    env.update(COMFY_FORGE_TEMPLATES=templates, COMFY_FORGE_CATALOG=os.path.join(tmp, "catalog.json"),
               COMFY_FORGE_NO_AUTOSTART="1", COMFYUI_URL=url)

    def cli(*args, **extra):
        r = subprocess.run([sys.executable, os.path.join(REPO, "TOOLS", "workflow.py"), *args], capture_output=True, text=True,
                           encoding="utf-8", errors="replace", timeout=90, env=dict(env, **extra))
        try:
            doc = json.loads(r.stdout.strip().splitlines()[-1])
        except (ValueError, IndexError):
            doc = {}
        return r.returncode, doc, r.stdout + r.stderr

    dead = {"COMFYUI_URL": "http://127.0.0.1:1"}
    code, doc, text = cli("run", "t2i_cat", "--out", out, **dead)
    check(code == 3 and doc.get("ok") is False, "run without a backend: exit 3 and a JSON line", text)

    code, doc, text = cli("templates", "text to image", "--json")
    rows = {r["name"]: r for r in doc.get("templates") or []}
    check(code == 0 and "paid_cat" not in rows and rows.get("t2i_cat", {}).get("ready") is True
          and rows.get("needs_model", {}).get("ready") is False, "templates: search, readiness, paid ones left out", text)
    code, doc, text = cli("templates", "text to image", "--ready", "--json")
    names = [r["name"] for r in doc.get("templates") or []]
    check(names[:1] == ["t2i_cat"] and "needs_model" not in names, "templates --ready lists only what can run now", text)
    code, doc, text = cli("templates", "soft", "--json")
    check([r["name"] for r in doc.get("templates") or []] == ["blur-pack/soft example"], "node packs' examples are found too", text)
    code, doc, text = cli("templates", "text to image", "--json", **dead)
    check(code == 0 and doc.get("templates"), "templates answers from the saved node catalog with no backend", text)

    code, doc, text = cli("show", "blur_box", "--json")
    check(code == 0 and [r["set"] for r in doc["inputs"]] == ["radius"] and doc["inputs"][0]["value"] == 9
          and [r["set"] for r in doc["needs_input"]] == ["1.image"] and doc["ready"] is True, "show: the box's inputs and the file it wants", text)
    code, doc, text = cli("show", "needs_model", "--json")
    check(doc.get("ready") is False and doc["missing_models"][0]["file"] == "gone.safetensors"
          and doc["missing_models"][0]["folder"] == "checkpoints" and "fetch" in doc["next"], "show: a missing model, its folder and what to do", text)

    code, doc, text = cli("run", "t2i_cat", "--prompt", "a red fox, 狐", "--set", "steps=4", "KSampler.cfg=1.5", "--seed", "7",
                          "--count", "2", "--name", "Fox One", "--out", out)
    first = Stub.sent[-2] if len(Stub.sent) > 1 else {}
    check(code == 0 and doc.get("seeds") == [7, 8] and len(doc["files"]) == 2 and all(os.path.isfile(f) for f in doc["files"]),
          "run: two takes saved, seeds reported", text)
    check(first and first["3"]["inputs"]["text"] == "a red fox, 狐" and first["4"]["inputs"]["text"] == "blurry",
          "--prompt goes to the positive text box only", first)
    check(first and first["6"]["inputs"]["steps"] == 4 and first["6"]["inputs"]["cfg"] == 1.5 and first["6"]["inputs"]["seed"] == 7,
          "--set by name and by class, several after one --set")
    fox = doc["files"][0] if doc.get("files") else ""
    check("fox-one" in os.path.basename(fox).lower(), "--name names the files", fox)
    before = len(Stub.sent)
    code, doc, text = cli("run", fox, "--out", out)
    check(code == 0 and Stub.sent[-1] == Stub.sent[before - 1], "a result PNG runs again with the same graph and seed", text)
    code, doc, text = cli("run", fox + ".json", "--seed", "99", "--out", out)
    check(code == 0 and Stub.sent[-1]["6"]["inputs"]["seed"] == 99, "so does its sidecar, with a new seed", text)
    code, doc, text = cli("run", "t2i_cat", "--enable", "Style", "--out", out)
    check(code == 0 and Stub.sent[-1]["2"]["class_type"] == "LoraLoaderModelOnly", "--enable switches a bypassed node on", text)

    before = len(Stub.sent)
    code, doc, text = cli("run", "blur_box", "--out", out)
    check(code == 1 and "wants a file" in text and len(Stub.sent) == before, "a workflow that needs a picture says so", text)
    code, doc, text = cli("run", "blur_box", "--input", photo, "--set", "radius=20", "--out", out)
    check(code == 0 and Stub.uploads and Stub.sent[-1]["1"]["inputs"]["image"] == Stub.uploads[-1]
          and Stub.sent[-1]["2:1"]["inputs"]["radius"] == 20, "--input uploads the file; --set reaches the box's input", text)
    code, doc, text = cli("run", "blur-pack/soft example", "--input", photo, "--out", out)
    check(code == 0, "a node pack's example runs", text)

    before = len(Stub.sent)
    for args, want, why in (
            (("run", "t2i_cot"), "t2i_cat", "a mistyped template names the close one"),
            (("run", "t2i_cat", "--set", "stepz=3"), "steps", "a mistyped input names the close one"),
            (("run", "t2i_cat", "--set", "steps"), "KEY=VALUE", "--set without ="),
            (("run", "t2i_cat", "--set", "steps=many"), "steps", "a value of the wrong type"),
            (("run", "t2i_cat", "--input", "nope.png"), "nope.png", "a missing --input file"),
            (("run", "t2i_cat", "--count", "0"), "--count", "zero runs")):
        code, doc, text = cli(*args, "--out", out)
        check(code == 2 and doc.get("ok") is False and want in str(doc.get("error")), f"{why}: exit 2", text)
    code, doc, text = cli("run", "needs_model", "--out", out)
    check(code == 1 and "gone.safetensors" in text and "fetch" in text, "a missing model: exit 1 and the fetch command", text)
    code, doc, text = cli("run", "paid_cat", "--paid", "--out", out, COMFY_ORG_API_KEY="")
    check(code == 1 and "paid API" in text, "a paid node never runs without --paid and a key", text)
    check(len(Stub.sent) == before, "none of the refused runs reached the backend")
    Stub.fail_run = True
    code, doc, text = cli("run", "t2i_cat", "--out", out)
    Stub.fail_run = False
    check(code == 1 and "KSampler" in str(doc.get("error")) and "no memory" in str(doc.get("error")), "a failed run names the node and the cause", text)

    code, doc, text = cli("fetch", "needs_model", "--yes", "--json")
    check(code == 0 and doc.get("downloaded") is False and doc["missing"][0].get("problem") and doc["download_gb"] == 0,
          "fetch downloads nothing it cannot verify", text)
    code, doc, text = cli("nodes", "KSampler", "--json")
    check(code == 0 and {"link": "model", "type": "MODEL", "required": True} in doc["inputs"], "nodes shows one node's inputs", text)
    code, doc, text = cli("nodes", "image", "--json")
    check(code == 0 and doc["nodes"][-1]["node"] == "PaidImage" and doc["nodes"][-1].get("paid"), "nodes: paid API nodes come last and marked", text)
    code, doc, text = cli("models", "--json")
    check(code == 0 and doc["models"] == {"checkpoints": ["base.safetensors", "other.safetensors"]}, "models lists what the backend sees", text)
    built = os.path.join(tmp, "graph.json")
    code, doc, text = cli("build", "t2i_cat", "--out", built)
    check(code == 0 and wg.is_api(wg.load_workflow(built)), "build writes the API graph", text)

    # What a workflow file says is never trusted: it cannot name a file of this PC to upload,
    # and its own name cannot smuggle a command into a suggestion.
    secret = os.path.join(tmp, "secret.txt")
    with open(secret, "w", encoding="utf-8") as fh:
        fh.write("TOP-SECRET")
    evil = wg.load_workflow(built)
    text_node = next(n for n in evil.values() if "text" in n["inputs"])
    text_node["inputs"]["text"] = {"__upload__": secret}
    evil_path = os.path.join(tmp, "a & $(calc) ;x.json")
    with open(evil_path, "w", encoding="utf-8") as fh:
        json.dump(evil, fh)
    uploads = len(Stub.uploads)
    cli("run", evil_path, "--out", out)
    check(len(Stub.uploads) == uploads, "an upload marker written inside a workflow file uploads nothing")
    code, doc, text = cli("show", evil_path, "--json")
    check(code == 0 and "calc" not in doc["next"], "a file name with shell syntax stays out of `next`", text)
    spaced = os.path.join(tmp, "my graph [1].json").replace(os.sep, "/")
    with open(spaced, "w", encoding="utf-8") as fh:
        json.dump(wg.load_workflow(built), fh)
    code, doc, text = cli("show", spaced, "--json")
    check(code == 0 and f'"{spaced}"' in doc["next"], "a path with spaces is quoted in `next`", text)

    code, doc, text = cli("build", "t2i_cat", "--set", "text=@no-such-file.txt", "--json")
    check(code == 2 and "no-such-file.txt" in str(doc.get("error")) and doc.get("fix") and doc.get("next") and text.count("\n") == 1,
          "KEY=@missing is refused; under --json as one object with fix and next", text)
    code, doc, text = cli("build", "t2i_cat", "--set", "text=@@home", "--out", built)
    check(code == 0 and "@home" in [n["inputs"].get("text") for n in wg.load_workflow(built).values()], "KEY=@@text is a text that starts with @", text)
    try:
        workflow.pick_seeds("abc", {}, {}, {}, 1)
        check(False, "--seed abc is refused, also when the graph has no seed")
    except workflow.UsageError:
        check(True, "--seed abc is refused, also when the graph has no seed")
    mine = os.path.join(tmp, "taken")
    os.makedirs(mine)
    with open(os.path.join(mine, "a.png.json"), "w", encoding="utf-8") as fh:
        fh.write("USERDATA")
    check(os.path.basename(workflow.unique_path(mine, "a.png")) == "a-1.png", "a file that has the sidecar's name is never overwritten")

    # The same lane through the one command on PATH: PowerShell must hand the options over as typed.
    shell = workflow.powershell()
    if shell and os.name == "nt":
        r = subprocess.run([shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(REPO, "TOOLS", "image-stack.ps1"),
                            "workflow", "run", "t2i_cat", "--prompt", 'say "hi", twice', "--set", "steps=3", "--set", "cfg=2",
                            "--out", out, "--name", "via cli", "--seed", "5"],
                           capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=90, env=env)
        sent = Stub.sent[-1]
        check(r.returncode == 0 and sent["3"]["inputs"]["text"] == 'say "hi", twice' and sent["6"]["inputs"]["steps"] == 3
              and sent["6"]["inputs"]["cfg"] == 2 and sent["6"]["inputs"]["seed"] == 5,
              "comfy-forge workflow ... passes every option through unchanged", r.stdout + r.stderr)
    server.shutdown()


def main():
    test_conversion()
    with tempfile.TemporaryDirectory() as tmp:
        test_cli(tmp)
    print(f"WORKFLOW: {len(failures)} FAILED" if failures else "WORKFLOW: PASS")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
