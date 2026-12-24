#!/usr/bin/python3
"""Offline checks for a clean checkout or an unpacked source distribution."""
import ast
import json
import os
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parent.parent
os.chdir(root)


def read(name):
    return Path(name).read_text(encoding="utf-8")


def require(condition, message):
    if not condition:
        sys.exit(message)


manifest = json.loads(read("plugin/.codex-plugin/plugin.json"))
marketplace = json.loads(read(".agents/plugins/marketplace.json"))
version = manifest["version"]
require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version), "Invalid release version")
entry, = marketplace["plugins"]
require(entry["name"] == manifest["name"] == "codex-reset-guard", "Plugin name mismatch")
require(entry["source"] == {"source": "local", "path": "./plugin"}, "Unexpected plugin path")
skill = Path(entry["source"]["path"]) / manifest["skills"] / "reset-guard/SKILL.md"
require(read(skill).startswith("---\nname: reset-guard\ndescription: "), "Missing Skill front matter")
for path, template in [
    ("plugin/launch.sh", "<key>CFBundleShortVersionString</key><string>{}</string>"),
    ("plugin/Sources/Control.swift", 'fields["serviceVersion"] = "{}"'),
    ("plugin/Sources/Client.swift", '"version":"{}"'),
    ("CHANGELOG.md", "## {}"),
]:
    require(template.format(version) in read(path), f"{path} disagrees with {version}")

require(read("LICENSE").startswith("MIT License\n"), "Missing MIT license")
for path in ["README.md", "README.en.md", "docs/guide.zh-CN.md"]:
    command = f'codex plugin add {manifest["name"]}@{marketplace["name"]}'
    require(command in read(path), f"Incorrect plugin installation command in {path}")

for directory in [".", "docs", ".github", "plugin/skills/reset-guard"]:
    for doc in Path(directory).glob("*.md"):
        for target in re.findall(r'\]\(([^)]+)\)|<img\s+src="([^"]+)"', read(doc)):
            link = (target[0] or target[1]).split("#", 1)[0]
            if not link or link.startswith(("https://", "http://")):
                continue
            dest = (doc.parent / link).resolve()
            require(root in dest.parents and dest.exists(), f"Broken link in {doc}: {link}")

cli = Path("plugin/codex-guard")
ast.parse(read(cli))
require(os.access(cli, os.X_OK), "CLI lost its execute permission")
for folder in ["plugin", "tests", "scripts"]:
    for script in Path(folder).glob("*.sh"):
        require(os.access(script, os.X_OK), f"Missing execute permission on {script}")
        subprocess.run(["/bin/bash", "-n", str(script)], check=True)
print(f"PASS — plugin {version}, Skill, license, local links, shell and Python syntax")
