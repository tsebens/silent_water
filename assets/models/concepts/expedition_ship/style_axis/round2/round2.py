"""Round 2 (#2453): layout variations around style step 4, aged; Nano Banana 2.1 with step 4 as a style reference."""
import base64, json, os, sys, urllib.request, concurrent.futures as cf
from pathlib import Path

HERE = Path(__file__).parent
REF = HERE.parent / "round1" / "4_sleek_lean.jpg"
MODEL = "gemini-nano-banana-2.1"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"

STYLE = (
    "The attached image is a STYLE REFERENCE ONLY: copy its architecture and shape language (chamfered, panelled "
    "walls and ceiling, angled structural frames, recessed linear cove lights, the moon pool's hazard-striped rim, "
    "the glass-walled lab, the matte grey and safety-orange submarine) but NOT its layout or camera; the layout and "
    "camera are described below. "
    "Age it: this deck has seen years of hard service at sea and is well maintained. Scuffed and dulled paint, edges "
    "worn to bare metal where hands and carts touch them, grime in panel seams, streaks below vents, a few replaced "
    "panels in a slightly different shade, scuffed walkway paint, condensation. Never rusty, broken or derelict: "
    "competent, professional, cared for. The original clean shapes stay fully readable under the wear. "
    "Add exposed conduit bundles and pipe runs, clamped neatly along the walls and under the ceiling, with coloured "
    "identification bands. No exposed steel I-beams. Cyan light only on information surfaces (map displays, "
    "screens, terminals); warm amber small practical lights; otherwise dim with deep shadows and a little haze. "
    "It should feel like a working ship, not a spaceship or a hospital. "
    "No people. No text, logos or readable labels. Concept art, wide view, 16:9. "
)

DECK = ("The operational deck of a deep-ocean expedition support ship at night at sea: one large open space. "
        "A small four-person research submarine hangs from an automated overhead gantry with a robotic arm for "
        "swapping its equipment modules; below it is a round moon pool closed by a segmented iris door. ")

SHOTS = {
    "a_long_hall": DECK + (
        "LAYOUT: a long rectangular hall, camera low at one end looking down its length. The moon pool is in the "
        "middle. The gantry runs on rails the full length of the ceiling, to a wall of racked spare equipment "
        "modules at the far end. A large map table sits on a low raised platform in the foreground. The glass-walled "
        "lab runs down the left side; suit lockers, a gear wall and a workbench line the right side."),
    "b_mezzanine_ring": DECK + (
        "LAYOUT: a tall square hall with a mezzanine gallery running around all four walls. The moon pool and "
        "the submarine are on the lower floor in the centre, a sunken focal point. On the mezzanine: the large map "
        "table overlooking the sub, and the glass-walled lab. Suit lockers and a gear wall are on the lower floor "
        "beneath the gallery. Camera on the mezzanine corner, looking across and down."),
    "c_bridge_over_pool": DECK + (
        "LAYOUT: the moon pool sits in a sunken well with stepped edges. A railed walkway bridge spans the room "
        "above the pool, beside the submarine at the height of its hatch: the boarding and launch point. The "
        "large map table is on a wide landing at one end of the bridge. The glass-walled lab and the suit "
        "lockers are at floor level on opposite sides. Camera at floor level near the well, looking up at the bridge and the sub."),
    "d_module_wall": DECK + (
        "LAYOUT: the moon pool is off-centre, against one side of the room. Behind the sub stands a tall wall of "
        "automated storage racks holding equipment module pods, served by the gantry arm. The large map table is "
        "in the open centre of the room, the social heart of the deck, with a small seating area. The glass-walled "
        "lab is across the back wall. Camera from a corner, three-quarter view."),
    "e_windows_to_sea": DECK + (
        "LAYOUT: a wide hall whose long outer wall has a row of thick, rain-streaked windows looking out on a dark "
        "night sea and the ship's deck lights. The moon pool is in the centre. The large map table stands near the "
        "windows. On the inner side, the glass-walled lab, and past it through more glass a small galley and mess "
        "with a table. Suit lockers and a gear wall at one end. Camera from the inner side looking toward the windows."),
    "f_pin_table": (
        "A close-up concept of the large map table on the same operational deck, the submarine and moon pool "
        "soft in the background. The map is a SOLID PHYSICAL relief, not a hologram: thousands of small square "
        "motorised pins rise to different heights to form the seabed terrain, a ridge, a canyon and a plateau, "
        "and a projector overhead lights them with thin cyan contour lines and a few small glowing markers for "
        "dive sites. A heavy instrument frame surrounds it, with an operator console, a trackball and a zoom lever "
        "on one side. Camera at standing eye height, three-quarter view."),
}

def gen(name: str, text: str) -> str:
    parts = [{"inline_data": {"mime_type": "image/jpeg", "data": base64.b64encode(REF.read_bytes()).decode()}},
             {"text": STYLE + text}]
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
    (HERE / "prompts.json").write_text(json.dumps({"model": MODEL, "reference": "round1/4_sleek_lean.jpg",
                                                   "style": STYLE, "shots": SHOTS}, indent=2))
    with cf.ThreadPoolExecutor(6) as ex:
        for r in ex.map(lambda n: gen(n, SHOTS[n]), only):
            print(r)
