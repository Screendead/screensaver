#!/bin/bash
# Builds the cracks' own tool in a few seconds: build/glass/cracks. Dice is one of many things in its file.
set -e
cd "$(dirname "$0")/../.."
mkdir -p build/glass
awk 'BEGIN { print "import Foundation" } /^package struct Dice/ { on = 1 } on { print } on && /^}/ { exit }' Sources/StrataCore/Battle/Field+Making.swift > build/glass/Dice.swift
swiftc -O -wmo -package-name strata -module-name Cracking tools/cracks/main.swift Sources/StrataCore/Glass/Cracks.swift build/glass/Dice.swift -o build/glass/cracks
