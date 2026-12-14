"""Round 7 (#2453): round 6's c (side skylights, plants) with d's forest-green frames."""
import base64, json, os, urllib.request, concurrent.futures as cf
from pathlib import Path

HERE = Path(__file__).parent
R6 = HERE.parent / "round6"
BASE, COLOUR = R6 / "c_green_both.jpg", R6 / "d_green_lead.jpg"
MODEL = "gemini-nano-banana-2.1"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"

PROMPT = (
    "Repaint the FIRST image. Keep everything in it exactly: the camera, framing and perspective; the architecture; "
    "the rows of skylight windows in the sloped ceiling panels on BOTH SIDES of the overhead gantry (no skylight over "
    "the gantry's centre line, the gantry keeps its own ceiling); the potted plants on the galleries; the green-teal "
    "lockers; signal-yellow railings; oxide-red safety boards; slate-blue gantry; the map table and display; the "
    "terminal at the fore railing; light wear only; pale morning daylight mixing with warm interior light. "
    "ONE CHANGE: repaint the angled structural frames (the ribs that run up the walls and over the ceiling) and the "
    "gallery fascias in the muted FOREST GREEN of the SECOND image, replacing their orange. Orange remains only on "
    "the submarine and small safety details. Cream and off-white panels between the frames. "
    "The submarine over the pool is clean and well kept, matte grey with safety-orange details, pointing away from "
    "the camera. Cyan only on the map and screens. Home base: bright, calm, pleasant, a competent working ship. "
    "No people. No text, logos or readable labels. Concept art, 16:9."
)

def gen(i: int) -> str:
    parts = [{"inline_data": {"mime_type": "image/jpeg", "data": base64.b64encode(p.read_bytes()).decode()}} for p in (BASE, COLOUR)]
    parts.append({"text": PROMPT})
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
                f = HERE / f"combo_v{i}.jpg"; f.write_bytes(base64.b64decode(blob["data"])); return str(f)
    return f"v{i}: NO IMAGE {json.dumps(reply)[:300]}"

if __name__ == "__main__":
    (HERE / "prompts.json").write_text(json.dumps({"model": MODEL, "references": ["round6/c_green_both.jpg",
        "round6/d_green_lead.jpg"], "prompt": PROMPT}, indent=2))
    with cf.ThreadPoolExecutor(3) as ex:
        for r in ex.map(gen, (1, 2, 3)):
            print(r)
