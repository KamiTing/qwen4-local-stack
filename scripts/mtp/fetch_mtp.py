import argparse, json, pathlib, struct, time, urllib.request

REPO = "OpenUncensored/Qwen4-35B-A3B-Uncensored"
DEFAULT_REVISION = "0b86787a3396095bc19ab2746ac58040ee53cc01"
SHARDS = [
    "model-00031-of-00033.safetensors",
    "model-00032-of-00033.safetensors",
    "model-00033-of-00033.safetensors",
]

def range_get(url, lo, hi, timeout=60):
    req = urllib.request.Request(url, headers={"Range": f"bytes={lo}-{hi}", "User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()

def inspect(revision=DEFAULT_REVISION):
    items = []
    total = 0
    for shard in SHARDS:
        url = f"https://huggingface.co/{REPO}/resolve/{revision}/{shard}"
        hlen = struct.unpack("<Q", range_get(url, 0, 7))[0]
        hdr = json.loads(range_get(url, 8, 8 + hlen - 1).decode("utf-8"))
        for k, v in hdr.items():
            if k != "__metadata__" and "mtp" in k.lower():
                lo, hi = v["data_offsets"]
                sz = hi - lo
                total += sz
                items.append({
                    "name": k,
                    "shard": shard,
                    "dtype": v["dtype"],
                    "shape": v["shape"],
                    "file_offset": 8 + hlen + lo,
                    "bytes": sz,
                })
    items.sort(key=lambda x: x["name"])
    for it in items:
        print(f"{it['name']:68s} {it['dtype']:4s} {str(it['shape']):22s} {it['bytes']/1e6:7.2f} MB")
    print(f"TOTAL: {len(items)} tensors, {total/1e9:.3f} GB")
    return items

def download(out_dir, items, revision=DEFAULT_REVISION):
    out = pathlib.Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    (out / "manifest.json").write_text(json.dumps(items, indent=2), encoding="utf-8")
    t0 = time.monotonic()
    done_bytes = 0
    total_bytes = sum(x["bytes"] for x in items)
    for i, it in enumerate(items):
        fn = out / (it["name"].replace("/", "_") + ".bin")
        if fn.exists() and fn.stat().st_size == it["bytes"]:
            done_bytes += it["bytes"]
            continue
        url = f"https://huggingface.co/{REPO}/resolve/{revision}/{it['shard']}"
        base = it["file_offset"]
        rem = it["bytes"]
        pos = 0
        CHUNK = 16 * 1024 * 1024
        tmp = fn.with_suffix(".part")
        with tmp.open("wb") as f:
            while rem > 0:
                n = min(CHUNK, rem)
                for attempt in range(5):
                    try:
                        data = range_get(url, base + pos, base + pos + n - 1, timeout=60)
                        if len(data) != n:
                            raise IOError(f"Short read {len(data)} != {n}")
                        f.write(data)
                        break
                    except Exception as e:
                        if attempt == 4:
                            raise
                        time.sleep(1.5)
                pos += n
                rem -= n
                done_bytes += n
        tmp.replace(fn)
        print(f"[{i+1:2d}/{len(items)}] {it['name']} ({it['bytes']/1e6:.2f} MB)  total={done_bytes/1e9:.2f}/{total_bytes/1e9:.2f} GB ({time.monotonic()-t0:.1f}s)", flush=True)
    print(f"ALL DOWNLOADED in {time.monotonic()-t0:.1f}s -> {out}")

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--download", action="store_true")
    ap.add_argument("--out", default="./models/mtp-raw")
    ap.add_argument("--revision", default=DEFAULT_REVISION)
    args = ap.parse_args()
    items = inspect(revision=args.revision)
    if args.download:
        download(args.out, items, revision=args.revision)

if __name__ == "__main__":
    main()
