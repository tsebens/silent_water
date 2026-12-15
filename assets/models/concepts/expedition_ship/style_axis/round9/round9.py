"""Round 9 (#2453): round 8's e (asymmetric terraces), and ways to fold a map-table pit into it."""
import base64, json, os, sys, urllib.request, concurrent.futures as cf
from pathlib import Path

HERE = Path(__file__).parent
BASE = HERE.parent / "round8" / "e_asymmetric_terraces.jpg"
MODEL = "gemini-nano-banana-2.1"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"

KEEP = (
    "The attached image is an isometric cutaway of a ship's operational deck. Keep its illustration style, colours "
    "(cream panels, forest-green ribs, skylights, yellow railings, teal lockers, slate-blue gantry), its hull shape, "
    "and its asymmetric terraced character: the sub hanging over a sunken moon pool at one end; terraces stepping up "
    "at the other end to a glass science lab at the top; lockers, the contract terminal and workbenches as side "
    "dressing. The SUB and the large cyan MAP TABLE (a pin-relief terrain with a display behind it) stay the two "
    "focal points, facing each other with a clear sightline. No people, no readable text. 16:9. "
)

SHOTS = {
    "a_amphitheatre": (
        "CHANGE: turn the terraces into an AMPHITHEATRE around the map table. Instead of standing on a raised "
        "platform, the map table sits at the BOTTOM of the terraces in a shallow pit, and the terraces step UP away "
        "from it on two sides like broad seating steps (with a few cushions and benches), climbing to the glass lab at "
        "the top. The open side of the pit faces the sub across the floor. Keep the same isometric camera."),
    "b_balcony_pit": (
        "CHANGE: keep the map table up on its mid-level terrace, but recess it into a shallow PIT IN THE TERRACE: "
        "two broad steps down into a sunken ring around the table, with a bench on the rim, so the table sits in a "
        "dished well on the balcony, looking out over the railing at the sub. Keep the same isometric camera."),
    "c_pit_under_terraces": (
        "CHANGE: put the map table on the LOWER floor in a shallow sunken pit, between the moon pool and the foot of "
        "the terraces, with the terraces rising behind it as a stepped backdrop (lockers and the contract terminal on "
        "the half level, the glass lab at the top). The sub hangs just beyond the pit. Keep the same isometric camera."),
    "d_eye_level": (
        "CHANGE: show this SAME layout unchanged, but from a first-person EYE-LEVEL camera standing on the lower floor "
        "beside the moon pool, looking up the terraces at the map table platform and the glass lab above, the sub's "
        "hull filling the near side of the frame. Painterly concept art rather than a cutaway; bright morning "
        "daylight from the skylights."),
}

def gen(name: str, change: str) -> str:
    parts = [{"inline_data": {"mime_type": "image/jpeg", "data": base64.b64encode(BASE.read_bytes()).decode()}},
             {"text": KEEP + change}]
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
    only = sys.argv[1:] or list(SHOTS)
    (HERE / "prompts.json").write_text(json.dumps({"model": MODEL, "reference": "round8/e_asymmetric_terraces.jpg",
                                                   "keep": KEEP, "shots": SHOTS}, indent=2))
    with cf.ThreadPoolExecutor(4) as ex:
        for r in ex.map(lambda n: gen(n, SHOTS[n]), only):
            print(r)
