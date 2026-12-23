"""Agent contract: the checks every forge CLI and its MCP bridge must pass.

Shared shape across forges. This forge has two entries and both are held to it:
  - the PATH command `comfy-forge`, which runs the launcher uabs-companion.json names
    (TOOLS/image-stack.ps1); that is what an agent on this PC actually calls
  - the repo-root `comfy-forge.cmd` -> TOOLS/comfy_forge.py, used by forge_mcp.py
The launcher is read from uabs-companion.json, so a retargeted shim is tested as it
ships. Runs under unittest and pytest, standard library only.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PYTHONPATH = []
BRIDGE = ROOT / "forge_mcp.py"
CEILING = 8 * 1024  # bytes: the fleet bound for a default listing


def _launcher() -> str:
    entry = json.loads((ROOT / "uabs-companion.json").read_text(encoding="utf-8"))["entry"]
    return next(x["launcher"] for x in entry["launch"] if x["name"] == "comfy-forge")


def _bases() -> dict[str, list[str]]:
    bases = {"comfy_forge.py": [sys.executable, "TOOLS/comfy_forge.py"]}
    shell = shutil.which("powershell") or shutil.which("pwsh")
    if shell:
        bases["PATH comfy-forge"] = [shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", _launcher()]
    return bases


BASES = _bases()


def cli(base: list[str], *args: str, timeout: float = 180) -> subprocess.CompletedProcess:
    env = dict(os.environ, PYTHONIOENCODING="utf-8")
    if PYTHONPATH:
        env["PYTHONPATH"] = os.pathsep.join([str(ROOT / p) for p in PYTHONPATH] + [env.get("PYTHONPATH", "")])
    return subprocess.run([*base, *args], cwd=ROOT, env=env, capture_output=True, text=True,
                          encoding="utf-8", errors="replace", timeout=timeout, stdin=subprocess.DEVNULL)


class AgentContract(unittest.TestCase):
    def test_launcher_is_the_powershell_cli(self):
        self.assertEqual(_launcher(), "TOOLS/image-stack.ps1")
        self.assertIn("PATH comfy-forge", BASES, "PowerShell is needed to test the PATH command")

    def test_version_exits_zero(self):
        for name, base in BASES.items():
            r = cli(base, "--version")
            self.assertEqual(r.returncode, 0, f"{name}: {r.stdout}{r.stderr}")
            self.assertRegex(r.stdout, r"\d+\.\d+\.\d+")

    def test_listings_and_plan_are_bounded_compact_json(self):
        for name, base in BASES.items():
            for args in (("capabilities", "--json"), ("plan", "make a sprite", "--json"), ("doctor", "--json")):
                r = cli(base, *args)
                self.assertEqual(r.returncode, 0, f"{name} {args}\n{r.stdout}\n{r.stderr}")
                doc = json.loads(r.stdout)  # the whole of stdout is one JSON document
                self.assertIsInstance(doc, dict)
                size = len(r.stdout.encode("utf-8"))
                self.assertLess(size, CEILING, f"{name} {args} printed {size} bytes")
                self.assertEqual(r.stdout.strip().count("\n"), 0, f"{name} {args}: JSON is not compact")
                if args[0] == "plan":
                    self.assertTrue(doc.get("ok"), doc)
                    self.assertEqual(doc["routes"][0]["lane"], "image", f"{name}: {doc}")

    def test_full_listing_is_behind_a_flag(self):
        base = BASES.get("PATH comfy-forge")
        if not base:
            self.skipTest("no PowerShell")
        brief = json.loads(cli(base, "capabilities").stdout)
        full = json.loads(cli(base, "capabilities", "--full").stdout)
        self.assertNotIn("keywords", brief["lanes"]["image"])
        self.assertTrue(full["lanes"]["image"]["keywords"])
        self.assertIn("full", brief)

    def test_unknown_command_is_a_usage_envelope(self):
        for name, base in BASES.items():
            for args in (("no-such-command-xyz", "--json"), ("plan", "--json")):
                r = cli(base, *args)
                self.assertEqual(r.returncode, 2, f"{name} {args}\n{r.stdout}\n{r.stderr}")
                self.assertEqual(r.stderr, "", f"{name} {args}: stderr must stay empty")
                doc = json.loads(r.stdout)
                self.assertIs(doc["ok"], False)
                for key in ("error", "fix", "next"):
                    self.assertTrue(doc.get(key), f"{name} {args}: no {key!r} in {doc}")
                # `next` is the one command to run, naming its subcommand, not the whole listing.
                self.assertRegex(doc["next"], r"^comfy-forge(\.cmd)? plan ", f"{name} {args}: {doc}")

    def test_a_mistyped_lane_gets_a_command_that_works(self):
        for name, base in BASES.items():
            r = cli(base, "workflwo", "--json")
            if "workflow --help" in r.stdout:
                self.assertEqual(cli(base, "workflow", "--help").returncode, 0, name)
            else:
                self.assertNotIn("workflow -Json", r.stdout, name)

    @unittest.skipUnless(BRIDGE.is_file(), "this forge ships its own MCP server")
    def test_mcp_bridge_stdio_handshake(self):
        msgs = [{"jsonrpc": "2.0", "id": 1, "method": "initialize",
                 "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "0"}}},
                {"jsonrpc": "2.0", "method": "notifications/initialized"},
                {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
                {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "x_capabilities", "arguments": {}}},
                {"jsonrpc": "2.0", "id": 4, "method": "no/such"}]
        feed = "".join(json.dumps(m) + "\n" for m in msgs)
        env = dict(os.environ, PYTHONPATH=os.pathsep.join([str(ROOT / x) for x in PYTHONPATH] + [os.environ.get("PYTHONPATH", "")]))
        r = subprocess.run([sys.executable, str(BRIDGE)], input=feed, capture_output=True, text=True,
                           encoding="utf-8", timeout=240, cwd=ROOT, env=env)
        replies = {m["id"]: m for m in map(json.loads, r.stdout.splitlines())}
        init = replies[1]["result"]
        self.assertEqual(init["protocolVersion"], "2025-06-18")
        tid = init["serverInfo"]["name"]
        names = [t["name"] for t in replies[2]["result"]["tools"]]
        for k in ("plan", "capabilities", "doctor", "run"):  # a richer server may add tools; these four are the contract
            self.assertIn(f"{tid}_{k}", names)
        self.assertIn("error", replies[3])  # wrong prefix is refused, not guessed
        self.assertEqual(replies[4]["error"]["code"], -32601)
        call = {"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": f"{tid}_capabilities", "arguments": {}}}
        r = subprocess.run([sys.executable, str(BRIDGE)], input=json.dumps(call) + "\n", capture_output=True,
                           text=True, encoding="utf-8", timeout=240, cwd=ROOT, env=env)
        res = json.loads(r.stdout)["result"]
        self.assertFalse(res["isError"], res)
        self.assertTrue(res["structuredContent"]["commands"])


if __name__ == "__main__":
    unittest.main()
