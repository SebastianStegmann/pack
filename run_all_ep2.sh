#!/usr/bin/env bash
# Runs every ep2 instance and writes <out>/<instance>.log.
# Instances with a finished log in <out> are skipped, so the script can be restarted.
#
# Usage:  ./run_ep2.sh <out folder> [jobs]
#   e.g.  ./run_ep2.sh results/ep2-test 6
set -euo pipefail

export OUT=${1:?"give an output folder, e.g. results/ep2-norot"}
JOBS=${2:-6}

odin build . -o:speed -out:pack
mkdir -p "$OUT"

ls data/ep2/*.2kp | xargs -n 1 -P "$JOBS" sh -c '
    log="$OUT/$(basename "$1" .2kp).log"
    if grep -q "^best" "$log" 2>/dev/null; then exit 0; fi    # already finished
    echo "start $1"
    ./pack "$1" > "$log" 2>&1
    echo "done  $1"
' _