#!/bin/zsh
# Opens a separate test copy of Contrail with its own logbook and settings, against pretend services on this computer.
# Never touches the real logbook, the keychain key, notifications or the calendar.
# Usage: tools/test-copy.sh [app arguments]   Stop: tools/test-copy.sh stop
# REAL_FEEDS=1 before it uses the real free sources (radar, FAA, weather stations, gates) instead. FlightAware stays pretend.
cd "$(dirname "$0")/.." || exit 1
D="$PWD/build/test-data"; mkdir -p "$D"
for n in app mock; do
  p=$(cat "$D/$n.pid" 2>/dev/null)
  [ -n "$p" ] && ps -o command= -p "$p" | grep -qE "build/Contrail.app/|mock-flightaware" && kill "$p"
  rm -f "$D/$n.pid"
done
[ "$1" = stop ] && exit 0
python3 tools/mock-flightaware.py > "$D/mock.log" 2>&1 & echo $! > "$D/mock.pid"
disown; sleep 1
FREE=${REAL_FEEDS:+real}
# The folder name can hold brackets, which pgrep would read as a pattern.
M="$(printf %s "$PWD" | sed 's/[][().+*?^$|{}\\]/\\&/g')/build/Contrail.app/Contents/MacOS/Contrail"
before=$(pgrep -f "$M")
# -g: opens behind whatever you are doing, never in front of it.
open -g -n --env CONTRAIL_DATA="$D" --env CONTRAIL_API=http://127.0.0.1:8931/aeroapi/ --env CONTRAIL_FREE="${FREE:-http://127.0.0.1:8931/free/}" build/Contrail.app --args "$@"; sleep 4
for p in $(pgrep -f "$M"); do echo "$before" | grep -qx "$p" || echo "$p" > "$D/app.pid"; done
