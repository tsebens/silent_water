"""Write hard_suit.kiln.js from the template and one or more parameter files (later files win).
python3 gen_suit.py <fit.json> [shaped_fit.json ...]"""
import json, sys
P = {}
for src in sys.argv[1:] or ["out/suit_fit.json"]:
    P.update({k: v for k, v in json.load(open(src))["params"].items() if not k.startswith("dx_")})
open("hard_suit.kiln.js", "w").write(open("hard_suit.template.js").read().replace("/*PARAMS*/", json.dumps(P, indent=1)))
