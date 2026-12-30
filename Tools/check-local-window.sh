#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$PWD/.build/local-window-check"
mkdir -p "$dir"
export CLANG_MODULE_CACHE_PATH="$dir/ModuleCache"
target="$(uname -m)-apple-macosx27.0"
swiftc -target "$target" -parse-as-library -whole-module-optimization -emit-object -emit-module \
  -module-name ThumbCore -emit-module-path "$dir/ThumbCore.swiftmodule" \
  Sources/ThumbCore/*.swift -o "$dir/ThumbCore.o"
sources=()
for file in Sources/ThumbDock/*.swift; do
  case "$file" in
    */Launcher.swift|*/WindowPreviews.swift|*/SelfTest.swift) continue ;;
  esac
  sources+=("$file")
done
swiftc -target "$target" -parse-as-library -I "$dir" "${sources[@]}" Tools/LocalWindowCheck.swift \
  "$dir/ThumbCore.o" -o "$dir/Check"
if [[ "${1:-}" != "--build-only" ]]; then "$dir/Check" "$@"; fi
