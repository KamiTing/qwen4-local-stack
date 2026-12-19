"""Windows extras for Recommended. No model or desktop applications are launched."""
import argparse
import ctypes
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import tomllib
import uuid

from recommended import BASE, CACHE, LOCK, ROOT, fetch

SAMPLE = ROOT / "addons/terminal/rio.example.toml"
FACES = {"Regular": "", "Bold": " Bold", "Italic": " Italic", "BoldItalic": " Bold Italic"}
KEY = r"Software\Microsoft\Windows NT\CurrentVersion\Fonts"


def asset(name):
    url, size = LOCK["extras"][name]
    return fetch(url, CACHE / Path(url).name, size)


def write_config(path, old, new):
    if old == new:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    if old is None:
        with path.open("xb") as f:
            f.write(new)
        return
    if path.is_symlink() or path.stat().st_nlink != 1:
        raise ValueError(f"Refusing to replace a linked file: {path}")
    backup = path.with_name(f"{path.name}.{uuid.uuid4().hex}.bak")
    with backup.open("xb") as f:
        f.write(old)
    print("Backup:", backup, flush=True)
    tmp = backup.with_suffix(".tmp")
    try:
        with tmp.open("xb") as f:
            f.write(new)
        if path.read_bytes() != old:
            raise RuntimeError(f"File changed during setup. Close the editor and retry: {path}")
        tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)


def merge_rio(old):
    sample = SAMPLE.read_bytes()
    preset = tomllib.loads(sample.decode("utf-8"))
    if old is None:
        return sample
    source = old.decode("utf-8-sig")
    expected = tomllib.loads(source)

    def apply(table, defaults):
        changed = False
        for key, value in defaults.items():
            if isinstance(value, dict):
                if key not in table:
                    table[key] = {}
                if not isinstance(table[key], dict):
                    raise ValueError(f"Cannot merge Rio table {key}. Original file retained.")
                changed |= apply(table[key], value)
            elif table.get(key) != value or isinstance(table.get(key), bool) != isinstance(value, bool):
                table[key] = value
                changed = True
        return changed

    if not apply(expected, preset):
        return old
    # Load only the hash-verified pure Python wheel. Keep comments and custom entries.
    sys.path.insert(0, str(asset("tomlkit")))
    try:
        import tomlkit
    finally:
        sys.path.pop(0)
    doc = tomlkit.parse(source)
    apply(doc, preset)
    result = tomlkit.dumps(doc)
    if tomllib.loads(result) != expected:
        raise ValueError("Rio merge failed validation. Original file retained.")
    return result.encode("utf-8-sig" if old.startswith(b"\xef\xbb\xbf") else "utf-8")


def install_fonts(local):
    import winreg
    missing = {}
    for face, suffix in FACES.items():
        label = f"Sarasa Term TC{suffix} (TrueType)"
        for hive in (winreg.HKEY_CURRENT_USER, winreg.HKEY_LOCAL_MACHINE):
            try:
                with winreg.OpenKey(hive, KEY) as key:
                    value = winreg.QueryValueEx(key, label)[0]
            except FileNotFoundError:
                continue
            if (Path(os.environ["WINDIR"]) / "Fonts" / os.path.expandvars(value)).is_file():
                break
        else:
            missing[f"SarasaTermTC-{face}.ttf"] = label
    if not missing:
        print("Sarasa Term TC: found all four styles")
        return
    folder = local / "Microsoft/Windows/Fonts"
    folder.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temp:
        subprocess.run(["tar.exe", "-xf", asset("fonts"), "-C", temp, *missing], check=True)
        for name, label in missing.items():
            src, dest = Path(temp) / name, folder / name
            if dest.exists():
                if src.read_bytes() != dest.read_bytes():
                    raise FileExistsError(f"Conflicting font file, resolve manually: {dest}")
            else:
                with src.open("rb") as inp, dest.open("xb") as out:
                    shutil.copyfileobj(inp, out)
            if not ctypes.windll.gdi32.AddFontResourceW(str(dest)):
                raise RuntimeError(f"Cannot load {dest}")
            with winreg.CreateKey(winreg.HKEY_CURRENT_USER, KEY) as key:
                winreg.SetValueEx(key, label, 0, winreg.REG_SZ, str(dest))
    # Notify running applications of the user font change (WM_FONTCHANGE).
    ctypes.windll.user32.SendMessageTimeoutW(0xffff, 0x1d, 0, 0, 2, 1000, None)


