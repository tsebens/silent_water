"""Tripo, start to finish: python tripo.py <front.png> <left.png> <back.png> <out_dir>

Uploads the three views, generates the parts model, rigs it and textures it, and downloads parts.glb, rigged.glb and
textured.glb into <out_dir> (docs/tripo_route.md, step 2). Every task's reply is kept in <out_dir>/tasks.json. The key
comes from TRIPO_API_KEY. A run costs about $0.85 (generation 0.40, rig 0.25, texture 0.20). Uses curl, which follows
the machine's proxy settings."""
import json, os, subprocess, sys, time

BASE = "https://openapi.tripo3d.ai/v3"
AUTH = ["-H", "Authorization: Bearer " + os.environ["TRIPO_API_KEY"]]

def curl(*args: str) -> dict:
    out = subprocess.run(["curl", "-sS", "-m", "120", *AUTH, *args], capture_output=True, text=True, check=True).stdout
    reply = json.loads(out)
    if reply.get("code", 0) != 0: sys.exit("tripo: " + out[:500])
    return reply["data"]

def post(path: str, body: dict) -> str:
    return curl("-H", "Content-Type: application/json", "-d", json.dumps(body), BASE + path)["task_id"]

def wait(task: str, what: str) -> dict:
    while True:
        data = curl(f"{BASE}/tasks/{task}"); status = data.get("status")
        if status == "success": log[what] = data; print(what, "done, cost", data.get("cost_amount"), flush=True); return data
        if status not in ("queued", "running"): sys.exit(f"tripo: {what} ended {status}: {json.dumps(data)[:500]}")
        time.sleep(8)

def fetch(data: dict, name: str) -> None:
    subprocess.run(["curl", "-sS", "-m", "600", "-o", os.path.join(out, name), data["output"]["model_url"]], check=True)

views, out = sys.argv[1:4], sys.argv[4]; os.makedirs(out, exist_ok=True); log: dict = {}
tokens = [curl("-F", "file=@" + v, BASE + "/files")["file_token"] for v in views]
images = [{"front": tokens[0]}, {"left": tokens[1]}, {"back": tokens[2]}]
try:
    # parts need texture off; the texture is a second task on the same model
    model = post("/generation/multiview-to-model", {"model": "v3.1-20260211", "inputs": images, "generate_parts": True, "texture": False, "pbr": False})
    fetch(wait(model, "generation"), "parts.glb")
    check = wait(post("/animations/rig-check", {"input": model}), "rig_check")
    if not check["output"].get("riggable"): sys.exit("tripo: the model is not riggable")
    rig = post("/animations/rig", {"input": model, "model": "v3.0-20260909", "rig_type": check["output"].get("rig_type", "biped"), "out_format": "glb"})
    texture = post("/models/texture", {"input": model, "model": "v3.5-20260815", "pbr": True, "texture_quality": "detailed",
                                       "texture_alignment": "original_image", "texture_prompt": {"images": images}})
    fetch(wait(rig, "rig"), "rigged.glb"); fetch(wait(texture, "texture"), "textured.glb")
finally:
    json.dump(log, open(os.path.join(out, "tasks.json"), "w"), indent=1)
