#!/bin/bash
# Exercise the actual runner without iOS view, notification, or live service dependencies.
set -eu
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
{
  printf 'import Foundation\nimport Observation\n'
  sed -n '/^@MainActor @Observable final class ScheduleRunner/,/^  @discardableResult static func notify/{ /static func notify/!p; }' SequelNative/Automations.swift
  printf '  static func notify(_ item:Schedule,requestPermission:Bool) async {}\n}\n'
} > "$tmp/Runner.swift"
swiftc "$@" SequelNative/{Chat,Knowledge,Personal,Providers,CloudWorkspace,Workspace}.swift NativeTests/LinuxDoubles.swift NativeTests/Jobs/Verify.swift "$tmp/Runner.swift" -o "$tmp/verify"
"$tmp/verify"
