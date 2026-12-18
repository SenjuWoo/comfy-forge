"""Weight installers: root discovery must never crash, and must find the stack.

Install-3DModels.ps1 and Install-MusicModels.ps1 probed `D:\\ComfyUI` with
Join-Path, which throws "Cannot find drive" on a machine without a D: drive, so
`-WhatIf` died before printing anything. CI runners have a D: drive, so the
missing drive is simulated here with a drive letter that does not exist.
Install-3DModels.ps1 also ignored the install record that names the SwarmUI.

Nothing is downloaded from the internet: discovery runs are -WhatIf, and the
download cases talk to a local stub through -BaseUrl with a dead proxy set for
everything else, so a run that ignored the stub could not reach a real host.
Windows only.
Run: python TESTS/test_installers.py
"""
import hashlib
import json
import os
import re
import shutil
import string
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INSTALLERS = ("Install-3DModels.ps1", "Install-MusicModels.ps1")
# Anything not addressed to 127.0.0.1 goes to a port nothing listens on.
DEAD_PROXY = {"HTTPS_PROXY": "http://127.0.0.1:9", "HTTP_PROXY": "http://127.0.0.1:9",
              "https_proxy": "http://127.0.0.1:9", "http_proxy": "http://127.0.0.1:9",
              "NO_PROXY": "127.0.0.1,localhost", "no_proxy": "127.0.0.1,localhost"}
fail = 0


def check(cond, name):
    global fail
    if cond:
        print("ok  ", name)
    else:
        print("FAIL", name)
        fail += 1


def missing_drive():
    used = {d[0].upper() for d in os.listdrives()} if hasattr(os, "listdrives") else set()
    for letter in reversed(string.ascii_uppercase[3:]):
        if letter not in used and not os.path.exists(letter + ":\\"):
            return letter + ":"
    return None


def run(script, local_appdata, extra_env=None, args=("-WhatIf",)):
    env = {k: v for k, v in os.environ.items()
           if k not in ("SWARMUI_ROOT", "COMFYUI_ROOT", "COMFY_FORGE_STATE_DIR", "COMFY_FORGE_WEIGHTS_OVERRIDE")}
    env["LOCALAPPDATA"] = local_appdata
    # The state folder resolver also looks at %USERPROFILE%\.comfy-kit.
    env["USERPROFILE"] = os.path.join(local_appdata, "profile")
    env.update(DEAD_PROXY)
    env.update(extra_env or {})
    r = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                        os.path.join(REPO, "TOOLS", script), *args],
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=120, env=env)
    return r.returncode, r.stdout + r.stderr


def static_pins():
    """Every weight is pinned: a commit-addressed URL, a byte count and a SHA-256."""
    text3d = open(os.path.join(REPO, "TOOLS", "Install-3DModels.ps1"), encoding="utf-8").read()
    rows = re.findall(r"Rel = '([^']+)';\s+Path = '([^']+)';\s+Bytes = (\d+);\s+Sha256 = '([^']*)'", text3d)
    check(len(rows) >= 12, "Install-3DModels.ps1: the file table carries Rel/Path/Bytes/Sha256 rows (%d)" % len(rows))
    check(all(re.search(r"/resolve/[0-9a-f]{40}/", p) for _r, p, _b, _s in rows),
          "Install-3DModels.ps1: every URL is pinned to a commit, not resolve/main")
    check(all(re.fullmatch(r"[0-9a-f]{64}", s) and int(b) > 1_000_000 for _r, _p, b, s in rows),
          "Install-3DModels.ps1: every file has a byte count and a SHA-256")
    check("upstream publishes no checksums" not in text3d.lower(),
          "Install-3DModels.ps1: the header no longer claims upstream has no checksums")
    check("-Download" not in text3d, "Install-3DModels.ps1: the header names no -Download switch that does not exist")
    textm = open(os.path.join(REPO, "TOOLS", "Install-MusicModels.ps1"), encoding="utf-8").read()
    mrows = re.findall(r"Rel = '([^']+)';\s+Repo = '([^']+)';\s+Bytes = (\d+);\s+Sha256 = '([^']*)'", textm)
    check(len(mrows) == 10 and all(re.fullmatch(r"[0-9a-f]{64}", s) for *_x, s in mrows),
          "Install-MusicModels.ps1: all 10 files carry a SHA-256 (%d rows)" % len(mrows))
    check(re.search(r"BaseUrl = 'https://huggingface\.co/Comfy-Org/ACE-Step-1\.5/resolve/[0-9a-f]{40}'", textm) is not None,
          "Install-MusicModels.ps1: the default source is the current repo name, pinned to a commit")
    check("publishes\n# no checksums" not in textm and "no checksums" not in textm.lower(),
          "Install-MusicModels.ps1: the header no longer claims upstream has no checksums")


