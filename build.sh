#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-$PWD/dist}"
app="$out/ThumbDock.app"
if [[ -e "$app" || -L "$app" ]]; then
  echo "为避免覆盖已授权的应用，请另选输出目录，如 ./build.sh dist/test-2" >&2
  exit 1
fi
identity="${THUMBDOCK_SIGN_IDENTITY:--}"
if [[ "$identity" == "-" ]]; then
  echo "本次使用临时签名。重新构建会改变应用身份，系统可能要求重新添加此应用。" >&2
fi
swift build -c release --product ThumbDock --disable-sandbox --cache-path "$PWD/.build/cache"
bin="$(swift build -c release --show-bin-path --disable-sandbox --cache-path "$PWD/.build/cache")"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/ThumbDock" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/*.icns Resources/*.png "$app/Contents/Resources"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign "$identity" --timestamp=none "$app"
codesign --verify --deep --strict "$app"
codesign -d -r- "$app"
echo "$app"
