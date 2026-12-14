"""Round 6 (#2453): skylights moved beside the gantry, round 5's colours, and green. Repaint of round 5's e_skylight."""
import base64, json, os, urllib.request, concurrent.futures as cf
from pathlib import Path

HERE = Path(__file__).parent
R5 = HERE.parent / "round5"
BASE, COLOUR = R5 / "e_skylight.jpg", R5 / "c_colourful.jpg"
MODEL = "gemini-nano-banana-2.1"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"

COMMON = (
    "Repaint the FIRST image. Keep its camera, framing, perspective and architecture: the view from the aft "
    "gallery down the double-height hall, the ring mezzanine and stairs, the moon pool with its iris door, the "
    "map table on the fore platform under its large display, the terminal at the fore railing, light wear only. "
    "SKYLIGHTS: move the skylights so they no longer sit where the overhead gantry crane runs. The gantry keeps "
    "its rail along the centre of the ceiling, and TWO long strips of skylight windows run fore and aft on either "
    "side of it, letting pale morning daylight fall into the hall on both sides of the crane and onto the galleries. "
    "COLOUR: use the colour scheme of the SECOND image: cream and off-white wall panels, signal-yellow railings, "
    "oxide-red safety points, slate-blue gantry machinery, conduit with coloured service bands, orange trim. "
    "The submarine over the pool is clean and well kept, matte grey with safety-orange details, pointing away from "
    "the camera. Cyan only on the map and screens. Home base: bright, calm, pleasant and appealing, distinct from "
    "the dark of the deep-sea dives, still a competent working ship. No people. No text, logos or readable labels. "
    "Concept art, 16:9. "
)

VARIANTS = {
    "a_green_paint": "GREEN: add green as a painted colour: sage-green lower wall panels and dados along the "
        "lower floor, deep green-teal lockers and cabinets, green service bands on some pipes.",
    "b_green_plants": "GREEN: add living green: a row of planter boxes with leafy plants along the gallery "
        "railings under the skylights, a few potted plants by the lab glass and the stairs, as if the crew tends "
        "a small garden in the daylight. Neat, not overgrown.",
    "c_green_both": "GREEN: both painted and living green, restrained: sage-green lower wall panels and lockers, "
        "and a few planters with leafy plants catching the skylight on the galleries.",
    "d_green_lead": "GREEN: make a muted forest green the main accent colour instead of orange for the painted "
        "structural frames, with orange kept only on the submarine and safety details; add a few plants on the "
        "galleries in the daylight.",
}

def gen(name: str, change: str) -> str:
    parts = [{"inline_data": {"mime_type": "image/jpeg", "data": base64.b64encode(p.read_bytes()).decode()}} for p in (BASE, COLOUR)]
    parts.append({"text": COMMON + change})
    body = {"contents": [{"parts": parts}],
            "generationConfig": {"responseModalities": ["IMAGE"], "imageConfig": {"aspectRatio": "16:9"}}}
    req = urllib.request.Request(URL, data=json.dumps(body).encode(), method="POST",
                                 headers={"x-goog-api-key": os.environ["GEMINI_API_KEY"], "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=240) as r:
        reply = json.load(r)
    for c in reply.get("candidates") or []:
        for p in (c.get("content") or {}).get("parts") or []:
            blob = p.get("inlineData") or p.get("inline_data")
            if blob and blob.get("data"):
                f = HERE / f"{name}.jpg"; f.write_bytes(base64.b64decode(blob["data"])); return str(f)
    return f"{name}: NO IMAGE {json.dumps(reply)[:300]}"

if __name__ == "__main__":
    (HERE / "prompts.json").write_text(json.dumps({"model": MODEL, "references": ["round5/e_skylight.jpg",
        "round5/c_colourful.jpg"], "common": COMMON, "variants": VARIANTS}, indent=2))
    with cf.ThreadPoolExecutor(4) as ex:
        for r in ex.map(lambda kv: gen(*kv), VARIANTS.items()):
            print(r)
