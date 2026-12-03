"""Repair one part of a large image through `generate`, window by window.

    python TOOLS/image_window.py crop  --image full.png --box 1200,600,640,640 --out win1 [--mask area.png] [--feather 48]
    image-stack.ps1 generate -InitImage win1/init.png -Mask win1/mask.png -Width 640 -Height 640 -Count 3 -Out win1/takes ...
    python TOOLS/image_window.py sheet --window win1/window.json --takes win1/takes/*.png --out win1/sheet.png
    python TOOLS/image_window.py paste --window win1/window.json --take win1/takes/<chosen>.png --out full-fixed.png

`crop` writes the window as `init.png`, its mask as `mask.png` (white is repainted) and
`window.json`. The mask fades to black over `--feather` pixels along every window edge
that lies inside the image - not along the image's own border - so a take pasted back
through the same mask, and overlapping windows, hand over without a visible cut.

`sheet` shows every take pasted into its surroundings, with its file name under it: a
take that looks right on its own can be wrong in place. Pick a take by its name, never
by its position in a sorted list (`a-1.png` sorts before `a.png`).

`paste` puts the chosen take back through the window's mask and writes a new file; it
never overwrites one. A base image with transparency keeps it. Every image is read the
way it is displayed: an EXIF rotation is applied on open.

Needs Pillow. Exit codes: 0 done, 1 failed, 2 bad arguments.
"""
import argparse
import glob
import json
import os
import sys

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
    init.save(os.path.join(args.out, "init.png"))
    mask.save(os.path.join(args.out, "mask.png"))
    record = {"image": os.path.abspath(args.image), "image_size": [full.width, full.height], "box": list(box),
              "feather": args.feather, "mask_source": os.path.abspath(args.mask) if args.mask else None,
              "init": os.path.abspath(os.path.join(args.out, "init.png")),
              "mask": os.path.abspath(os.path.join(args.out, "mask.png"))}
    with open(os.path.join(args.out, "window.json"), "w", encoding="utf-8") as fh:
        json.dump(record, fh, indent=2)
        fh.write("\n")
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


def composite(base, take_path, rec):
    """`base` with the take pasted into the window through the window's mask.

    The take is brought to the base's mode, so an RGBA base stays RGBA: outside the
    window its transparency is untouched, inside it the mask blends alpha as well.
    """
    x, y, w, h = rec["box"]
    take = open_image(take_path).convert(base.mode)
    if take.size != (w, h):
        take = take.resize((w, h), Image.LANCZOS)
    mask = open_image(rec["mask"]).convert("L")
    out = base.copy()
    out.paste(take, (x, y), mask)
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
    out = composite(base, args.take, rec)
    if out.mode == "RGBA" and os.path.splitext(dest)[1].lower() in (".jpg", ".jpeg"):
        out = out.convert("RGB")          # JPEG has no alpha channel
    out.save(dest)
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
    base = open_image(args.image or rec["image"]).convert("RGB")
    x, y, w, h = rec["box"]
    m = args.margin
    region = (max(0, x - m), max(0, y - m), min(base.width, x + w + m), min(base.height, y + h + m))
    tiles = []
    for t in takes:
        tile = composite(base, t, rec).crop(region)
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
    sheet.save(dest)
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
    try:
        return {"crop": cmd_crop, "sheet": cmd_sheet, "paste": cmd_paste}[args.command](args)
    except UsageError as e:
        print(f"error  {e}", file=sys.stderr)
        return 2
    except (OSError, ValueError, KeyError) as e:
        print(f"error  {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
