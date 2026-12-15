"""The release archive: built twice from HEAD, identical, checksums true, payload only.

    python TESTS/test_release_build.py

Exit 0 pass, 1 fail, 3 when this is not a Git checkout (nothing to archive).
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "TOOLS"))
import build_release  # noqa: E402

failures = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f": {detail}" if detail and not ok else ""))
    if not ok:
        failures.append(name)


NAMING_DOCS = ("AGENTS.md", "CLAUDE.md", "README.md")
CHECKOUT_ONLY_NOTE = "exist in the Git checkout only"


def docs_named_but_not_shipped(shipped):
    """Paths in the agent docs that are tracked here but absent from the archive.

    A doc may name a checkout-only folder or file (build_release.FORBIDDEN) only when
    AGENTS.md says those exist in the Git checkout only; everything else must ship."""
    run = subprocess.run(["git", "-C", ROOT, "ls-files"], capture_output=True, text=True)
    tracked = set(run.stdout.splitlines())
    folders = {p.rsplit("/", 1)[0] for p in tracked if "/" in p}
    folders |= {f.rsplit("/", i)[0] for f in list(folders) for i in range(1, f.count("/") + 1)}
    agents = open(os.path.join(ROOT, "AGENTS.md"), encoding="utf-8").read()
    allowed = build_release.FORBIDDEN if CHECKOUT_ONLY_NOTE in agents else set()
    missing = []
    for doc in NAMING_DOCS:
        with open(os.path.join(ROOT, doc), encoding="utf-8") as fh:
            text = fh.read()
        for token in set(re.findall(r"[A-Za-z0-9_.\-]+(?:[\\/][A-Za-z0-9_.\-]+)*[\\/]?", text)):
            path = token.replace("\\", "/").strip("/").strip(".")
            if not path or path.startswith("."):
                continue
            if path in tracked:
                ok = path in shipped
            elif path in folders:
                ok = any(s.startswith(path + "/") for s in shipped)
            else:
                continue  # not a file of this repo (a URL part, a placeholder, an output name)
            if not ok and path.split("/")[0] not in allowed:
                missing.append(f"{doc}: {path}")
    return sorted(set(missing))


def main():
    probe = subprocess.run(["git", "-C", ROOT, "rev-parse", "--is-inside-work-tree"], capture_output=True, text=True)
    if probe.returncode != 0:
        print("RELEASE BUILD: UNVERIFIED (not a Git checkout)")
        return 3
    out = tempfile.mkdtemp(prefix="cf-release-")
    try:
        run = subprocess.run([sys.executable, os.path.join(ROOT, "TOOLS", "build_release.py"), "HEAD", "--out", out],
                             capture_output=True, text=True)
        check("build exits 0", run.returncode == 0, run.stdout[-400:] + run.stderr[-400:])
        if run.returncode != 0:
            print("RELEASE BUILD: FAIL")
            return 1
        receipt = json.loads(run.stdout)
        check("stderr is empty on success", run.stderr == "", run.stderr[:200])
        check("receipt says ok and built twice identical", receipt.get("ok") is True and receipt.get("built_twice_identical") is True)
        archive = os.path.join(out, receipt["archive"])
        with open(archive, "rb") as fh:
            data = fh.read()
        check("receipt hash is the archive's hash", hashlib.sha256(data).hexdigest() == receipt["sha256"])

        sums = {}
        with open(os.path.join(out, "SHA256SUMS"), encoding="utf-8") as fh:
            for line in fh.read().splitlines():
                digest, name = line.split("  ", 1)
                sums[name] = digest
        check("SHA256SUMS lists the archive, the manifest and the receipt",
              sorted(sums) == sorted([receipt["archive"], "MANIFEST.json", "RECEIPT.json"]), str(sorted(sums)))
        for name, digest in sums.items():
            with open(os.path.join(out, name), "rb") as fh:
                check(f"checksum of {name}", hashlib.sha256(fh.read()).hexdigest() == digest)

        with open(os.path.join(out, "MANIFEST.json"), encoding="utf-8") as fh:
            manifest = json.load(fh)
        with zipfile.ZipFile(archive) as bundle:
            names = [info.filename for info in bundle.infolist() if not info.is_dir()]
            listed = {item["path"]: item for item in manifest["files"]}
            check("manifest lists every file in the archive", sorted(names) == sorted(listed))
            bad = [n for n in names if hashlib.sha256(bundle.read(n)).hexdigest() != listed.get(n, {}).get("sha256")]
            check("manifest hashes match the archive", not bad, str(bad[:3]))
            scripts = [n for n in names if n.endswith(".ps1")]
            lone = [n for n in scripts if b"\n" in bundle.read(n).replace(b"\r\n", b"")]
            check("PowerShell scripts ship with CRLF", bool(scripts) and not lone, str(lone[:3]))
        prefix = f"comfy-forge-{receipt['version']}/"
        check("every path sits under the versioned folder", all(n.startswith(prefix) for n in names))
        tops = {n[len(prefix):].split("/")[0] for n in names}
        check("only the runtime payload ships", tops <= set(build_release.PAYLOAD), str(sorted(tops - set(build_release.PAYLOAD))))
        check("tests, state and plans do not ship", not (tops & build_release.FORBIDDEN), str(sorted(tops & build_release.FORBIDDEN)))
        check("the CLI and its help ship", prefix + "TOOLS/image-stack.ps1" in names and prefix + "AGENTS.md" in names)
        shipped = {n[len(prefix):] for n in names}
        missing = docs_named_but_not_shipped(shipped)
        check("every tracked file the agent docs and README name ships (or is checkout-only by design)",
              not missing, str(missing[:8]))

        bad_ref = subprocess.run([sys.executable, os.path.join(ROOT, "TOOLS", "build_release.py"), "no-such-ref", "--out", out],
                                 capture_output=True, text=True)
        try:
            error = json.loads(bad_ref.stdout)
        except ValueError:
            error = {}
        check("a bad ref exits 1 with one JSON error and an example",
              bad_ref.returncode == 1 and error.get("ok") is False and error.get("error", {}).get("example"), bad_ref.stdout[:200])
        # 0.16.0 audit A24: a second build that fails half-way leaves no .second behind.
        flaky_out = os.path.join(out, "flaky")
        original = build_release.archive

        def flaky(commit, version, target):
            if target.endswith(".second"):
                with open(target, "wb") as fh:
                    fh.write(b"half an archive")
                raise OSError("simulated disk full")
            return original(commit, version, target)

        build_release.archive = flaky
        try:
            build_release.build("HEAD", flaky_out)
        except OSError:
            pass
        finally:
            build_release.archive = original
        left = [n for n in os.listdir(flaky_out) if n.endswith(".second")] if os.path.isdir(flaky_out) else []
        check("a failed reproducibility build leaves no .second archive", not left, str(left))
    finally:
        shutil.rmtree(out, ignore_errors=True)
    print("RELEASE BUILD: " + ("FAIL" if failures else "PASS"))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
