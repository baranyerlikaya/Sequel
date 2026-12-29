#!/bin/bash
# Linux: Swift, Python 3, OpenSSL and bubblewrap. Trust the temporary cert only in the test process.
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/Sources"
cp SequelNative/{RelayExchange,Chat,Providers,Personal,Knowledge,CloudWorkspace,Workspace}.swift NativeTests/LinuxDoubles.swift NativeTests/Relay/Verify.swift "$tmp/Sources/"
{
  echo 'import Foundation'
  echo 'import FoundationNetworking'
  sed -n '/^final class NoRedirects/,/^}/p' SequelNative/Reply.swift
} > "$tmp/Sources/Redirect.swift"
cat > "$tmp/Package.swift" <<'SWIFT'
// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Test", dependencies: [
  .package(url: "https://github.com/apple/swift-crypto.git", exact: "3.8.0")
], targets: [
  .executableTarget(name: "Test", dependencies: [
    .product(name: "Crypto", package: "swift-crypto")
  ], path: "Sources")
])
SWIFT
swift build --package-path "$tmp" -j 4 "$@"
python3 -B NativeTests/Relay/run.py "$tmp/.build/debug/Test"
