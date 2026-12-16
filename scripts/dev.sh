#!/usr/bin/env bash
# Opens a developer link in HeyKiki: ./scripts/dev.sh mock-media, ./scripts/dev.sh "ai/ask?text=hello"
# HeyKiki only takes a link that carries the key in this private file, so a website can't use them.
set -euo pipefail
[ $# -eq 1 ] || { echo "usage: $0 <link>, e.g. $0 mock-media" >&2; exit 64; }
DIR="$HOME/Library/Application Support/HeyKiki"
KEY="$DIR/dev-link-key"
if [ ! -s "$KEY" ]; then
  mkdir -p "$DIR"
  (umask 077; openssl rand -hex 16 > "$KEY")
fi
case "$1" in *\?*) SEP="&" ;; *) SEP="?" ;; esac
open "heykiki://dev/$1${SEP}devkey=$(cat "$KEY")"
