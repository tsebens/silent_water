"""Round 5 (#2453): the locked hero repainted less worn, brighter and more welcoming; home base, distinct from the dark dives."""
import base64, json, os, urllib.request, concurrent.futures as cf
from pathlib import Path

HERE = Path(__file__).parent
BASE = HERE.parent / "round4" / "hero_v3.jpg"
MODEL = "gemini-nano-banana-2.1"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"

COMMON = (
    "Repaint the attached image. Keep its camera, framing, perspective and architecture exactly: the view from the "
    "aft gallery down the double-height hall, the ring mezzanine and stairs, the moon pool with its iris door, the "
    "overhead gantry, the map table on the fore platform under its large display, the terminal at the fore railing. "
    "This deck is the crew's HOME BASE between dangerous, dark deep-sea dives: it should feel safe, pleasant, "
    "appealing and distinct from the oppressive dark of the dives, while staying a competent working ship. "
    "The submarine over the pool is clean and well kept: matte grey hull with safety-orange details, pointing away "
    "from the camera. Cyan stays only on the map and screens. No people. No text, logos or readable labels. "
    "Concept art, 16:9. "
)

VARIANTS = {
    "a_cleaner": (
        "CHANGE: much less wear and grime: a well-kept, regularly cleaned deck; only light honest wear on edges and "
        "walkways, no dirt streaks, no stains. Raise the overall light level noticeably: brighter warm-white cove "
        "lighting, lit ceiling panels, the far end of the hall clearly visible. Keep the painted frames and conduit."),
    "b_warm_lit": (
        "CHANGE: light wear only. The hall is bright and warm, lit like a busy hangar in the evening: warm-white "
        "overhead light pools on the floor, gentle bounce light on the walls, no deep shadows, no haze. Soft amber "
        "accents. Clean light-grey and off-white panels between the painted frames, so the space reads open and airy, "
        "not cave-like."),
    "c_colourful": (
        "CHANGE: light wear only, bright and clean. Add several distinct, restrained painted colours beside orange, "
        "each with a function: signal-yellow railings and stair edges, deep teal-green equipment lockers and cabinets, "
        "oxide-red fire and safety points, slate-blue gantry machinery, conduit runs with coloured service bands. "
        "Off-white upper wall panels. Warm, even light; the space feels lively and cared for."),
    "d_homely": (
        "CHANGE: light wear only, bright, warm, lived-in. Add small signs of a crew that lives here: a coffee "
        "station with mugs on the gallery, a worn rug and a couple of chairs near the map table, potted plants by the "
        "lab glass, jackets hung by the lockers, a few framed photos and charts (no readable text). Warm-white and "
        "soft amber light, light-grey and off-white panels. Comfortable, not cluttered."),
    "e_skylight": (
        "CHANGE: light wear only. Add a long strip of large skylight windows along the ceiling's centreline above the "
        "gantry, showing an early-morning sky, so pale natural daylight falls into the hall and mixes with warm "
        "interior light. Clean light-grey and off-white panels, painted frames kept. Airy, open and calm."),
}

def gen(name: str, change: str) -> str:
    parts = [{"inline_data": {"mime_type": "image/jpeg", "data": base64.b64encode(BASE.read_bytes()).decode()}},
             {"text": COMMON + change}]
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
    (HERE / "prompts.json").write_text(json.dumps({"model": MODEL, "reference": "round4/hero_v3.jpg",
                                                   "common": COMMON, "variants": VARIANTS}, indent=2))
    with cf.ThreadPoolExecutor(5) as ex:
        for r in ex.map(lambda kv: gen(*kv), VARIANTS.items()):
            print(r)
