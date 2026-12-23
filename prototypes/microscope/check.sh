#!/bin/zsh
# Compiles a prototype's shaders without a GPU, as the host joins them at launch: ./check.sh neural
set -euo pipefail
cd "$(dirname "$0")"
out=../../build/microscope
mkdir -p $out
for f in host/Common.metal host/Optics.metal host/Survey.metal $1/${(C)1}.metal; do print "#line 1 \"$f\""; cat $f; print; done > $out/$1.metal
xcrun metal -std=metal3.1 -fsyntax-only $out/$1.metal && print "$1: shaders compile"
