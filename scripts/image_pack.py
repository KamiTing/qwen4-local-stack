"""Install optional Qwen image assets without redistributing weights or private workflows."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

from recommended import BASE, ROOT, fetch
from image.comfy import graph, select_recipe

LOCK = json.loads((ROOT / "config/image-pack.lock.json").read_text("utf-8"))


def acquire(folder, files):
    folder.mkdir(parents=True, exist_ok=True)
    needed = 0
    for asset in files.values():
        path = folder / asset["path"]
        part = path.with_suffix(path.suffix + ".part")
        if not path.resolve().is_relative_to(folder.resolve()) or part.is_symlink():
            raise ValueError(f"Refusing a redirected model path: {path}")
        if path.exists():
            if path.stat().st_size != asset["bytes"]:
                raise ValueError(f"Unexpected existing file. Keep it separate before retrying: {path}")
        else:
            if part.exists() and (part.stat().st_nlink != 1 or part.stat().st_size > asset["bytes"]):
                raise ValueError(f"Check incomplete download: {part}")
            needed += asset["bytes"] - (part.stat().st_size if part.exists() else 0)
    if shutil.disk_usage(folder).free < needed + 1024**3:
        raise OSError(f"Need {needed} more bytes plus 1 GiB free at {folder}")
    failures = []
    for alias, asset in files.items():
        path = folder / asset["path"]
        print(f"{alias}: {path.name}", flush=True)
        try:
            fetch(asset["url"], path, asset["bytes"], expected=asset["sha256"])
        except subprocess.CalledProcessError:
            failures.append(f"{asset['url']} -> {path}")
    if failures:
        raise SystemExit("Download failed. For gated files, sign in at the source and save as shown, then rerun:\n"
                         + "\n".join(failures))


def export_presets(recipe):
    outputs = {"recipe.json": recipe}
    for name in ("standard", "turbo", "edit", "pose"):
        selected = select_recipe(recipe, {"workflow": name})
        refs = {"edit": ["input.png"], "pose": ["input.png", "pose.png"]}.get(name, [])
        outputs[f"{name}.api.json"] = graph(
            selected, "A ceramic teapot on a wooden table" if not refs else "Preserve the subject and apply the reference",
            1024, 1024, 42, selected["steps"], refs)
    data = {key: (json.dumps(value, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
            for key, value in outputs.items()}
    tag = hashlib.sha256(b"".join(data.values())).hexdigest()[:16]
    dest = BASE / "image-pack" / tag
    dest.mkdir(parents=True, exist_ok=True)
    for name, content in data.items():
        path = dest / name
        if path.exists():
            if path.read_bytes() != content:
                raise ValueError(f"Edited preset retained. Move it aside and retry: {path}")
        else:
            with path.open("xb") as f:
                f.write(content)
    print("IMAGE_PACK_OK", dest)
    return "./" + (dest / "recipe.json").relative_to(ROOT).as_posix()


def install_pack(comfy_dir, adult=False):
    if not (comfy_dir / "main.py").is_file() or not (comfy_dir / "models").is_dir():
        raise ValueError("Expected a ComfyUI directory containing main.py and models/")
    groups = {"core", "adult"} if adult else {"core"}
    files = {k: v for k, v in LOCK.items() if v["group"] in groups}
    acquire(comfy_dir / "models", files)
    recipe = {key: Path(files[key]["path"]).name for key in ("unet", "clip", "vae")}
    recipe.update(adapters={k: Path(v["path"]).name for k, v in files.items() if v["path"].startswith("loras/")},
                  cfg=1.0, strength=1.0, default_workflow="turbo")
    return export_presets(recipe)


def install_sd():
    acquire(ROOT / "models/image/qwen-image-2.1", {k: v for k, v in LOCK.items() if v["group"] == "sd"})
    print("SD_WEIGHTS_OK (sd-cli executable and backend settings are separate)")
