"""Round 4 (#2453): one hero view. Round 3's aft-gallery view repainted with round 3's map-table colour and placements."""
import base64, json, os, urllib.request, concurrent.futures as cf
from pathlib import Path

HERE = Path(__file__).parent
R3 = HERE.parent / "round3"
BASE, COLOUR = R3 / "1_from_aft_gallery.jpg", R3 / "2_from_map_table.jpg"
MODEL = "gemini-nano-banana-2.1"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"

PROMPT = (
    "Repaint the FIRST image. Keep its camera, framing, perspective and architecture exactly: the view from the aft "
    "gallery looking fore down the double-height hall, the ring mezzanine, the stairs, the moon pool with its iris, "
    "the gantry, and the map table on the fore platform near the far wall with the large display above it. "
    "Changes: "
    "(1) The small four-person submarine hangs above the moon pool pointing AWAY from the camera, toward the fore "
    "platform; it is matte grey with safety-orange details, tidy and maintained, not battered. "
    "(2) On the fore platform, at the railing edge closest to the sub, add the SUB MAINTENANCE TERMINAL: a standing "
    "console with two screens, facing aft toward the sub, like the terminal in the SECOND image. "
    "(3) Bring in the colour of the SECOND image: warm rust-orange and ochre painted frames and trim, coloured bands "
    "on the conduit runs, amber practical lights, warm orange accents against the steel, while the map and screens "
    "stay cyan. Restrained, not loud: colour adds texture and depth to the steel. "
    "(4) Slightly less grime than the first image: clearly old and hard-worked but cared for, original shapes crisp. "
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
                f = HERE / f"hero_v{i}.jpg"; f.write_bytes(base64.b64decode(blob["data"])); return str(f)
    return f"v{i}: NO IMAGE {json.dumps(reply)[:300]}"

if __name__ == "__main__":
    (HERE / "prompts.json").write_text(json.dumps({"model": MODEL, "references": ["round3/1_from_aft_gallery.jpg",
        "round3/2_from_map_table.jpg"], "prompt": PROMPT}, indent=2))
    with cf.ThreadPoolExecutor(3) as ex:
        for r in ex.map(gen, (1, 2, 3)):
            print(r)
