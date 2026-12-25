"""Face-video lane: template conversion, lock/installer/tool agreement, and
(when a backend answers) node registration.

Offline part (always runs): every shipped template in presets/facevideo/
converts to an API graph without guessing; the morph graph carries flat
dotted autogrow keys (the backend drops a nested dict and the face bank
comes back with zero poses); the checkpoint and loader file names the graphs
use are exactly the rows TOOLS/Install-FaceVideoModels.ps1 downloads and the
files TOOLS/facevideo.py declares in its variants table; the dependency lock
pins both packs at 40-hex commits.

Live part (needs a backend, else exit 3): ComfyUI registers Sapiens2Loader
and all nine SystmsPose* nodes, the 0.4B checkpoint is visible to the loader,
and every node the lock says the packs provide is registered. This is the
test_nodepack_compat coverage for these packs made explicit: that suite
statically scans installed packs for removed ComfyUI APIs (these two packs
included whenever they are installed); this one checks they actually
register. A real render is exercised by TOOLS/facevideo.py itself and
recorded in docs/FACE-VIDEO.md.

CLI part (always runs, no GPU): the tool against TESTS/fixtures/backend_stub.py -
no backend is exit 3 with the JSON line, a bad command line is exit 2 with the
JSON line and no backend work, check separates a ready variant from one whose
file is missing, and pose finds the backend by itself, saves through a .part
name, returns the prompt hint and keeps stderr empty on success.

Exit codes: 0 PASS, 1 FAIL, 3 UNVERIFIED (offline checks passed, no backend).
Run: python TESTS/test_facevideo.py
"""
import json
import os
import re
import sys
import urllib.error

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "TOOLS"))
sys.path.insert(0, os.path.join(ROOT, "TESTS"))
sys.path.insert(0, os.path.join(ROOT, "TESTS", "fixtures"))
import backend_stub  # noqa: E402
import facevideo  # noqa: E402

fail = 0


def check(cond, name, detail=""):
    global fail
    if cond:
        print("ok  ", name)
    else:
        print("FAIL", name, detail)
        fail += 1


