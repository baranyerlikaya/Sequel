#!/bin/bash
# Run from the extracted Xcode project on a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! xcrun --find simctl >/dev/null 2>&1; then
  echo "Open Xcode 26 or later and install the iOS 26 simulator runtime first."
  exit 1
fi
out=$(mktemp -d "$PWD/Sequel-Screens.XXXXXXXX")
bash NativeTests/capture.sh "$out"
(
  cd "$out"
  zip -q Sequel-iOS.zip iPhone-*.png iPad-*.png
)
cp NativeTests/gallery.html "$out/index.html"
echo "Saved simulator screenshots in $out"
open "$out/index.html"
