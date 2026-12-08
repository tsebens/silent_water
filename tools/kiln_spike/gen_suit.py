"""Write hard_suit.kiln.js from the template and a parameter file. python3 gen_suit.py [out/suit_fit.json]"""
import json, sys
src = sys.argv[1] if len(sys.argv) > 1 else "out/suit_fit.json"
P = {k: v for k, v in json.load(open(src))["params"].items() if not k.startswith("dx_")}
open("hard_suit.kiln.js", "w").write(open("hard_suit.template.js").read().replace("/*PARAMS*/", json.dumps(P, indent=1)))
