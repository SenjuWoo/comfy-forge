"""Dataset defects found in the 0.10.0 audit, each driven through a real process.

1. --exclude must strip the tag from captions that already exist. inspect and the
   docs tell you to `--exclude` a tag that is in most captions; it only filtered
   tagger predictions, so a convert run kept every excluded tag.
2. A caption saved as UTF-16 (what Windows PowerShell 5.1's `>` writes) must be
   read as text, not exported as NUL-filled garbage with status ok.
3. A rebuild after a source image was removed must not leave that pair in the
   output; the tool's own `validate` failed the folder it had just written.
   A file the user changed in the output is never deleted.

The 0.14.0 audit (`audit_0_14`) adds one block per finding, numbered as in the audit:
output/source path guards, prune and naming collisions, failed writes, truncated
images, a missing onnxruntime, trigger.txt collisions, duplicate ranking, `@_@`,
verbatim resume, read-only sources, JSON on failure, legacy manifests, --zip overwrite.
The 0.16.0 audit (`audit_0_16`) adds DS1-DS6: --limit over a built dataset, non-UTF-8
hand edits on resume, pre-1980 timestamps in the zip, a corrupt archive member, an
empty build, near duplicates across exact groups.

Needs Pillow. Run: python TESTS/test_dataset_regressions.py
"""
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

from PIL import Image

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = os.path.join(REPO, "TOOLS", "anima_dataset.py")
fail = 0


def check(cond, name):
    global fail
    if cond:
        print("ok  ", name)
    else:
        print("FAIL", name)
        fail += 1


def picture(path, colour, size=(800, 800)):
    img = Image.new("RGB", size, colour)
    for x in range(0, size[0], 7):
        img.putpixel((x, (x * 3 + colour[0]) % size[1]), (255, 255, 255))
    img.save(path)


def cli(*args, env=None):
    r = subprocess.run([sys.executable, TOOL, *args], capture_output=True, text=True,
                       encoding="utf-8", errors="replace", timeout=120, env=env)
    # Without --json the readable report is on stdout; with it, on stderr. Tests
    # that look for a message read both.
    return r.returncode, r.stdout, r.stdout + r.stderr


def caption_of(folder, stem):
    with open(os.path.join(folder, stem + ".txt"), encoding="utf-8") as fh:
        return fh.read().strip()


def last_json(stdout):
    """The JSON document that ends stdout, or None."""
    text = stdout.strip()
    start = text.rfind("\n{")
    for candidate in ([text[start + 1:]] if start >= 0 else []) + [text]:
        try:
            return json.loads(candidate)
        except ValueError:
            continue
    return None


def manifest_of(folder):
    with open(os.path.join(folder, "dataset-manifest.json"), encoding="utf-8") as fh:
        return json.load(fh)


