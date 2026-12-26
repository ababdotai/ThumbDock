#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-$PWD/dist}"
app="$out/ThumbDock.app"
if [[ -e "$app" && ! -f "$app/Contents/MacOS/ThumbDock" ]]; then
  echo "目标已存在，请选择其他输出目录" >&2
  exit 1
fi
swift build -c release --product ThumbDock --disable-sandbox --cache-path "$PWD/.build/cache"
bin="$(swift build -c release --show-bin-path --disable-sandbox --cache-path "$PWD/.build/cache")"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/ThumbDock" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/*.icns Resources/*.png "$app/Contents/Resources"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
echo "$app"
