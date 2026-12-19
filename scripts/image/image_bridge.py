import uuid, json, os, pathlib, random, subprocess, threading, time, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]


def _resolve(env_key, default_rel):
    val = os.environ.get(env_key, "").strip()
    p = pathlib.Path(val) if val else (REPO_ROOT / default_rel)
    return p if p.is_absolute() else (REPO_ROOT / p).resolve()


SD_CLI = _resolve("SD_CLI_BIN", "third_party/stable-diffusion.cpp/build/bin/sd-cli.exe")
IMAGE_MODELS_DIR = _resolve("IMAGE_MODELS_DIR", "models/image")
CHROMA_DIR = IMAGE_MODELS_DIR / "chroma"
QWEN21_DIR = IMAGE_MODELS_DIR / "qwen-image-2.1"
OUT_DIR = _resolve("IMAGE_OUT_DIR", "outputs/images")
OUT_DIR.mkdir(parents=True, exist_ok=True)
START_BASALT_PS1 = str(REPO_ROOT / "scripts" / "Start-Basalt-128K.ps1")
START_LLAMA_PS1 = str(REPO_ROOT / "scripts" / "Start-Llama-128K.ps1")
BACKEND = os.environ.get("QWEN4_BACKEND", "basalt").strip().lower()
LLAMA_PORT = int(os.environ.get("LLAMA_PORT", "11441"))
IMAGE_BRIDGE_PORT = int(os.environ.get("IMAGE_BRIDGE_PORT", "11445"))
NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)

GEN_LOCK = threading.Lock()


def _backend_script():
    return START_LLAMA_PS1 if BACKEND in ("llama", "llamacpp", "llama.cpp") else START_BASALT_PS1


def _backend_command():
    args = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", _backend_script()]
    if os.environ.get("IMAGE_STACK_RECOMMENDED") == "1" and _backend_script() == START_BASALT_PS1:
        args.append("-Recommended")
    return args


def http_ok(url, timeout=2):
    try:
        with urllib.request.urlopen(url, timeout=timeout) as r:
            return r.status == 200
    except Exception:
        return False


def wait_port_closed(url, timeout_s=15.0):
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        if not http_ok(url, timeout=1):
            return True
        time.sleep(0.5)
    return not http_ok(url, timeout=1)


