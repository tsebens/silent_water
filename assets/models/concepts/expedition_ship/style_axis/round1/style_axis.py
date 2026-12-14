"""Style-axis mood round for the expedition ship's operational deck (#2448). Nano Banana 2.1, own prompts."""
import base64, json, os, sys, urllib.request, concurrent.futures as cf
from pathlib import Path

OUT = Path(sys.argv[1]); OUT.mkdir(parents=True, exist_ok=True)
MODEL = "gemini-nano-banana-2.1"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"

COMMON = (
    "Concept art, a single wide establishing view from a high mezzanine walkway, of the operational deck of a "
    "deep-ocean expedition support ship at night at sea. The deck is one large open double-height hangar-like hall. "
    "At its centre is a round moon pool in the floor, closed by a massive segmented iris door. Suspended above the "
    "iris in a cradle hangs a small, stubby four-person research submarine (about 12 m long, rounded hull, a clear "
    "acrylic dome at the bow, matte grey with safety-orange details), held by an overhead automated gantry crane "
    "with a robotic arm that can swap equipment modules on the sub. Around the pool: a large map table with a "
    "terrain display, a row of dive-suit lockers with a gear wall and a workbench, and a side laboratory separated "
    "from the hall only by tall glass walls so it reads as part of the same space. Dim, moody lighting from a few "
    "practical lights; deep shadows; a little haze. No people. No text, logos or readable labels. "
    "Tone: a measured deep-sea thriller; humanity on the back foot, competent and overbuilt equipment. "
)

STEPS = {
    "1_industrial": (
        "STYLE (fully industrial, retro-analog end of the scale): heavy riveted steel everywhere, painted machinery "
        "with chipped and worn paint, exposed I-beams, chains, thick cables and pipe runs, hazard stripes, big "
        "analog dials, gauges, toggle switches and levers, small monochrome amber CRT screens in chunky steel "
        "housings, sodium-orange and tungsten work lamps. The map table is a physical relief model lit from above. "
        "Nothing glossy or holographic."),
    "2_industrial_lean": (
        "STYLE (mostly industrial, some modern tech): a heavy steel shell with exposed beams, pipe runs and worn "
        "painted deck plates; machinery still has physical dials and levers. Modern flat displays sit in rugged "
        "bolted steel housings, and white LED strip lights run along the beams. The map table shows a modest "
        "amber-and-cyan projected terrain inside a heavy steel frame. Mostly warm amber light with small accents of cyan."),
    "3_blend": (
        "STYLE (an even blend): a rugged, heavy industrial steel structure, exposed ribs, pipework and scuffed "
        "deck plates, with clean modern installations set into it: smooth light-grey composite panels, glass "
        "partitions, sleek touchscreen consoles with cyan interfaces, and a glowing cyan holographic terrain "
        "hovering over the map table. The contrast between the brutal working shell and the precise, clean "
        "technology is the point. Lighting balances warm amber work lights against cool cyan screen light."),
    "4_sleek_lean": (
        "STYLE (mostly sleek, some industrial): clean panelled walls and ceilings in satin white-grey and brushed "
        "metal, sharp chamfered edges, recessed linear cove lighting, the ship's structure mostly hidden behind "
        "panels. Cyan holographic displays dominate: the map table's large hovering hologram, floating "
        "interfaces at the consoles. Industrial elements remain where work happens: the gantry crane, "
        "hazard-striped moon pool rim, scuffed floor, heavy hinges on the iris door. Cool cyan and white light, "
        "small amber accents."),
    "5_sleek": (
        "STYLE (fully sleek, spaceship end of the scale): a polished, seamless, high-tech interior like a "
        "near-future space station: glossy white and polished metal surfaces, sharp clean geometry, glass "
        "walls and floor inserts, glowing cyan holographic displays and interfaces everywhere, the gantry and "
        "arm smooth and enclosed in white fairings. Everything is pristine and precise. Cool cyan and white light."),
}

def gen(name: str, prompt: str) -> str:
    body = {"contents": [{"parts": [{"text": prompt}]}],
            "generationConfig": {"responseModalities": ["IMAGE"], "imageConfig": {"aspectRatio": "16:9"}}}
    req = urllib.request.Request(URL, data=json.dumps(body).encode(), method="POST",
                                 headers={"x-goog-api-key": os.environ["GEMINI_API_KEY"], "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=240) as r:
        reply = json.load(r)
    for c in reply.get("candidates") or []:
        for p in (c.get("content") or {}).get("parts") or []:
            blob = p.get("inlineData") or p.get("inline_data")
            if blob and blob.get("data"):
                ext = "jpg" if "jpeg" in blob.get("mimeType", blob.get("mime_type", "")) else "png"
                f = OUT / f"{name}.{ext}"; f.write_bytes(base64.b64decode(blob["data"])); return str(f)
    return f"{name}: NO IMAGE {json.dumps(reply)[:300]}"

(OUT / "prompts.json").write_text(json.dumps({"model": MODEL, "common": COMMON, "steps": STEPS}, indent=2))
with cf.ThreadPoolExecutor(5) as ex:
    for r in ex.map(lambda kv: gen(kv[0], COMMON + kv[1]), STEPS.items()):
        print(r)
