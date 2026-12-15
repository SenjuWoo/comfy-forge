"""Build the release archive from a tag or commit, twice, and prove the bytes match.

    python TOOLS/build_release.py [REF] [--out DIR]

Writes into DIR (default `release/`, git-ignored):

    comfy-forge-<version>.zip  git archive of the runtime payload at REF
    MANIFEST.json              every file in the zip with its size and SHA-256
    RECEIPT.json               what was built, from which commit, with which tools
    SHA256SUMS                 checksums of the three files above

The archive comes from `git archive`, so only tracked files at REF can ship, and
`.gitattributes` fixes line endings, so the machine does not change the bytes.
Maintainers and the release workflow run this same script. Prints the receipt as
JSON; exit 0 on success, 1 with one `error` object on stdout otherwise.
"""
import argparse
import hashlib
import json
import os
import platform
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NAME = "comfy-forge"

# The runtime payload. State, plans, decisions, tests, CI and local inboxes stay out.
PAYLOAD = ["VERSION", "LICENSE", "README.md", "CHANGELOG.md", "AGENTS.md", "CLAUDE.md", "SECURITY.md", "uabs-companion.json",
           "TOOLS", "presets", "workflows", "config", "docs", "forge_mcp.py", "comfy-forge.cmd"]
# Top-level names that must never be in the archive, whatever PAYLOAD says later. The
# agent docs may name these; AGENTS.md says they exist in the Git checkout only.
FORBIDDEN = {"TESTS", ".github", "lesson-inbox", "out", "artifacts", "release", "STATE.md", "PLAN.md", "DECISIONS.md",
             "WORKSPACE_OWNERSHIP.md"}


class BuildError(Exception):
    pass


def git(*args, binary=False):
    # TZ=UTC: git archive stamps zip entries with the commit time in the local zone,
    # so the same commit would give different bytes on machines in different zones.
    try:
        run = subprocess.run(["git", "-C", ROOT, *args], capture_output=True, env={**os.environ, "TZ": "UTC"})
    except OSError as e:
        raise BuildError(f"git could not be started: {e}")
    if run.returncode != 0:
        raise BuildError(f"git {' '.join(args)} failed: {run.stderr.decode('utf-8', 'replace').strip()}")
    return run.stdout if binary else run.stdout.decode("utf-8", "replace").strip()


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def archive(commit, version, target):
    present = [item for item in PAYLOAD if git("ls-tree", "--name-only", commit, "--", item)]
    missing = sorted(set(PAYLOAD) - set(present))
    if missing:
        raise BuildError(f"{commit[:12]} does not contain: {', '.join(missing)}")
    # -6 is pinned: the default level is a git build option.
    git("archive", "--format=zip", "-6", f"--prefix={NAME}-{version}/", "-o", target, commit, "--", *present)
    with open(target, "rb") as fh:
        return fh.read()


def manifest(zip_path):
    entries = []
    with zipfile.ZipFile(zip_path) as bundle:
        for info in sorted(bundle.infolist(), key=lambda item: item.filename):
            if not info.is_dir():
                entries.append({"path": info.filename, "bytes": info.file_size, "sha256": sha256(bundle.read(info))})
    return entries


def write(path, text):
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def build(ref, out):
    commit = git("rev-parse", f"{ref}^{{commit}}")
    version = git("show", f"{commit}:VERSION").strip()
    tags = git("tag", "--points-at", commit).split()
    if ref != "HEAD" and f"v{version}" not in tags:
        raise BuildError(f"{ref} is {commit[:12]} with VERSION {version}, but tag v{version} does not point at it")
    os.makedirs(out, exist_ok=True)
    name = f"{NAME}-{version}.zip"
    target = os.path.join(out, name)
    first = archive(commit, version, target)
    try:
        second = archive(commit, version, target + ".second")
    finally:
        # The second build only proves reproducibility; it never stays in out/,
        # whatever stopped the comparison.
        if os.path.exists(target + ".second"):
            os.remove(target + ".second")
    if first != second:
        raise BuildError(f"two builds of {name} differ ({sha256(first)} vs {sha256(second)})")

    files = manifest(target)
    forbidden = [item["path"] for item in files if item["path"].split("/")[1] in FORBIDDEN]
    if forbidden:
        raise BuildError(f"the archive holds files that must not ship: {', '.join(forbidden[:5])}")
    write(os.path.join(out, "MANIFEST.json"), json.dumps(
        {"schema": 1, "archive": name, "version": version, "commit": commit, "files": files}, indent=2) + "\n")
    receipt = {
        "schema": 1, "archive": name, "version": version, "commit": commit,
        "commit_time": git("show", "-s", "--format=%cI", commit), "tags": tags,
        "source": "git archive of tracked files only", "payload": PAYLOAD,
        "files": len(files), "bytes": len(first), "sha256": sha256(first), "built_twice_identical": True,
        "tools": {"git": git("--version"), "python": platform.python_version(), "platform": sys.platform},
        "not_covered": ["SwarmUI, ComfyUI, node packs and model weights are installed by the tool, not shipped",
                        "TESTS/ is not in the archive: `verify` runs the full gate from a Git checkout only"],
    }
    write(os.path.join(out, "RECEIPT.json"), json.dumps(receipt, indent=2) + "\n")
    lines = []
    for item in (name, "MANIFEST.json", "RECEIPT.json"):
        with open(os.path.join(out, item), "rb") as fh:
            lines.append(f"{sha256(fh.read())}  {item}")
    write(os.path.join(out, "SHA256SUMS"), "\n".join(lines) + "\n")
    return receipt


def main(argv=None):
    parser = argparse.ArgumentParser(description="Build the reproducible comfy-forge release archive")
    parser.add_argument("ref", nargs="?", default="HEAD", help="tag or commit to build (default HEAD)")
    parser.add_argument("--out", default=os.path.join(ROOT, "release"))
    args = parser.parse_args(argv)
    try:
        receipt = build(args.ref, os.path.abspath(args.out))
    except BuildError as e:
        print(json.dumps({"ok": False, "error": {"message": str(e),
                                                 "example": "python TOOLS/build_release.py v0.14.0 --out release"}}))
        return 1
    print(json.dumps({"ok": True, **receipt}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
