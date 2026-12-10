"""cadkit: one JSON object on stdout per command (catalogue prints a table unless --json).

    cadkit catalogue [word ...] [--json]   the asset library, read fresh: generated scenes, hand-built ones, behaviours
    cadkit check [slug...]                 build everything in a staging folder; write nothing
    cadkit build [slug...]                 the same, then write the result if every scene passed (all or nothing)
    cadkit verify [slug...]                the same, then report generated files that are stale or hand-edited
    cadkit render <slug> [--out DIR] [--cameras FILE] [--pose BONE=RX,RY,RZ[,SCALE] ...]
                                           PNGs of a scene (default out: build/renders/<slug>/); --pose renders the
                                           scene's skinned mesh alone with those bones rotated (degrees)
    cadkit sheet <slug> [--pose BONE=RX,RY,RZ[,SCALE] ...]
                                           render afresh, then write review sheets in <scene>/review/; --pose adds a posed view
    cadkit plan <program.yaml> [out_dir]   check a facility floorplan program, write its plan images and report.txt
    cadkit site <program.yaml> [out_dir]   check an exterior site program, write its plan, elevation, layout.json and report.txt
    cadkit palette [--sheets] [--out DIR]  swatches with their values and roles with their swatches; --sheets renders
                                           the swatch sheets (default out: docs/images/palette/)

The process these serve is docs/asset_process.md.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from cadkit import library


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(prog="cadkit", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("catalogue")
    c.add_argument("words", nargs="*")
    c.add_argument("--json", action="store_true")
    for name in ("check", "build", "verify"):
        sub.add_parser(name).add_argument("slugs", nargs="*")
    r = sub.add_parser("render")
    r.add_argument("slug")
    r.add_argument("--out", type=Path)
    r.add_argument("--cameras", type=Path)
    r.add_argument("--pose", action="append", default=[])
    s = sub.add_parser("sheet")
    s.add_argument("slug")
    s.add_argument("--pose", action="append", default=[])
    pl = sub.add_parser("plan")
    pl.add_argument("program", type=Path)
    pl.add_argument("out", nargs="?", type=Path)
    st = sub.add_parser("site")
    st.add_argument("program", type=Path)
    st.add_argument("out", nargs="?", type=Path)
    pp = sub.add_parser("palette")
    pp.add_argument("--sheets", action="store_true")
    pp.add_argument("--out", type=Path)
    args = p.parse_args(argv)

    if args.cmd == "catalogue":
        from cadkit import catalogue
        cat = catalogue.load()
        if args.words:
            cat = catalogue.search(cat, args.words)
        print(json.dumps(cat, indent=1) if args.json else catalogue.table(cat))
        return 0
    if args.cmd == "plan":
        from cadkit import facility
        failed, lines, out = facility.run(args.program, args.out)
        print(json.dumps({"ok": not failed, "out": str(out), "failures": failed, "problems": len(failed)}, indent=1))
        return 1 if failed else 0
    if args.cmd == "site":
        from cadkit import site
        failed, lines, out = site.run(args.program, args.out)
        print(json.dumps({"ok": not failed, "out": str(out), "failures": failed, "problems": len(failed)}, indent=1))
        return 1 if failed else 0
    if args.cmd == "palette":
        if args.sheets:
            from cadkit import render
            try:
                shots = render.palette_sheets(args.out.resolve() if args.out else None)
            except RuntimeError as e:
                print(json.dumps({"ok": False, "error": str(e)}, indent=1))
                return 1
            print(json.dumps({"ok": True, "sheets": [str(x) for x in shots]}, indent=1))
            return 0
        sw = library.swatches()
        print("## swatches: name | value")
        print("\n".join(f"- {n} | #{''.join(f'{round(c * 255):02X}' for c in rgb)}" for n, rgb in sw.items()))
        print("## roles: name | swatch | glow | stripe")
        print("\n".join(f"- {n} | {r['swatch']} | {r['glow'] or '-'} | {r['stripe'] or '-'}" for n, r in library.roles().items()))
        return 0
    if args.cmd in ("check", "build", "verify"):
        from cadkit import build
        out = build.run(args.cmd, slugs=args.slugs)
        print(json.dumps(out, indent=1))
        return 0 if out["ok"] else 1
    from cadkit import render
    rel = lambda paths: [Path(x).resolve().relative_to(library.REPO).as_posix() for x in paths]
    try:
        if args.cmd == "render":
            shots = render.render(args.slug, args.out.resolve() if args.out else None, args.cameras,
                                  render.parse_pose(args.pose))
            print(json.dumps({"ok": True, "slug": args.slug, "renders": [str(x) for x in shots]}, indent=1))
        else:
            print(json.dumps({"ok": True, "slug": args.slug, "sheets": rel(render.sheet(args.slug, pose=render.parse_pose(args.pose)))}, indent=1))
    except (RuntimeError, FileNotFoundError, ValueError) as e:
        print(json.dumps({"ok": False, "slug": args.slug, "error": str(e)}, indent=1))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
