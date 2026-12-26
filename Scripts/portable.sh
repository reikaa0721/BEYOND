#!/usr/bin/env bash
# Swift on Linux. Test shared mathematics, state transitions and sample generation only.
set -euo pipefail
root=$(cd "$(dirname "$0")"/.. && pwd)
dest="$root/build/portable"
mkdir -p "$dest"/{Sources/BEYOND,Tests/BEYONDTests}
cd "$dest"
cat > Package.swift <<'SWIFT'
// swift-tools-version:5.10
import PackageDescription
let package = Package(name: "BEYOND", dependencies: [
    .package(url: "https://github.com/keyvariable/kvSIMD.swift.git", revision: "d95f3590b28ffc35c51d570a521daea1ce74e490")
], targets: [
    .target(name: "BEYOND", dependencies: [.product(name: "kvSIMD", package: "kvSIMD.swift")]),
    .testTarget(name: "BEYONDTests", dependencies: ["BEYOND"])
])
SWIFT
cp "$root"/Tests/*.swift Tests/BEYONDTests/
cp "$root"/App/Spatial.swift Sources/BEYOND/
sed -n '/^struct ViewState/,/^}/p' "$root/App/Renderer.swift" > Sources/BEYOND/State.swift
{
  echo 'import Foundation'
  echo '@MainActor final class Soundscape {'
  sed -n '/nonisolated static func compose/,$p' "$root/App/Soundscape.swift"
} > Sources/BEYOND/Soundscape.swift
swift test -c release