class Stub3D(BaseHTTPRequestHandler):
    files = {}          # url path -> bytes
    mode = "ok"         # ok | norange
    requests = []

    def log_message(self, *a):
        pass

    def do_GET(self):
        body = Stub3D.files.get(self.path)
        Stub3D.requests.append((self.path, self.headers.get("Range")))
        if body is None:
            self.send_error(404)
            return
        start = 0
        rng = self.headers.get("Range")
        if rng and Stub3D.mode == "ok" and rng.startswith("bytes="):
            start = int(rng[6:].split("-")[0] or 0)
            if start >= len(body):
                self.send_response(416)
                self.send_header("Content-Range", "bytes */%d" % len(body))
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
        part = body[start:]
        self.send_response(206 if start else 200)
        if start:
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, len(body) - 1, len(body)))
        self.send_header("Content-Length", str(len(part)))
        self.end_headers()
        self.wfile.write(part)


IDOL = ("diffusion_models\\idol_fp16.safetensors", "clip_vision\\dino_v3_vit_h_bf16.safetensors",
        "vae\\idol_decoder_fp16.safetensors", "vae\\flux2-vae.safetensors",
        "background_removal\\birefnet.safetensors")


def stub_downloads_3d():
    """Install-3DModels.ps1 downloads through the shared transaction: verified
    by SHA-256 before it is published, and a stale partial a server cannot resume
    is dropped once and fetched from zero instead of failing every re-run."""
    server = ThreadingHTTPServer(("127.0.0.1", 0), Stub3D)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d" % server.server_address[1]
    tmp = tempfile.mkdtemp(prefix="installers 3d ")
    try:
        root = os.path.join(tmp, "Comfy [3d] root")
        os.makedirs(os.path.join(root, "models"))
        payloads, override = {}, []
        for i, rel in enumerate(IDOL):
            body = hashlib.sha256(rel.encode()).digest() * (2048 + i * 37)
            payloads[rel] = body
            path = "stub/%d/%s" % (i, rel.split("\\")[-1])
            Stub3D.files["/" + path] = body
            override.append({"rel": rel, "path": path, "bytes": len(body),
                             "sha256": hashlib.sha256(body).hexdigest()})
        ov = os.path.join(tmp, "override.json")
        with open(ov, "w", encoding="utf-8") as fh:
            json.dump(override, fh)
        appdata = os.path.join(tmp, "appdata")
        os.makedirs(appdata)
        env = {"COMFY_FORGE_WEIGHTS_OVERRIDE": ov}
        args = ("-Set", "idol", "-ComfyRoot", root, "-BaseUrl", url)
        dest = {rel: os.path.join(root, "models", *rel.split("\\")) for rel in IDOL}

        # A: the server sends the right length but the wrong bytes.
        first = "/" + override[0]["path"]
        good = Stub3D.files[first]
        Stub3D.files[first] = bytes([good[0] ^ 0xFF]) + good[1:]
        Stub3D.mode = "ok"
        code, out = run("Install-3DModels.ps1", appdata, env, args)
        check(code == 1 and not os.path.exists(dest[IDOL[0]]),
              "3D: a file whose SHA-256 does not match is refused and not published (exit %d) %s" % (code, out.strip()[-200:]))
        Stub3D.files[first] = good

        # B: every file verifies and lands; nothing of the transaction is left.
        code, out = run("Install-3DModels.ps1", appdata, env, args)
        ok = all(os.path.isfile(dest[r]) and open(dest[r], "rb").read() == payloads[r] for r in IDOL)
        check(code == 0 and ok, "3D: verified files are published (exit %d) %s" % (code, out.strip()[-200:]))
        leftovers = [n for _d, dirs, files in os.walk(os.path.join(root, "models"))
                     for n in dirs + files if ".stage-" in n or n.endswith(".part") or ".install-" in n]
        check(not leftovers, "3D: no staging, partial or lock files are left (%s)" % leftovers)
        code, out = run("Install-3DModels.ps1", appdata, env, args)
        check(code == 0 and out.count("have ") == len(IDOL), "3D: a second run keeps every present file")

        # C: a stale partial from an older run, and a server that ignores Range.
        vae = dest[IDOL[3]]
        if os.path.exists(vae):
            os.remove(vae)
        os.makedirs(os.path.dirname(vae), exist_ok=True)
        with open(vae + ".part", "wb") as fh:
            fh.write(b"\x01" * 5000)
        Stub3D.mode = "norange"
        code, out = run("Install-3DModels.ps1", appdata, env, args)
        check(code == 0 and os.path.isfile(vae) and open(vae, "rb").read() == payloads[IDOL[3]],
              "3D: a partial the server cannot resume is dropped and fetched from zero (exit %d) %s" % (code, out.strip()[-200:]))
        check(not os.path.exists(vae + ".part"), "3D: the old .part file is gone after the install")
        check("cannot resume" in out, "3D: curl's exit 33 is what restarted the download (%s)" % out.strip()[-200:])
    finally:
        server.shutdown()
        shutil.rmtree(tmp, ignore_errors=True)


