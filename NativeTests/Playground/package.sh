#!/bin/bash
# Export the native sources to an iPad app playground without Xcode or signing.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:-$PWD/Sequel-iPad.zip}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Sequel.swiftpm"
mkdir "$app"
cp NativeTests/Playground/Package.swift.in "$app/Package.swift"
cp SequelNative/Flow.bin SequelNative/*.swift LICENSE "$app/"
cp -R SequelNative/Assets.xcassets "$app/"
mkdir -p "$app/Assets.xcassets/AccentColor.colorset"
cat > "$app/Assets.xcassets/AccentColor.colorset/Contents.json" <<'JSON'
{"colors":[{"idiom":"universal","color":{"color-space":"srgb","components":{"red":"1.000","green":"1.000","blue":"1.000","alpha":"1.000"}}}],"info":{"author":"xcode","version":1}}
JSON
(cd "$tmp" && zip -qr Sequel-iPad.zip Sequel.swiftpm)
cp "$tmp/Sequel-iPad.zip" "$out"
