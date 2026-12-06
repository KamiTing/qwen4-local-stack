import argparse
import concurrent.futures
import hashlib
import json
import pathlib
import shutil
import threading
import time
import urllib.request

MMPROJ_FILENAME = "mmproj-Qwen4-35B-A3B-Uncensored-BF16.gguf"
MMPROJ_URL = (
    "https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF/resolve/"
    "81a0b3d826fcfb27cdc3a04ee91df94218a451d7/mmproj-Qwen4-35B-A3B-Uncensored-BF16.gguf"
)


def download_resumable(url, dest, expected_size=None, expected_sha256=None, workers=8):
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        print(f"[SKIP] Already exists: {dest}")
        return

    if expected_size is None:
        req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=30) as r:
            expected_size = int(r.headers["Content-Length"])

    part = dest.with_suffix(dest.suffix + ".partial")
    checkpoint = dest.with_suffix(dest.suffix + ".state.json")
    block = 32 * 1024 * 1024

    if checkpoint.exists() and part.exists():
        state = json.loads(checkpoint.read_text(encoding="utf-8"))
        assert state["url"] == url
    else:
        assert shutil.disk_usage(dest.parent).free > expected_size + 4 * 1024**3, "Insufficient disk space"
        state = {"url": url, "size": expected_size, "done": []}
        with part.open("wb") as f:
            f.truncate(expected_size)
        checkpoint.write_text(json.dumps(state), encoding="utf-8")

    done = set(state["done"])
    lock = threading.Lock()
    progress = sum(min(block, expected_size - i * block) for i in done)
    started = time.monotonic()
    initial = progress
    last_print = started

    def get_chunk(i):
        nonlocal progress
        lo = i * block
        hi = min(expected_size, lo + block) - 1
        pos = lo
        for attempt in range(10):
            try:
                req = urllib.request.Request(
                    url,
                    headers={"User-Agent": "Mozilla/5.0", "Range": f"bytes={pos}-{hi}"},
                )
                with urllib.request.urlopen(req, timeout=30) as r, part.open("r+b", buffering=0) as f:
                    assert r.status == 206, f"Expected 206, got {r.status}"
                    f.seek(pos)
                    while pos <= hi:
                        buf = r.read(min(1024 * 1024, hi - pos + 1))
                        if not buf:
                            raise IOError("Truncated response")
                        f.write(buf)
                        pos += len(buf)
                        with lock:
                            progress += len(buf)
                return i
            except Exception as e:
                if pos > hi:
                    return i
                if attempt == 9:
                    raise
                print(f"[retry] chunk {i} attempt {attempt + 1}: {str(e)[:100]}", flush=True)
                time.sleep(1.5)

    n_chunks = (expected_size + block - 1) // block
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        futures = {pool.submit(get_chunk, i) for i in range(n_chunks) if i not in done}
        while futures:
            finished, futures = concurrent.futures.wait(
                futures, timeout=15, return_when=concurrent.futures.FIRST_COMPLETED
            )
            for f in finished:
                done.add(f.result())
                state["done"] = sorted(done)
            if finished:
                tmp = checkpoint.with_suffix(".tmp")
                tmp.write_text(json.dumps(state), encoding="utf-8")
                tmp.replace(checkpoint)
            now = time.monotonic()
            if now - last_print >= 15:
                speed = (progress - initial) / 2**20 / max(1.0, now - started)
                print(
                    f"[{dest.name}] {progress / 2**30:.2f}/{expected_size / 2**30:.2f} GiB "
                    f"({progress / expected_size * 100:.1f}%, {speed:.1f} MiB/s)",
                    flush=True,
                )
                last_print = now

    if expected_sha256:
        print(f"Verifying SHA-256 for {dest.name}...", flush=True)
        h = hashlib.sha256()
        with part.open("rb") as f:
            while b := f.read(8 * 1024 * 1024):
                h.update(b)
        actual = h.hexdigest()
        assert actual == expected_sha256, f"SHA256 mismatch: expected {expected_sha256}, got {actual}"
        print(f"[OK] SHA-256 verified: {actual}")

    part.replace(dest)
    checkpoint.unlink(missing_ok=True)
    print(f"[DONE] {dest}")


def main():
    ap = argparse.ArgumentParser(description="Download Qwen4-35B-A3B-Uncensored Q4_K_M GGUF (and optional mmproj).")
    ap.add_argument("--out", default="./models", help="Output directory for GGUF files (default: ./models)")
    ap.add_argument(
        "--source",
        default=str(pathlib.Path(__file__).with_name("source.json")),
        help="Path to source.json metadata",
    )
    ap.add_argument("--with-mmproj", action="store_true", help="Also download BF16 mmproj for image input")
    ap.add_argument("--workers", type=int, default=8, help="Parallel range workers (default: 8)")
    args = ap.parse_args()

    out_dir = pathlib.Path(args.out)
    meta = json.loads(pathlib.Path(args.source).read_text(encoding="utf-8"))
    download_resumable(
        url=meta["download_url"],
        dest=out_dir / meta["file"]["rfilename"],
        expected_size=meta["file"]["size"],
        expected_sha256=meta["file"]["lfs"]["sha256"],
        workers=args.workers,
    )
    if args.with_mmproj:
        download_resumable(
            url=MMPROJ_URL,
            dest=out_dir / MMPROJ_FILENAME,
            workers=min(4, args.workers),
        )


if __name__ == "__main__":
    main()
