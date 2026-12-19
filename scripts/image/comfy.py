"""Local Qwen Image 2.1 graph builder. No user-supplied nodes or host paths."""
import base64
import json
import os
import time
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

BASE = 'http://127.0.0.1:8188'


def select_recipe(recipe, body):
    if "adapters" not in recipe:
        if any(k in body for k in ("workflow", "loras", "input_data", "pose_data", "lora_strength")):
            raise ValueError("Install -WithImagePack to use the preset options.")
        return recipe
    fallback = "pose" if body.get("pose_data") else "edit" if body.get("input_data") else recipe["default_workflow"]
    mode = body.get("workflow", fallback)
    presets = {"standard": (28, []), "turbo": (5, ["turbo"]),
               "edit": (28, []), "pose": (28, ["pose3"])}
    if mode not in presets:
        raise ValueError("Unknown ComfyUI workflow")
    steps, names = presets[mode]
    names = body.get("loras", names)
    if not isinstance(names, list) or len(names) > 7 or any(n not in recipe["adapters"] for n in names):
        raise ValueError("Use only enabled LoRA aliases: " + ", ".join(recipe["adapters"]))
    if len(names) != len(set(names)):
        raise ValueError("Duplicate LoRA alias")
    return dict(recipe, workflow=mode, steps=steps, loras=[recipe["adapters"][n] for n in names],
                strength=float(body.get("lora_strength", recipe.get("strength", 1))),
                negative=str(body.get("negative_prompt", "")))


def graph(recipe, prompt, width, height, seed, steps, refs=()):
    wf = {}
    def node(key, kind, **inputs):
        wf[key] = {"class_type": kind, "inputs": inputs}
        return [key, 0]

    model = node('1', 'UNETLoader', unet_name=recipe['unet'], weight_dtype='default')
    clip = node('2', 'CLIPLoader', clip_name=recipe['clip'], type='qwen_image')
    vae = node('3', 'VAELoader', vae_name=recipe['vae'])
    strength = float(recipe.get('strength', 1))
    if not 0 <= strength <= 2:
        raise ValueError('LoRA strength must be in [0, 2]')
    for idx, name in enumerate(recipe.get('loras', []), 20):
        if not name.endswith('.safetensors') or any(ch in name for ch in '/\\:'):
            raise ValueError('Use a local LoRA basename')
        model = node(str(idx), 'LoraLoaderModelOnly', model=model, lora_name=name, strength_model=strength)
    inputs = dict(clip=clip, prompt=prompt, negative_prompt=recipe.get('negative', ''),
                  resolution=max(width, height), vae=vae)
    if refs:
        model = node('12', 'QwenImage21Cache', model=model, device='auto', dtype='int8')
        inputs['images.image_1'] = node('4', 'LoadImage', image=refs[0])
        if len(refs) == 2:
            inputs['images.image_2'] = node('11', 'LoadImage', image=refs[1])
        positive = node('5', 'TextEncodeQwenImage21', **inputs)
        latent = ['5', 2]
    else:
        positive = node('4', 'TextEncodeQwenImage21', **inputs)
        latent = node('5', 'EmptyLatentImage', width=width, height=height, batch_size=1)
    samples = node('6', 'KSampler', model=model, positive=positive, negative=[positive[0],1], latent_image=latent,
                   seed=seed, steps=max(4,min(50,steps)), cfg=float(recipe.get('cfg',1.0)),
                   sampler_name='euler', scheduler='simple', denoise=1.0)
    decoded = node('7', 'VAEDecode', samples=samples, vae=vae)
    node('8', 'SaveImage', images=decoded, filename_prefix='qwen_stack')
    return wf


