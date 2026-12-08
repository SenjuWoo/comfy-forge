#!/usr/bin/env python3
"""
Offline Anima checkpoint merger.

Why this exists: the HaDeS 4-way merge node only patches a model in memory while
ComfyUI is running, and its save node is bypassed by default. This tool writes a
real .safetensors checkpoint on disk so a merge can be shared, reloaded and
verified. It reproduces the node's math exactly (see MERGE MATH below), so a
merge made here matches the same settings in the graph.

Requires: torch + safetensors (both ship with ComfyUI's python_embeded).
"""
import argparse
import hashlib
import re
import json
import math
import os
import struct
import sys
import uuid
import time

try:
    import torch
    from safetensors import safe_open
except ImportError as _missing:  # --help and argument errors still work without them
    torch = safe_open = None
    _MISSING = str(_missing)

# ---------------------------------------------------------------------------
# MERGE MATH - copied from the HaDeS merger so results match the node.
#
#   task-arithmetic : out = base + scale * sum(w_i * (theta_i - base)) / sum(w_i)
#   weighted-sum    : out = sum(w_i * theta_i) / sum(w_i)
#
# The node's "density" / kept-fraction only affects TIES and DARE; Task
# Arithmetic ignores it, so this tool does not take a density value at all.
# Tensors whose name contains "llm_adapter" are kept from the base when
# protect-adapter is on, because Anima trains that adapter with lr=0.
# ---------------------------------------------------------------------------

DTYPE_NAMES = {
    torch.bfloat16: "BF16",
    torch.float16: "F16",
    torch.float32: "F32",
} if torch is not None else {}
NAME_DTYPES = {v: k for k, v in DTYPE_NAMES.items()}
# Every safetensors dtype, not just the float ones: full checkpoints carry
# int64 step counters and bool masks, and a missing entry used to raise
# KeyError in the writer before anything was written.
ITEM_SIZE = {
    "BOOL": 1, "U8": 1, "I8": 1, "I16": 2, "U16": 2,
    "I32": 4, "U32": 4, "I64": 8, "U64": 8,
    "F16": 2, "BF16": 2, "F32": 4, "F64": 8,
    # FP8 and complex appear in newer checkpoints. They are sized so a byte-exact
    # copy is possible, but they are deliberately absent from NAME_DTYPES: they
    # are copied, never blended, because averaging them through float32 would be
    # a silent precision lie. Anything not listed here aborts the merge instead
    # of producing a header that misdescribes its own bytes.
    "F8_E4M3": 1, "F8_E5M2": 1, "F8_E4M3FNUZ": 1, "F8_E5M2FNUZ": 1,
    "F8_E8M0": 1, "C64": 8,
}


def read_header(path):
    """Return (tensors dict, metadata dict) from a safetensors file header."""
    with open(path, "rb") as f:
        (n,) = struct.unpack("<Q", f.read(8))
        header = json.loads(f.read(n))
    meta = header.pop("__metadata__", {}) or {}
    return header, meta


def numel(shape):
    n = 1
    for d in shape:
        n *= d
    return n


def tensor_bytes(t):
    """Raw little-endian bytes of a contiguous CPU tensor, any float dtype.

    reshape(-1) first: a 0-dim tensor (scalar) cannot be viewed as uint8
    directly, and full checkpoints do contain scalars."""
    return t.contiguous().reshape(-1).view(torch.uint8).numpy().tobytes()


def open_lazy(path):
    """Memory-mapped handle so donors are never fully loaded."""
    return safe_open(path, framework="pt", device="cpu")


# Anima checkpoints in the wild use two namespaces for the same weights:
#   "net.blocks.0..."                      (modelspec/Comfy-style diffusion file)
#   "model.diffusion_model.blocks.0..."    (full checkpoint with encoder + VAE)
# Matching on the raw name finds zero overlap between the two, so keys are
# compared after dropping the wrapper prefix. Output always uses the BASE
# spelling, because the merged file must keep the base topology.
KEY_PREFIXES = ("model.diffusion_model.", "diffusion_model.", "net.")