def bracket_root_without_curl():
    """P01: with no curl.exe the transaction falls back to a .NET download. Under
    Windows PowerShell 5.1 Invoke-WebRequest -OutFile read [ ] in the model folder
    as a wildcard and wrote nothing; the fallback must take the path literally."""
    body = os.urandom(300_000)
    Stub3D.files = {"/w/model.bin": body}
    Stub3D.mode = "ok"
    server = ThreadingHTTPServer(("127.0.0.1", 0), Stub3D)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d/w/model.bin" % server.server_address[1]
    tmp = tempfile.mkdtemp(prefix="installers bracket ")
    try:
        dest = os.path.join(tmp, "models [x]", "checkpoints", "model.bin")
        os.makedirs(os.path.dirname(dest))
        lib = os.path.join(REPO, "TOOLS", "model-install-lib.ps1").replace("'", "''")
        script = ("$env:PATH = ''; . '%s'; "
                  "if (Get-Command curl.exe -ErrorAction SilentlyContinue) { 'CURL-STILL-FOUND'; exit 9 }; "
                  "$r = Install-ModelFile -Destination '%s' -Url '%s' -ExpectedBytes %d -ExpectedSha256 '%s'; "
                  "'STATE=' + $r.State + ' ' + $r.Message") % (
            lib, dest.replace("'", "''"), url, len(body), hashlib.sha256(body).hexdigest().upper())
        r = subprocess.run([os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "WindowsPowerShell",
                                         "v1.0", "powershell.exe"), "-NoProfile", "-ExecutionPolicy", "Bypass",
                            "-Command", script], capture_output=True, text=True, encoding="utf-8", errors="replace",
                           timeout=120)
        out = r.stdout + r.stderr
        ok = os.path.isfile(dest) and open(dest, "rb").read() == body
        check("CURL-STILL-FOUND" not in out and "STATE=installed" in out and ok,
              "P01: no curl, a model folder with [ ]: the file is downloaded, verified and published (%s)"
              % out.strip()[-200:])
    finally:
        server.shutdown()
        shutil.rmtree(tmp, ignore_errors=True)


