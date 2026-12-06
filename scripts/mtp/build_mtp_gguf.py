import argparse, json, pathlib, struct, time
import numpy as np

GGUF_TYPE_FMT = {
    0: "B", 1: "b", 2: "H", 3: "h",
    4: "I", 5: "i", 6: "f", 7: "?",
    10: "Q", 11: "q", 12: "d",
}
GGML_TYPE_F32  = 0
GGML_TYPE_BF16 = 30

def read_exact(f, n):
    b = f.read(n)
    if len(b) != n:
        raise EOFError(f"Expected {n} bytes, got {len(b)}")
    return b

def read_u32(f): return struct.unpack("<I", read_exact(f, 4))[0]
def read_u64(f): return struct.unpack("<Q", read_exact(f, 8))[0]
def read_str(f): return read_exact(f, read_u64(f)).decode("utf-8")
def align_up(x, a): return ((x + a - 1) // a) * a

def read_kv_raw(f, vtype):
    if vtype in GGUF_TYPE_FMT:
        sz = struct.calcsize("<" + GGUF_TYPE_FMT[vtype])
        raw = read_exact(f, sz)
        val = struct.unpack("<" + GGUF_TYPE_FMT[vtype], raw)[0]
        return raw, val
    if vtype == 8:
        n_raw = read_exact(f, 8)
        n = struct.unpack("<Q", n_raw)[0]
        s_raw = read_exact(f, n)
        return n_raw + s_raw, s_raw.decode("utf-8")
    if vtype == 9:
        sub_raw = read_exact(f, 4)
        cnt_raw = read_exact(f, 8)
        sub = struct.unpack("<I", sub_raw)[0]
        cnt = struct.unpack("<Q", cnt_raw)[0]
        chunks = [sub_raw, cnt_raw]
        vals = []
        for _ in range(cnt):
            r, v = read_kv_raw(f, sub)
            chunks.append(r)
            vals.append(v)
        return b"".join(chunks), (sub, vals)
    raise ValueError(f"Unsupported GGUF metadata type {vtype}")

def bf16_bytes_to_f32(raw_bytes, shape):
    u16 = np.frombuffer(raw_bytes, dtype=np.uint16).reshape(shape)
    u32 = u16.astype(np.uint32) << 16
    return u32.view(np.float32)

def load_raw_bf16(raw_dir, manifest_map, name):
    it = manifest_map[name]
    p = pathlib.Path(raw_dir) / (name.replace("/", "_") + ".bin")
    b = p.read_bytes()
    assert len(b) == it["bytes"], f"Size mismatch for {name}: {len(b)} != {it['bytes']}"
    return np.frombuffer(b, dtype=np.uint16).reshape(it["shape"])

def load_norm_f32_plus1(raw_dir, manifest_map, name):
    it = manifest_map[name]
    p = pathlib.Path(raw_dir) / (name.replace("/", "_") + ".bin")
    arr = bf16_bytes_to_f32(p.read_bytes(), it["shape"]) + 1.0
    return np.ascontiguousarray(arr, dtype=np.float32)

def pack_kv(key, vtype, raw_val):
    kb = key.encode("utf-8")
    return struct.pack("<Q", len(kb)) + kb + struct.pack("<I", vtype) + raw_val

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src-gguf", required=True)
    ap.add_argument("--raw-dir", default="./models/mtp-raw")
    ap.add_argument("--dst-gguf", required=True)
    args = ap.parse_args()

    raw_dir = pathlib.Path(args.raw_dir)
    manifest = json.loads((raw_dir / "manifest.json").read_text(encoding="utf-8"))
    mmap = {it["name"]: it for it in manifest}

    # Build all blk.40.* tensors in (gguf_name, ggml_type, ggml_dims, raw_bytes)
    # Note: numpy row-major shape (d_outer, ..., d_inner) -> GGML dims [d_inner, ..., d_outer]
    mtp_tensors = []
    def add_bf16(gname, arr_u16):
        arr_u16 = np.ascontiguousarray(arr_u16, dtype=np.uint16)
        ggml_dims = list(reversed(arr_u16.shape))
        mtp_tensors.append((gname, GGML_TYPE_BF16, ggml_dims, arr_u16.tobytes()))
    def add_f32(gname, arr_f32):
        arr_f32 = np.ascontiguousarray(arr_f32, dtype=np.float32)
        ggml_dims = list(reversed(arr_f32.shape))
        mtp_tensors.append((gname, GGML_TYPE_F32, ggml_dims, arr_f32.tobytes()))

    il = 40
    # 1. NextN projections & norms
    fc_e = load_raw_bf16(raw_dir, mmap, "mtp.fc_embedding.weight")      # [2048, 2048]
    fc_h = load_raw_bf16(raw_dir, mmap, "mtp.fc_hidden.weight")         # [2048, 2048]
    eh   = np.concatenate([fc_e, fc_h], axis=1)                         # [2048, 4096] -> GGML {4096, 2048}
    add_bf16(f"blk.{il}.nextn.eh_proj.weight", eh)
    add_f32(f"blk.{il}.nextn.enorm.weight", load_norm_f32_plus1(raw_dir, mmap, "mtp.pre_fc_norm_embedding.weight"))
    add_f32(f"blk.{il}.nextn.hnorm.weight", load_norm_f32_plus1(raw_dir, mmap, "mtp.pre_fc_norm_hidden.weight"))
    add_f32(f"blk.{il}.nextn.hc_head_norm.weight", load_norm_f32_plus1(raw_dir, mmap, "mtp.hyper_connection_mixer.hc_norm.weight"))
    add_bf16(f"blk.{il}.nextn.hc_head_down.weight", load_raw_bf16(raw_dir, mmap, "mtp.hyper_connection_mixer.input_mix_weight_down.weight"))
    add_bf16(f"blk.{il}.nextn.hc_head_up.weight",   load_raw_bf16(raw_dir, mmap, "mtp.hyper_connection_mixer.input_mix_weight_up.weight"))

    # 2. Hyper-connections (merged down_inject: [256+4, 8192] -> GGML {8192, 260})
    add_f32(f"blk.{il}.hc_attn_norm.weight", load_norm_f32_plus1(raw_dir, mmap, "mtp.layers.0.attn_hyper_connection.hc_norm.weight"))
    add_bf16(f"blk.{il}.hc_attn_up.weight",  load_raw_bf16(raw_dir, mmap, "mtp.layers.0.attn_hyper_connection.input_mix_weight_up.weight"))
    hc_ad = load_raw_bf16(raw_dir, mmap, "mtp.layers.0.attn_hyper_connection.input_mix_weight_down.weight")
    hc_ai = load_raw_bf16(raw_dir, mmap, "mtp.layers.0.attn_hyper_connection.block_inject_weight.weight")
    add_bf16(f"blk.{il}.hc_attn_down_inject.weight", np.concatenate([hc_ad, hc_ai], axis=0))

    add_f32(f"blk.{il}.hc_ffn_norm.weight", load_norm_f32_plus1(raw_dir, mmap, "mtp.layers.0.mlp_hyper_connection.hc_norm.weight"))
    add_bf16(f"blk.{il}.hc_ffn_up.weight",  load_raw_bf16(raw_dir, mmap, "mtp.layers.0.mlp_hyper_connection.input_mix_weight_up.weight"))
    hc_fd = load_raw_bf16(raw_dir, mmap, "mtp.layers.0.mlp_hyper_connection.input_mix_weight_down.weight")
    hc_fi = load_raw_bf16(raw_dir, mmap, "mtp.layers.0.mlp_hyper_connection.block_inject_weight.weight")
    add_bf16(f"blk.{il}.hc_ffn_down_inject.weight", np.concatenate([hc_fd, hc_fi], axis=0))

    # 3. Full attention + QSA indexer
    add_bf16(f"blk.{il}.attn_q.weight",      load_raw_bf16(raw_dir, mmap, "mtp.layers.0.self_attn.q_proj.weight"))
    add_bf16(f"blk.{il}.attn_k.weight",      load_raw_bf16(raw_dir, mmap, "mtp.layers.0.self_attn.k_proj.weight"))
    add_bf16(f"blk.{il}.attn_v.weight",      load_raw_bf16(raw_dir, mmap, "mtp.layers.0.self_attn.v_proj.weight"))
    add_bf16(f"blk.{il}.attn_output.weight", load_raw_bf16(raw_dir, mmap, "mtp.layers.0.self_attn.o_proj.weight"))
    add_f32(f"blk.{il}.attn_q_norm.weight",  load_norm_f32_plus1(raw_dir, mmap, "mtp.layers.0.self_attn.q_norm.weight"))
    add_f32(f"blk.{il}.attn_k_norm.weight",  load_norm_f32_plus1(raw_dir, mmap, "mtp.layers.0.self_attn.k_norm.weight"))

    idx_qk = load_raw_bf16(raw_dir, mmap, "mtp.layers.0.self_attn.indexer.index_qk_proj.weight") # [640, 2048]
    add_bf16(f"blk.{il}.indexer.q_proj.weight", idx_qk[:512])
    add_bf16(f"blk.{il}.indexer.k_proj.weight", idx_qk[512:])
    add_f32(f"blk.{il}.indexer.q_norm.weight", load_norm_f32_plus1(raw_dir, mmap, "mtp.layers.0.self_attn.indexer.q_layernorm.weight"))
    add_f32(f"blk.{il}.indexer.k_norm.weight", load_norm_f32_plus1(raw_dir, mmap, "mtp.layers.0.self_attn.indexer.k_layernorm.weight"))

    # 4. MoE + shared expert
    gate_up = load_raw_bf16(raw_dir, mmap, "mtp.layers.0.mlp.experts.gate_up_proj") # [256, 1024, 2048]
    add_bf16(f"blk.{il}.ffn_gate_exps.weight", gate_up[:, :512, :])
    add_bf16(f"blk.{il}.ffn_up_exps.weight",   gate_up[:, 512:, :])
    add_bf16(f"blk.{il}.ffn_down_exps.weight", load_raw_bf16(raw_dir, mmap, "mtp.layers.0.mlp.experts.down_proj"))
    # Router weight in F32 (matches blk.0..39)
    gate_inp = bf16_bytes_to_f32((raw_dir / "mtp.layers.0.mlp.gate.weight.bin").read_bytes(), (256, 2048))
    add_f32(f"blk.{il}.ffn_gate_inp.weight", gate_inp)
    shexp_gate = bf16_bytes_to_f32((raw_dir / "mtp.layers.0.mlp.shared_expert_gate.weight.bin").read_bytes(), (1, 2048)).reshape(2048)
    add_f32(f"blk.{il}.ffn_gate_inp_shexp.weight", shexp_gate)
    add_bf16(f"blk.{il}.ffn_gate_shexp.weight", load_raw_bf16(raw_dir, mmap, "mtp.layers.0.mlp.shared_expert.gate_proj.weight"))
    add_bf16(f"blk.{il}.ffn_up_shexp.weight",   load_raw_bf16(raw_dir, mmap, "mtp.layers.0.mlp.shared_expert.up_proj.weight"))
    add_bf16(f"blk.{il}.ffn_down_shexp.weight", load_raw_bf16(raw_dir, mmap, "mtp.layers.0.mlp.shared_expert.down_proj.weight"))

    print(f"Prepared {len(mtp_tensors)} blk.40.* tensors ({sum(len(x[3]) for x in mtp_tensors)/1e9:.3f} GB)")

    # Read metadata + token_embd.weight + output.weight from src_gguf
    src_path = pathlib.Path(args.src_gguf)
    with src_path.open("rb") as fin:
        assert read_exact(fin, 4) == b"GGUF"
        version = read_u32(fin)
        n_tensors = read_u64(fin)
        n_kv = read_u64(fin)

        alignment = 32
        kv_blobs = []
        has_nextn_kv = False
        for _ in range(n_kv):
            key = read_str(fin)
            vtype = read_u32(fin)
            raw_val, val = read_kv_raw(fin, vtype)
            if key == "general.alignment":
                alignment = int(val)
            # Drop PLE keys (MTP-only file carries no PLE)
            if ".ple." in key or key.endswith("embedding_length_per_layer_input"):
                continue
            if key == "qwen4exp.block_count" and vtype == 4:
                raw_val = struct.pack("<I", 41)
                print(f"Updated {key}: {val} -> 41 (40 trunk + 1 MTP)")
            if key == "qwen4exp.nextn_predict_layers":
                raw_val = struct.pack("<I", 1)
                has_nextn_kv = True
            if key == "qwen4exp.attention.compress_ratios" and vtype == 9:
                sub, vals = val
                ratio = max(vals) if vals else 32
                vals_ext = list(vals) + [ratio]
                fmt = "<" + GGUF_TYPE_FMT[sub]
                raw_val = struct.pack("<IQ", sub, len(vals_ext)) + b"".join(struct.pack(fmt, v) for v in vals_ext)
                print(f"Extended {key}: len {len(vals)} -> {len(vals_ext)} (appended {ratio})")
            if key == "qwen4exp.attention.recurrent_layers" and vtype == 9:
                sub, vals = val
                vals_ext = list(vals) + [False]
                fmt = "<" + GGUF_TYPE_FMT[sub]
                raw_val = struct.pack("<IQ", sub, len(vals_ext)) + b"".join(struct.pack(fmt, v) for v in vals_ext)
                print(f"Extended {key}: len {len(vals)} -> {len(vals_ext)} (appended False)")
            kv_blobs.append(pack_kv(key, vtype, raw_val))

        if not has_nextn_kv:
            kv_blobs.append(pack_kv("qwen4exp.nextn_predict_layers", 4, struct.pack("<I", 1)))
            print("Added qwen4exp.nextn_predict_layers = 1")

        src_tensors = []
        for _ in range(n_tensors):
            name = read_str(fin)
            nd = read_u32(fin)
            dims = [read_u64(fin) for _ in range(nd)]
            tt = read_u32(fin)
            off = read_u64(fin)
            src_tensors.append({"name": name, "dims": dims, "type": tt, "offset": off})
        data_start = align_up(fin.tell(), alignment)

        # Grab token_embd.weight and output.weight verbatim
        order = sorted(range(n_tensors), key=lambda i: src_tensors[i]["offset"])
        src_size = src_path.stat().st_size
        copied = []
        for pos, idx in enumerate(order):
            t = src_tensors[idx]
            if t["name"] in ("token_embd.weight", "output.weight"):
                nxt = src_tensors[order[pos + 1]]["offset"] if pos + 1 < n_tensors else (src_size - data_start)
                fin.seek(data_start + t["offset"])
                raw_b = read_exact(fin, nxt - t["offset"])
                copied.append((t["name"], t["type"], t["dims"], raw_b))
                print(f"Copied {t['name']} (type={t['type']}, dims={t['dims']}, {len(raw_b)/1e6:.2f} MB)")

    all_out = copied + mtp_tensors
    dst_path = pathlib.Path(args.dst_gguf)
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    with dst_path.open("wb") as fout:
        fout.write(b"GGUF")
        fout.write(struct.pack("<IQQ", version, len(all_out), len(kv_blobs)))
        for b in kv_blobs:
            fout.write(b)
        cur_off = 0
        offsets = []
        for name, tt, dims, raw_b in all_out:
            nb = name.encode("utf-8")
            fout.write(struct.pack("<Q", len(nb)) + nb)
            fout.write(struct.pack("<I", len(dims)))
            for d in dims:
                fout.write(struct.pack("<Q", d))
            fout.write(struct.pack("<IQ", tt, cur_off))
            offsets.append(cur_off)
            cur_off = align_up(cur_off + len(raw_b), alignment)
        new_data_start = align_up(fout.tell(), alignment)
        if new_data_start > fout.tell():
            fout.write(b"\x00" * (new_data_start - fout.tell()))
        for (name, tt, dims, raw_b), off in zip(all_out, offsets):
            target = new_data_start + off
            if fout.tell() < target:
                fout.write(b"\x00" * (target - fout.tell()))
            fout.write(raw_b)
    print(f"Wrote standalone MTP BF16 GGUF -> {dst_path} ({dst_path.stat().st_size/1e9:.3f} GB)")

if __name__ == "__main__":
    main()
