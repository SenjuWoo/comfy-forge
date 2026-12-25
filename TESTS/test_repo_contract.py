"""Things that are written in more than one place stay the same, and the files the
forge standard asks for exist and say true things.

    python TESTS/test_repo_contract.py

Exit 0 pass, 1 fail. Reads files only; starts nothing.
"""
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
failures = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f": {detail}" if detail and not ok else ""))
    if not ok:
        failures.append(name)


def read(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as fh:
        return fh.read()


def tracked():
    run = subprocess.run(["git", "-C", ROOT, "ls-files"], capture_output=True, text=True)
    if run.returncode != 0:
        return None
    return [line for line in run.stdout.splitlines() if line]


def main():
    cli = read("TOOLS/image-stack.ps1")
    lock = json.loads(read("config/dependencies.lock.json"))

    # One pinned comfyui-mcp version, everywhere it is written.
    pinned = [p["version"] for p in lock.get("npm_packages", []) if p.get("name") == "comfyui-mcp"]
    check("the lock pins comfyui-mcp once", len(pinned) == 1, str(pinned))
    version = pinned[0] if pinned else "?"
    for rel in ("TOOLS/image-stack.ps1", "README.md", ".gitignore", "TESTS/test_mcp_config.py", "TESTS/test_mcp_handshake.py"):
        found = set(re.findall(r"comfyui-mcp@(\d+\.\d+\.\d+)", read(rel)))
        check(f"{rel} names comfyui-mcp {version} only", found <= {version}, str(sorted(found)))
    fallback = re.search(r"function Get-McpPackage \{.*?\$version = '([^']+)'", cli, re.S)
    check("the CLI's fallback MCP version is the lock's", bool(fallback) and fallback.group(1) == version)
    # ComfyUI 0.50.0 deprecates its API routes without /api; the page's own files (/templates) stay bare.
    routes = r"system_stats|object_info|queue|history|view|prompt|upload/\w+|models|workflow_templates|interrupt|free"
    bare = [f"{rel}: {m.group(0)}" for rel in (f"TOOLS/{n}" for n in sorted(os.listdir(os.path.join(ROOT, "TOOLS"))) if n.endswith((".py", ".ps1")))
            for m in re.finditer(rf'(?:\b(?:base|url)\s*\+\s*f?["\']|\{{(?:self\.)?(?:base|url)\}}|127\.0\.0\.1:\$(?:\w+|\([^)]*\)))/(?:{routes})\b', read(rel))]
    check("every ComfyUI call goes to /api", not bare, str(bare))
    # One Node.js minimum for that package, in every hint and in the README.
    node_min = set()
    for rel in ("TOOLS/image-stack.ps1", "README.md"):
        node_min |= set(re.findall(r"Node\.js (\d+(?:\.\d+)*)", read(rel)))
    check("README and every CLI hint name one Node.js minimum", len(node_min) == 1, str(sorted(node_min)))

    # The gate's check table names real files, and CI runs the gate, not a second list.
    gate = read("TOOLS/preflight.ps1")
    files = re.findall(r"File = '([^']+)'", gate)
    missing = sorted({f for f in files if not os.path.isfile(os.path.join(ROOT, f.replace("\\", os.sep)))})
    check("every check in the gate exists", len(files) >= 25 and not missing, str(missing))
    listed = {f.replace("\\", "/") for f in files}
    suites = sorted(f"TESTS/{n}" for n in os.listdir(os.path.join(ROOT, "TESTS"))
                    if re.match(r"(test_.*\.py|Test-.*\.ps1|validate_.*\.py)$", n))
    check("every suite in TESTS/ is in the gate", not (set(suites) - listed), str(sorted(set(suites) - listed)))
    for rel in (".github/workflows/ci.yml", ".github/workflows/release-verify.yml"):
        text = read(rel)
        check(f"{rel} runs the gate", "TOOLS/preflight.ps1" in text)
        check(f"{rel} keeps no check list of its own", not re.search(r"run:.*TESTS/", text), "a TESTS/ path in a run step")
        unpinned = [u for u in re.findall(r"uses:\s*(\S+)", text) if not re.search(r"@[0-9a-f]{40}$", u)]
        check(f"{rel} pins every action to a commit", not unpinned, str(unpinned))
    check("the required job is still called test", re.search(r"^  test:\s*$", read(".github/workflows/ci.yml"), re.M) is not None)

    # Asset Forge learns which options this release accepts by reading the parameter
    # block as text, one `[type]$Name` per option (assetforge/adapters.py PS_PARAM).
    # A parameter without a [type] is an option Asset Forge never passes.
    block = cli[cli.find("param("):cli.find("$ErrorActionPreference")]
    declared = re.findall(r"(?m)^\s*(?:\[[A-Za-z\[\]]+\])?\$([A-Za-z]+)\s*(?:=|,|$)", block)
    typed = set(re.findall(r"(?m)^\s*\[[A-Za-z\[\]]+\]\$([A-Za-z]+)", block))
    check("every image-stack.ps1 parameter carries a [type] (Asset Forge reads them by it)",
          len(declared) >= 40 and set(declared) <= typed, str(sorted(set(declared) - typed)))
    for name in ("Prompt", "Preset", "Model", "Width", "Height", "Seed", "Count", "Steps", "Cfg", "Out", "Port",
                 "Negative", "InitImage", "Creativity", "Mask", "Lora", "Upscale", "Transparent", "Tileable", "Json"):
        check(f"Asset Forge's -{name} is still declared", name in typed)

    # Every verb the CLI accepts is in its own help and in the agent runbook or README.
    verbs = re.search(r"(?m)^\$verbs = @\(([^)]*)\)", cli)
    names = re.findall(r"'([a-z0-9]+)'", verbs.group(1)) if verbs else []
    check("the CLI declares its verbs in one list", len(names) >= 12, str(names))
    header = cli.split("#>")[0]
    docs = read("AGENTS.md") + read("README.md")
    for verb in names:
        if verb == "help":
            continue
        check(f"verb {verb} is in --help", re.search(rf"\b{verb}\b", header) is not None)
        check(f"verb {verb} is in AGENTS.md or README.md", re.search(rf"image-stack\.ps1`? {verb}\b|comfy-forge {verb}\b|\b{verb}`", docs) is not None)

    # Forge standard files.
    for rel in ("SECURITY.md", "DECISIONS.md", "uabs-companion.json", ".gitattributes", "LICENSE", "AGENTS.md", "STATE.md", "PLAN.md"):
        check(f"{rel} exists", os.path.isfile(os.path.join(ROOT, rel)))
    companion = json.loads(read("uabs-companion.json"))
    entry = companion.get("entry", {})
    check("companion id and schema", companion.get("id") == "comfy-forge" and companion.get("schema") == 1)
    for key in ("doctor", "verify"):
        argv = entry.get(key, {}).get("entrypoint") or []
        check(f"companion {key} entry names a real verb", key in argv and "TOOLS/image-stack.ps1" in argv, str(argv))
    for item in entry.get("launch", []):
        check(f"launcher {item.get('name')} exists", os.path.isfile(os.path.join(ROOT, item.get("launcher", "?"))))
    for marker in entry.get("markers", []):
        check(f"marker {marker} exists", os.path.exists(os.path.join(ROOT, marker)))
    state = read("STATE.md")
    current = read("VERSION").strip()
    check("STATE.md names a next action", "NEXT ACTION" in state)
    # Current truth only: a body that still calls an older release the version passed a
    # one-line match before (0.16.4 header over a 0.16.1 body).
    labelled = re.findall(r"(?im)^\**(?:-\s*)?\**version\**\s*[-:]\s*\**\s*v?(\d+\.\d+\.\d+)", state)
    check("STATE.md has one Version line and it is VERSION", labelled == [current], str(labelled))
    for line in state.splitlines():
        if re.search(r"(?i)next action|last release", line):
            stale = [v for v in re.findall(r"\b\d+\.\d+\.\d+\b", line) if v != current]
            check(f"STATE.md '{line[:30]}' names no other version", not stale, str(stale))
    plan = read("PLAN.md")
    rows = [line for line in plan.splitlines() if re.match(r"\| [A-Z]+\d+ \|", line)]
    bad = [r.split("|")[1].strip() for r in rows
           if r.split("|")[3].strip() == "complete" and not re.search(r"@ [0-9a-f]{7,40}\b", r.split("|")[6])]
    check("every complete PLAN row carries evidence at a commit", not bad, str(bad))
    check("CLAUDE.md is the one line @AGENTS.md", read("CLAUDE.md").strip() == "@AGENTS.md")
    check("QUALITY.md assesses the current version",
          re.search(rf"(?m)^Version: {re.escape(current)}$", read("QUALITY.md")) is not None)
    check("ROADMAP.md does not exist (open ideas are PLAN rows)", not os.path.exists(os.path.join(ROOT, "ROADMAP.md")))

    # Nothing of the machine it was written on in what gets published.
    files = tracked()
    if files is None:
        print("skip no Git checkout: tracked-file checks")
    else:
        # Public text names only SenjuWoo. Everything below comes from this machine at
        # run time (home folder, where the checkout lives, the committer name), so the
        # test itself names nobody.
        home = os.path.basename(os.path.expanduser("~")).lower()
        generic = {"runneradmin", "runner", "user", "admin", "administrator", "root", ""}
        parent = os.path.dirname(ROOT)
        layout = [p for p in {parent, parent.replace("\\", "/"), parent.replace("\\", "\\\\")}
                  if len(parent) > 12 and not re.search(r"(?i)[\\/](a|runner|work|home)$", parent)]
        who = subprocess.run(["git", "-C", ROOT, "config", "user.name"], capture_output=True, text=True).stdout.strip()
        names = [n for n in {who} if n and n.lower() not in {"senjuwoo", "senju"} and len(n) > 2]
        leaks = []
        for rel in files:
            if rel.endswith((".png", ".jpg", ".glb", ".zip")):
                continue
            try:
                text = read(rel)
            except (UnicodeDecodeError, OSError):
                continue
            if home not in generic and re.search(rf"(?i)users[\\/]+{re.escape(home)}\b", text):
                leaks.append(f"{rel}: home folder")
            low = text.lower()
            leaks += [f"{rel}: checkout path" for p in layout if p.lower() in low]
            leaks += [f"{rel}: committer name" for n in names if re.search(rf"(?i)\b{re.escape(n)}\b", text)]
        check("no tracked file names this machine's home folder, checkout path or another name", not leaks, str(leaks[:5]))
        check("renders, release output and inboxes are ignored",
              all(subprocess.run(["git", "-C", ROOT, "check-ignore", "-q", p]).returncode == 0
                  for p in ("out/x.png", "release/x.zip", "lesson-inbox/x.md")))

    print("REPO CONTRACT: " + ("FAIL" if failures else "PASS"))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