def tagger_and_anima_pins():
    """0.16.0 audit A10/A11: the Anima manifest and the tagger installer are pinned to
    commits with SHA-256, and a tagger download that does not verify is one error line,
    nothing published."""
    manifest = json.load(open(os.path.join(REPO, "presets", "anima-manifest.json"), encoding="utf-8"))
    urls = [f["url"] for f in manifest["files"]]
    check(urls and all(re.search(r"/resolve/[0-9a-f]{40}/", u) for u in urls),
          "anima-manifest.json: every URL is pinned to a commit (%d files)" % len(urls))
    tagger = open(os.path.join(REPO, "TOOLS", "Install-Tagger.ps1"), encoding="utf-8").read()
    check("/resolve/main/" not in tagger and len(re.findall(r"Commit = '[0-9a-f]{40}'", tagger)) == 2,
          "Install-Tagger.ps1: both taggers are pinned to a commit")
    check(len(re.findall(r"Sha256 = '[0-9a-f]{64}'", tagger)) == 2 and re.search(r"\$csvSha = '[0-9a-f]{64}'", tagger),
          "Install-Tagger.ps1: every file carries a SHA-256")
    server = ThreadingHTTPServer(("127.0.0.1", 0), Stub3D)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d" % server.server_address[1]
    tmp = tempfile.mkdtemp(prefix="installers tagger ")
    try:
        Stub3D.mode = "ok"
        commit = re.search(r"Repo = 'SmilingWolf/wd-swinv2-tagger-v3'; Commit = '([0-9a-f]{40})'", tagger).group(1)
        Stub3D.files["/SmilingWolf/wd-swinv2-tagger-v3/resolve/%s/model.onnx" % commit] = b"" + b"x" * 4095
        env = {"COMFY_KIT_TAGGER_DIR": os.path.join(tmp, "taggers")}
        code, out = run("Install-Tagger.ps1", os.path.join(tmp, "appdata"), env, ("-Name", "swinv2", "-WhatIf"))
        check(code == 0 and out.count("would get") == 2 and not os.path.exists(os.path.join(env["COMFY_KIT_TAGGER_DIR"], "SmilingWolf")),
              "Install-Tagger.ps1 -WhatIf lists both files and writes nothing (exit %d)" % code)
        code, out = run("Install-Tagger.ps1", os.path.join(tmp, "appdata"), env,
                        ("-Name", "swinv2", "-BaseUrl", url, "-MinSpeedMB", "0"))
        onnx = os.path.join(env["COMFY_KIT_TAGGER_DIR"], "SmilingWolf", "wd-swinv2-tagger-v3", "model.onnx")
        check(code == 1 and not os.path.exists(onnx) and "error  SmilingWolf/wd-swinv2-tagger-v3/model.onnx" in out
              and "resume:" in out and "Exception" not in out and "At line" not in out,
              "Install-Tagger.ps1: a download that does not verify is one error line, nothing published (exit %d) %s"
              % (code, out.strip()[-240:]))
    finally:
        server.shutdown()
        shutil.rmtree(tmp, ignore_errors=True)


