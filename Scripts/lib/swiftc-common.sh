# shellcheck shell=bash
#
# Shared by ./Scripts/build.sh and ./Scripts/test.sh: pick a macOS SDK this compiler can
# read, and compile the vendored Swift modules with plain swiftc (no Xcode, no SwiftPM).
#
# Source it from a script that runs with `set -euo pipefail` and has set:
#   ROOT          the repository root
#   TARGET        e.g. arm64-apple-macos14.0
# and, before calling build_module / build_vendored_modules:
#   COMMON_FLAGS  (array) -sdk "$SDK" -target "$TARGET" <optimisation flags> -module-cache-path …
#   MOD_DIR LIB_DIR STAMP_DIR
# The same flags give the same stamps, so build.sh --debug and test.sh share their modules.
#

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

# --- Pick an SDK whose Swift interfaces this compiler can read -----------------
pick_sdk() {
  local cache="$ROOT/.build/manual/sdk.txt"
  local compiler_id
  compiler_id="$(swiftc --version 2>&1 | head -1)"
  if [[ -f "$cache" ]] && [[ "$(head -1 "$cache")" == "$compiler_id" ]] && [[ -d "$(sed -n 2p "$cache")" ]]; then
    sed -n 2p "$cache"; return
  fi
  local candidates=()
  [[ -n "${SDKROOT:-}" ]] && candidates+=("$SDKROOT")
  local clt="/Library/Developer/CommandLineTools/SDKs"
  for s in "$clt"/MacOSX26*.sdk "$clt"/MacOSX.sdk "$(xcrun --show-sdk-path 2>/dev/null || true)" "$clt"/MacOSX*.sdk; do
    [[ -d "$s" ]] && candidates+=("$s")
  done
  local probe="$ROOT/.build/manual/sdk-probe"
  mkdir -p "$probe"
  echo 'import SwiftUI; let _ = Text("x")' > "$probe/probe.swift"
  for sdk in ${candidates[@]+"${candidates[@]}"}; do
    if swiftc -typecheck -sdk "$sdk" -target "$TARGET" "$probe/probe.swift" >/dev/null 2>&1; then
      printf '%s\n%s\n' "$compiler_id" "$sdk" > "$cache"
      echo "$sdk"; return
    fi
  done
  echo "No usable macOS SDK found for $(swiftc --version 2>&1 | head -1)" >&2
  exit 1
}

# --- Vendored dependency modules (rebuilt only when their sources change) ------
build_module() {
  local name="$1"; shift
  local lang="$1"; shift
  local src_dir="$ROOT/Vendor/$name"
  local sources=()
  while IFS= read -r -d '' f; do sources+=("$f"); done < <(find "$src_dir" -name '*.swift' -print0 | sort -z)
  local hash
  hash="$( (printf '%s\n' "${COMMON_FLAGS[@]}" "$lang"; cat "${sources[@]}") | shasum -a 256 | cut -d' ' -f1)"
  if [[ -f "$STAMP_DIR/$name" ]] && [[ "$(cat "$STAMP_DIR/$name")" == "$hash" ]] \
     && [[ -f "$LIB_DIR/lib$name.a" ]] && [[ -d "$MOD_DIR/$name.swiftmodule" || -f "$MOD_DIR/$name.swiftmodule" ]]; then
    return
  fi
  log "Compiling module $name (${#sources[@]} files)"
  swiftc "${COMMON_FLAGS[@]}" -swift-version "$lang" -suppress-warnings \
    -module-name "$name" -parse-as-library \
    -I "$MOD_DIR" \
    -emit-module -emit-module-path "$MOD_DIR/$name.swiftmodule" \
    -emit-library -static -o "$LIB_DIR/lib$name.a" \
    "${sources[@]}"
  echo "$hash" > "$STAMP_DIR/$name"
}

# The vendored modules in dependency order, each with the Swift language mode it needs.
VENDORED_MODULES=(Defaults:5 KeyboardShortcuts:5 LaunchAtLogin:5 SwiftUIIntrospect:5 SkyLightWindow:5 MacroVisionKit:6)
# Linker flags for them (the app and the tests link the same set).
VENDORED_LINK_FLAGS=(-lDefaults -lKeyboardShortcuts -lLaunchAtLogin -lSwiftUIIntrospect -lSkyLightWindow -lMacroVisionKit)
# Apple frameworks newer than Hoverbird's minimum macOS (14): weak-linked, so Hoverbird still launches
# where they don't exist. Code that uses them checks `#available` first.
#   FoundationModels — Apple's on-device model (macOS 26), Assistant/
#   Translation      — on-device translation (macOS 15), SmartActions/
WEAK_FRAMEWORK_FLAGS=(-Xlinker -weak_framework -Xlinker FoundationModels -Xlinker -weak_framework -Xlinker Translation)

build_vendored_modules() {
  local entry
  for entry in "${VENDORED_MODULES[@]}"; do
    build_module "${entry%%:*}" "${entry##*:}"
  done
}

# The app's Swift sources (what build.sh compiles), NUL-separated and sorted.
app_sources() {
  find "$ROOT/boringNotch" -name '*.swift' -not -path '*/Preview Content/*' -print0 | sort -z
}
