#!/usr/bin/env bash
# Builds (if needed) and (re)launches Nudge. Optional env overrides are read from .env (see .env.example).
set -euo pipefail
cd "$(dirname "$0")/.."
[ -d build/Nudge.app ] || ./scripts/build-app.sh
# Stop a running copy of *this* app only (matched by its bundle executable path).
pkill -f "Nudge.app/Contents/MacOS/Nudge" 2>/dev/null || true
sleep 0.5
ARGS=()
if [ -f .env ]; then
  while IFS='=' read -r k v; do
    [[ -z "$k" || "$k" == \#* ]] && continue
    ARGS+=(--env "$k=$v")
  done < .env
fi
open ${ARGS[@]+"${ARGS[@]}"} build/Nudge.app
