#!/bin/bash
set -euo pipefail
cd -P "$(dirname "$0")"
umask 022
target="$(uname -m)-apple-macosx14.0"
root="$PWD"
build="$root/build"
cache="$build/ModuleCache"
destination="$build/VectorScroll.app"
if [[ -L "$build" || -L "$cache" || -L "$destination" ]]; then
    echo "Путь сборки, кеш модулей и пакет приложения не должны быть символьными ссылками." >&2
    exit 1
fi
mkdir -p "$build"
work="$(mktemp -d "$build/.VectorScroll.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
export TMPDIR="$work/"
app="$work/VectorScroll.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -swift-version 6 -O -whole-module-optimization -parse-as-library \
    -module-cache-path "$cache" -target "$target" \
    Sources/*.swift -o "$app/Contents/MacOS/VectorScroll"
cp -X Resources/Info.plist "$app/Contents/"
(
    cd "$work"
    xcrun swift -module-cache-path "$cache" "$root/Tools/MakeIcon.swift"
    iconutil -c icns VectorScroll.iconset -o "$app/Contents/Resources/VectorScroll.icns"
)
plutil -lint "$app/Contents/Info.plist" Resources/VectorScroll.entitlements
codesign --force --sign - --timestamp=none --options runtime \
    --entitlements Resources/VectorScroll.entitlements "$app"
codesign --verify --strict --verbose=2 "$app"

# Keep the last working package intact until the new one passes verification.
if [[ -e "$destination" ]]; then
    if [[ ! -d "$destination" || -L "$destination" ]]; then
        echo "Не удалось заменить пакет. Проверьте путь $destination." >&2
        exit 1
    fi
    backup="$(mktemp -d "$build/previous.XXXXXXXX")"
    mv "$destination" "$backup/"
    echo "Предыдущая сборка сохранена в $backup/VectorScroll.app" >&2
fi
mv "$app" "$build/"
echo "$destination"
