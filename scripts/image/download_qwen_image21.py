import argparse, pathlib, time, urllib.request

FILES = [
    ("qwen_image_2.1_vae_bf16.safetensors", "https://huggingface.co/Comfy-Org/Qwen-Image-2.1/resolve/main/vae/qwen_image_2.1_vae_bf16.safetensors"),
    ("Qwen-Image-2.1-Turbo-Uncensored-AD-Q4_K.gguf", "https://huggingface.co/AtomicChat/Qwen-Image-2.1-Turbo-Uncensored-GGUF/resolve/main/Qwen-Image-2.1-Turbo-Uncensored-AD-Q4_K.gguf"),
    ("qwen-image-2.1-turbo-Q8_0.gguf", "https://huggingface.co/unsloth/Qwen-Image-2.1-Turbo-GGUF/resolve/main/qwen-image-2.1-turbo-Q8_0.gguf"),
]

def download_one(out_dir, name, url):
    dst = out_dir / name
    req_head = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req_head, timeout=30) as r:
        total = int(r.headers.get("Content-Length", "0"))
    if dst.exists() and total > 0 and dst.stat().st_size == total:
        print(f"[SKIP] {name} already complete ({total/1e9:.2f} GB)", flush=True)
        return
    part = dst.with_suffix(dst.suffix + ".part")
    pos = part.stat().st_size if part.exists() else 0
    t0 = time.monotonic()
    last_print = t0
    while pos < total:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0", "Range": f"bytes={pos}-{total-1}"})
        try:
            with urllib.request.urlopen(req, timeout=60) as r, part.open("ab") as f:
                while True:
                    chunk = r.read(4 * 1024 * 1024)
                    if not chunk:
                        break
                    f.write(chunk)
                    pos += len(chunk)
                    now = time.monotonic()
                    if now - last_print >= 10:
                        pct = pos / max(1, total) * 100
                        mbps = pos / max(1e-3, now - t0) / 1e6
                        print(f"[{name}] {pos/1e9:.2f}/{total/1e9:.2f} GB ({pct:.1f}%, {mbps:.1f} MB/s)", flush=True)
                        last_print = now
        except Exception as e:
            print(f"[{name}] retry at {pos}: {e}", flush=True)
            time.sleep(2)
    part.replace(dst)
    print(f"[DONE] {name} ({dst.stat().st_size/1e9:.2f} GB) in {time.monotonic()-t0:.1f}s", flush=True)

if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Download Qwen-Image-2.1 Turbo GGUF & VAE.")
    ap.add_argument("--out", default="./models/image/qwen-image-2.1", help="Output directory")
    args = ap.parse_args()
    out_dir = pathlib.Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, url in FILES:
        download_one(out_dir, name, url)
    print("ALL_QWEN_IMAGE_21_READY", flush=True)