def canon(key):
    for prefix in KEY_PREFIXES:
        if key.startswith(prefix):
            return key[len(prefix):]
    return key


def donor_index(header):
    """canonical name -> actual key in that donor file.

    Two spellings of the same tensor (`net.x` and `model.diffusion_model.x`) mean
    the file is internally ambiguous; picking one silently would blend the wrong
    weights, so the caller refuses instead.
    """
    index = {}
    for key in header:
        ck = canon(key)
        if ck in index and index[ck] != key:
            raise ValueError(
                f"{key!r} and {index[ck]!r} describe the same tensor; "
                f"the checkpoint has duplicate canonical names")
        index[ck] = key
    return index


def block_indices(header):
    """Which transformer blocks the file contains, e.g. {0..39}."""
    found = set()
    for key in header:
        match = re.match(r"(?:^|\.)blocks\.(\d+)\.", canon(key))
        if match:
            found.add(int(match.group(1)))
    return found


def get(handle, key):
    return handle.get_tensor(key)


def merge_key(method, base, donors, weights, scale):
    """One tensor of the merge, accumulated in float32."""
    b = base.to(torch.float32)
    total = sum(weights)
    acc = None
    for donor, w in zip(donors, weights):
        t = donor.to(torch.float32)
        part = (t - b) * (w / total) if method == "task-arithmetic" else t * (w / total)
        acc = part if acc is None else acc + part
    out = b + scale * acc if method == "task-arithmetic" else scale * acc
    return out


# Which part of a checkpoint a tensor belongs to. Only diffusion weights may be
# blended: averaging two text encoders or two VAEs produces a file that loads and
# renders nonsense, and the caller has no way to notice.
DIFFUSION_PREFIXES = ("net.", "model.diffusion_model.", "diffusion_model.")
ENCODER_PREFIXES = ("cond_stage_model.", "text_encoder.", "text_encoders.",
                    "conditioner.", "te.")
VAE_PREFIXES = ("first_stage_model.", "vae.")


def tensor_role(key):
    """Classify a tensor key: diffusion | encoder | vae | adapter | scale | other.

    Unknown components are treated as "other" and preserved from the base on
    purpose: merging something we cannot name is how a checkpoint gets ruined.
    """
    if key.endswith(".scale_weight"):
        return "scale"
    if "llm_adapter" in key:
        return "adapter"
    if key.startswith(ENCODER_PREFIXES):
        return "encoder"
    if key.startswith(VAE_PREFIXES):
        return "vae"
    if key.startswith(DIFFUSION_PREFIXES):
        return "diffusion"
    return "other"


def verify_checkpoint(path, keys, shapes, dtypes):
    """Prove the staging file is loadable before it replaces anything.

    The reader is ours, so a header that parses proves little; when the real
    safetensors library is available it is asked to open the file as well.
    """
    header, _ = read_header(path)
    if set(header) != set(keys):
        raise RuntimeError("verification: header keys do not match the written set")
    for key in keys:
        got = header[key]
        if tuple(got["shape"]) != tuple(shapes[key]) or got["dtype"] != dtypes[key]:
            raise RuntimeError(f"verification: '{key}' is {got['dtype']}{got['shape']}, "
                               f"expected {dtypes[key]}{tuple(shapes[key])}")
    try:
        from safetensors import safe_open
    except ImportError:
        return
    with safe_open(path, framework="pt") as f:
        if set(f.keys()) != set(keys):
            raise RuntimeError("verification: safetensors disagrees with our header")