def read(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as fh:
        return fh.read()


def test_templates_convert():
    for mode, fname in facevideo.MODES.items():
        wf = facevideo.load_template(mode)
        try:
            prompt = facevideo.ui_to_api(wf)
        except facevideo.ConvertError as e:
            check(False, f"{fname}: converts to an API graph", str(e))
            continue
        check(len(prompt) >= 8, f"{fname}: converts to an API graph ({len(prompt)} nodes)")
        classes = {n["class_type"] for n in prompt.values()}
        check("MarkdownNote" not in classes, f"{fname}: notes are not submitted as nodes")


def test_morph_graph_shape():
    images = {"image": "target.png", "expressions": ["a.png", "b.png", "c.png"]}
    g = facevideo.build_graph("morph", images, frames=48, name="t")
    bank = [n for n in g.values() if n["class_type"] == "SystmsPoseFaceBank"][0]
    flat = [k for k in bank["inputs"] if k.startswith("expression_images.")]
    check(sorted(flat) == ["expression_images.image_0", "expression_images.image_1", "expression_images.image_2"],
          "morph graph: autogrow inputs are flat dotted keys", str(sorted(bank["inputs"])))
    check("expression_images" not in bank["inputs"],
          "morph graph: no nested autogrow dict (the backend would drop it, poses=0)")
    check(bank["inputs"].get("target_image") is not None, "morph graph: target image linked")
    loader = [n for n in g.values() if n["class_type"] == "Sapiens2Loader"][0]
    check(loader["inputs"]["checkpoint"] == facevideo.CHECKPOINT,
          "morph graph: loader uses the pinned 0.4B checkpoint", str(loader["inputs"]))
    morph = [n for n in g.values() if n["class_type"] == "SystmsPoseFaceMorph"][0]
    check(morph["inputs"]["total_frames"] == 48, "morph graph: --frames reaches FaceMorph")
    # Each expression LoadImage got its own file, in order.
    got = []
    for key in sorted(flat):
        ref = bank["inputs"][key]
        got.append(g[ref[0]]["inputs"]["image"])
    check(got == ["a.png", "b.png", "c.png"], "morph graph: expressions land on their inputs in order", str(got))
    # Wrong expression count is refused here, not by the backend mid-render.
    try:
        facevideo.build_graph("morph", {"image": "t.png", "expressions": ["only.png"]})
        check(False, "morph graph: a wrong expression count is refused")
    except facevideo.UsageError:
        check(True, "morph graph: a wrong expression count is refused")


def test_pose_and_video_graphs():
    g = facevideo.build_graph("pose", {"image": "p.png"}, template="mouth_wave", frames=33, name="t")
    fx = [n for n in g.values() if n["class_type"] == "SystmsPoseFaceFX"][0]
    check(fx["inputs"]["motion"] == "mouth_wave" and fx["inputs"]["total_frames"] == 33,
          "pose graph: template and frames reach FaceFX")
    prefixes = [g[n]["inputs"]["filename_prefix"] for n in facevideo.nodes_of(g, "SaveVideo")]
    check(len(prefixes) == 2 and all(p.startswith("comfy-forge-facevideo/t") for p in prefixes),
          "pose graph: both videos are prefixed", str(prefixes))

    g = facevideo.build_graph("video", {"image": "p.png"}, template="strong_wink", frames=81,
                              prompt_text="Base prompt.", hint="Hint text.", seed=7, name="t")
    vace = [n for n in g.values() if n["class_type"] == "WanVaceToVideo"][0]
    check((vace["inputs"]["width"], vace["inputs"]["height"], vace["inputs"]["length"]) == (512, 704, 81),
          "video graph: 512x704x81 reaches WanVaceToVideo")
    seeds = [g[n]["inputs"]["noise_seed"] for n in facevideo.nodes_of(g, "KSamplerAdvanced")]
    check(seeds == [7, 7], "video graph: --seed reaches both samplers", str(seeds))
    pos = g[vace["inputs"]["positive"][0]]
    check(pos["inputs"]["text"] == "Base prompt. Hint text.",
          "video graph: the FaceFX prompt_hint is appended to the positive prompt", pos["inputs"]["text"])
    loaders = {}
    for cls, (field, _folder) in facevideo.LOADERS.items():
        for nid in facevideo.nodes_of(g, cls):
            loaders.setdefault(cls, g[nid]["inputs"][field])
            break
    want = {"Sapiens2Loader": "sapiens2_0.4b_pose.safetensors",
            "UNETLoader": "Wan2.2-VACE-Fun-A14B-high-noise-fp8_scaled.safetensors",
            "LoraLoaderModelOnly": "wan2.2_t2v_lightx2v_4steps_lora_v1.1_high_noise.safetensors",
            "CLIPLoader": "umt5_xxl_fp8_e4m3fn_scaled.safetensors",
            "VAELoader": "wan_2.1_vae.safetensors"}
    check(loaders == want, "video graph: loader files are the installer rows' names", str(loaders))


def installer_rows():
    text = read("TOOLS/Install-FaceVideoModels.ps1")
    rows = re.findall(r"Rel = '([^']+)';\s+Path = '([^']+)';\s+Bytes = (\d+);\s+Sha256 = '([^']*)'", text)
    return text, rows


def test_installer_and_lock_agree():
    text, rows = installer_rows()
    check(len(rows) == 7, "installer: 7 pinned files (1 pose + 6 video)", "%d rows" % len(rows))
    check(all(re.search(r"/resolve/[0-9a-f]{40}/", p) for _r, p, _b, _s in rows),
          "installer: every URL is pinned to a commit, not resolve/main")
    check(all(re.fullmatch(r"[0-9a-f]{64}", s) and int(b) > 1_000_000 for _r, _p, b, s in rows),
          "installer: every file has a byte count and a SHA-256")
    check("no checksums" not in text.lower(), "installer: the header does not claim upstream has no checksums")
    # The rows, as (folder, file), are exactly the variants table's union.
    rels = {(r.split("\\")[0].lower(), r.split("\\")[-1]) for r, _p, _b, _s in rows}
    table = set()
    for spec in facevideo.VARIANTS.values():
        table.update((folder.lower(), name) for folder, name in spec["files"])
    check(rels == table, "installer rows == facevideo.py variant files", str(sorted(rels ^ table)))

    lock = json.loads(read("config/dependencies.lock.json"))
    packs = {p["name"]: p for p in lock.get("node_packs", [])}
    for name in ("ComfyUI-Sapiens2", "ComfyUI-SYSTMS-Pose"):
        pack = packs.get(name)
        check(pack is not None and re.fullmatch(r"[0-9a-f]{40}", pack.get("sha", "")),
              f"lock: {name} pinned at a commit")
    if packs.get("ComfyUI-SYSTMS-Pose"):
        check(len(packs["ComfyUI-SYSTMS-Pose"].get("provides", [])) == 9,
              "lock: SYSTMS-Pose provides its 9 nodes")


def test_odd_dimensions_refused():
    # SaveVideo's libx264/yuv420p refuses odd dimensions, discovered live on
    # 1347x1500 and 2419x3225 crops only after the pose graph had run. The tool
    # must refuse up front instead.
    import struct
    import tempfile
    for w, h, ok in [(960, 1280, True), (1347, 1500, False), (2419, 3225, False), (646, 524, True)]:
        head = b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + b"IHDR" + struct.pack(">II", w, h)
        head = head + b"\x00" * (32 - len(head))
        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as fh:
            fh.write(head)
            path = fh.name
        try:
            got = facevideo.image_size(path)
            check(got == (w, h), f"image_size reads a PNG header ({w}x{h})", str(got))
            try:
                facevideo.check_image(path, "portrait image")
                check(ok, f"check_image {'accepts' if ok else 'refuses'} {w}x{h}")
            except facevideo.UsageError as e:
                check(not ok and "odd dimensions" in str(e),
                      f"check_image refuses {w}x{h} with the resize fix", str(e))
        finally:
            os.unlink(path)


def _free_port():
    import socket
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def _tool(args, env, timeout=120):
    import subprocess
    run = subprocess.run([sys.executable, os.path.join(ROOT, "TOOLS", "facevideo.py")] + args,
                         capture_output=True, text=True, encoding="utf-8", errors="replace",
                         env=env, timeout=timeout, stdin=subprocess.DEVNULL)
    return run.returncode, run.stdout, run.stderr


def _last_json(out):
    try:
        return json.loads(out.strip().splitlines()[-1])
    except (ValueError, IndexError):
        return {}


def test_cli_against_stub():
    import shutil
    import subprocess
    import tempfile
    import time
    import urllib.request
    root = tempfile.mkdtemp(prefix="fv-cli-")
    port = _free_port()
    record = os.path.join(root, "record")
    env = dict(os.environ, COMFY_FORGE_PROBE_PORTS=str(port), COMFY_FORGE_NO_AUTOSTART="1")
    env.pop("COMFYUI_URL", None)
    portrait = os.path.join(root, "portrait.png")
    with open(portrait, "wb") as fh:
        fh.write(backend_stub.png(64, 80))
    server = None
    try:
        code, out, err = _tool(["pose", "--image", portrait, "--out", os.path.join(root, "o")], env)
        res = _last_json(out)
        check(code == 3 and res.get("ok") is False and "UNVERIFIED" in res.get("error", {}).get("message", ""),
              "no backend and no start: exit 3 with the JSON line", out + err)
        for args, what in ((["pose", "--image", os.path.join(root, "none.png")], "a missing picture"),
                           (["pose"], "no --image"),
                           (["video", "--image", portrait, "--bogus"], "an unknown flag"),
                           (["morph", "--image", portrait], "morph with no expression")):
            code, out, err = _tool(args, env)
            res = _last_json(out)
            check(code == 2 and res.get("ok") is False and res.get("error", {}).get("example") and "error" in err,
                  f"{what}: exit 2 with the JSON line, before any backend work", out + err)
        code, out, err = _tool(["check", "--variant", "video", "--bogus"], env)
        check(code == 2 and out.strip() == "", "a bad check command line prints no JSON line (only render commands do)",
              out + err)

        server = subprocess.Popen([sys.executable, os.path.join(ROOT, "TESTS", "fixtures", "backend_stub.py"),
                                   "--port", str(port), "--record", record],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                  env=dict(env, COMFY_FORGE_TEST_MISSING=json.dumps(
                                      ["wan2.2_t2v_lightx2v_4steps_lora_v1.1_low_noise.safetensors"])))
        for _ in range(100):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{port}/api/system_stats", timeout=1).read()
                break
            except OSError:
                time.sleep(0.1)
        code, out, err = _tool(["check", "--variant", "all"], env)
        check(code == 0 and "ok   variant     pose" in out and "video: not ready" in out
              and "lightx2v_4steps_lora_v1.1_low_noise" in out, "check --variant all separates ready from missing", out + err)
        code, out, err = _tool(["check", "--variant", "video", "--json"], env)
        res = _last_json(out)
        check(code == 1 and res.get("ok") is False and res.get("ready") == [], "check --json: a missing file is exit 1", out)

        dest = os.path.join(root, "clips")
        code, out, err = _tool(["pose", "--image", portrait, "--out", dest, "--template", "mouth_wave"], env)
        res = _last_json(out)
        files = [f["path"] for f in res.get("files", [])]
        check(code == 0 and res.get("ok") and files and all(os.path.isfile(f) for f in files),
              "pose finds the backend by itself and saves the videos", out + err)
        check(res.get("prompt_hint") == "stub prompt hint: raise both brows", "pose returns the template's prompt hint",
              str(res.get("prompt_hint")))
        check(err == "", "stderr stays empty on a run that succeeds", err)
        check(not [n for n in os.listdir(dest) if n.endswith(".part")], "no .part file is left behind", str(os.listdir(dest)))
        check(os.path.isfile(res.get("sidecar") or "") and res.get("warnings") == [],
              "a sidecar is written and the closing line lists the warnings", str(res)[:300])
        rows = [json.loads(line) for line in open(os.path.join(record, "requests.jsonl"), encoding="utf-8")]
        uploads = [r["body"]["name"] for r in rows if r["route"] == "upload/image"]
        check(len(uploads) == 1, "the portrait is uploaded once", str(uploads))
        code, out, err = _tool(["video", "--image", portrait, "--out", dest], env)
        res = _last_json(out)
        rows = [json.loads(line) for line in open(os.path.join(record, "requests.jsonl"), encoding="utf-8")]
        check(code == 1 and "lightx2v_4steps_lora_v1.1_low_noise" in res.get("error", {}).get("message", "")
              and not [r for r in rows if r["route"] == "prompt" and "WanVaceToVideo" in json.dumps(r["body"])],
              "a missing video weight fails before the graph is queued", out + err)
    finally:
        if server:
            server.kill()
            server.wait()
        shutil.rmtree(root, ignore_errors=True)


def test_live_registration():
    """Returns True when a backend answered, False when unverified."""
    base = None
    saved = os.environ.pop("COMFYUI_URL", None)
    try:
        for port in (8188, 7821, 7822, 7823, 7820, 7824, 7825):
            cand = f"http://127.0.0.1:{port}"
            if facevideo.backend_up(cand, timeout=1):
                base = cand
                break
    finally:
        if saved is not None:
            os.environ["COMFYUI_URL"] = saved
    if not base:
        print("UNVERIFIED: no backend answered on 8188/7820-7825; registration not checked live")
        return False
    info = facevideo.http_json(base + "/api/object_info", timeout=120)
    lock = json.loads(read("config/dependencies.lock.json"))
    packs = {p["name"]: p for p in lock.get("node_packs", [])}
    for name in ("ComfyUI-Sapiens2", "ComfyUI-SYSTMS-Pose"):
        provides = packs.get(name, {}).get("provides", [])
        missing = [n for n in provides if n not in info]
        check(not missing, f"live: every {name} node the lock lists is registered", str(missing))
    check(facevideo.CHECKPOINT in facevideo.visible_options(info, "Sapiens2Loader", "checkpoint"),
          "live: the 0.4B checkpoint is visible to Sapiens2Loader")
    return True


def main():
    test_templates_convert()
    test_morph_graph_shape()
    test_pose_and_video_graphs()
    test_installer_and_lock_agree()
    test_odd_dimensions_refused()
    test_cli_against_stub()
    live = test_live_registration()
    if fail:
        print(f"FACEVIDEO: {fail} FAILED")
        return 1
    if not live:
        print("FACEVIDEO: PASS (offline) / UNVERIFIED (no backend for registration)")
        return 3
    print("FACEVIDEO: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
