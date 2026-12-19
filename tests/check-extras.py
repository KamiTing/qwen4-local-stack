"""Windows Recommended regression checks. Uses a verified tomlkit wheel, no model or UI."""
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import tomllib
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "scripts"), str(ROOT / "scripts/image")]
import recommended_extras as extras
import comfy

with tempfile.TemporaryDirectory() as d:
    tmp = Path(d)
    cfg = tmp / "config.toml"
    sample = extras.SAMPLE.read_bytes()
    assert extras.merge_rio(None) == sample
    assert extras.merge_rio(sample) == sample
    old = b'# keep\r\n[fonts]\r\nsize=10 # small\r\n[colors]\r\nbackground="#fff"\r\n[shell]\r\nprogram="pwsh.exe"\r\n'
    cfg.write_bytes(old)
    for _ in range(2):
        before = cfg.read_bytes()
        extras.write_config(cfg, before, extras.merge_rio(before))
    after = cfg.read_bytes()
    assert b"# keep" in after and b"# small" in after
    expected = tomllib.loads(sample.decode())
    expected["colors"]["background"] = "#fff"
    expected["shell"] = {"program": "pwsh.exe"}
    assert tomllib.loads(after.decode()) == expected
    assert [f.read_bytes() for f in tmp.glob("*.bak")] == [old]
    for bad in (b"[fonts", b"fonts=1\n"):
        try:
            extras.merge_rio(bad)
        except ValueError:
            pass
        else:
            raise AssertionError("Malformed TOML should fail closed")
    env = tmp / "settings.env"
    original = b"EXTRA_FEATURES=web\r\nDISABLE_FEATURES=\r\nIMAGE_ENGINE=sd-cli\r\nIMAGE_SWAP=1\r\n"
    env.write_bytes(original)
    extras.enable_images(env, True, False)
    assert env.read_bytes() == original.replace(b"=web", b"=web,clipboard")
    extras.enable_images(env, False, True)
    assert b"=web,clipboard,image\r\n" in env.read_bytes()
    assert b"IMAGE_ENGINE=comfy\r\nIMAGE_SWAP=0" in env.read_bytes()
    extras.enable_images(env, True, True)
    assert len(list(tmp.glob("settings.env.*.bak"))) == 2
    blocked = original.replace(b"DISABLE_FEATURES=", b"DISABLE_FEATURES=clipboard")
    env.write_bytes(blocked)
    try:
        extras.enable_images(env, True, False)
    except ValueError:
        assert env.read_bytes() == blocked
    else:
        raise AssertionError("DISABLE_FEATURES must win")

    os.environ["IMAGE_RECIPE"] = str(ROOT / "recipes/lora/qwen21.json")
    recipe = json.loads(Path(os.environ["IMAGE_RECIPE"]).read_text())
    workflow = comfy.graph(recipe, "test", 512, 512, 1, 8)
    nodes = {v["class_type"]: {} for v in workflow.values()}
    for kind, name in (("UNETLoader", "unet"), ("CLIPLoader", "clip"), ("VAELoader", "vae")):
        nodes[kind] = {"input": {"required": {name + "_name": [[recipe[name]]]}}}
    def info(url, timeout):
        assert url.endswith("/object_info")
        return io.BytesIO(json.dumps(nodes).encode())
    with patch("urllib.request.urlopen", info):
        assert comfy.preflight() == recipe
        nodes["VAELoader"]["input"]["required"]["vae_name"] = ["COMBO", {"options": []}]
        os.environ.update(IMAGE_ENGINE="comfy", IMAGE_OUT_DIR=d, IMAGE_SWAP="1")
        import image_bridge
        from threading import Thread
        import http.client
        with image_bridge.ThreadingHTTPServer(("127.0.0.1", 0), image_bridge.Handler) as server:
            image_bridge.IMAGE_BRIDGE_PORT = server.server_port
            with patch.object(image_bridge, "detect_and_unload_llm") as unload:
                Thread(target=server.serve_forever, daemon=True).start()
                try:
                    conn = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                    conn.request("POST", "/generate", '{"prompt":"test"}', {"Content-Type":"application/json"})
                    response = conn.getresponse()
                    assert response.status == 500 and "VAELoader" in json.load(response)["error"]
                    unload.assert_not_called()
                    conn.close()
                    nodes["VAELoader"]["input"]["required"]["vae_name"][1]["options"] = [recipe["vae"]]
                    unload.return_value = None
                    def render(dest, prompt, width, height, seed, steps, selected):
                        assert selected == recipe
                        dest.write_bytes(b"mock")
                    with patch.object(comfy, "render", render):
                        conn = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                        conn.request("POST", "/generate", '{"prompt":"test"}', {"Content-Type":"application/json"})
                        response = conn.getresponse()
                        assert response.status == 200 and json.load(response)["model_key"] == "comfy"
                        unload.assert_called_once()
                        conn.close()
                finally:
                    server.shutdown()
print("PASS Rio backup, merge, retries, image opt-ins and preflight before unload")
