#!/usr/bin/env bash
# Runs every ep2 instance and writes results/ep2/<instance>.log.
# Instances with a finished log are skipped, so the script can be restarted.
#
# Usage:  caffeinate -i ./run_all_ep2.sh [jobs]      (jobs = runs at the same time, default 4)
set -euo pipefail

JOBS=${1:-4}

odin build . -o:speed -out:pack
mkdir -p results/ep2

# each instance file is passed to the small sh script as $1
ls data/ep2/ep2-[35]0*-75.2kp | xargs -n 1 -P "$JOBS" sh -c '
    log="results/ep2/$(basename "$1" .2kp).log"
    if grep -q "^best" "$log" 2>/dev/null; then exit 0; fi    # already finished
    echo "start $1"
    ./pack "$1" > "$log" 2>&1
    echo "done  $1"
' _