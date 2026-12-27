#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
dir="$(mktemp -d "$PWD/.build/relaunch.noindex.XXXXXX")"
app="$dir/RestartCheck.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleName</key><string>ThumbDock Restart Check</string>
<key>CFBundleExecutable</key><string>RestartCheck</string>
<key>CFBundleIdentifier</key><string>local.thumbdock.relaunchcheck</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
export CLANG_MODULE_CACHE_PATH="$PWD/.build/local-window-check/ModuleCache"
target="$(uname -m)-apple-macosx27.0"
swiftc -target "$target" -parse-as-library -emit-object -emit-module -module-name ThumbCore \
  -emit-module-path "$dir/ThumbCore.swiftmodule" Sources/ThumbCore/InterfaceLanguage.swift -o "$dir/ThumbCore.o"
swiftc -target "$target" -parse-as-library -I "$dir" "$dir/ThumbCore.o" \
  Sources/ThumbDock/{Access,Appearance,PermissionGuide,PermissionRelaunch}.swift Tools/RelaunchCheck.swift \
  -o "$app/Contents/MacOS/RestartCheck"
codesign --force --sign - --timestamp=none "$app"
if [[ "${1:-}" == "--build-only" ]]; then echo "$app"; exit 0; fi
open -g -n "$app"
for ((i=0; i<125; i++)); do
  if [[ -f "$dir/result.txt" ]] && grep -Eq 'PASS|FAIL' "$dir/result.txt"; then break; fi
  sleep 0.2
done
cat "$dir/result.txt"
grep -q 'PASS replacement' "$dir/result.txt"