def detect_and_unload_llm():
    """Stop active local LLM (Basalt or llama-server) and wait for full VRAM/RAM release before generating."""
    if BACKEND == 'external' or os.environ.get('IMAGE_SWAP') != '1':
        return None
    if http_ok(f"http://127.0.0.1:{LLAMA_PORT}/v1/models") or http_ok(f"http://127.0.0.1:{LLAMA_PORT}/health"):
        res = subprocess.run(
            [*_backend_command(), "-Stop"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            timeout=30,
            creationflags=NO_WINDOW,
        )
        if res.returncode != 0:
            raise RuntimeError(f"Failed to stop active LLM backend (exit {res.returncode}): {(res.stderr or '').strip()[:300]}")
        wait_port_closed(f"http://127.0.0.1:{LLAMA_PORT}/v1/models", timeout_s=15.0)
        if http_ok(f"http://127.0.0.1:{LLAMA_PORT}/v1/models"):
            raise RuntimeError("Backend is still active")
        time.sleep(1.5)
        return BACKEND
    return None


def restore_llm(target):
    if not target:
        return
    if os.environ.get("IMAGE_ENGINE") == "comfy":
        from comfy import release_idle
        release_idle()
    # The detached engine must not inherit pipes from the bridge.
    subprocess.run(_backend_command(), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, timeout=450, creationflags=NO_WINDOW,
                   close_fds=True, check=True)


def round_mult(val, lo, hi, mult, default):
    try:
        v = int(val)
    except Exception:
        v = default
    v = max(lo, min(hi, v))
    return (v // mult) * mult

class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        print(f"[image-bridge] {self.address_string()} - {fmt % args}", flush=True)

    def send_json(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self.send_json(200, {
                "ok": True,
                "busy": GEN_LOCK.locked(),
                "stack": os.environ.get("IMAGE_INSTANCE"),
                "sd_cli_ready": SD_CLI.exists(),
                "default_model": "qwen-image-2.1",
                "available_models": {
                    "qwen-image-2.1": (QWEN21_DIR / "qwen-image-2.1-turbo-Q8_0.gguf").exists(),
                    "chroma": (CHROMA_DIR / "Chroma1-HD-Q6_K.gguf").exists(),
                },
            })
            return
        self.send_json(404, {"error": "Not found"})

    def do_POST(self):
        if self.headers.get("Origin") or self.headers.get_content_type() != "application/json" or self.headers.get("Host") != f"127.0.0.1:{IMAGE_BRIDGE_PORT}":
            self.send_json(403, {"error": "Only local JSON requests accepted"})
            return
        if self.path != "/generate":
            self.send_json(404, {"error": "Not found"})
            return
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0 or length > 33 * 1024 * 1024:
            self.send_json(400, {"error": "Invalid body length"})
            return
        try:
            body = json.loads(self.rfile.read(length).decode("utf-8"))
        except Exception as e:
            self.send_json(400, {"error": f"Invalid JSON: {e}"})
            return

        if not isinstance(body, dict):
            self.send_json(400, {"error": "Expected a JSON object"})
            return
        if os.environ.get("IMAGE_ENGINE") != "comfy" and any(
            k in body for k in ("workflow", "input_data", "pose_data", "loras", "lora_strength")
        ):
            self.send_json(400, {"error": "These options require the ComfyUI image pack"})
            return
        prompt = str(body.get("prompt", "")).strip()
        if not prompt:
            self.send_json(400, {"error": "Missing required 'prompt'"})
            return

        model_key = str(body.get("model", "qwen-image-2.1")).strip().lower()
        if model_key not in ("qwen-image-2.1", "chroma"):
            model_key = "qwen-image-2.1"

        try:
            width = round_mult(body.get("width", 1024), 512, 1536, 64, 1024)
            height = round_mult(body.get("height", 1024), 512, 1536, 64, 1024)
            seed = int(body.get("seed", -1))
            if seed < 0:
                seed = random.randint(1, 2147483647)

            ts = uuid.uuid4().hex
            if model_key == "qwen-image-2.1":
                steps = 8
                cfg = float(body.get("cfg_scale", 1.0))
                fname = f"qwen21_{ts}_{seed}.png"
                out_path = OUT_DIR / fname
                model_label = "Qwen-Image-2.1-Turbo-Q8_0 + Uncensored Qwen3-VL-8B"
                cmd = [
                    str(SD_CLI),
                    "--diffusion-model", str(QWEN21_DIR / "qwen-image-2.1-turbo-Q8_0.gguf"),
                    "--vae", str(QWEN21_DIR / "qwen_image_2.1_vae_bf16.safetensors"),
                    "--llm", str(QWEN21_DIR / "Qwen-Image-2.1-Turbo-Uncensored-AD-Q4_K.gguf"),
                    "--sigmas", "qwen-image-2.1-turbo",
                    "--steps", str(steps),
                    "--cfg-scale", str(cfg),
                    "--sampling-method", "euler",
                    "-W", str(width),
                    "-H", str(height),
                    "-s", str(seed),
                    "--offload-to-cpu",
                    "--diffusion-fa",
                    "--vae-tiling",
                    "-p", prompt,
                    "-o", str(out_path),
                ]
            else:
                neg = str(body.get("negative_prompt", "low quality, blurry, watermark, deformed")).strip()
                steps = max(8, min(40, int(body.get("steps", 20))))
                cfg = max(1.0, min(8.0, float(body.get("cfg_scale", 4.0))))
                fname = f"chroma_{ts}_{seed}.png"
                out_path = OUT_DIR / fname
                model_label = "Chroma1-HD-Q6_K (uncensored)"
                cmd = [
                    str(SD_CLI),
                    "--diffusion-model", str(CHROMA_DIR / "Chroma1-HD-Q6_K.gguf"),
                    "--vae", str(CHROMA_DIR / "ae.safetensors"),
                    "--t5xxl", str(CHROMA_DIR / "t5-v1_1-xxl-encoder-Q4_K_M.gguf"),
                    "--model-args", "chroma_use_dit_mask=false",
                    "--cfg-scale", str(cfg),
                    "--sampling-method", "euler",
                    "--steps", str(steps),
                    "-W", str(width),
                    "-H", str(height),
                    "-s", str(seed),
                    "--clip-on-cpu",
                    "--diffusion-fa",
                    "--vae-tiling",
                    "-p", prompt,
                    "-n", neg,
                    "-o", str(out_path),
                ]
        except (TypeError, ValueError) as e:
            self.send_json(400, {"error": f"Invalid numeric parameter: {e}"})
            return

        with GEN_LOCK:
            t0 = time.monotonic()
            try:
                if os.environ.get("IMAGE_ENGINE") == "comfy":
                    from comfy import preflight, render
                    recipe = preflight(body)
                    steps = max(4, min(50, int(body.get("steps", recipe.get("steps", 20)))))
                    cfg = float(recipe.get("cfg", 1.0))
                prev_llm = detect_and_unload_llm()
            except Exception as e:
                self.send_json(500, {"error": str(e)})
                return
            error = None
            try:
                if os.environ.get("IMAGE_ENGINE") == "comfy":
                    render(out_path, prompt, width, height, seed, steps, recipe)
                    model_key, model_label = "comfy", "ComfyUI"
                    proc = subprocess.CompletedProcess([],0)
                else:
                    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=300, creationflags=NO_WINDOW)
                if proc.returncode != 0 or not out_path.exists():
                    raise RuntimeError("sd-cli failed: " + (proc.stderr or proc.stdout)[-480:])
            except Exception as exc:
                error = str(exc)[:512]
            finally:
                try:
                    restore_llm(prev_llm)
                except Exception as exc:
                    error = (error + " | " if error else "") + "Backend restore failed: " + str(exc)[:320]
            if error:
                self.send_json(500, {"error": error, "saved_image": out_path.name if out_path.is_file() else None})
                return

            elapsed = round(time.monotonic() - t0, 2)
            self.send_json(200, {
                "ok": True,
                "model": model_label,
                "model_key": model_key,
                "filename": fname,
                "host_path": str(out_path),
                "workspace_path": f"/workspace/outputs/images/{fname}",
                "width": width,
                "height": height,
                "steps": steps,
                "cfg_scale": cfg,
                "seed": seed,
                "elapsed_s": elapsed,
            })

def main():
    srv = ThreadingHTTPServer(("127.0.0.1", IMAGE_BRIDGE_PORT), Handler)
    print(f"[image-bridge] Listening on http://127.0.0.1:{IMAGE_BRIDGE_PORT} (default: qwen-image-2.1)", flush=True)
    srv.serve_forever()

if __name__ == "__main__":
    main()
