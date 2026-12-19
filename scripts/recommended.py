"""Prepare a pinned Windows Basalt installation. Does not start the model."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import uuid
import tomllib
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
LOCK = json.loads((ROOT / "config/recommended.lock.json").read_text("utf-8"))
BASE = ROOT / "third_party/recommended-v3"
CACHE = BASE / "cache"
RELEASE = "https://github.com/KamiTing/qwen4-local-stack/releases/download/" + LOCK["tag"]
LF = "https://raw.githubusercontent.com/yi-sudo/qwen4-langfix-basalt/" + LOCK["langfix"]
SAMPLER = ROOT / "backends/basalt/0.9.0/adaptive-v3.patch"


NATIVE = SAMPLER.with_name("langfix-v4-090.patch")


def check(path, key, expected=None):
    print("Verifying", path, flush=True)
    with path.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    if digest != (expected or LOCK["sha256"][key]):
        raise SystemExit(f"SHA256 mismatch: {path} ({digest}). Keep it separate and retry.")
    return path


def fetch(url, path, size=None, *, expected=None):
    if path.exists():
        return check(path, path.name, expected)
    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_suffix(path.suffix + ".part")
    have = part.stat().st_size if part.exists() else 0
    if size and shutil.disk_usage(path.parent).free < size - have + 1024**3:
        raise SystemExit("Not enough disk space for the model.")
    if not size or have != size:
        subprocess.run(["curl.exe", "-q", "--proto", "=https", "--proto-redir", "=https",
                        "--fail", "--location", "--retry", "3", "--continue-at", "-",
                        "--output", part, url], check=True)
    check(part, path.name, expected)
    part.rename(path)
    return path


def patch(tree, file):
    env = dict(os.environ, GIT_CEILING_DIRECTORIES=str(tree.parent))
    for key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"):
        env.pop(key, None)
    cmd = ["git", "-C", tree, "-c", "core.autocrlf=false", "apply", "--no-index", "--whitespace=nowarn"]
    for args in (["--check"], []):
        subprocess.run([*cmd, *args, file], env=env, check=True)


def prepare(source):
    tree = BASE / ("source" if source else "prebuilt")
    exe = tree / "bin/basalt.exe"
    check(SAMPLER, SAMPLER.name)
    if not tree.exists():
        src = fetch("https://codeload.github.com/jesdga95/basalt/zip/" + LOCK["basalt"],
                    CACHE / "basalt.zip")
        if source:
            native = check(NATIVE, NATIVE.name)
            probe = fetch(LF + "/langfix.bin", CACHE / "langfix.bin")
        else:
            engine = fetch(RELEASE + "/" + LOCK["engineZip"], CACHE / LOCK["engineZip"])
            data = fetch(RELEASE + "/langfix-v4.zip", CACHE / "langfix-v4.zip")
        with tempfile.TemporaryDirectory(dir=BASE) as temp:
            with ZipFile(src) as z:
                z.extractall(temp)
            stage = Path(temp) / ("basalt-" + LOCK["basalt"])
            if source:
                patch(stage, native)
                if not (stage / "src/models/qwen4exp/kernels/langfix.cu").is_file():
                    raise SystemExit("Native patch missing.")
                shutil.copyfile(probe, stage / "langfix.bin")
            else:
                with ZipFile(engine) as z:
                    z.extractall(stage / "bin")
                with ZipFile(data) as z:
                    z.extractall(stage / "langfix")
                (stage / "langfix/langfix.bin").rename(stage / "langfix.bin")
            patch(stage, SAMPLER)
            (stage / ".stack-version").write_text(LOCK["tag"], "ascii")
            stage.rename(tree)
    if (tree / ".stack-version").read_text("ascii") != LOCK["tag"]:
        raise SystemExit("Existing installation version mismatch.")
    if not (tree / "serve/reasoning_sampler.py").is_file():
        raise SystemExit("Sampler V3 missing.")
    check(tree / "langfix.bin", "langfix.bin")
    if source:
        subprocess.run(["cmd.exe", "/d", "/c", r".\scripts\Build-Engine.cmd",
                        r"third_party\recommended-v3\source"], check=True, cwd=ROOT)
    else:
        check(exe, "basalt.exe")
        check(tree / "bin/basalt-vision.exe", "basalt-vision.exe")
    version = subprocess.check_output([exe, "--version"], cwd=tree, stderr=subprocess.STDOUT)
    if b"0.9.0" not in version:
        raise SystemExit("Unexpected engine version.")
    py = BASE / "venv/Scripts/python.exe"
    if not py.exists():
        subprocess.run([sys.executable, "-m", "venv", py.parents[1]], check=True)
    # v0.9.0 pins its runtime dependencies in pyproject.toml.
    deps = tomllib.loads((tree / "pyproject.toml").read_text("utf-8"))["project"]["dependencies"]
    subprocess.run([py, "-m", "pip", "install", "--disable-pip-version-check",
                    "--only-binary=:all:", *deps], check=True)
    subprocess.run([py, "-m", "pip", "check"], check=True)
    subprocess.run([py, "-m", "compileall", "-q", tree / "serve"], check=True)
    subprocess.run([py, "-c", "import serve.handler; from serve.reasoning_sampler import AdaptiveV3"], cwd=tree, check=True)
    print("ENGINE_OK", tree, flush=True)
    return tree


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", action="store_true")
    ap.add_argument("--model", type=Path)
    ap.add_argument("--engine-only", action="store_true")
    ap.add_argument("--distro", default="Ubuntu")
    args = ap.parse_args()
    if sys.version_info[:2] != (3, 12) or sys.maxsize < 2**32:
        raise SystemExit("Use 64-bit Python 3.12.")
    if args.model and not args.model.is_file():
        raise SystemExit("ModelPath must be an existing local file.")
    tree = prepare(args.source)
    if args.engine_only:
        return
    name = LOCK["modelFile"]
    if args.model:
        model = check(args.model.resolve(), name)
    else:
        url = f"https://huggingface.co/{LOCK['modelRepo']}/resolve/{LOCK['modelRevision']}/{name}"
        model = fetch(url, ROOT / "models" / name, LOCK["modelBytes"])
    config = ROOT / "config/recommended.local.env"
    values = dict(WORKSPACE_DIR="../QwenRecommendedWorkspace", WSL_DISTRO=args.distro,
                  PROFILE="recommended", QWEN4_BACKEND="basalt", BASALT_DIR=tree,
                  BASALT_PY312_SCRIPTS=BASE / "venv/Scripts", BASALT_MODEL=model,
                  BASALT_LANGFIX=tree / "langfix.bin", BASALT_DRAFTER="mtp",
                  BASALT_RESIDENT_BUDGET_GIB=9, BASALT_POOL_WORKERS=8, BASALT_V3_MAX_CODEBLOCKS=8,
                  QWEN4_CTX_SIZE=131072, THINKING="xhigh", LLAMA_PORT=11441)
    lines = []
    for line in (ROOT / ".env.example").read_text("utf-8").splitlines():
        key = line.partition("=")[0].removeprefix("# ")
        if key in values:
            line = f"{key}={values.pop(key)}"
        elif line.startswith("#"):
            continue
        if line:
            lines.append(line)
    if values:
        raise SystemExit("Template missing settings: " + str(list(values)))
    content = ("\n".join(lines) + "\n").encode("utf-8")
    if config.exists():
        if config.read_bytes() == content:
            return
        backup = BASE / ("previous-" + uuid.uuid4().hex + ".env")
        shutil.copyfile(config, backup)
        print("Previous Recommended settings saved to", backup)
    tmp = config.with_suffix(".env.tmp")
    tmp.write_bytes(content)
    tmp.replace(config)


if __name__ == "__main__":
    main()
