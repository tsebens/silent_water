"""Write hard_suit.kiln.js from the template and one or more parameter files (later files win).
python3 gen_suit.py <fit.json> [shaped_fit.json ...] [--helmet-wrap wrap.json]"""
import json, sys
args = sys.argv[1:]
wrap = "null"
if "--helmet-wrap" in args:
    i = args.index("--helmet-wrap"); wrap = open(args[i + 1]).read(); del args[i:i + 2]
P = {}
for src in args or ["out/suit_fit.json"]:
    P.update({k: v for k, v in json.load(open(src))["params"].items() if not k.startswith("dx_")})
src = open("hard_suit.template.js").read().replace("/*PARAMS*/", json.dumps(P, indent=1)).replace("/*HELMET_WRAP*/", wrap)
open("hard_suit.kiln.js", "w").write(src)
