#!/bin/bash
# Capture the running app on dedicated simulators. No signing account or network model required.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-$PWD/Captures}"
mkdir -p "$out"
work=$(mktemp -d)
device=""
cleanup() {
  if [[ -n "$device" ]]; then
    xcrun simctl shutdown "$device" || true
    xcrun simctl delete "$device" || true
    device=""
  fi
}
trap cleanup EXIT
runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json,sys
r=[r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["name"].startswith("iOS 26")]
if not r: sys.exit("Install an iOS 26 Simulator runtime in Xcode.")
print(max(r,key=lambda x:tuple(map(int,x["version"].split("."))))["identifier"])')
bundle=app.sequel.nativechat
xcodebuild -quiet -project Sequel.xcodeproj -scheme Sequel -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work" \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG SEQUEL_CAPTURE' \
   CODE_SIGNING_ALLOWED=NO build
app="$work/Build/Products/Debug-iphonesimulator/Sequel.app"
capture() {
  local view=$1
  local ready="$root/Library/Caches/capture-ready"
  rm -f "$ready"
  SIMCTL_CHILD_SEQUEL_SCREEN="$view" xcrun simctl launch --terminate-running-process "$device" "$bundle" -AppleLanguages '(en)' -AppleLocale en_US
  for _ in {1..60}; do
    if [[ -e "$ready" ]]; then break; fi
    sleep 1
  done
  if [[ ! -e "$ready" ]]; then
    echo "Sequel did not open $view in 60 seconds." >&2
    exit 1
  fi
  sleep 3
  xcrun simctl io "$device" screenshot "$out/$family-$view.png"
  xcrun simctl terminate "$device" "$bundle"
}
for family in iPhone iPad; do
  if [[ "$family" == iPhone ]]; then
    model='com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro'
  else
    model='com.apple.CoreSimulator.SimDeviceType.iPad-Pro-11-inch-M4-8GB'
  fi
  if ! xcrun simctl list devicetypes | grep -F "$model)" >/dev/null; then
    model=$(xcrun simctl list devicetypes -j | python3 -c '
import sys,json
print(next(x["identifier"] for x in json.load(sys.stdin)["devicetypes"] if x["name"].startswith(sys.argv[1]+" ")))' "$family")
  fi
  device=$(xcrun simctl create "Sequel Capture $family" "$model" "$runtime")
  xcrun simctl boot "$device"
  xcrun simctl bootstatus "$device" -b
  xcrun simctl ui "$device" appearance dark
  xcrun simctl install "$device" "$app"
  root=$(xcrun simctl get_app_container "$device" "$bundle" data)
  capture start
  capture agents
  capture editor
  # Isolated, test-only user data. The app never installs these agents.
  python3 NativeTests/sample_chat.py "$root/Library/Application Support/Conversations"
  capture channel
  capture calculus
  capture permission
  capture mention
  capture members
  capture history
  cleanup
done
