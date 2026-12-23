#!/usr/bin/env python3
"""comfy-forge: one agent-facing entry point over the image, 3D, music, face-video and dataset tools.

    comfy-forge plan "<request>"          which lane and command fit (image-stack.ps1 route)
    comfy-forge doctor                    every lane and its health (image-stack.ps1 doctor)
    comfy-forge capabilities [command]    this entry point's commands, generated from the parser
    comfy-forge image <verb> [options]    TOOLS/image-stack.ps1 <verb> ... (generate, start, stop, merge, ...)
    comfy-forge workflow templates|show|fetch|run <args>        any ComfyUI workflow
    comfy-forge model3d|music|facevideo|dataset|window <args>   the matching TOOLS/*.py tool
    comfy-forge generate|start|stop|install|... [options]       an image verb without the word `image`

The lane tools keep their own JSON contracts and exit codes; this entry point passes their
stdout, stderr and exit code through unchanged. Its own commands print one JSON document.
Standard library only.
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
IMAGE_VERBS = ("status", "route", "start", "stop", "install", "presets", "generate", "merge", "mcp", "python", "verify")
PY_LANES = {
    "workflow": ("workflow.py", "any ComfyUI workflow: shipped templates, a workflow file, the graph in a PNG"),
    "model3d": ("model3d.py", "3D model (.glb) from a picture or text, optionally game-ready"),
    "music": ("music.py", "songs and instrumentals (ACE Music V1 Flash, ACE-Step 1.5)"),
    "facevideo": ("facevideo.py", "portrait pose, morph or video"),
    "dataset": ("anima_dataset.py", "tagged image folder to a training archive: inspect, build, validate"),
    "window": ("image_window.py", "repair or extend a large image window by window: crop, sheet, paste"),
}


def _shell() -> str | None:
    return shutil.which("powershell") or shutil.which("pwsh")


def _ps(args: list[str], capture: bool) -> subprocess.CompletedProcess | int:
    shell = _shell()
    if not shell:
        return emit({"ok": False, "error": "PowerShell is not on PATH; the image lane is a PowerShell script",
                     "fix": "run on Windows, or install PowerShell 7 (pwsh)"}, 4)
    cmd = [shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(TOOLS / "image-stack.ps1"), *args]
    if capture:
        return subprocess.run(cmd, capture_output=True, stdin=subprocess.DEVNULL)
    return subprocess.call(cmd)


def emit(doc: dict, code: int = 0) -> int:
    # Compact for a program reading a pipe, indented for a person at a terminal.
    indent = 1 if sys.stdout.isatty() else None
    sys.stdout.write(json.dumps(doc, indent=indent, ensure_ascii=False) + "\n")
    sys.stdout.flush()
    return code


NEXT = 'comfy-forge.cmd plan "<what you want made>"'


class UsageError(Exception):
    """A command line argparse could not read; reported as one JSON envelope, exit 2."""


class Parser(argparse.ArgumentParser):
    # argparse prints usage to stderr and exits 2; the contract is one JSON object on
    # stdout with stderr empty, so the message is raised and emitted by main().
    def error(self, message: str):  # type: ignore[override]
        raise UsageError(f"{self.prog}: {message}")


def usage_error(message: str, next_cmd: str = NEXT) -> int:
    return emit({"ok": False, "usage": True, "error": message,
                 "fix": "commands: plan, doctor, capabilities, image, " + ", ".join(PY_LANES),
                 "next": next_cmd}, 2)


def _last_json(raw: bytes):
    text = raw.decode("utf-8", "replace").strip()
    for start in (0, text.rfind("\n{") + 1 if "\n{" in text else 0):
        try:
            return json.loads(text[start:])
        except ValueError:
            continue
    return None


def version() -> str:
    try:
        return (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    except OSError:
        return "unknown"


def cmd_plan(a) -> int:
    request = " ".join(a.request)
    r = _ps(["route", "-Prompt", request], capture=True)
    if isinstance(r, int):
        return r
    data = _last_json(r.stdout)
    if data is None:
        return emit({"ok": False, "request": request, "exit": r.returncode,
                     "output": r.stdout.decode("utf-8", "replace")[-3000:],
                     "stderr": r.stderr.decode("utf-8", "replace")[-2000:]}, 1)
    if isinstance(data, dict):
        data.setdefault("ok", r.returncode == 0)
    return emit(data if isinstance(data, dict) else {"ok": True, "route": data}, r.returncode)


def cmd_doctor(a) -> int:
    r = _ps(["doctor", *(["-Full"] if a.full else [])], capture=True)
    if isinstance(r, int):
        return r
    data = _last_json(r.stdout)
    if data is None:
        return emit({"ok": False, "exit": r.returncode, "output": r.stdout.decode("utf-8", "replace")[-3000:]}, 1)
    if isinstance(data, dict):
        data.setdefault("version", version())
    return emit(data, r.returncode)


def cmd_capabilities(a) -> int:
    cmds = []
    for action in build_parser()._actions:
        if isinstance(action, argparse._SubParsersAction):
            helps = {c.dest: c.help or "" for c in action._choices_actions}
            cmds = [{"command": n, "help": helps.get(n, "")} for n in action.choices]
    if a.name:
        if a.name in PY_LANES:
            r = subprocess.run([sys.executable, str(TOOLS / PY_LANES[a.name][0]), "--help"], capture_output=True)
            return emit({"ok": True, "command": a.name, "help": r.stdout.decode("utf-8", "replace")})
        if a.name == "image":
            return emit({"ok": True, "command": "image",
                         "verbs": "status doctor plan route capabilities generate presets start stop merge install mcp python verify",
                         "options": "comfy-forge image --help prints every option", "guide": "docs/IMAGES.md"})
        match = [c for c in cmds if c["command"] == a.name]
        if not match:
            return usage_error(f"unknown command {a.name!r}", "comfy-forge.cmd capabilities")
        return emit({"ok": True, **match[0]})
    return emit({"ok": True, "version": version(), "commands": {c["command"]: c["help"] for c in cmds},
                 "lanes": {k: v[1] for k, v in PY_LANES.items()} | {"image": "text/image to image, edits, merges"},
                 "mcp": "python forge_mcp.py (opt-in stdio server); comfy-forge image mcp wires an agent to ComfyUI",
                 "next": "comfy-forge plan \"<request>\", then the lane command it names"})


def build_parser() -> argparse.ArgumentParser:
    p = Parser(prog="comfy-forge", description="comfy-forge agent entry point")
    p.add_argument("--version", action="store_true")
    sub = p.add_subparsers(dest="cmd")
    s = sub.add_parser("plan", help="route a request to the lane and command that fit (JSON)")
    s.add_argument("request", nargs="+")
    s = sub.add_parser("doctor", help="every lane, ready or not, and health by cause with the fix (JSON; --full for everything)")
    s.add_argument("--full", action="store_true", help="the whole report: route keywords, missing files, every checkpoint")
    s = sub.add_parser("capabilities", help="this entry point's commands and lanes (JSON)")
    s.add_argument("name", nargs="?")
    sub.add_parser("image", help="TOOLS/image-stack.ps1 <verb> [options]: generate, start, stop, merge, install, ...")
    for name, (_, text) in PY_LANES.items():
        sub.add_parser(name, help=f"{text} (TOOLS/{PY_LANES[name][0]})")
    for sp in sub.choices.values():
        sp.add_argument("--json", action="store_true", help=argparse.SUPPRESS)
    return p


def main(argv: list[str] | None = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except (AttributeError, ValueError):
        pass
    if argv[:1] in (["--version"], ["version"]):
        return emit({"ok": True, "version": version()})
    # Lane pass-through: everything after the lane name belongs to the lane tool, unparsed.
    if argv and argv[0] == "image":
        rest = argv[1:]
        if "--help" in rest or "-h" in rest:
            rest = ["--help"]
        r = _ps(rest, capture=False)
        return r if isinstance(r, int) else r.returncode
    if argv and argv[0] in IMAGE_VERBS:
        r = _ps(argv, capture=False)
        return r if isinstance(r, int) else r.returncode
    if argv and argv[0] in PY_LANES:
        env = dict(os.environ, PYTHONIOENCODING="utf-8")
        return subprocess.call([sys.executable, str(TOOLS / PY_LANES[argv[0]][0]), *argv[1:]], env=env)
    p = build_parser()
    try:
        a = p.parse_args(argv)
    except UsageError as e:
        return usage_error(str(e))
    except SystemExit as e:  # --help: argparse printed it to stdout
        return 0 if e.code in (0, None) else 2
    if a.version:
        return emit({"ok": True, "version": version()})
    if not a.cmd:
        return usage_error("a command is required")
    return {"plan": cmd_plan, "doctor": cmd_doctor, "capabilities": cmd_capabilities}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
