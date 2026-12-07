# Shared Sparkle helpers. Sourced by build-app.sh and release.sh (cwd = repo root).
# Never prints or copies the EdDSA private key.

sparkle_framework_src() {
  local xc slice
  xc="$(find .build/artifacts -type d -name 'Sparkle.xcframework' 2>/dev/null | head -1)"
  if [ -n "$xc" ]; then
    if [ -d "$xc/macos-arm64/Sparkle.framework" ]; then
      echo "$xc/macos-arm64/Sparkle.framework"
      return
    fi
    for slice in "$xc"/macos-*/Sparkle.framework; do
      if [ -d "$slice" ]; then
        echo "$slice"
        return
      fi
    done
  fi
  find .build/artifacts -type d -name 'Sparkle.framework' 2>/dev/null | while read -r d; do
    if [ -f "$d/Sparkle" ] || [ -f "$d/Versions/Current/Sparkle" ] || [ -f "$d/Versions/B/Sparkle" ]; then
      echo "$d"
      break
    fi
  done
}

sparkle_bin() {
  local name="$1" f
  while IFS= read -r f; do
    if [ -x "$f" ]; then
      echo "$f"
      return 0
    fi
  done < <(find .build/artifacts -type f -name "$name" 2>/dev/null)
  return 1
}

sparkle_public_key() {
  if [ -n "${HEYKIKI_SPARKLE_PUBLIC_KEY:-}" ]; then
    printf '%s' "$HEYKIKI_SPARKLE_PUBLIC_KEY" | tr -d '[:space:]'
    return
  fi
  local file="${HEYKIKI_SPARKLE_PUBLIC_KEY_FILE:-Config/sparkle-public-key.txt}"
  [ -f "$file" ] || return 0
  grep -v '^#' "$file" | grep -v '^[[:space:]]*$' | head -1 | tr -d '[:space:]'
}

sparkle_key_is_usable() {
  local key="$1"
  [ -n "$key" ] || return 1
  case "$key" in
    *REPLACE_ME*|*placeholder*|*YOUR_PUBLIC_KEY*) return 1 ;;
  esac
  [ "${#key}" -ge 40 ]
}

thin_macho_to_arm64() {
  local f="$1" archs tmp
  archs="$(lipo -archs "$f" 2>/dev/null || true)"
  [ -n "$archs" ] || return 0
  case " $archs " in
    *" arm64 "*) ;;
    *) echo "no arm64 slice: $f ($archs)" >&2; return 1 ;;
  esac
  if [ "$archs" != "arm64" ]; then
    tmp="$f.arm64.$$"
    lipo -thin arm64 "$f" -output "$tmp"
    mv "$tmp" "$f"
  fi
}

thin_tree_to_arm64() {
  local root="$1" f
  while IFS= read -r -d '' f; do
    thin_macho_to_arm64 "$f"
  done < <(find "$root" -type f -print0)
}

verify_arm64_only() {
  local root="$1" f archs bad=0
  while IFS= read -r -d '' f; do
    archs="$(lipo -archs "$f" 2>/dev/null || true)"
    [ -n "$archs" ] || continue
    if [ "$archs" != "arm64" ]; then
      echo "not arm64-only: $f ($archs)" >&2
      bad=1
    fi
  done < <(find "$root" -type f -print0)
  return "$bad"
}

# Sign Sparkle nested code inside-out. Extra args (identity, runtime, timestamp) follow the app path.
# Does not use --deep. Downloader.xpc keeps its entitlements (Sparkle 2.6+).
sign_sparkle_inside_out() {
  local app="$1"; shift
  local fw="$app/Contents/Frameworks/Sparkle.framework"
  [ -d "$fw" ] || { echo "missing $fw" >&2; return 1; }
  local ver="$fw/Versions/Current"
  [ -d "$ver" ] || ver="$fw/Versions/B"
  local sign=(codesign --force "$@")
  if [ -d "$ver/XPCServices/Installer.xpc" ]; then
    "${sign[@]}" "$ver/XPCServices/Installer.xpc"
  fi
  if [ -d "$ver/XPCServices/Downloader.xpc" ]; then
    "${sign[@]}" --preserve-metadata=entitlements "$ver/XPCServices/Downloader.xpc"
  fi
  if [ -e "$ver/Autoupdate" ]; then
    "${sign[@]}" "$ver/Autoupdate"
  fi
  if [ -d "$ver/Updater.app" ]; then
    "${sign[@]}" "$ver/Updater.app"
  fi
  "${sign[@]}" "$fw"
}