def write(path, text):
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def audit_0_14(tmp):
    """The 0.14.0 audit. Each block reproduces one finding through the real CLI."""
    # No real tagger: an empty tagger folder keeps category data and weights out of it.
    no_tagger = os.path.join(tmp, "no tagger")
    os.makedirs(no_tagger)
    env = dict(os.environ, COMFY_KIT_TAGGER_DIR=no_tagger)
    probe = os.path.join(tmp, "probe.tmp")
    write(probe, "x")
    case_blind = os.path.exists(os.path.join(tmp, "PROBE.TMP"))

    def run(*args):
        return cli(*args, env=env)

    def validates(path):
        code, stdout, _ = run("validate", path, "--json")
        doc = last_json(stdout) or {}
        return code == 0 and doc.get("status") == "PASS", doc.get("problems")

    # 1. --out equal to --images except for letter case is the same folder.
    f1 = os.path.join(tmp, "f1 src")
    os.makedirs(f1)
    picture(os.path.join(f1, "a.png"), (120, 20, 20))
    write(os.path.join(f1, "a.txt"), "1girl, red_hair\n")
    if case_blind:
        code, _, err = run("--images", f1, "--out", f1.upper(), "--mode", "convert", "--force")
        check(code == 1 and "differ" in err, "#1 --out that is --images in other letter case is refused (exit %d)" % code)
        check(caption_of(f1, "a") == "1girl, red_hair", "#1 the source caption is untouched")
    else:
        print("skip #1 (case-sensitive file system)")

    # 2. --out inside --images holding other files, and --images inside --out.
    f2 = os.path.join(tmp, "f2 src")
    os.makedirs(os.path.join(f2, "inner"))
    picture(os.path.join(f2, "a.png"), (20, 120, 20))
    write(os.path.join(f2, "a.txt"), "1girl\n")
    picture(os.path.join(f2, "inner", "a.png"), (20, 20, 120))
    write(os.path.join(f2, "inner", "a.txt"), "my source caption\n")
    code, _, err = run("--images", f2, "--out", os.path.join(f2, "inner"), "--mode", "convert", "--force")
    check(code == 1 and "inside" in err, "#2 --out inside --images that holds files is refused (exit %d)" % code)
    check(caption_of(os.path.join(f2, "inner"), "a") == "my source caption", "#2 the nested source caption is untouched")
    code, _, err = run("--images", os.path.join(f2, "inner"), "--out", f2, "--mode", "convert", "--force")
    check(code == 1 and "inside" in err, "#2 --images inside --out is refused (exit %d)" % code)
    code, _, err = run("--images", f2, "--mode", "convert")
    check(code == 0 and os.path.isfile(os.path.join(f2, "anima-dataset", "a.txt")),
          "#2 the default --out inside --images still works: %s" % err[-200:])
    code, _, err = run("--images", f2, "--mode", "convert", "--force")
    check(code == 0, "#2 an --out inside --images holding our own manifest is accepted: %s" % err[-200:])

    # 3a. A source subfolder renamed by case must not lose the pair just written.
    f3 = os.path.join(tmp, "f3 src")
    os.makedirs(os.path.join(f3, "Sub"))
    picture(os.path.join(f3, "Sub", "x.png"), (60, 20, 90))
    write(os.path.join(f3, "Sub", "x.txt"), "1girl, smile\n")
    o3 = os.path.join(tmp, "f3 out")
    run("--images", f3, "--out", o3, "--mode", "convert")
    os.rename(os.path.join(f3, "Sub"), os.path.join(f3, "tmp-name"))
    os.rename(os.path.join(f3, "tmp-name"), os.path.join(f3, "sub"))
    code, _, err = run("--images", f3, "--out", o3, "--mode", "convert", "--force")
    check(code == 0 and os.path.isfile(os.path.join(o3, "sub", "x.png"))
          and os.path.isfile(os.path.join(o3, "sub", "x.txt")),
          "#3a a case-renamed source folder keeps its pair (exit %d): %s" % (code, err[-200:]))
    ok, why = validates(o3)
    check(ok, "#3a the folder still validates: %s" % why)

    # 3b. A new image with the same stem renames the old pair; the prune must not take
    #     the caption that now belongs to the new image.
    f3b = os.path.join(tmp, "f3b src")
    os.makedirs(f3b)
    picture(os.path.join(f3b, "a.png"), (90, 90, 20))
    write(os.path.join(f3b, "a.txt"), "1girl, red_hair\n")
    o3b = os.path.join(tmp, "f3b out")
    run("--images", f3b, "--out", o3b, "--mode", "convert")
    Image.new("RGB", (800, 800), (5, 99, 160)).save(os.path.join(f3b, "a.jpg"), quality=90)
    code, _, err = run("--images", f3b, "--out", o3b, "--mode", "convert", "--force")
    check(code == 0 and os.path.isfile(os.path.join(o3b, "a.txt")) and os.path.isfile(os.path.join(o3b, "a_png.txt")),
          "#3b the caption the new image now owns is kept (exit %d): %s" % (code, err[-300:]))
    ok, why = validates(o3b)
    check(ok, "#3b the folder validates: %s" % why)

    # 4. A caption that cannot be written is a failure, not an ok entry in the
    #    manifest and the archive.
    f4 = os.path.join(tmp, "f4 src")
    os.makedirs(f4)
    picture(os.path.join(f4, "a.png"), (10, 160, 160))
    write(os.path.join(f4, "a.txt"), "1girl\n")
    picture(os.path.join(f4, "b.png"), (160, 10, 160))
    write(os.path.join(f4, "b.txt"), "1girl, smile\n")
    o4 = os.path.join(tmp, "f4 out")
    os.makedirs(os.path.join(o4, "a.txt"))          # a folder where the caption must go
    z4 = os.path.join(tmp, "f4.zip")
    code, stdout, err = run("--images", f4, "--out", o4, "--mode", "convert", "--force", "--zip", z4, "--json")
    status = {e["image"]: e["status"] for e in manifest_of(o4)["entries"]} if os.path.isfile(
        os.path.join(o4, "dataset-manifest.json")) else {}
    check(code == 2 and status.get("a.png") == "write-failed" and status.get("b.png") == "ok",
          "#4 a failed caption write is recorded as write-failed (exit %d, %s)" % (code, status))
    check(not os.path.exists(os.path.join(o4, "a.txt.part")), "#4 no .part file is left behind")
    if os.path.isfile(z4):
        with zipfile.ZipFile(z4) as zf:
            names = zf.namelist()
        check("a.png" not in names and "b.png" in names, "#4 the archive leaves the failed pair out: %s" % names)
        ok, why = validates(z4)
        check(ok, "#4 the archive validates: %s" % why)
    else:
        check(False, "#4 the archive of the good pairs is written")

    # 5. The renamed second image must not land on a name a third image already took.
    f5 = os.path.join(tmp, "f5 src")
    os.makedirs(f5)
    picture(os.path.join(f5, "A_png.png"), (200, 100, 0))
    write(os.path.join(f5, "A_png.txt"), "1girl, orange\n")
    Image.new("RGB", (800, 800), (0, 100, 200)).save(os.path.join(f5, "a.jpg"), quality=90)
    picture(os.path.join(f5, "a.png"), (100, 0, 200))
    write(os.path.join(f5, "a.txt"), "1girl, purple\n")
    o5 = os.path.join(tmp, "f5 out")
    code, _, err = run("--images", f5, "--out", o5, "--mode", "convert")
    entries = manifest_of(o5)["entries"]
    outs = [e["out_image"].lower() for e in entries] + [e["out_caption"].lower() for e in entries]
    check(code == 0 and len(set(outs)) == 6, "#5 three images get six distinct output names: %s" % outs)
    ok, why = validates(o5)
    check(ok, "#5 the folder validates: %s" % why)

    # 6. A truncated JPEG passes Image.verify(); it must still count as unreadable.
    f6 = os.path.join(tmp, "f6 src")
    os.makedirs(f6)
    noise = Image.frombytes("RGB", (512, 512), os.urandom(512 * 512 * 3))
    noise.save(os.path.join(f6, "cut.jpg"), quality=95)
    with open(os.path.join(f6, "cut.jpg"), "rb") as fh:
        data = fh.read()
    with open(os.path.join(f6, "cut.jpg"), "wb") as fh:
        fh.write(data[: len(data) // 2])
    write(os.path.join(f6, "cut.txt"), "1girl\n")
    o6 = os.path.join(tmp, "f6 out")
    code, _, err = run("--images", f6, "--out", o6, "--mode", "convert")
    status = manifest_of(o6)["entries"][0]["status"]
    check(code == 2 and status == "unreadable", "#6 a truncated JPEG is unreadable (exit %d, %s)" % (code, status))
    ok, why = validates(f6)
    check(not ok and "decode" in " ".join(why or []), "#6 validate fails a truncated JPEG: %s" % why)

    # 7. No onnxruntime in this Python: a clean message and JSON, not a traceback.
    f7 = os.path.join(tmp, "f7 src")
    os.makedirs(f7)
    picture(os.path.join(f7, "nocap.png"), (30, 60, 90))
    weights = os.path.join(tmp, "fake tagger", "SmilingWolf", "wd-eva02-large-tagger-v3")
    os.makedirs(weights)
    write(os.path.join(weights, "model.onnx"), "not a model")
    write(os.path.join(weights, "selected_tags.csv"), "tag_id,name,category,count\n1,1girl,0,1\n")
    shim = os.path.join(tmp, "shim")
    os.makedirs(shim)
    write(os.path.join(shim, "onnxruntime.py"), "raise ImportError('simulated: onnxruntime is not installed')\n")
    env7 = dict(os.environ, COMFY_KIT_TAGGER_DIR=os.path.join(tmp, "fake tagger"),
                PYTHONPATH=shim + os.pathsep + os.environ.get("PYTHONPATH", ""))
    # An embedded Python (python._pth) ignores PYTHONPATH, so the stand-in module cannot
    # hide a real onnxruntime there; the case is then skipped, not failed.
    shimmed = subprocess.run([sys.executable, "-c", "import onnxruntime"], env=env7, capture_output=True).returncode != 0
    if not shimmed:
        print("skip #7 this interpreter ignores PYTHONPATH: a missing onnxruntime cannot be simulated")
    else:
        code, stdout, err = cli("--images", f7, "--out", os.path.join(tmp, "f7 out"), "--json", env=env7)
        doc = last_json(stdout)
        check(code == 2 and "Traceback" not in err, "#7 a missing onnxruntime ends the run cleanly (exit %d): %s" % (code, err[-300:]))
        check(doc is not None and doc.get("excluded") == {"missing-caption": 1},
              "#7 the JSON result is printed and the image is missing-caption")
        check("onnxruntime" in err and "COMFY_FORGE_PYTHON" in err, "#7 the message names the module and the fix")

    # 8. A source image named trigger.* must not collide with the archive's trigger.txt.
    f8 = os.path.join(tmp, "f8 src")
    os.makedirs(f8)
    picture(os.path.join(f8, "trigger.png"), (250, 200, 0))
    write(os.path.join(f8, "trigger.txt"), "1girl, yellow\n")
    picture(os.path.join(f8, "other.png"), (0, 200, 250))
    write(os.path.join(f8, "other.txt"), "1girl, blue\n")
    o8 = os.path.join(tmp, "f8 out")
    z8 = os.path.join(tmp, "f8.zip")
    code, _, err = run("--images", f8, "--out", o8, "--mode", "convert", "--trigger", "tok", "--zip", z8)
    check(code == 0, "#8 a source named trigger.png builds (exit %d): %s" % (code, err[-300:]))
    for path in (o8, z8):
        ok, why = validates(path)
        check(ok, "#8 %s validates: %s" % (os.path.basename(path), why))
    if os.path.isfile(z8):
        with zipfile.ZipFile(z8) as zf:
            names = zf.namelist()
            body = zf.read("trigger.txt").decode("utf-8").strip() if "trigger.txt" in names else ""
        check(names.count("trigger.txt") == 1 and body == "tok", "#8 trigger.txt holds only the trigger: %r" % body)

    # 9. Of two identical images, the one whose caption keeps more tags after the
    #    bookkeeping filter is exported.
    f9 = os.path.join(tmp, "f9 src")
    os.makedirs(f9)
    picture(os.path.join(f9, "a.png"), (70, 140, 210))
    shutil.copyfile(os.path.join(f9, "a.png"), os.path.join(f9, "b.png"))
    write(os.path.join(f9, "a.txt"), "commentary_request, bad_id, tagme, translated, md5_mismatch\n")
    write(os.path.join(f9, "b.txt"), "1girl, smile\n")
    o9 = os.path.join(tmp, "f9 out")
    code, _, err = run("--images", f9, "--out", o9, "--mode", "convert")
    status = {e["image"]: e["status"] for e in manifest_of(o9)["entries"]}
    check(code == 0 and status == {"a.png": "duplicate", "b.png": "ok"},
          "#9 the copy with the useful caption is kept (exit %d, %s)" % (code, status))

    # 10. The danbooru tag @_@ is a face, not the artist "@".
    f10 = os.path.join(tmp, "f10 src")
    os.makedirs(f10)
    picture(os.path.join(f10, "a.png"), (140, 70, 210))
    write(os.path.join(f10, "a.txt"), "1girl, @_@, artist:bob\n")
    o10 = os.path.join(tmp, "f10 out")
    run("--images", f10, "--out", o10, "--mode", "convert", "--drop-artists")
    tags = manifest_of(o10)["entries"][0]["tags"]
    check("@" not in tags and "@ @" in tags and "@bob" not in tags, "#10 @_@ stays a tag, bob is dropped: %s" % tags)

    # 11. Resume compares the caption file as written, and keeps a hand edit verbatim.
    f11 = os.path.join(tmp, "f11 src")
    os.makedirs(f11)
    picture(os.path.join(f11, "a.png"), (210, 140, 70))
    write(os.path.join(f11, "a.txt"), "1girl, red_hair\n")
    picture(os.path.join(f11, "b.png"), (70, 210, 140))
    write(os.path.join(f11, "b.txt"), "1girl, green_hair\n")
    o11 = os.path.join(tmp, "f11 out")
    common = ("--images", f11, "--out", o11, "--mode", "convert", "--trigger", "tok",
              "--concept", "An Original Illustration", "--append-concept")
    run(*common)
    write(os.path.join(f11, "a.txt"), "1girl, blue_hair\n")               # source moved, output untouched
    write(os.path.join(o11, "b.txt"), "tok, My Hand Edit, Green Hair\n")   # output edited, source untouched
    code, _, err = run(*common, "--resume")
    status = {e["image"]: e["status"] for e in manifest_of(o11)["entries"]}
    check(code == 0 and status.get("a.png") == "ok", "#11 an untouched caption is not a conflict (exit %d, %s)" % (code, status))
    check("blue hair" in caption_of(o11, "a"), "#11 the changed source caption is regenerated: %s" % caption_of(o11, "a"))
    check(caption_of(o11, "b") == "tok, My Hand Edit, Green Hair",
          "#11 a hand edit is kept verbatim: %s" % caption_of(o11, "b"))

    # 12 is in TESTS/test_image_window.py.

    # 13. A read-only source must not make its output copy read-only.
    f13 = os.path.join(tmp, "f13 src")
    os.makedirs(f13)
    src13 = os.path.join(f13, "a.png")
    picture(src13, (33, 66, 99))
    write(os.path.join(f13, "a.txt"), "1girl\n")
    o13 = os.path.join(tmp, "f13 out")
    try:
        os.chmod(src13, stat.S_IREAD)
        run("--images", f13, "--out", o13, "--mode", "convert")
        os.chmod(src13, stat.S_IREAD | stat.S_IWRITE)
        picture(src13, (99, 66, 33))
        os.chmod(src13, stat.S_IREAD)
        code, _, err = run("--images", f13, "--out", o13, "--mode", "convert", "--force")
        with open(src13, "rb") as a, open(os.path.join(o13, "a.png"), "rb") as b:
            same = a.read() == b.read()
        check(code == 0 and same, "#13 a refresh after a read-only source succeeds (exit %d): %s" % (code, err[-200:]))
        check(not os.path.exists(os.path.join(o13, "a.png.part")), "#13 no .part file is left behind")
    finally:
        for path in (src13, os.path.join(o13, "a.png")):
            if os.path.exists(path):
                os.chmod(path, stat.S_IREAD | stat.S_IWRITE)

    # 15. With --json every failure still ends stdout with one JSON document.
    code, stdout, err = run("--images", f1, "--mode", "nonsense", "--json")
    doc = last_json(stdout) or {}
    check(code == 2 and doc.get("ok") is False and doc.get("error", {}).get("example"),
          "#15 a bad argument with --json prints an error document (exit %d): %s" % (code, stdout[-200:]))
    check("example" in err, "#15 a bad argument prints a working example command")
    code, stdout, _ = run("--images", os.path.join(tmp, "absent"), "--json")
    doc = last_json(stdout) or {}
    check(code == 1 and doc.get("ok") is False and doc.get("error", {}).get("message"),
          "#15 a refusal with --json prints an error document (exit %d)" % code)
    code, stdout, _ = run("--images", f6, "--out", os.path.join(tmp, "f6 dry"), "--mode", "convert", "--dry-run", "--json")
    doc = last_json(stdout) or {}
    check(code == 2 and doc.get("ok") is False, "#15 --dry-run exits 2 when the real run would leave an image out (exit %d)" % code)
    code, stdout, _ = run("--images", f9, "--out", os.path.join(tmp, "f9 dry"), "--mode", "convert", "--dry-run", "--json")
    doc = last_json(stdout) or {}
    check(code == 0 and doc.get("ok") is True, "#15 a clean --dry-run exits 0 with ok true (exit %d)" % code)
    code, stdout, _ = run("inspect", "--images", f6, "--json")
    check(code == 2 and (last_json(stdout) or {}).get("ok") is False,
          "#15 inspect exits 2 when the build would leave an image out (exit %d)" % code)
    code, stdout, _ = run("inspect", "--images", f9, "--json")
    check(code == 0 and (last_json(stdout) or {}).get("ok") is True, "#15 a clean inspect exits 0 (exit %d)" % code)

    # 16. A manifest with no settings block still guards a resume.
    f16 = os.path.join(tmp, "f16 src")
    os.makedirs(f16)
    picture(os.path.join(f16, "a.png"), (16, 116, 216))
    write(os.path.join(f16, "a.txt"), "1girl, hatsune_miku\n")
    o16 = os.path.join(tmp, "f16 out")
    run("--images", f16, "--out", o16, "--mode", "convert", "--type", "character")
    data = manifest_of(o16)
    data.pop("settings")
    with open(os.path.join(o16, "dataset-manifest.json"), "w", encoding="utf-8") as fh:
        json.dump(data, fh)
    code, _, err = run("--images", f16, "--out", o16, "--mode", "convert", "--type", "style", "--resume")
    check(code == 1 and "type" in err, "#16 resume under another --type is refused without a settings block (exit %d)" % code)

    # 18. --zip never replaces a file it did not write, unless --force says so.
    foreign = os.path.join(tmp, "not ours.zip")
    write(foreign, "a file that is not our archive\n")
    code, _, err = run("--images", f9, "--out", os.path.join(tmp, "f18 out"), "--mode", "convert", "--zip", foreign)
    with open(foreign, "rb") as fh:
        kept = fh.read()
    check(code == 1 and kept.startswith(b"a file that"), "#18 an existing foreign --zip is refused (exit %d)" % code)
    code, _, _ = run("--images", f9, "--out", os.path.join(tmp, "f18 out"), "--mode", "convert", "--zip", foreign, "--force")
    check(code == 0 and zipfile.is_zipfile(foreign), "#18 --force replaces it")
    code, _, err = run("--images", f9, "--out", os.path.join(tmp, "f18 out"), "--mode", "convert", "--zip", foreign, "--resume")
    check(code == 0, "#18 our own archive is refreshed without --force (exit %d): %s" % (code, err[-200:]))

    # 19, 22, 24 in one auto run over a captioned folder: the manifest keeps the trigger
    # the captions carry, an earlier export inside the source is named in the warnings,
    # and weights nobody used are not hashed.
    f19 = os.path.join(tmp, "f19 src")
    os.makedirs(os.path.join(f19, "old export"))
    picture(os.path.join(f19, "a.png"), (190, 19, 91))
    write(os.path.join(f19, "a.txt"), "1girl\n")
    write(os.path.join(f19, "old export", "dataset-manifest.json"), "{}")
    o19 = os.path.join(tmp, "f19 out")
    env19 = dict(os.environ, COMFY_KIT_TAGGER_DIR=os.path.join(tmp, "fake tagger"))
    code, stdout, err = cli("--images", f19, "--out", o19, "--mode", "auto", "--trigger", "My_Char", "--json", env=env19)
    doc = last_json(stdout) or {}
    data = manifest_of(o19)
    check(data["trigger"] == "my char", "#19 the manifest records the trigger as captions carry it: %r" % data["trigger"])
    check(any("old export" in w for w in doc.get("warnings", [])) and any("old export" in w for w in data["warnings"]),
          "#22 a skipped subfolder with a manifest is named in the warnings")
    check(data["tagger_weights_sha256"] is None, "#24 weights are not hashed when no image needed the tagger")

    # 20. In retag the note names exactly the predictions that made it past --max-tags.
    sys.path.insert(0, os.path.join(REPO, "TOOLS"))
    import anima_dataset

    class Stub:
        tags = [("smile", 0), ("blush", 0), ("open mouth", 0)]

        def __init__(self, name=None):
            pass

        def predict(self, path):
            return {"smile": 0.9, "blush": 0.8, "open mouth": 0.7}

    o20 = os.path.join(tmp, "f20 out")
    saved = os.environ.get("COMFY_KIT_TAGGER_DIR")
    os.environ["COMFY_KIT_TAGGER_DIR"] = no_tagger
    try:
        anima_dataset.main(["--images", f10, "--out", o20, "--mode", "retag", "--max-tags", "4"],
                           tagger_factory=Stub)
    finally:
        if saved is None:
            os.environ.pop("COMFY_KIT_TAGGER_DIR", None)
        else:
            os.environ["COMFY_KIT_TAGGER_DIR"] = saved
    entry = manifest_of(o20)["entries"][0]
    note = [n for n in entry["notes"] if n.startswith("added")]
    check(note == ["added 1 tag(s): smile"] and "blush" not in entry["tags"],
          "#20 the retag note lists only the predictions that were kept: %s %s" % (note, entry["tags"]))


def audit_0_16(tmp):
    """0.16.0 audit, findings DS1-DS6 (PLAN.md A01, A03, A12, A13, A16, A17)."""
    src = os.path.join(tmp, "a16src")
    os.makedirs(src)
    for i in range(6):
        picture(os.path.join(src, "p%d.png" % i), (30 + i * 30, 90, 160 - i * 20), size=(96, 96))
        write(os.path.join(src, "p%d.txt" % i), "1girl, tag%d" % i)

    # DS1: a --limit trial into a built dataset must not delete the pairs past the limit.
    out = os.path.join(tmp, "a16out")
    code, _, err = cli("--images", src, "--out", out, "--mode", "convert")
    check(code == 0, "A01 full build exits 0 (%s)" % err[-200:])
    code, stdout, err = cli("--images", src, "--out", out, "--mode", "convert", "--force",
                            "--limit", "2", "--json")
    doc = last_json(stdout) or {}
    pngs = [f for f in os.listdir(out) if f.endswith(".png")]
    check(code == 1 and len(pngs) == 6, "A01 --limit into a full dataset is refused and deletes "
          "nothing (exit %s, %d pngs left)" % (code, len(pngs)))
    check(doc.get("ok") is False and "--limit" in (doc.get("error") or {}).get("message", "")
          and "-trial" in (doc.get("error") or {}).get("example", ""),
          "A01 the refusal is one JSON document naming --limit, with a trial-folder example")
    check(len(manifest_of(out)["entries"]) == 6, "A01 the manifest still lists every pair")
    code, _, err = cli("--images", src, "--out", out, "--mode", "convert", "--force",
                       "--limit", "2", "--dry-run")
    check(code == 0, "A01 a --limit dry run writes nothing and is not refused (%s)" % err[-200:])
    trial = os.path.join(tmp, "a16trial")
    code, _, err = cli("--images", src, "--out", trial, "--mode", "convert", "--limit", "2")
    check(code == 0 and len(manifest_of(trial)["entries"]) == 2, "A01 a trial into its own folder works")
    code, _, err = cli("--images", src, "--out", trial, "--mode", "convert", "--limit", "2", "--force")
    check(code == 0, "A01 the same --limit again over its own trial is not refused (%s)" % err[-200:])

    # DS2: --resume must not rewrite a hand-edited caption saved in a legacy code page.
    edited = os.path.join(out, "p0.txt")
    with open(edited, "wb") as fh:
        fh.write("1girl, café".encode("cp1252"))
    before = open(edited, "rb").read()
    code, _, err = cli("--images", src, "--out", out, "--mode", "convert", "--resume")
    check(open(edited, "rb").read() == before, "A03 a non-UTF-8 hand edit survives --resume byte for byte")
    entry = [e for e in manifest_of(out)["entries"] if e["out_image"] == "p0.png"][0]
    check(code == 2 and entry["status"] == "caption-not-utf8" and "p0.txt" in err,
          "A03 the run names the file and exits 2 (exit %s, status %s)" % (code, entry["status"]))

    # DS3: a source dated before 1980 still makes a verified archive.
    old = os.path.join(tmp, "a16old")
    shutil.copytree(src, old)
    for name in os.listdir(old):
        os.utime(os.path.join(old, name), (0, 0))
    zip_path = os.path.join(tmp, "a16old.zip")
    code, _, err = cli("--images", old, "--out", os.path.join(tmp, "a16oldout"), "--mode", "convert",
                       "--zip", zip_path)
    check(code == 0 and os.path.isfile(zip_path) and not os.path.exists(zip_path + ".part"),
          "A16 epoch-0 sources archive and verify (exit %s, %s)" % (code, err[-200:]))

    # DS4: validate on an archive with a damaged member reports FAIL, it does not crash.
    zp = os.path.join(tmp, "a16bad.zip")
    shutil.copy(zip_path, zp)
    with zipfile.ZipFile(zp) as zf:
        info = [i for i in zf.infolist() if i.filename.endswith(".png")][0]
    blob = bytearray(open(zp, "rb").read())
    blob[info.header_offset + 30 + len(info.filename.encode()) + 8] ^= 0xFF
    open(zp, "wb").write(blob)
    code, stdout, err = cli("validate", zp, "--json")
    doc = last_json(stdout) or {}
    check(code == 2 and doc.get("status") == "FAIL" and "Traceback" not in err,
          "A17 a corrupt member is FAIL exit 2 without a traceback (exit %s, %s)" % (code, err[-200:]))
    try:
        os.remove(zp)
        released = True
    except OSError:
        released = False
    check(released, "A17 validate closed the archive")

    # DS5: a build that exports nothing is not a clean exit.
    empty = os.path.join(tmp, "a16empty")
    os.makedirs(empty)
    code, stdout, _ = cli("--images", empty, "--out", os.path.join(tmp, "a16emptyout"), "--json")
    check(code == 2 and (last_json(stdout) or {}).get("images_exported") == 0,
          "A12 an empty source folder exits 2")
    code, _, _ = cli("--images", src, "--out", os.path.join(tmp, "a16big"), "--mode", "convert",
                     "--min-side", "5000")
    check(code == 2, "A12 --min-side above every image exits 2")

    # DS6: near duplicates between two different exact-duplicate groups are reported.
    near = os.path.join(tmp, "a16near")
    os.makedirs(near)
    base = Image.new("RGB", (128, 128))
    base.putdata([((x * 2) % 256, (y * 2) % 256, (x + y) % 256) for y in range(128) for x in range(128)])
    base.save(os.path.join(near, "a1.png"))
    shutil.copy(os.path.join(near, "a1.png"), os.path.join(near, "a2.png"))
    other = base.copy()
    other.putpixel((5, 5), (0, 0, 0))
    other.save(os.path.join(near, "b1.png"))
    shutil.copy(os.path.join(near, "b1.png"), os.path.join(near, "b2.png"))
    code, stdout, _ = cli("inspect", "--images", near, "--json")
    doc = json.loads(stdout) if stdout.strip().startswith("{") else {}
    pairs = {(p["a"], p["b"]) for p in doc.get("near_duplicates", [])}
    check(any(a[0] != b[0] for a, b in pairs),
          "A13 a near pair across two exact groups is reported: %s" % sorted(pairs))
    check(("a1.png", "a2.png") not in pairs and ("b1.png", "b2.png") not in pairs,
          "A13 the two copies of one file stay out of the near list")


def main():
    with tempfile.TemporaryDirectory(prefix="dataset regress ") as tmp:
        src = os.path.join(tmp, "src")
        os.makedirs(src)
        for i, colour in enumerate([(200, 10, 10), (10, 200, 10), (10, 10, 200)]):
            picture(os.path.join(src, "img%d.png" % i), colour)
            with open(os.path.join(src, "img%d.txt" % i), "w", encoding="utf-8") as fh:
                fh.write("1girl, watermark, long_hair, signature, artist:some_painter, red_dress, smile\n")

        # 1. --exclude reaches existing captions, artist tags included.
        out = os.path.join(tmp, "out")
        code, _, err = cli("--images", src, "--out", out, "--mode", "convert", "--trigger", "tok",
                           "--exclude", "watermark,signature,some_painter")
        cap = caption_of(out, "img0")
        check(code == 0, "convert with --exclude exits 0 (%s)" % err[-200:])
        check("watermark" not in cap and "signature" not in cap, "--exclude strips existing tags: %s" % cap)
        check("@some painter" not in cap, "--exclude matches an artist tag by name, without the @")
        check("long hair" in cap and "red dress" in cap, "tags that were not excluded stay")
        with open(os.path.join(out, "_review.tsv"), encoding="utf-8") as fh:
            review = fh.read()
        check("excluded" in review and "watermark" in review, "the review file says which tags --exclude removed")

        # 2. UTF-16 captions, with and without a BOM, read as the text they hold.
        u16 = os.path.join(tmp, "u16")
        os.makedirs(u16)
        picture(os.path.join(u16, "a.png"), (90, 30, 30))
        picture(os.path.join(u16, "b.png"), (30, 90, 30))
        with open(os.path.join(u16, "a.txt"), "wb") as fh:
            fh.write("1girl, smile, café\r\n".encode("utf-16"))      # BOM, little endian
        with open(os.path.join(u16, "b.txt"), "wb") as fh:
            fh.write("1girl, frown\r\n".encode("utf-16-le"))         # no BOM
        u16_out = os.path.join(tmp, "u16-out")
        code, _, err = cli("--images", u16, "--out", u16_out, "--mode", "convert")
        a, b = caption_of(u16_out, "a"), caption_of(u16_out, "b")
        check(a == "1girl, smile, café", "UTF-16 with a BOM reads as text: %r" % a)
        check(b == "1girl, frown", "UTF-16 without a BOM reads as text: %r" % b)
        check("\x00" not in a + b and "�" not in a + b, "no NUL or replacement characters reach a caption")
        check(code == 0, "UTF-16 captions are not a problem (exit %d, %s)" % (code, err[-200:]))

        # Bytes that are no text encoding at all are still reported, not passed as ok.
        bad = os.path.join(tmp, "bad")
        os.makedirs(bad)
        picture(os.path.join(bad, "c.png"), (30, 30, 90))
        with open(os.path.join(bad, "c.txt"), "wb") as fh:
            fh.write(b"1girl, \xff\xfe\xfa smile\n")
        code, _, err = cli("--images", bad, "--out", os.path.join(tmp, "bad-out"), "--mode", "convert")
        check(code == 2 and "not valid UTF-8" in err, "undecodable bytes still produce a named problem")

        # 3. A removed source leaves no stale pair after a rebuild.
        os.remove(os.path.join(src, "img2.png"))
        os.remove(os.path.join(src, "img2.txt"))
        code, _, err = cli("--images", src, "--out", out, "--mode", "convert", "--trigger", "tok",
                           "--exclude", "watermark,signature,some_painter", "--force")
        check(code == 0, "rebuild after a removed source exits 0 (%s)" % err[-200:])
        check(not os.path.exists(os.path.join(out, "img2.png")) and not os.path.exists(os.path.join(out, "img2.txt")),
              "the pair whose source is gone was removed from the output")
        code, stdout, _ = cli("validate", out, "--json")
        stdout = stdout.strip()
        check(code == 0 and json.loads(stdout)["status"] == "PASS", "the rebuilt folder validates: %s" % stdout[-300:])

        # A stale output file the user changed is kept, and the run says so.
        os.remove(os.path.join(src, "img1.png"))
        os.remove(os.path.join(src, "img1.txt"))
        with open(os.path.join(out, "img1.txt"), "w", encoding="utf-8") as fh:
            fh.write("tok, my own caption\n")
        code, _, err = cli("--images", src, "--out", out, "--mode", "convert", "--trigger", "tok",
                           "--exclude", "watermark,signature,some_painter", "--force")
        check(os.path.isfile(os.path.join(out, "img1.txt")), "a caption you edited is never deleted")
        check(not os.path.exists(os.path.join(out, "img1.png")), "its unchanged image copy is removed")
        check(code == 2 and "img1.txt" in err, "the kept file is reported, so validate's complaint is explained")

        audit_0_14(tmp)
        audit_0_16(tmp)

    print("DATASET REGRESSIONS: %s" % ("PASS" if not fail else "%d FAILED" % fail))
    return 1 if fail else 0


if __name__ == "__main__":
    sys.exit(main())
