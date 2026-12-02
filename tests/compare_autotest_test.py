#!/usr/bin/env python3
"""Feeds tools/compare_autotest.py synthetic logs: matching reports pass, diverged ones fail."""
import contextlib
import copy
import io
import json
import os
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import compare_autotest  # noqa: E402

TOUR = compare_autotest.TOUR


def report(role, peer, host=False):
    r = {
        "role": role, "peer": peer, "is_host": host,
        "players": {"1": [0.0, 1.0, 0.0], "2": [1.0, 1.0, 0.0], "3": [2.0, 1.0, 0.0]},
        "throttle": 1.0, "flood": 0.5, "rudder": -1.0, "seat_holder": 3,
        "seat_point": [2.0, 1.0, 0.0], "engine": 0.9, "tank": 0.3, "depth": 20.0,
        "sub_db": 80.0, "host_events": 3, "pins": 1, "headset_holder": 2,
        "apex_state": 0, "apex_pos": [5.0, -30.0, -80.0], "ambient_db": 50.0,
        "visits": list(TOUR) if role == "Crew1" else [],
        "saw_collapse": True, "saw_rescue": True, "crew1_down": False,
    }
    if host:
        r["voices_db"] = {"2": 75.0}
    return r


def good():
    # Crew3 holds the seat (peer 3), so its report's own position is the seat point.
    return [report("Crew1", 1, True), report("Crew2", 2), report("Crew3", 3)]


def run(reports, extra=""):
    with tempfile.NamedTemporaryFile("w", suffix=".log", delete=False) as f:
        f.write("noise\n" + extra)
        for r in reports:
            f.write("AUTOTEST_REPORT " + json.dumps(r) + "\n")
        path = f.name
    out = io.StringIO()
    old = sys.argv
    sys.argv = ["compare_autotest.py", path, "3"]
    try:
        with contextlib.redirect_stdout(out):
            rc = compare_autotest.main()
    finally:
        sys.argv = old
        os.unlink(path)
    return rc, out.getvalue()


def main():
    failures = []

    rc, out = run(good())
    if rc != 0:
        failures.append("matching reports should pass:\n" + out)

    reports = good()
    reports[1]["sub_db"] = 85.0
    rc, out = run(reports)
    if rc == 0 or "sub_db disagrees" not in out:
        failures.append("sub_db 5 dB apart should fail with 'sub_db disagrees':\n" + out)

    reports = good()
    reports[1]["players"] = copy.deepcopy(reports[1]["players"])
    reports[1]["players"]["1"][0] += 1.0
    rc, out = run(reports)
    if rc == 0 or "player 1 position disagrees" not in out:
        failures.append("a player 1 m apart should fail with 'position disagrees':\n" + out)

    reports = good()
    reports[1]["missing"] = ["flood"]
    rc, out = run(reports)
    if rc == 0 or "Crew2 flood never replicated" not in out:
        failures.append("missing flood should be named with its instance:\n" + out)

    rc, out = run([], "AUTOTEST_STARTED Crew1\nAUTOTEST_STARTED Crew3\n")
    if rc == 0 or "got 0" not in out or "Crew2 never started" not in out or "Crew1 started but never reported" not in out:
        failures.append("zero reports should name who never started or reported:\n" + out)

    for f in failures:
        print("FAIL " + f)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
