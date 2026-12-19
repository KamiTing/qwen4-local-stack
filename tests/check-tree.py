"""Local check of tracked source, examples, links and build scripts. No model."""
from pathlib import Path
import json
import os
import re
import subprocess
import sys

base = Path(__file__).resolve().parents[1]
os.chdir(base)
paths = set(subprocess.check_output(["git", "ls-files", "-z"]).decode().strip("\0").split("\0"))
for name in sorted(paths):
    p = Path(name)
    assert not p.is_symlink() and p.stat().st_size < 1024 * 1024, name
    assert not set(p.parts) & {"sessions", ".pi-lite", "backups", "node_modules", ".env"}, name
    assert p.suffix not in {".gguf", ".safetensors", ".basalt", ".bin", ".exe", ".sqlite3", ".log", ".pem"}, name
    source = p.read_text("utf-8-sig")
    if p.suffix in (".mjs", ".cjs"):
        subprocess.run(["node", "--check", name], check=True)
    if p.suffix == ".json":
        json.loads(source)
    if p.suffix == ".py":
        compile(source, name, "exec")
    if p.suffix == ".sh":
        assert b"\r" not in p.read_bytes(), name
        if os.name == "posix":
            subprocess.run(["bash", "-n", name], check=True)
    if p.suffix == ".md":
        for link in re.findall(r"\]\(([^)]+)\)", source):
            file = link.split("#")[0]
            if not file or "://" in file:
                continue
            assert (p.parent / file).resolve().relative_to(base).as_posix() in paths, (name, link)

sys.path.insert(0, str(base / "scripts/image"))
from comfy import graph
recipe = json.loads(Path("recipes/lora/qwen21.json").read_text("utf8"))
recipe["loras"] = ["first.safetensors", "second.safetensors"]
flow = graph(recipe, "test", 512, 512, 1, 5)
assert flow["21"]["inputs"]["model"] == ["20",0]
assert flow["6"]["inputs"]["model"] == ["21",0]
print(f"PASS {len(paths)} tracked files, syntax, local links and LoRA chain")