def setup_rio():
    local = Path(os.environ["LOCALAPPDATA"])
    path = local / "rio/config.toml"
    old = path.read_bytes() if path.exists() else None
    new = merge_rio(old)
    exe = Path(os.environ["ProgramFiles"]) / "Rio/rio.exe"
    if not shutil.which("rio.exe") and not exe.is_file():
        rc = subprocess.run([Path(os.environ["WINDIR"]) / "System32/msiexec.exe",
                             "/i", asset("rio"), "/passive", "/norestart"]).returncode
        if rc not in (0, 3010) or not (exe.is_file() or shutil.which("rio.exe")):
            raise RuntimeError(f"Rio MSI status {rc}. Check installation or use -SkipRio.")
    install_fonts(local)
    write_config(path, old, new)
    print("RIO_OK", path, "(unchanged)" if old == new else "(restart Rio)")


def install_portable():
    dest = BASE / "comfy-0.49.0"
    launcher = Path("ComfyUI_windows_portable/run_nvidia_gpu.bat")
    if not dest.exists():
        archive = asset("comfy")
        if shutil.disk_usage(BASE).free < 12 * 1024**3:
            raise RuntimeError("Keep 12 GiB free for extracting ComfyUI.")
        with tempfile.TemporaryDirectory(dir=BASE) as temp:
            stage = Path(temp) / "portable"
            stage.mkdir()
            subprocess.run(["tar.exe", "-xf", archive, "-C", stage], check=True)
            if not (stage / launcher).is_file():
                raise RuntimeError("Unexpected ComfyUI portable layout.")
            stage.rename(dest)
    if not (dest / launcher).is_file():
        raise FileNotFoundError("Incomplete portable installation. Existing files retained.")
    print("COMFY_PORTABLE_OK", dest / launcher)
    return dest / launcher.parent / "ComfyUI"


def enable_images(path, clipboard, comfy, recipe=None):
    old = path.read_bytes()
    lines = old.decode("utf-8-sig").splitlines(keepends=True)
    indexes = {}
    values = {}
    for i, line in enumerate(lines):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        key, sep, value = line.partition("=")
        key = key.strip()
        if not sep or key in indexes:
            raise ValueError("Malformed or duplicate Recommended settings")
        indexes[key] = i
        values[key] = value.strip().strip('"').strip("'")
    extra = [x.strip() for x in values["EXTRA_FEATURES"].split(",") if x.strip()]
    disabled = {x.strip().lower() for x in values["DISABLE_FEATURES"].split(",")}
    updates = {}
    for feature, on in [("clipboard", clipboard), ("image", comfy)]:
        if on:
            if feature in disabled:
                raise ValueError(f"Remove {feature} from DISABLE_FEATURES before enabling it.")
            if feature not in extra:
                extra.append(feature)
    updates["EXTRA_FEATURES"] = ",".join(extra)
    if comfy:
        updates["IMAGE_ENGINE"] = "comfy"
        if recipe:
            updates["IMAGE_RECIPE"] = recipe
        if values.get("IMAGE_ENGINE") != "comfy":
            updates["IMAGE_SWAP"] = "0"
    for key, value in updates.items():
        if value != values[key]:
            i = indexes[key]
            lines[i] = f"{key}={value}" + lines[i][len(lines[i].rstrip("\r\n")):]
    write_config(path, old, "".join(lines).encode("utf-8-sig" if old.startswith(b"\xef\xbb\xbf") else "utf-8"))


def main():
    ap = argparse.ArgumentParser()
    for name in ("rio", "clipboard", "comfy", "portable", "image-pack", "adult", "sd-weights"):
        ap.add_argument("--" + name, action="store_true")
    ap.add_argument("--comfy-dir", type=Path)
    args = ap.parse_args()
    if args.adult and not args.image_pack:
        ap.error("--adult requires --image-pack")
    if args.image_pack and bool(args.portable) == bool(args.comfy_dir):
        ap.error("--image-pack needs exactly one of --portable or --comfy-dir")
    config = ROOT / "config/recommended.local.env"
    if (args.portable or args.comfy or args.clipboard or args.image_pack) and not config.is_file():
        raise SystemExit("No Recommended settings file found.")
    if args.rio:
        setup_rio()
    target = install_portable() if args.portable else args.comfy_dir
    recipe = None
    if args.image_pack:
        from image_pack import install_pack
        recipe = install_pack(target, args.adult)
    if args.clipboard or args.comfy or args.portable or args.image_pack:
        enable_images(config, args.clipboard, args.comfy or args.portable or args.image_pack, recipe)
    if args.sd_weights:
        from image_pack import install_sd
        install_sd()


if __name__ == "__main__":
    main()
