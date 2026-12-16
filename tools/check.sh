#!/usr/bin/env bash
# Headless project check: import, unit tests, network smoke test, three-instance autotest.
# Usage: tools/check.sh            (exits non-zero on any failure)
# Env:   GODOT  path to the Godot binary (default: godot)
#        SHARD, SHARDS  run only unit-test shard SHARD (0-based) of SHARDS (default: all)
#        PARTS  comma list of parts to run: import, unit, coverage, net, autotest, small (default: all).
#        ONLY   comma list of unit-test file names (e.g. test_a.gd,test_b.gd): the unit part runs just
#               those files (focused check, for the development role). Every name must exist in
#               tests/unit/. Unset: the unit part runs the whole suite, as CI does.
#               CI runs one part group per job (docs/process.md, "CI").
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
LOG_DIR="${LOG_DIR:-$(mktemp -d)}"
status=0
PARTS="${PARTS:-import,unit,coverage,net,autotest,small}"
part() { case ",$PARTS," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }

run() { # name, timeout, args...
  local name="$1" t="$2"; shift 2
  timeout "$t" "$GODOT" --headless --path . "$@" >"$LOG_DIR/$name.log" 2>&1
  local rc=$?
  if grep -qE "SCRIPT ERROR|SHADER ERROR|Parse Error|Failed to load script" "$LOG_DIR/$name.log"; then rc=1; fi
  return $rc
}

step() { # name, rc
  if [ "$2" -eq 0 ]; then echo "PASS  $1"; else echo "FAIL  $1 (log: $LOG_DIR/$1.log)"; status=1; fi
}

# Name the Godot binary and version up front, so logs say what actually ran.
GODOT_PATH="$(command -v "$GODOT" 2>/dev/null || true)"
if [ -z "$GODOT_PATH" ] || ! GODOT_VERSION="$("$GODOT_PATH" --version 2>&1 | head -n 1)" || [ -z "$GODOT_VERSION" ]; then
  echo "FAIL  Godot binary '$GODOT' not found or not executable (set GODOT to its path)"
  exit 1
fi
echo "Godot $GODOT_VERSION at $GODOT_PATH"

# The import takes 85 to 110 s on a CI runner (2026-12); 120 s cut it off on a slow one (#2486).
if part import; then run import 300 --import --quit; step import $?; fi

if part unit; then
  ONLY_ARGS=()
  if [ -n "${ONLY:-}" ]; then
    IFS=',' read -ra only_names <<<"$ONLY"
    for n in "${only_names[@]}"; do
      if [ ! -f "tests/unit/$n" ]; then
        echo "FAIL  ONLY names '$n', which is not a file in tests/unit/ (use exact names like test_a.gd)"
        exit 1
      fi
    done
    ONLY_ARGS=(--only "$ONLY")
  fi
  # --fixed-fps runs the simulation as fast as the CPU allows instead of in
  # real time, so tests that simulate whole dives finish in seconds.
  SHARD_ARGS=()
  if [ -n "${SHARDS:-}" ]; then SHARD_ARGS=(-- --shard "${SHARD:-0}" --shards "$SHARDS"); fi
  if [ ${#ONLY_ARGS[@]} -gt 0 ]; then
    if [ ${#SHARD_ARGS[@]} -gt 0 ]; then SHARD_ARGS+=("${ONLY_ARGS[@]}"); else SHARD_ARGS=(-- "${ONLY_ARGS[@]}"); fi
  fi
  run unit 1200 --fixed-fps 60 res://tests/test_runner.tscn ${SHARD_ARGS[@]+"${SHARD_ARGS[@]}"}; rc=$?
  grep -E "test\(s\) passed|^FAIL|PARSE FAIL|^  +[0-9]+ ms" "$LOG_DIR/unit.log" | sed 's/^/      /'
  step unit $rc
fi

if part coverage; then
  # Coverage check: shards for n = 1..6 each cover the full test set exactly once.
  rc=0
  for n in 1 2 3 4 5 6; do
    run "shards_$n" 120 res://tests/test_runner.tscn -- --list-shards "$n" || rc=1
    grep -q "SHARD COVERAGE OK" "$LOG_DIR/shards_$n.log" || rc=1
  done
  step shard_coverage $rc
fi

if part net; then
  PORT=$(( 25000 + RANDOM % 5000 ))
  run net_host 30 res://tests/net_smoke.tscn -- --host --port "$PORT" & host_pid=$!
  sleep 1
  run net_client 30 res://tests/net_smoke.tscn -- --join --port "$PORT"; client_rc=$?
  wait $host_pid; host_rc=$?
  step net_host $host_rc
  step net_client $client_rc
fi

if part autotest; then
  # Multi-instance session: 1 host + 2 clients run scripted bots and compare state.
  # Warm the per-seed terrain cache with one instance first: a cold terrain build blocks the host
  # for tens of seconds, long enough for the clients' connection attempts to time out.
  HEADLESS=1 WAIT_ALL=1 PORT=$(( 25000 + RANDOM % 5000 )) GAME_ARGS=--autotest GODOT="$GODOT" \
    timeout 150 tools/launch.sh 1 >"$LOG_DIR/autotest_warm.log" 2>&1 || true
  PORT=$(( 25000 + RANDOM % 5000 ))
  # The host's output goes to its own file so the clients start only once it is listening (a host still generating terrain
  # can't take a join); the whole run is bounded by a wall clock that covers two terrain generations.
  HEADLESS=1 WAIT_ALL=1 PORT=$PORT GAME_ARGS=--autotest GODOT="$GODOT" HOST_LOG="$LOG_DIR/autotest_host.log" \
    timeout 300 tools/launch.sh 3 >"$LOG_DIR/autotest.log" 2>&1; rc=$?
  cat "$LOG_DIR/autotest_host.log" >>"$LOG_DIR/autotest.log" 2>/dev/null
  if grep -qE "SCRIPT ERROR|SHADER ERROR|Parse Error" "$LOG_DIR/autotest.log"; then rc=1; fi
  python3 tools/compare_autotest.py "$LOG_DIR/autotest.log" 3 || rc=1
  step autotest $rc
fi

if part small; then
  python3 tools/validate_style_bible.py >"$LOG_DIR/style_bible.log" 2>&1; step style_bible $?

  python3 tools/check_asset_sizes.py >"$LOG_DIR/asset_sizes.log" 2>&1; step asset_sizes $?
  python3 tools/check_export_presets.py >"$LOG_DIR/export_presets.log" 2>&1; step export_presets $?
  python3 tools/structure_kit/structure.py check >"$LOG_DIR/structures.log" 2>&1; step structures $?
  python3 tools/structure_kit/shells.py check >"$LOG_DIR/station_shells.log" 2>&1; step station_shells $?
fi

exit $status
