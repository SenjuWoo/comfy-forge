"""Repair one part of a large image through `generate`, window by window.

    python TOOLS/image_window.py crop  --image full.png --box 1200,600,640,640 --out win1 [--mask area.png] [--feather 48]
    image-stack.ps1 generate -InitImage win1/init.png -Mask win1/mask.png -Width 640 -Height 640 -Count 3 -Out win1/takes ...
    python TOOLS/image_window.py sheet --window win1/window.json --takes win1/takes/*.png --out win1/sheet.png
    python TOOLS/image_window.py paste --window win1/window.json --take win1/takes/<chosen>.png --out full-fixed.png

`crop` writes the window as `init.png`, its mask as `mask.png` (white is repainted) and
`window.json`. It refuses a folder that already holds an earlier window (`--force`
replaces it) and never writes over its own `--image` or `--mask`. The mask fades to black over `--feather` pixels along every window edge
that lies inside the image - not along the image's own border - so a take pasted back
through the same mask, and overlapping windows, hand over without a visible cut.

`sheet` shows every take pasted into its surroundings, with its file name under it: a
take that looks right on its own can be wrong in place. Pick a take by its name, never
by its position in a sorted list (`a-1.png` sorts before `a.png`).

`paste` puts the chosen take back through the window's mask and writes a new file; it
never overwrites one. A base image with transparency keeps it. Every image is read the
way it is displayed: an EXIF rotation is applied on open.

Every file is written under a temporary name and renamed when complete, so a failed
save never leaves a half-written picture. Images up to about 1 gigapixel open (32768
x 32768); Pillow's own guard stops at 179 MP, below the sizes this tool is for.

Needs Pillow. Exit codes: 0 done, 1 failed, 2 bad arguments.
"""
import argparse
import glob
import json
import os
import sys
import uuid

# Pillow's decompression-bomb guard is 178,956,970 px: a 16384 x 16384 picture, the
# size this tool exists to repair, would not open. 2**30 px still refuses a forged
# header that claims a 100k x 100k image.
MAX_PIXELS = 1 << 30

# Pillow is imported in main(), after the arguments parsed: --help starts faster and
# still works without it.
Image = ImageChops = ImageDraw = ImageOps = None


class UsageError(Exception):
    pass


def positive_int(text):
    """argparse type: a whole number of at least 1."""
    try:
        value = int(text)
    except ValueError:
        raise argparse.ArgumentTypeError(f"{text!r} is not a whole number")
    if value < 1:
        raise argparse.ArgumentTypeError(f"{text} must be 1 or more")
    return value


def open_image(path):
    """Open an image upright: the EXIF orientation is applied, so a window is cut from
    and pasted into the picture as it is seen."""
    with Image.open(path) as im:
        return ImageOps.exif_transpose(im)


def same_file(a, b):
    """True when two paths name one file (case, short names and links included)."""
    try:
        return os.path.samefile(a, b)
    except OSError:
        return os.path.normcase(os.path.abspath(a)) == os.path.normcase(os.path.abspath(b))


def save_atomic(img, dest):
    """Save under a temporary name beside `dest`, then rename it over `dest`.

    The temporary name keeps the extension, so Pillow picks the same format."""
    stem, ext = os.path.splitext(dest)
    part = f"{stem}.part-{uuid.uuid4().hex[:8]}{ext}"
    try:
        img.save(part)
        os.replace(part, dest)
    except BaseException:
        try:
            os.remove(part)
        except OSError:
            pass
        raise


def has_alpha(img):
    return img.mode in ("RGBA", "LA", "PA") or (img.mode == "P" and "transparency" in img.info)


def parse_box(text):
    try:
        x, y, w, h = (int(v) for v in text.split(","))
    except ValueError:
        raise UsageError("--box is x,y,width,height in pixels, for example 1200,600,640,640")
    if w < 64 or h < 64 or x < 0 or y < 0:
        raise UsageError("--box needs a non-negative corner and a window of at least 64 x 64")
    return x, y, w, h