def upload_reference(encoded):
    data = base64.b64decode(encoded, validate=True)
    if len(data) > 12 * 1024 * 1024:
        raise ValueError("Reference exceeds 12 MiB")
    if data.startswith(b'\x89PNG\r\n\x1a\n'):
        ext = 'png'
    elif data.startswith(b'\xff\xd8\xff'):
        ext = 'jpeg'
    elif data.startswith(b'RIFF') and data[8:12] == b'WEBP':
        ext = 'webp'
    else:
        raise ValueError("Use a PNG, JPEG or WebP reference")
    name = f"qwen_{uuid.uuid4().hex}.{ext}"
    boundary = uuid.uuid4().hex
    payload = (f'--{boundary}\r\nContent-Disposition: form-data; name="image"; filename="{name}"\r\n'
               f'Content-Type: image/{ext}\r\n\r\n').encode() + data + f'\r\n--{boundary}--\r\n'.encode()
    req = urllib.request.Request(BASE + '/upload/image', data=payload,
                                 headers={'Content-Type': 'multipart/form-data; boundary=' + boundary})
    with urllib.request.urlopen(req, timeout=30) as reply:
        result = json.load(reply)
    if result.get('name') != name or result.get('subfolder') or result.get('type') != 'input':
        raise ValueError("Unexpected ComfyUI input location")
    return name


def preflight(body=None):
    """Fail before touching the text model when a local generation dependency is absent."""
    recipe = json.loads(Path(os.environ['IMAGE_RECIPE']).read_text('utf-8-sig'))
    body = body or {}
    recipe = select_recipe(recipe, body)
    mode = recipe.get('workflow')
    primary, pose = body.get('input_data'), body.get('pose_data')
    if bool(primary) != (mode in ('edit', 'pose')) or bool(pose) != (mode == 'pose'):
        raise ValueError("edit needs input_image; pose needs both input_image and pose_image")
    refs = [x for x in (primary, pose) if x]
    workflow = graph(recipe, 'check', 512, 512, 1, 8, ['input.png'] * len(refs))
    with urllib.request.urlopen(BASE + '/object_info', timeout=15) as reply:
        nodes = json.load(reply)
    missing = sorted({item['class_type'] for item in workflow.values()} - nodes.keys())
    if missing:
        raise RuntimeError("Missing ComfyUI nodes: " + ", ".join(missing))
    for item in workflow.values():
        kind = item['class_type']
        for key in ('unet_name', 'clip_name', 'vae_name', 'lora_name'):
            if key not in item['inputs']:
                continue
            spec = nodes[kind]['input']['required'][key]
            choices = spec[0] if isinstance(spec[0], list) else spec[1].get('options', [])
            if item['inputs'][key] not in choices:
                raise RuntimeError(f"ComfyUI {kind} does not list {item['inputs'][key]}")
    if refs:
        recipe['refs'] = [upload_reference(x) for x in refs]
    return recipe


def render(dest, prompt, width, height, seed, steps, recipe):
    payload = json.dumps({'prompt': graph(recipe,prompt,width,height,seed,steps,recipe.get('refs', []))}).encode()
    req = urllib.request.Request(BASE+'/prompt', data=payload, headers={'Content-Type':'application/json'})
    with urllib.request.urlopen(req, timeout=20) as reply:
        key = json.load(reply)['prompt_id']
    for _ in range(300):
        time.sleep(2)
        with urllib.request.urlopen(BASE+'/history/'+key, timeout=10) as reply:
            entry = json.load(reply).get(key)
        if entry:
            if entry.get('status', {}).get('status_str') == 'error':
                raise RuntimeError("ComfyUI job failed. Check its local log.")
            info = entry['outputs']['8']['images'][0]
            query = urllib.parse.urlencode({k:info[k] for k in ('filename','subfolder','type')})
            with urllib.request.urlopen(BASE+'/view?'+query, timeout=30) as reply:
                data = reply.read(32*1024*1024+1)
            if len(data)>32*1024*1024 or not data.startswith(b'\x89PNG\r\n\x1a\n'):
                raise ValueError('Expected a PNG up to 32 MiB')
            with dest.open('xb') as out:
                out.write(data)
            return
    raise TimeoutError('ComfyUI job timed out')


def release_idle():
    """An exclusive swap must not unload a shared ComfyUI job."""
    with urllib.request.urlopen(BASE + '/queue', timeout=5) as reply:
        queue = json.load(reply)
    if queue['queue_running'] or queue['queue_pending']:
        raise RuntimeError('ComfyUI still busy. Restart the model when its queue clears.')
    data = json.dumps({'unload_models': True, 'free_memory': True}).encode()
    req = urllib.request.Request(BASE + '/free', data=data, headers={'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=10):
        pass
    time.sleep(1)
