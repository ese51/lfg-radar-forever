#!/bin/sh
# Builds release/LFGRadar-<version>.zip from addon/LFGRadar. Re-run after any addon change.
set -e
cd "$(dirname "$0")/.."
luajit tests/run.lua | tail -1
version=$(sed -n 's/^## Version: *//p' addon/LFGRadar/LFGRadar.toc | tr -d '\r')
out="$PWD/release/LFGRadar-$version.zip"
rm -f "$out"
cd addon
zip -X -r "$out" LFGRadar -i '*.toc' '*.lua' '*.xml' '*.tga' '*.ttf' '*.txt'
unzip -t "$out"
