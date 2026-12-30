#!/bin/zsh
# Builds the glass's workbench alone, without the rest of StrataCore and Strata: in seconds, and with an older Swift.
set -e
cd ${1:-.}
M=build/glass/mini
mkdir -p $M/Sources/StrataCore $M/Sources/Strata $M/Sources/glass $M/Sources/Darkroom
sync() { cmp -s "$1" "$2" || cp "$1" "$2" }
for f in Sources/StrataCore/Glass/*.swift Sources/StrataCore/Math/Beat.swift; do sync $f $M/Sources/StrataCore/${f:t}; done
for f in Sources/Strata/GPU/GPU.swift Sources/Strata/GPU/MTLTextureDescriptor+Kernel.swift Sources/Strata/Microscope/Lab.swift Sources/Strata/Glass/Pane.swift; do sync $f $M/Sources/Strata/${f:t}; done
for f in tools/glass/*.swift; do sync $f $M/Sources/glass/${f:t}; done
for f in tools/darkroom/*.swift; do sync $f $M/Sources/Darkroom/${f:t}; done
{ print 'import Foundation'; sed -n '/^\/\/\/ Random numbers from a seed/,/^}/p' Sources/StrataCore/Battle/Field+Making.swift } > $M/dice.new; sync $M/dice.new $M/Sources/StrataCore/Dice.swift
print 'import Foundation\nextension GPU { static func build(of library: URL) -> String { "" } }' > $M/gpu.new; sync $M/gpu.new $M/Sources/Strata/Build.swift
cat > $M/package.new <<'P'
// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Glass", platforms: [.macOS(.v14)], targets: [
    .target(name: "StrataCore"), .target(name: "Strata", dependencies: ["StrataCore"]), .target(name: "Darkroom"), .executableTarget(name: "glass", dependencies: ["Strata", "StrataCore", "Darkroom"])])
P
sync $M/package.new $M/Package.swift
xcrun metal -O3 -std=metal3.1 Shaders/Glass/Glass.metal -o build/glass/new.metallib && mv -f build/glass/new.metallib build/glass/Glass.metallib
swift build --disable-sandbox -c release -Xswiftc -Xfrontend -Xswiftc -solver-expression-time-threshold=600 --package-path $M 2>&1 | grep -E "error|warning: (var|imm)|Compl" | sort -u | head -30
cp $M/.build/release/glass build/glass/glass.new && mv -f build/glass/glass.new build/glass/glass
