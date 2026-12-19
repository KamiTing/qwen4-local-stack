"""Offline contract test. Optionally check an installed Recommended engine tree."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy
from types import SimpleNamespace

root = Path(__file__).resolve().parents[1]
lock = json.loads((root / "config/recommended.lock.json").read_text("utf-8"))
patch = root / "backends/basalt/0.9.0/adaptive-v3.patch"
assert hashlib.sha256(patch.read_bytes()).hexdigest() == lock["sha256"][patch.name]
native = patch.with_name("langfix-v4-090.patch")
assert hashlib.sha256(native.read_bytes()).hexdigest() == lock["sha256"][native.name]
assert lock["modelBytes"] == 46176597911
assert all(len(bytes.fromhex(h)) == 32 for h in lock["sha256"].values())
assert lock["modelFile"] in lock["sha256"] and lock["engineZip"] in lock["sha256"]
model = json.loads((root / "config/models.json").read_text("utf-8"))["providers"]["llamacpp"]["models"][0]
assert model["id"] == "qwen4-mtp:128k" and model["contextWindow"] == 131072
assert model["samplingParamsByThinkingLevel"]["xhigh"] == {
    "temperature": 1.0, "top_p": 0.95, "reasoning_effort": "xhigh"
}
parser = argparse.ArgumentParser()
parser.add_argument("--tree", type=Path)
tree = parser.parse_args().tree
if tree:
    for binary in ("basalt.exe", "basalt-vision.exe"):
        assert (tree / "bin" / binary).is_file()
    assert hashlib.sha256((tree / "langfix.bin").read_bytes()).hexdigest() == lock["sha256"]["langfix.bin"]
    impl = runpy.run_path(str(tree / "serve/reasoning_sampler.py"))
    s = impl["AdaptiveV3"]()
    enabled = impl["enabled"]
    assert enabled({"reasoning_effort": "xhigh"}, True, "qwen4")
    assert not enabled({"reasoning_effort": "high"}, True, "qwen4")
    base = {"temperature": 1.0, "top_p": 0.95}
    assert s.sampling(base) is base
    actions = [v for i in range(88) if (v := s.observe(i % 6, "reasoning", "reasoning", [], True))]
    assert actions == ["mild", "strong", "close"]
    s.clear()
    for i in range(1800):
        event = SimpleNamespace(kind="content", text=f"row {i}: {i*i}\\n")
        assert s.observe(i, "content", "content", [event], True) is None
    assert len(s.text) <= 768
    for i in range(8):
        action = s.observe(1, "content", "content", [SimpleNamespace(kind="content", text="check.")], True)
    assert action == "mild"
    print("PASS native files, probe digest and Sampler V3 transitions")
print("PASS Recommended pins and xhigh defaults")
