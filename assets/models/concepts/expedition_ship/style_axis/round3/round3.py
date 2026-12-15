"""Round 3 (#2453): one mezzanine-ring layout, several cameras; more wear. Nano Banana 2.1, round 2's b as style reference."""
import base64, json, os, sys, urllib.request, concurrent.futures as cf
from pathlib import Path

HERE = Path(__file__).parent
REF = HERE.parent / "round2" / "b_mezzanine_ring.jpg"
MODEL = "gemini-nano-banana-2.1"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"

STYLE = (
    "The attached image is a STYLE REFERENCE: keep its architecture and shape language (chamfered panelled walls "
    "and ceiling, angled structural frames, recessed linear cove lights, mezzanine gallery with railings, the moon "
    "pool's hazard-striped rim and segmented iris door, the matte grey and safety-orange submarine on an overhead "
    "gantry with robotic arms). Follow the LAYOUT and CAMERA described below, not the reference's. "
    "WEAR: noticeably more aged than the reference. Decades of hard service at sea, well maintained: paint scuffed, "
    "faded and chipped along edges and corners down to bare metal, heavy wear paths on the floor and gallery "
    "walkways, grime and oil darkening panel seams, streaks and water stains below vents and pipe joints, mismatched "
    "replacement panels, patched and re-welded spots, worn hazard stripes, dents. Never rusty, broken or derelict: "
    "competent and cared for, the clean original shapes still fully readable. "
    "CONDUIT: exposed conduit bundles and pipe runs clamped along the walls and under the gallery and ceiling, with "
    "coloured identification bands; a little more than the reference, never cluttered. No exposed steel I-beams. "
    "LIGHT: cyan only on information surfaces (the map, screens, terminals); warm amber small practical lights; "
    "white cove light; otherwise dim with deep shadows and a little haze. A working ship, not a spaceship or a hospital. "
    "No people. No text, logos or readable labels. Concept art, 16:9. "
)

LAYOUT = (
    "LAYOUT (the same space in every image): the operational deck of a deep-ocean expedition support ship at night "
    "at sea. A tall double-height hall running fore and aft along the ship. In the centre of the LOWER floor is a "
    "round moon pool closed by a segmented iris door; the small submarine hangs above it from the gantry, its bow "
    "(the clear acrylic dome) pointing FORE, the same way as the ship. A MEZZANINE gallery rings the hall on all "
    "four sides. The gallery is narrow along the port and starboard sides, and much DEEPER at the FORE end, forming "
    "a wide platform. In the middle of that fore platform stands the large MAP TABLE: a solid physical relief of "
    "the seabed made of thousands of small motorised pins, lit by an overhead projector with thin cyan contour "
    "lines and glowing site markers, with an operator console (trackball, zoom lever) on one side. At the railing "
    "edge of the fore platform, facing aft toward the sub's dome, stands the SUB MAINTENANCE TERMINAL: a console "
    "with screens looking out over the railing at the submarine. At the AFT end, also on the mezzanine level, is "
    "the SCIENCE LAB: a room walled in glass toward the hall, with benches, specimen tanks and screens. On the "
    "LOWER floor: the moon pool in the centre; rows of DIVE-SUIT LOCKERS with a gear wall and workbench beneath "
    "the side galleries; and the CONTRACT TERMINAL fore of the sub, under the fore platform, a standing console "
    "with a screen and a slot printer in a recess beneath the overhang. Stairs lead from the lower floor up to "
    "the gallery. "
)

SHOTS = {
    "1_from_aft_gallery": "CAMERA: standing on the aft mezzanine just outside the glass lab, looking FORE down "
        "the length of the hall over the submarine's stern toward the deep fore platform with the map table and "
        "the maintenance terminal facing the sub. The lower floor and moon pool visible below.",
    "2_from_map_table": "CAMERA: standing on the fore platform beside the pin map table, looking AFT past the "
        "sub maintenance terminal at the railing, straight at the submarine's dome and down onto the moon pool; "
        "the glass science lab glowing on the far aft mezzanine.",
    "3_lower_floor": "CAMERA: on the lower floor at the dive-suit lockers under the port gallery, looking across "
        "the moon pool and up at the hanging submarine; the contract terminal visible fore in its recess under the "
        "fore platform, the gallery railings and the maintenance terminal above.",
    "4_cutaway": "CAMERA: an isometric three-quarter CUTAWAY of the whole deck with the near side wall and the "
        "ceiling removed, viewed from above starboard-aft, so the full layout reads at once: the ring mezzanine, the "
        "deep fore platform with the map table and maintenance terminal, the aft glass lab, the lower floor with "
        "lockers, moon pool and contract terminal, the sub on its gantry pointing fore. Still dim and moody.",
}

NOREF = os.environ.get("NOREF") == "1"
TEXT_STYLE = STYLE.replace("The attached image is a STYLE REFERENCE: keep its architecture and shape language",
    "ARCHITECTURE: near-future industrial ship interior with").replace(
    "Follow the LAYOUT and CAMERA described below, not the reference's. ",
    "Walls and ceiling of large chamfered grey panels set between angled, sloping structural frames like ribs; "
    "linear white cove lights along the frames; gallery decks of steel grating with tubular railings. ").replace(
    "noticeably more aged than the reference", "clearly aged").replace(
    "a little more than the reference, never cluttered", "noticeable but never cluttered")


def gen(name: str, text: str) -> str:
    parts = ([] if NOREF else [{"inline_data": {"mime_type": "image/jpeg", "data": base64.b64encode(REF.read_bytes()).decode()}}]) \
        + [{"text": (TEXT_STYLE if NOREF else STYLE) + LAYOUT + text}]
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
    (HERE / "prompts.json").write_text(json.dumps({"model": MODEL, "reference": "round2/b_mezzanine_ring.jpg (shot 3)",
        "style_with_reference": STYLE, "style_text_only": TEXT_STYLE, "text_only_shots": ["1", "2", "4"],
        "layout": LAYOUT, "shots": SHOTS}, indent=2))
    with cf.ThreadPoolExecutor(4) as ex:
        for r in ex.map(lambda n: gen(n, SHOTS[n]), only):
            print(r)
