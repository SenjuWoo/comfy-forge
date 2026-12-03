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

    print("IMAGE WINDOW: %s" % ("PASS" if not fail else "%d FAILED" % fail))
    return 1 if fail else 0


if __name__ == "__main__":
    sys.exit(main())
