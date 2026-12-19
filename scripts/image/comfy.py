"""Local ComfyUI API client for a fixed Qwen 2.1 text-to-image graph."""
import json
import os
import time
import urllib.parse
import urllib.request
from pathlib import Path

BASE = 'http://127.0.0.1:8188'


def graph(recipe, prompt, width, height, seed, steps):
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
    positive = node('4', 'TextEncodeQwenImage21', clip=clip, prompt=prompt, negative_prompt='',
                    resolution=max(width, height), vae=vae)
    latent = node('5', 'EmptyLatentImage', width=width, height=height, batch_size=1)
    samples = node('6', 'KSampler', model=model, positive=positive, negative=['4',1], latent_image=latent,
                   seed=seed, steps=max(4,min(50,steps)), cfg=float(recipe.get('cfg',1.0)),
                   sampler_name='euler', scheduler='simple', denoise=1.0)
    decoded = node('7', 'VAEDecode', samples=samples, vae=vae)
    node('8', 'SaveImage', images=decoded, filename_prefix='qwen_stack')
    return wf


def preflight():
    """Fail before touching the text model when a local generation dependency is absent."""
    recipe = json.loads(Path(os.environ['IMAGE_RECIPE']).read_text('utf-8-sig'))
    workflow = graph(recipe, 'check', 512, 512, 1, 8)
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
    return recipe


def render(dest, prompt, width, height, seed, steps, recipe):
    payload = json.dumps({'prompt': graph(recipe,prompt,width,height,seed,steps)}).encode()
    req = urllib.request.Request(BASE+'/prompt', data=payload, headers={'Content-Type':'application/json'})
    with urllib.request.urlopen(req, timeout=20) as reply:
        key = json.load(reply)['prompt_id']
    for _ in range(300):
        time.sleep(2)
        with urllib.request.urlopen(BASE+'/history/'+key, timeout=10) as reply:
            entry = json.load(reply).get(key)
        if entry:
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