def edge_ramp(size, box, image_size, feather):
    """L-mode mask: 255 inside, falling to 0 over `feather` px at window edges inside the image."""
    w, h = size
    x, y, bw, bh = box
    iw, ih = image_size
    ramp = Image.new("L", (w, h), 255)
    if feather <= 0:
        return ramp

    def line(n):
        return bytes(min(255, (i * 255) // feather) for i in range(n))

    sides = []
    if x > 0:                      # left edge is inside the image
        sides.append(Image.frombytes("L", (w, 1), line(w)).resize((w, h), Image.NEAREST))
    if x + bw < iw:                # right edge
        sides.append(Image.frombytes("L", (w, 1), line(w)[::-1]).resize((w, h), Image.NEAREST))
    if y > 0:                      # top edge
        sides.append(Image.frombytes("L", (1, h), line(h)).resize((w, h), Image.NEAREST))
    if y + bh < ih:                # bottom edge
        sides.append(Image.frombytes("L", (1, h), line(h)[::-1]).resize((w, h), Image.NEAREST))
    for side in sides:
        ramp = ImageChops.darker(ramp, side)
    return ramp


def free_path(path):
    stem, ext = os.path.splitext(path)
    n, candidate = 1, path
    while os.path.exists(candidate):
        candidate = f"{stem}-{n}{ext}"
        n += 1
    return candidate


def cmd_crop(args):
    if not os.path.isfile(args.image):
        raise UsageError(f"--image not found: {args.image}")
    full = open_image(args.image).convert("RGB")
    box = parse_box(args.box)
    x, y, w, h = box
    if x + w > full.width or y + h > full.height:
        raise UsageError(f"--box {args.box} reaches past the image ({full.width} x {full.height})")
    targets = [os.path.join(args.out, n) for n in ("init.png", "mask.png", "window.json")]
    for t in targets:
        for name, src in (("--image", args.image), ("--mask", args.mask)):
            if src and os.path.exists(t) and same_file(t, src):
                raise UsageError(f"{name} {src} is the {os.path.basename(t)} this crop would write; "
                                 f"crop into another folder: --out \"{args.out}-win\"")
    present = [os.path.basename(t) for t in targets if os.path.exists(t)]
    if present and not args.force:
        raise UsageError(f"{args.out} already holds a window ({', '.join(present)}); pick a new "
                         f"--out, or pass --force to replace it")
    os.makedirs(args.out, exist_ok=True)
    init = full.crop((x, y, x + w, y + h))
    if args.mask:
        if not os.path.isfile(args.mask):
            raise UsageError(f"--mask not found: {args.mask}")
        area = open_image(args.mask).convert("L")
        if area.size != full.size:
            raise UsageError(f"--mask is {area.width} x {area.height}; it must match the image ({full.width} x {full.height})")
        mask = area.crop((x, y, x + w, y + h))
    else:
        mask = Image.new("L", (w, h), 255)
    mask = ImageChops.multiply(mask, edge_ramp((w, h), box, full.size, args.feather))
    save_atomic(init, os.path.join(args.out, "init.png"))
    save_atomic(mask, os.path.join(args.out, "mask.png"))
    record = {"image": os.path.abspath(args.image), "image_size": [full.width, full.height], "box": list(box),
              "feather": args.feather, "mask_source": os.path.abspath(args.mask) if args.mask else None,
              "init": os.path.abspath(os.path.join(args.out, "init.png")),
              "mask": os.path.abspath(os.path.join(args.out, "mask.png"))}
    record_path = os.path.join(args.out, "window.json")
    part = f"{record_path}.part-{uuid.uuid4().hex[:8]}"
    with open(part, "w", encoding="utf-8") as fh:
        json.dump(record, fh, indent=2)
        fh.write("\n")
    os.replace(part, record_path)
    print(json.dumps({"window": os.path.abspath(os.path.join(args.out, "window.json")), "init": record["init"],
                      "mask": record["mask"], "width": w, "height": h}))
    return 0


def load_window(path):
    if not os.path.isfile(path):
        raise UsageError(f"--window not found: {path}")
    with open(path, encoding="utf-8") as fh:
        rec = json.load(fh)
    # A window folder that was moved or copied still works: its mask.png and init.png
    # sit next to window.json, whatever absolute path the record kept.
    here = os.path.dirname(os.path.abspath(path))
    for key in ("mask", "init"):
        if rec.get(key) and not os.path.isfile(rec[key]) and os.path.isfile(os.path.join(here, os.path.basename(rec[key]))):
            rec[key] = os.path.join(here, os.path.basename(rec[key]))
    return rec


def composite(base, take_path, rec, origin=(0, 0), mask=None, copy=True):
    """`base` with the take pasted into the window through the window's mask.

    The take is brought to the base's mode, so an RGBA base stays RGBA: outside the
    window its transparency is untouched, inside it the mask blends alpha as well.
    `origin` is where `base` sits in the full image (a sheet passes the crop around
    the window, so a 16k image is not copied once per take); `copy=False` pastes
    into `base` itself.
    """
    x, y, w, h = rec["box"]
    take = open_image(take_path).convert(base.mode)
    if take.size != (w, h):
        take = take.resize((w, h), Image.LANCZOS)
    if mask is None:
        mask = open_image(rec["mask"]).convert("L")
    out = base.copy() if copy else base
    out.paste(take, (x - origin[0], y - origin[1]), mask)
    return out


def cmd_paste(args):
    rec = load_window(args.window)
    base_path = args.image or rec["image"]
    if not os.path.isfile(args.take):
        raise UsageError(f"--take not found: {args.take}")
    base = open_image(base_path)
    base = base.convert("RGBA" if has_alpha(base) else "RGB")
    if list(base.size) != rec["image_size"]:
        raise UsageError(f"{base_path} is {base.width} x {base.height}; the window was cut from a "
                         f"{rec['image_size'][0]} x {rec['image_size'][1]} image")
    dest = free_path(args.out)
    os.makedirs(os.path.dirname(os.path.abspath(dest)), exist_ok=True)
    out = composite(base, args.take, rec, copy=False)
    if out.mode == "RGBA" and os.path.splitext(dest)[1].lower() in (".jpg", ".jpeg"):
        out = out.convert("RGB")          # JPEG has no alpha channel
    save_atomic(out, dest)
    print(json.dumps({"file": os.path.abspath(dest), "take": os.path.abspath(args.take), "box": rec["box"]}))
    return 0


def expand_pattern(pattern):
    """A file pattern whose folder may itself hold [ ] (a literal there, not a class)."""
    folder, name = os.path.split(pattern)
    return glob.glob(os.path.join(glob.escape(folder), name)) if folder else glob.glob(name)


def cmd_sheet(args):
    rec = load_window(args.window)
    # PowerShell hands a pattern like takes\*.png to a native program unexpanded.
    takes = []
    for t in args.takes:
        # A file that exists is taken as named, even when its name holds [ ] * ?.
        for hit in ([t] if os.path.isfile(t) or not any(ch in t for ch in "*?[") else sorted(expand_pattern(t))):
            if os.path.isfile(hit) and not hit.lower().endswith(".json") and hit not in takes:
                takes.append(hit)
    if not takes:
        raise UsageError("--takes names no file that exists")
    base_path = args.image or rec["image"]
    base = open_image(base_path).convert("RGB")
    if list(base.size) != rec["image_size"]:
        # The same rule as paste: a take shown in another-sized image lands off its window.
        raise UsageError(f"{base_path} is {base.width} x {base.height}; the window was cut from a "
                         f"{rec['image_size'][0]} x {rec['image_size'][1]} image")
    x, y, w, h = rec["box"]
    m = args.margin
    region = (max(0, x - m), max(0, y - m), min(base.width, x + w + m), min(base.height, y + h + m))
    around = base.crop(region)
    del base
    mask = open_image(rec["mask"]).convert("L")
    tiles = []
    for t in takes:
        tile = composite(around, t, rec, origin=region[:2], mask=mask)
        tile.thumbnail((args.tile, args.tile))
        tiles.append((os.path.basename(t), tile))
    label = 22
    cell_w = max(t.width for _, t in tiles)
    cell_h = max(t.height for _, t in tiles) + label
    cols = min(len(tiles), args.columns)
    rows = (len(tiles) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell_w, rows * cell_h), (24, 24, 24))
    draw = ImageDraw.Draw(sheet)
    for i, (name, tile) in enumerate(tiles):
        cx, cy = (i % cols) * cell_w, (i // cols) * cell_h
        sheet.paste(tile, (cx, cy))
        draw.text((cx + 6, cy + tile.height + 5), name, fill=(235, 235, 235))
    dest = free_path(args.out)
    os.makedirs(os.path.dirname(os.path.abspath(dest)), exist_ok=True)
    save_atomic(sheet, dest)
    print(json.dumps({"file": os.path.abspath(dest), "takes": [os.path.abspath(t) for t in takes]}))
    return 0


def make_parser():
    p = argparse.ArgumentParser(description="Crop a window for generate, show takes in place, paste one back")
    sub = p.add_subparsers(dest="command", required=True)
    c = sub.add_parser("crop", help="cut a window: init.png, a feathered mask.png and window.json")
    c.add_argument("--image", required=True, help="the full image")
    c.add_argument("--box", required=True, help="x,y,width,height of the window")
    c.add_argument("--out", required=True, help="folder for init.png, mask.png, window.json")
    c.add_argument("--mask", default="", help="full-size mask of what may change (white); default: the whole window")
    c.add_argument("--feather", type=int, default=48, help="fade at window edges inside the image, in px (default 48)")
    c.add_argument("--force", action="store_true", help="replace an earlier window in --out (never --image or --mask)")
    s = sub.add_parser("sheet", help="contact sheet of takes pasted into their surroundings, named")
    s.add_argument("--window", required=True)
    s.add_argument("--takes", nargs="+", required=True)
    s.add_argument("--out", required=True)
    s.add_argument("--image", default="", help="paste into this image instead of the one the window was cut from")
    s.add_argument("--margin", type=int, default=160, help="surroundings shown around the window, px (default 160)")
    s.add_argument("--tile", type=positive_int, default=720, help="largest side of one tile, px (default 720)")
    s.add_argument("--columns", type=positive_int, default=3, help="tiles per row (default 3)")
    a = sub.add_parser("paste", help="paste the chosen take back through the window's mask")
    a.add_argument("--window", required=True)
    a.add_argument("--take", required=True)
    a.add_argument("--out", required=True, help="the new full image (never overwritten)")
    a.add_argument("--image", default="", help="paste into this image (same size) instead of the original")
    return p


def main(argv=None):
    global Image, ImageChops, ImageDraw, ImageOps
    args = make_parser().parse_args(argv)
    try:
        from PIL import Image, ImageChops, ImageDraw, ImageOps
    except ImportError:
        print("error  Pillow is not installed: python -m pip install pillow", file=sys.stderr)
        return 1
    Image.MAX_IMAGE_PIXELS = MAX_PIXELS
    try:
        return {"crop": cmd_crop, "sheet": cmd_sheet, "paste": cmd_paste}[args.command](args)
    except UsageError as e:
        print(f"error  {e}", file=sys.stderr)
        return 2
    except Image.DecompressionBombError as e:
        print(f"error  image too large to open safely ({e}); the limit is {MAX_PIXELS:,} pixels",
              file=sys.stderr)
        return 1
    except (OSError, ValueError, KeyError) as e:
        print(f"error  {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
