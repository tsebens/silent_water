# /// script
# requires-python = ">=3.13"
# dependencies = []
# ///
"""Moved into cadkit: run `uv run --project tools/cadkit cadkit site <program.yaml> [out_dir]` (docs/asset_process.md, 10.6)."""
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
sys.exit(subprocess.call(["uv", "run", "--project", str(root / "tools" / "cadkit"), "cadkit", "site", *sys.argv[1:]]))
