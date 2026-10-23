#!/usr/bin/env bash
# Developer screenshots of the Island activities. Requires developer mode
# (defaults write com.misbah.nudge NudgeDeveloperMode -bool YES) and a freshly launched Nudge.
# Uses nudge://dev/... triggers only; never touches ~/Downloads or the real calendar.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-build/shots}"; mkdir -p "$OUT"
STATE="$HOME/Library/Application Support/Nudge/debug-state.json"
shot() { sleep "${2:-0.9}"; screencapture -x -R 306,0,900,260 "$OUT/$1.png"; echo "captured $1"; }
state() { open "nudge://dev/state"; sleep 0.5; /usr/bin/python3 -c "import json,sys;d=json.load(open(sys.argv[1]));print('$1', {k:d.get(k) for k in ['presentation','contentKind','activity','timer','battery','downloads','calendar']})" "$STATE"; }
open "nudge://dev/timer-picker"; shot a01-timer-picker 1.0
open "nudge://collapse"; sleep 0.8
open "nudge://dev/timer/1500"; shot a02-timer-compact 1.0; state timer-compact
open "nudge://expand"; shot a03-timer-expanded 1.0; state timer-expanded
open "nudge://dev/download"; sleep 0.8; state held-while-expanded
open "nudge://dev/timer-pause"; shot a04-timer-paused 0.8
open "nudge://collapse"; sleep 0.4; state released-after-collapse; shot a05-download-notice 0.5
sleep 5.5; state after-download-autodismiss
open "nudge://dev/timer-done"; shot a06-timer-done 0.8; state timer-done
sleep 6.5
open "nudge://dev/battery/charging"; shot a07-battery-charging 0.8
sleep 4
open "nudge://dev/battery/unplugged"; shot a08-battery-unplugged 0.8
sleep 4
open "nudge://dev/battery/low"; shot a09-battery-low 0.8
sleep 5.5
open "nudge://dev/calendar"; shot a10-calendar-join 0.8
sleep 10.5
open "nudge://dev/timer/4"; sleep 5.5; state real-4s-timer-finished; shot a11-real-timer-finish 0.1
sleep 6.5; state final
