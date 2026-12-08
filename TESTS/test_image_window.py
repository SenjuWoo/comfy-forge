"""TOOLS/image_window.py: crop a feathered window, paste a take back, contact sheet.

Runs the real CLI on synthetic images (Pillow only, no backend).
    python TESTS/test_image_window.py
"""
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(os.path.dirname(HERE), "TOOLS", "image_window.py")
fail = 0


def check(cond, name, detail=""):
    global fail
    if cond:
        print(f"ok   {name}")
    else:
        fail += 1
        print(f"FAIL {name} {detail}")


def run(*args):
    r = subprocess.run([sys.executable, TOOL, *args], capture_output=True, text=True)
    last = (r.stdout.strip().splitlines() or [""])[-1]
    try:
        return r.returncode, json.loads(last), r.stdout + r.stderr
    except ValueError:
        return r.returncode, None, r.stdout + r.stderr


def main():
    try:
        from PIL import Image
    except ImportError:
        print("IMAGE WINDOW: UNVERIFIED (Pillow not installed)")
        return 3

    def load(path):
        # Read and close at once: Windows will not delete a temp folder holding an open file.
        with Image.open(path) as im:
            return im.copy()

    with tempfile.TemporaryDirectory(prefix="image window ") as tmp:
        full = os.path.join(tmp, "full image.png")
        Image.new("RGB", (1000, 600), (0, 0, 255)).save(full)
        win = os.path.join(tmp, "win 1")
        code, res, out = run("crop", "--image", full, "--box", "400,100,256,256", "--out", win)
        check(code == 0 and res and os.path.isfile(res["init"]) and os.path.isfile(res["mask"]),
              "crop writes init.png, mask.png and window.json", out)
        mask = load(os.path.join(win, "mask.png"))
        check(mask.size == (256, 256) and mask.getpixel((128, 128)) == 255 and mask.getpixel((0, 128)) == 0
              and mask.getpixel((255, 128)) == 0 and 0 < mask.getpixel((24, 128)) < 255,
              "an interior window's mask fades to 0 at every edge and is 255 inside",
              str([mask.getpixel(p) for p in ((128, 128), (0, 128), (24, 128))]))

        corner = os.path.join(tmp, "corner")
        run("crop", "--image", full, "--box", "0,0,256,256", "--out", corner)
        cmask = load(os.path.join(corner, "mask.png"))
        check(cmask.getpixel((0, 128)) == 255 and cmask.getpixel((128, 0)) == 255 and cmask.getpixel((255, 128)) == 0,
              "a window on the image border is not faded along that border")

        area = os.path.join(tmp, "area.png")
        a = Image.new("L", (1000, 600), 0)
        a.paste(255, (500, 200, 560, 260))
        a.save(area)
        masked = os.path.join(tmp, "masked")
        run("crop", "--image", full, "--box", "400,100,256,256", "--out", masked, "--mask", area)
        mm = load(os.path.join(masked, "mask.png"))
        check(mm.getpixel((130, 130)) == 255 and mm.getpixel((20, 20)) == 0, "a full-size --mask is cropped with the window")

        take = os.path.join(tmp, "take.png")
        Image.new("RGB", (256, 256), (255, 0, 0)).save(take)
        dest = os.path.join(tmp, "fixed.png")
        code, res, out = run("paste", "--window", os.path.join(win, "window.json"), "--take", take, "--out", dest)
        img = load(res["file"]) if res else None
        check(code == 0 and img and img.getpixel((528, 228)) == (255, 0, 0) and img.getpixel((10, 10)) == (0, 0, 255)
              and img.getpixel((400, 228)) == (0, 0, 255),
              "paste puts the take in the window through the mask; outside and the faded edge keep the original", out)
        code, res2, _ = run("paste", "--window", os.path.join(win, "window.json"), "--take", take, "--out", dest)
        check(code == 0 and res2 and os.path.normcase(res2["file"]) != os.path.normcase(dest) and os.path.isfile(dest),
              "paste never overwrites an existing file")

        small = os.path.join(tmp, "small take.png")
        Image.new("RGB", (128, 128), (0, 255, 0)).save(small)
        code, res, out = run("sheet", "--window", os.path.join(win, "window.json"), "--takes", take, small,
                             "--out", os.path.join(tmp, "sheet.png"))
        sheet = load(res["file"]) if res else None
        check(code == 0 and sheet and sheet.width > sheet.height and len(res["takes"]) == 2,
              "sheet shows every take in its surroundings, side by side", out)

        code, res, out = run("sheet", "--window", os.path.join(win, "window.json"), "--takes",
                             os.path.join(tmp, "*take.png"), "--out", os.path.join(tmp, "sheet.png"))
        check(code == 0 and res and len(res["takes"]) == 2, "--takes expands a pattern itself (PowerShell does not)", out)

        bracket = os.path.join(tmp, "b[1].png")
        Image.new("RGB", (256, 256), (9, 9, 9)).save(bracket)
        code, res, out = run("sheet", "--window", os.path.join(win, "window.json"), "--takes", bracket,
                             "--out", os.path.join(tmp, "sheet.png"))
        check(code == 0 and res and len(res["takes"]) == 1, "a take whose name holds [ ] is taken as named", out)

        import shutil
        moved = os.path.join(tmp, "moved window")
        shutil.copytree(win, moved)
        shutil.rmtree(win)
        code, res, out = run("paste", "--window", os.path.join(moved, "window.json"), "--take", take,
                             "--out", os.path.join(tmp, "after-move.png"))
        check(code == 0 and res, "a moved window folder still pastes (mask found next to window.json)", out)

        code, _, out = run("crop", "--image", full, "--box", "900,100,256,256", "--out", os.path.join(tmp, "bad"))
        check(code == 2 and "past the image" in out, "a box past the image is refused (exit 2)", out)
        code, _, out = run("crop", "--image", full, "--box", "1,2,3", "--out", os.path.join(tmp, "bad"))
        check(code == 2, "a malformed --box is refused (exit 2)", out)

        # 0.14.0 audit #12: a base with transparency keeps it outside the window.
        clear = os.path.join(tmp, "clear.png")
        base = Image.new("RGBA", (600, 400), (0, 0, 255, 0))
        base.paste((0, 0, 255, 255), (0, 0, 300, 400))
        base.save(clear)
        cwin = os.path.join(tmp, "clear win")
        run("crop", "--image", clear, "--box", "100,100,128,128", "--out", cwin)
        code, res, out = run("paste", "--window", os.path.join(cwin, "window.json"), "--take", take,
                             "--out", os.path.join(tmp, "clear fixed.png"))
        img = load(res["file"]) if res else None
        check(code == 0 and img and img.mode == "RGBA" and img.getpixel((500, 300))[3] == 0
              and img.getpixel((50, 50))[3] == 255 and img.getpixel((164, 164))[:3] == (255, 0, 0),
              "#12 paste keeps the base image's transparency", out)

        # #23: EXIF orientation is applied, so the window is cut from the image as it is seen.
        turned = os.path.join(tmp, "turned.jpg")
        exif = Image.Exif()
        exif[0x0112] = 6                      # rotate 90 on display: 1000 x 600 shows as 600 x 1000
        Image.new("RGB", (1000, 600), (200, 200, 0)).save(turned, exif=exif.tobytes())
        code, res, out = run("crop", "--image", turned, "--box", "0,700,256,256", "--out", os.path.join(tmp, "turned win"))
        check(code == 0 and res, "#23 crop measures the image after its EXIF rotation", out)

        # 0.16.0 audit A02: crop never writes over an earlier window or its own source.
        again = os.path.join(tmp, "again")
        code, _, out = run("crop", "--image", full, "--box", "0,0,128,128", "--out", again)
        first = open(os.path.join(again, "window.json"), encoding="utf-8").read()
        code, _, out = run("crop", "--image", full, "--box", "64,64,128,128", "--out", again)
        check(code == 2 and open(os.path.join(again, "window.json"), encoding="utf-8").read() == first,
              "A02 a second crop into the same folder is refused and changes nothing", out[-200:])
        code, _, out = run("crop", "--image", full, "--box", "64,64,128,128", "--out", again, "--force")
        check(code == 0 and json.load(open(os.path.join(again, "window.json"), encoding="utf-8"))["box"] == [64, 64, 128, 128],
              "A02 --force replaces the earlier window", out[-200:])
        own = os.path.join(tmp, "own")
        os.makedirs(own)
        src = os.path.join(own, "init.png")
        Image.new("RGB", (512, 512), (1, 2, 3)).save(src)
        for extra in ([], ["--force"]):
            code, _, out = run("crop", "--image", src, "--box", "0,0,128,128", "--out", own, *extra)
            check(code == 2 and load(src).size == (512, 512) and "--image" in out,
                  "A02 crop refuses to write over its own --image %s" % " ".join(extra), out[-200:])
        leftovers = [f for f in os.listdir(again) if ".part-" in f]
        check(not leftovers, "A02 no temporary file is left behind", str(leftovers))

        # A14: sheet refuses an --image of another size, as paste does.
        small = os.path.join(tmp, "small.png")
        Image.new("RGB", (120, 120), (0, 0, 0)).save(small)
        code, _, out = run("sheet", "--window", os.path.join(moved, "window.json"), "--takes", take,
                           "--image", small, "--out", os.path.join(tmp, "small-sheet.png"))
        check(code == 2 and "120 x 120" in out, "A14 sheet --image of another size is refused", out[-200:])

        # A18: a 16k x 16k image (over Pillow's own 179 MP guard) opens.
        big = os.path.join(tmp, "big.png")
        Image.new("L", (16400, 16400), 7).save(big)
        code, res, out = run("crop", "--image", big, "--box", "8000,8000,256,256", "--out", os.path.join(tmp, "bigwin"))
        check(code == 0 and res and res["width"] == 256 and "Traceback" not in out,
              "A18 a 16400 x 16400 image crops", out[-300:])
        os.remove(big)
        # #26: a zero --columns or --tile is a bad argument, not a crash.
        for flag in ("--columns", "--tile"):
            code, _, out = run("sheet", "--window", os.path.join(moved, "window.json"), "--takes", take,
                               "--out", os.path.join(tmp, "zero.png"), flag, "0")
            check(code == 2 and "Traceback" not in out, "#26 %s 0 is refused with exit 2" % flag, out[-200:])

    print("IMAGE WINDOW: %s" % ("PASS" if not fail else "%d FAILED" % fail))
    return 1 if fail else 0


if __name__ == "__main__":
    sys.exit(main())
