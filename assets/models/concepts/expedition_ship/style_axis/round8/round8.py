"""Round 8 (#2453): layout exploration in round 7's combo_v2 look. Text-only (a reference image pins the camera)."""
import base64, json, os, sys, urllib.request, concurrent.futures as cf
from pathlib import Path

HERE = Path(__file__).parent
MODEL = "gemini-nano-banana-2.1"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"

LOOK = (
    "LOOK: the operational deck of a deep-ocean expedition support ship, the crew's bright, calm HOME BASE between "
    "dark and dangerous dives. Clean cream and off-white chamfered wall and ceiling panels set between angled "
    "structural ribs painted muted FOREST GREEN; rows of skylight windows in the sloped upper panels letting in pale "
    "morning daylight, mixed with warm-white interior cove light; signal-yellow tubular railings and stair edges; "
    "green-teal lockers; oxide-red safety boards; a slate-blue overhead gantry crane; exposed conduit runs with "
    "coloured service bands; a few potted plants; light, honest wear on a well-kept working ship. Cyan light only on "
    "the map and screens. A small four-person research submarine, matte grey with safety-orange details, hangs from "
    "the gantry over a round MOON POOL closed by a hazard-striped segmented iris door, bow pointing FORE like the ship. "
)
FOCI = (
    "The SUB and the MAP TABLE are the two focal points of the space, with a clear sightline between them. The map "
    "table is large: a physical pin-relief terrain lit with cyan contour lines, with an operator console, and a "
    "large display above or behind it. The secondary stations are side dressing at the edges: dive-suit lockers with "
    "a gear wall and workbench, a contract board terminal, the sub maintenance terminal facing the sub, and the "
    "glass-walled science lab. OPEN PLAN, with varied levels and generous use of vertical space. "
)
VIEW = (
    "VIEW: an isometric three-quarter CUTAWAY of the whole deck, near side wall and part of the roof removed, seen "
    "from above, so the layout, levels and stairs read at once. Bright, appealing concept art. No people. No text, "
    "logos or readable labels. 16:9. "
)
LAYOUTS = {
    "a_platform_over_lab_pool_aft": (
        "LAYOUT: at the FORE end of the hall a raised platform holds the map table; directly BENEATH the platform, at "
        "floor level, is the glass-fronted science lab. Wide stairs rise to the platform on BOTH sides, and the "
        "platform joins a mezzanine gallery. The moon pool and the sub are AFT of the platform, in full view from it."),
    "b_platform_over_lab_pool_fore": (
        "LAYOUT: at the AFT end of the hall a raised platform holds the map table; directly BENEATH the platform, at "
        "floor level, is the glass-fronted science lab. Wide stairs rise to the platform on BOTH sides, and the "
        "platform joins a mezzanine gallery. The moon pool and the sub are FORE of the platform, the bow facing away "
        "from the table, in full view from it."),
    "c_pit_pool_fore": (
        "LAYOUT: the map table sits in the CENTRE of the deck in a gently recessed, wide shallow pit, a few broad "
        "steps down, with a low bench around its rim, like a sunken conversation pit. The moon pool and sub are FORE "
        "of the pit. A mezzanine runs along one side only, with the glass science lab up on it."),
    "d_pit_pool_aft": (
        "LAYOUT: the map table sits in the CENTRE of the deck in a gently recessed, wide shallow pit, a few broad "
        "steps down, with a low bench around its rim. The moon pool and sub are AFT of the pit, the bow pointing at "
        "the table. The glass science lab is on a raised level fore, reached by stairs, looking down on the pit."),
    "e_asymmetric_terraces": (
        "LAYOUT: strongly ASYMMETRIC. The port side is a full double-height space with tall windows and the moon pool "
        "and sub (aft). The starboard side climbs in TERRACES: from the lower floor, a few steps up to a wide "
        "half-level with lockers and the contract board, then up again to an upper gallery with the glass science "
        "lab. The map table stands on a balcony CANTILEVERED out from the upper terrace over the hall, fore of the "
        "sub, facing it across open space."),
    "f_asymmetric_split_level": (
        "LAYOUT: strongly ASYMMETRIC split level. The FORE part of the deck is the low hall with the moon pool and sub. "
        "The AFT part is raised a half storey, reached by a broad, diagonal flight of steps across the hall. The map "
        "table sits at the front edge of the raised part on a landing that steps out over the low hall, looking fore at "
        "the sub. A narrow gallery runs along the PORT side only; the glass science lab is tucked under it. Lockers and "
        "the contract board line the starboard side of the low hall."),
}

def gen(name: str, layout: str) -> str:
    body = {"contents": [{"parts": [{"text": LOOK + FOCI + layout + " " + VIEW}]}],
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
    only = sys.argv[1:] or list(LAYOUTS)
    (HERE / "prompts.json").write_text(json.dumps({"model": MODEL, "look": LOOK, "foci": FOCI, "view": VIEW,
                                                   "layouts": LAYOUTS}, indent=2))
    with cf.ThreadPoolExecutor(6) as ex:
        for r in ex.map(lambda n: gen(n, LAYOUTS[n]), only):
            print(r)
