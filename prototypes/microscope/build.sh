#!/bin/zsh
# Builds one prototype: ./build.sh neural makes build/microscope/neural, which reads its shaders from here at launch.
set -euo pipefail
cd "$(dirname "$0")"
name=$1 out=../../build/microscope
mkdir -p $out
swiftc -O -swift-version 5 -o $out/$name.new host/Host.swift $name/*.swift
mv -f $out/$name.new $out/$name