def main():
    if os.name != "nt":
        print("INSTALLERS: SKIP (Windows only)")
        return 0
    drive = missing_drive()
    with tempfile.TemporaryDirectory(prefix="installers ") as tmp:
        empty = os.path.join(tmp, "empty appdata")
        os.makedirs(empty)
        # 1. An install root on a drive that does not exist is "not found", not a crash.
        if drive:
            for script in INSTALLERS:
                code, out = run(script, empty, {"COMFYUI_ROOT": drive + "\\ComfyUI"})
                check("Cannot find drive" not in out and "DriveNotFound" not in out,
                      "%s: a root on a missing drive (%s) does not crash" % (script, drive))
                check(code == 1 and "Could not locate" in out, "%s: no root found exits 1 and says so" % script)
                code, out = run(script, empty, args=("-WhatIf", "-ComfyRoot", drive + "\\ComfyUI"))
                check("Cannot find drive" not in out and code == 1,
                      "%s: -ComfyRoot on a missing drive is refused cleanly" % script)
        else:
            print("skip missing-drive case: every drive letter is in use")

        # 2. The install record names the SwarmUI; its backend's models folder is used.
        swarm = os.path.join(tmp, "Swarm UI (test)")
        models = os.path.join(swarm, "dlbackend", "comfy", "ComfyUI", "models")
        os.makedirs(models)
        record = os.path.join(tmp, "appdata", "comfy-kit")
        os.makedirs(record)
        with open(os.path.join(record, "anima-swarmui.json"), "w", encoding="utf-8") as fh:
            json.dump({"schema": 1, "frontends": [{"kind": "SwarmUI", "root": swarm}]}, fh)
        for script in INSTALLERS:
            code, out = run(script, os.path.join(tmp, "appdata"))
            check(code == 0 and os.path.dirname(models) in out,
                  "%s: the SwarmUI named by the install record is found (%s)" % (script, out.strip()[-160:]))
            check("would get" in out and "nothing was downloaded" in out, "%s: -WhatIf lists files and fetches none" % script)
        check(not any(files for _r, _d, files in os.walk(models)), "no file was written into the models folder")

        # 3. COMFY_FORGE_STATE_DIR moves the record for the installers as it does for
        # image-stack.ps1; %LOCALAPPDATA% (empty here) is then not the place to look.
        moved = os.path.join(tmp, "moved state")
        os.makedirs(moved)
        with open(os.path.join(moved, "anima-swarmui.json"), "w", encoding="utf-8") as fh:
            json.dump({"schema": 1, "frontends": [{"kind": "SwarmUI", "root": swarm}]}, fh)
        for script in INSTALLERS:
            code, out = run(script, empty, {"COMFY_FORGE_STATE_DIR": moved})
            check(code == 0 and os.path.dirname(models) in out,
                  "%s: the install record in COMFY_FORGE_STATE_DIR is read (%s)" % (script, out.strip()[-160:]))

        # 4. One list of standalone ComfyUI folders: image-stack.ps1 uses the root
        # library's, so the two cannot drift apart (the portable folder was missing).
        stack = open(os.path.join(REPO, "TOOLS", "image-stack.ps1"), encoding="utf-8").read()
        check("comfy-root-lib.ps1" in stack and "Get-ComfyCandidateRoots" in stack and "'C:\\ComfyUI'" not in stack,
              "image-stack.ps1 takes its ComfyUI candidates from comfy-root-lib.ps1")

        # 5. The install record is UTF-8; a SwarmUI path with a non-ASCII letter
        # must survive the read (Get-Content read it as the ANSI code page).
        swarm8 = os.path.join(tmp, "Swarm-" + chr(0xE9) + "-recordtest")
        os.makedirs(os.path.join(swarm8, "dlbackend", "comfy", "ComfyUI", "models"))
        appdata8 = os.path.join(tmp, "appdata utf8")
        os.makedirs(os.path.join(appdata8, "comfy-kit"))
        with open(os.path.join(appdata8, "comfy-kit", "anima-swarmui.json"), "w", encoding="utf-8") as fh:
            json.dump({"schema": 1, "frontends": [{"kind": "SwarmUI", "root": swarm8}]}, fh, ensure_ascii=False)
        for script in INSTALLERS:
            code, out = run(script, appdata8)
            check(code == 0 and "recordtest" in out,
                  "%s: a non-ASCII SwarmUI root in the UTF-8 install record is found (%s)" % (script, out.strip()[-160:]))

    static_pins()
    stub_downloads_3d()
    bracket_root_without_curl()
    tagger_and_anima_pins()

    print("INSTALLERS: %s" % ("PASS" if not fail else "%d FAILED" % fail))
    return 1 if fail else 0


if __name__ == "__main__":
    sys.exit(main())
