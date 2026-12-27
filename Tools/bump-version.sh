#!/bin/bash
# Only run for a release. Ordinary builds and commits leave versions alone.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -gt 1 ]]; then echo "用法：$0 [patch|minor|major]" >&2; exit 2; fi
plists=(Resources/Info.plist Resources/Receiver-Info.plist)
read_field() { /usr/bin/plutil -extract "$1" raw "$2"; }
version=$(read_field CFBundleShortVersionString "${plists[0]}")
build=$(read_field CFBundleVersion "${plists[0]}")
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ || ! "$build" =~ ^(0|[1-9][0-9]*)$ ]]; then
    echo "请检查版本号和构建号格式。" >&2
    exit 1
fi
IFS=. read -r major minor patch <<< "$version"
case "${1-patch}" in
    patch) next="$major.$minor.$((patch+1))" ;;
    minor) next="$major.$((minor+1)).0" ;;
    major) next="$((major+1)).0.0" ;;
    *) echo "用法：$0 [patch|minor|major]" >&2; exit 2 ;;
esac

if [[ "$(read_field CFBundleShortVersionString "${plists[1]}")" != "$version" ||
      "$(read_field CFBundleVersion "${plists[1]}")" != "$build" ||
      "$(head -n 1 README.md)" != "# ThumbDock $version" ]]; then
    echo "应用、验证工具和 README 的版本信息不一致，请先核对。" >&2
    exit 1
fi
# Preserve key order and indentation in the project's compact XML plists.
for file in "${plists[@]}"; do
    grep -Fq "<key>CFBundleShortVersionString</key><string>$version</string>" "$file"
    grep -Fq "<key>CFBundleVersion</key><string>$build</string>" "$file"
done
sed -i '' -E \
    -e "s|(<key>CFBundleShortVersionString</key><string>)[0-9.]+|\1$next|" \
    -e "s|(<key>CFBundleVersion</key><string>)[0-9]+|\1$((build+1))|" "${plists[@]}"
sed -i '' "1s/^# ThumbDock .*/# ThumbDock $next/" README.md
printf 'ThumbDock %s → %s（构建号 %s）\n' "$version" "$next" "$((build+1))"
