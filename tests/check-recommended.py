"""Offline contract test. Optionally check an installed Recommended engine tree."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy
from types import SimpleNamespace

root = Path(__file__).resolve().parents[1]
lock = json.loads((root / "config/recommended.lock.json").read_text("utf-8"))
patch = root / "backends/basalt/0.7.1/sampler-v2.patch"
assert hashlib.sha256(patch.read_bytes()).hexdigest() == lock["sha256"][patch.name]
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
    s = impl["AdaptiveReasoningSampler"]()
    base = {"temperature": 1.0, "top_p": 0.95}
    for i in range(100):
        s.observe(i)
    assert s.intervene(100) is None and s.effective_sampling(base) == base
    for i, action in enumerate(("mild", "strong", "close"), start=1):
        for _ in range(40):
            s.observe(123)
        assert s.intervene(100 + 40 * i) == action
    guard = impl["EarlyAnswerGuard"]()
    guard.append(SimpleNamespace(text="abc" * 24))
    assert guard.repeats()
    print("PASS native files, probe digest and Sampler V2 transitions")
print("PASS Recommended pins and xhigh defaults")