def write_checkpoint(path, keys, shapes, dtypes, producer, metadata):
    """Stream a checkpoint to disk one tensor at a time (bounded RAM).

    Each tensor keeps its own dtype: Anima files mix BF16 weights with F32
    scale_weight tensors, and one global dtype would desync the header.
    """
    header = {"__metadata__": metadata}
    offset = 0
    for key in keys:
        nbytes = numel(shapes[key]) * ITEM_SIZE[dtypes[key]]
        header[key] = {"dtype": dtypes[key], "shape": list(shapes[key]),
                       "data_offsets": [offset, offset + nbytes]}
        offset += nbytes
    raw = json.dumps(header, separators=(",", ":")).encode("utf-8")
    raw += b" " * ((-len(raw)) % 8)  # header must be 8-byte aligned

    # Unique temporary name: two merges writing the same output must not share a
    # staging file, and a leftover from a killed run must never be reused.
    tmp = f"{path}.part-{uuid.uuid4().hex[:12]}"
    digest = hashlib.sha256()
    # The length prefix is part of the file, so it is part of the hash: a
    # reported digest that skipped it did not match `sha256sum` (publish bug).
    prefix = struct.pack("<Q", len(raw))
    try:
        with open(tmp, "wb") as f:
            f.write(prefix)
            digest.update(prefix)
            f.write(raw)
            digest.update(raw)
            for key in keys:
                blob = producer(key)
                if blob is None:
                    raise RuntimeError(f"no value produced for tensor '{key}'")
                if len(blob) != header[key]["data_offsets"][1] - header[key]["data_offsets"][0]:
                    # A short/long blob silently shifts every later offset, so the
                    # header would describe a file that does not exist.
                    raise RuntimeError(
                        f"tensor '{key}' produced {len(blob)} bytes but the header "
                        f"declares {header[key]['data_offsets'][1] - header[key]['data_offsets'][0]}")
                f.write(blob)
                digest.update(blob)
        expected = 8 + len(raw) + offset
        actual = os.path.getsize(tmp)
        if actual != expected:
            raise RuntimeError(f"checkpoint size {actual} != header-declared {expected}")
        # Reopen and let the real parser prove the file is loadable before it
        # replaces anything the user already had.
        verify_checkpoint(tmp, keys, shapes, dtypes)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            try:
                os.unlink(tmp)
            except OSError:
                pass
        raise
    return digest.hexdigest(), offset


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Merge Anima checkpoints into a real .safetensors file.")
    ap.add_argument("--base", required=True, help="ancestor checkpoint (Anima-2.9B-preview-v1)")
    ap.add_argument("--donor", action="append", required=True,
                    help="checkpoint to merge in; repeat once per model (up to 4)")
    ap.add_argument("--weights", default=None,
                    help="comma-separated per-donor weights, e.g. 0.85,0.75,0.60,0.50")
    ap.add_argument("--scale", type=float, default=1.0, help="merge strength (default 1.0)")
    ap.add_argument("--method", default="task-arithmetic",
                    choices=["task-arithmetic", "weighted-sum"])
    ap.add_argument("--out", required=True, help="output .safetensors path")
    ap.add_argument("--title", default=None, help="modelspec.title for the merged file")
    ap.add_argument("--dtype", default=None, choices=["bf16", "fp16", "fp32"],
                    help="output dtype (default: same as base)")
    ap.add_argument("--no-protect-adapter", action="store_true",
                    help="merge llm_adapter tensors instead of keeping the base copy")
    ap.add_argument("--dry-run", action="store_true",
                    help="report what would merge, write nothing")
    ap.add_argument("--report", metavar="FILE",
                    help="write a small JSON summary (roles, counts, full_checkpoint)")
    ap.add_argument("--force", action="store_true", help="overwrite an existing --out file")
    ap.add_argument("--allow-topology-mismatch", action="store_true",
                    help="merge even when the donor has a different block count (usually garbage)")
    args = ap.parse_args(argv)
    if torch is None:
        sys.exit(f"torch and safetensors are needed for a merge ({_MISSING}); run it with "
                 f"ComfyUI's python - `image-stack.ps1 merge` finds it, or `image-stack.ps1 "
                 f"python` prints its path")

    def same_file(a, b):
        # File identity, not path text: two spellings of one file (relative vs
        # absolute, hard link, symlink, 8.3 name) must be the same file here.
        try:
            return os.path.samefile(a, b)
        except OSError:
            return os.path.normcase(os.path.abspath(a)) == os.path.normcase(os.path.abspath(b))

    # An input checkpoint is never a valid output target: --force means
    # "overwrite an old merge", not "destroy a model you still need".
    for src in [args.base] + args.donor:
        if same_file(args.out, src):
            sys.exit(f"refusing to write over an input checkpoint: {args.out}")
    if args.out and not args.force and os.path.exists(args.out):
        sys.exit(f"refusing to overwrite {args.out} (use --force)")
    if len(args.donor) > 4:
        sys.exit("at most 4 donors, matching the 4-way merge node")

    if args.weights:
        try:
            weights = [float(w) for w in args.weights.split(",")]
        except ValueError:
            sys.exit(f"--weights must be comma-separated numbers, one per donor "
                     f"(e.g. --weights 0.85,0.75); got {args.weights!r}")
        if len(weights) != len(args.donor):
            sys.exit(f"--weights has {len(weights)} values but there are "
                     f"{len(args.donor)} donors")
    else:
        weights = [1.0] * len(args.donor)
    if not math.isfinite(args.scale):
        sys.exit("--scale must be a finite number")
    if any(not math.isfinite(w) for w in weights):
        sys.exit("donor weights must all be finite")
    if sum(weights) <= 0:
        sys.exit("donor weights must add up to more than zero")

    started = time.time()
    base_header, base_meta = read_header(args.base)

    donors = [open_lazy(p) for p in args.donor]
    donor_headers = [read_header(p)[0] for p in args.donor]
    try:
        donor_keys = [donor_index(h) for h in donor_headers]
    except ValueError as e:
        sys.exit(str(e))
    try:
        donor_index(base_header)
    except ValueError as e:
        sys.exit(str(e))
    base = open_lazy(args.base)

    keys, shapes, dtypes, can_merge, roles = [], {}, {}, {}, {}
    merged = kept = skipped = nonfloat = 0
    kept_roles = {}
    for key, info in base_header.items():
        if info["dtype"] not in ITEM_SIZE:
            sys.exit(f"unsupported tensor dtype '{info['dtype']}' on '{key}': "
                     f"this build cannot copy it byte-exactly, so it refuses rather "
                     f"than write a corrupt checkpoint")
        keys.append(key)
        shapes[key] = tuple(info["shape"])
        # `--dtype` applies only to tensors that are genuinely blended. A
        # protected adapter, a scale_weight, an encoder/VAE tensor or an integer
        # counter keeps its original dtype even when conversion is requested:
        # converting them would corrupt the file without saying so.
        # A tensor that is not present in every donor is carried from the base,
        # so it is not merged and must not be converted either.
        role = tensor_role(key)
        roles[key] = role
        # Only diffusion weights blend. `--no-protect-adapter` is the explicit
        # opt-in for adapters; encoder, VAE and unknown components never merge.
        eligible = (role == "diffusion"
                    or (role == "adapter" and args.no_protect_adapter))
        mergeable = (eligible
                     and info["dtype"] in NAME_DTYPES
                     and all(canon(key) in dk for dk in donor_keys))
        can_merge[key] = mergeable
        dtypes[key] = ({"bf16": "BF16", "fp16": "F16", "fp32": "F32"}[args.dtype]
                       if (mergeable and args.dtype) else info["dtype"])
        if key.endswith(".scale_weight") or info["dtype"] not in NAME_DTYPES:
            # Integer / bool / scalar tensors cannot be blended meaningfully and
            # are copied verbatim from the base rather than silently coerced.
            nonfloat += 1
            skipped += 1
            continue
        if role != "diffusion" and role != "adapter":
            # Encoder, VAE, scale and unknown components stay exactly as the base
            # has them; they are counted so the report cannot hide them.
            kept += 1
            kept_roles[role] = kept_roles.get(role, 0) + 1
            continue
        if role == "adapter" and not args.no_protect_adapter:
            kept += 1
            kept_roles[role] = kept_roles.get(role, 0) + 1
            continue
        ck = canon(key)
        if any(ck not in dk for dk in donor_keys):
            skipped += 1
            continue
        for i, dk in enumerate(donor_keys):
            donor_shape = tuple(donor_headers[i][dk[ck]]["shape"])
            if donor_shape != tuple(info["shape"]):
                sys.exit(f"shape mismatch on '{key}': {info['shape']} vs {donor_shape} "
                         f"in {os.path.basename(args.donor[i])} - different Anima "
                         f"topologies cannot merge")
            donor_dtype = donor_headers[i][dk[ck]]["dtype"]
            if donor_dtype not in NAME_DTYPES:
                # An fp8 donor stores scaled values (its scale_weight tensors are
                # separate); cast to float32 they are not weights, and blending them
                # writes a checkpoint that loads and renders garbage.
                sys.exit(f"'{key}' is {donor_dtype} in {os.path.basename(args.donor[i])}; only "
                         f"BF16, F16 and F32 weights can be blended - use that model's "
                         f"bf16/fp16 file as the donor")
        merged += 1

    # Layer count is the real compatibility check. Two Anima checkpoints can
    # share tensor names and shapes yet hold a different number of blocks (the
    # 2.9B base is layer-expanded). Blending block N of a 40-block model with
    # block N of a 28-block model mixes unrelated weights and renders black.
    base_blocks = block_indices(base_header)
    for i, header in enumerate(donor_headers):
        donor_blocks = block_indices(header)
        if donor_blocks and base_blocks and donor_blocks != base_blocks:
            msg = (f"{os.path.basename(args.donor[i])} has {len(donor_blocks)} blocks, "
                   f"the base has {len(base_blocks)} - not the same Anima lineage, so "
                   f"the merge would pair unrelated layers")
            if not args.allow_topology_mismatch:
                print("error: " + msg, file=sys.stderr)
                print("       anchor on a checkpoint from the same lineage (e.g. --base with one "
                      "of the donors), or pass --allow-topology-mismatch to merge anyway",
                      file=sys.stderr)
                return 3  # distinct code: a caller can retry with a same-lineage anchor
            print("warning: " + msg)

    print(f"base      {os.path.basename(args.base)}  ({len(base_header)} tensors)")
    for path, w in zip(args.donor, weights):
        print(f"donor     {os.path.basename(path)}  weight {w:g}")
    print(f"method    {args.method}  scale {args.scale:g}  dtype {args.dtype or 'same as base'}")
    # File identity, the same test the output guard uses: a donor that is the
    # base under another spelling (hard link, symlink, 8.3 name) is the anchor.
    anchor_donor = next((i for i, d in enumerate(args.donor)
                         if same_file(d, args.base)), None)
    if anchor_donor is not None:
        print(f"anchor    donor #{anchor_donor + 1} also serves as the base: its task vector is "
              f"zero, but its weight still counts in the denominator")
    total_w = sum(weights)
    for i, (path, w) in enumerate(zip(args.donor, weights)):
        print(f"share     {w / total_w * 100:6.2f}%  {os.path.basename(path)}")

    census = {}
    for key, role in roles.items():
        if role != "diffusion":
            census[role] = census.get(role, 0) + 1
    if census:
        print("preserved " + ", ".join(f"{v} {k}" for k, v in sorted(census.items())))
    if merged == 0:
        sys.exit("nothing to merge: every tensor is protected or missing from a donor")

    def producer(key):
        ck = canon(key)
        keep = (not can_merge[key]
                or any(ck not in dk for dk in donor_keys))
        if keep:
            # Carried verbatim: no conversion, no blend. Its header dtype was
            # already set to the original for the same reason.
            return tensor_bytes(get(base, key))
        values = [get(d, dk[ck]) for d, dk in zip(donors, donor_keys)]
        value = merge_key(args.method, get(base, key), values, weights, args.scale)
        return tensor_bytes(value.to(NAME_DTYPES[dtypes[key]]))

    if args.dry_run:
        # `kept` covers every tensor carried unmerged from the base for its role
        # (adapter, encoder, VAE, unknown), so the line names each role's count.
        detail = ", ".join(f"{v} {k}" for k, v in sorted(kept_roles.items()))
        print(f"dry run    would merge {merged}, keep {kept} unmerged"
              f"{' (' + detail + ')' if detail else ''}, skip {skipped}")
        return 0

    # Identity: keep the base's topology facts, never its provenance.
    # `workflow` / `prompt` describe how the BASE was generated (they name the
    # base's own models), and `modelspec.hash_sha256` belongs to the base's
    # weights, so both would claim this file is the base. Dropped.
    DROP = ("workflow", "prompt", "__spacer", "modelspec.hash_sha256",
            "modelspec.author", "modelspec.email", "modelspec.license",
            "modelspec.license_url", "modelspec.merged_from", "modelspec.date")
    meta = {k: v for k, v in base_meta.items() if k not in DROP}
    meta["modelspec.title"] = args.title or f"{os.path.splitext(os.path.basename(args.out))[0]}"
    # The description must name the method that actually ran; a weighted-sum
    # output labelled "task-arithmetic" is a provenance lie.
    method_label = ("Task-arithmetic merge" if args.method == "task-arithmetic"
                    else "Weighted-sum merge")
    meta["modelspec.description"] = (
        f"{method_label} of {len(args.donor)} donor(s) over "
        f"{os.path.basename(args.base)} (weights {', '.join(f'{w:g}' for w in weights)}, "
        f"scale {args.scale:g}).")
    meta["modelspec.merge"] = json.dumps({
        "method": args.method,
        "scale": args.scale,
        "weights": weights,
        "donors": [os.path.basename(p) for p in args.donor],
        "base": os.path.basename(args.base),
        "adapter_protected": not args.no_protect_adapter,
    }, sort_keys=True)

    # A new folder for the merge is made here; the staging file beside --out needs it.
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    try:
        digest, total_bytes = write_checkpoint(args.out, keys, shapes, dtypes,
                                               producer, meta)
    except BaseException:
        # The writer owns its unique staging file and already removed it. This
        # handler must not touch `<out>.part`: that name belongs to somebody
        # else - an older operation, or a file the user created.
        raise

    # Trust the file, not the writer: re-read it and compare the inventory.
    check_header, _ = read_header(args.out)
    if len(check_header) != len(keys):
        sys.exit(f"write verification failed: {len(check_header)} tensors on disk, "
                 f"{len(keys)} expected")
    print(f"merged    {merged} tensors, kept {kept} non-diffusion, "
          f"preserved {nonfloat} non-float, skipped {skipped}")
    if args.report:
        # The CLI needs to know whether this file is loadable by
        # CheckpointLoaderSimple (encoder+VAE present) or only by a diffusion
        # loader, because they read different folders. A sidecar report beats
        # re-parsing a 5 GB header from PowerShell. Full means both: a file with
        # only one of the two cannot be loaded as a checkpoint.
        summary = {
            "out": os.path.abspath(args.out),
            "tensors": len(keys),
            "merged": merged,
            "roles": census,
            "full_checkpoint": bool(census.get("encoder") and census.get("vae")),
            "dtype": args.dtype,
            "method": args.method,
            "scale": args.scale,
            "weights": weights,
        }
        with open(args.report, "w", encoding="utf-8") as f:
            json.dump(summary, f, indent=2)

    print(f"wrote     {args.out}  ({total_bytes / 1e9:.2f} GB, {len(keys)} tensors)")
    print(f"sha256    {digest}")
    print(f"elapsed   {time.time() - started:.1f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
