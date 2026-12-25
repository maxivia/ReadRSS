#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
version=$(sed -n 's/.*version = "\([^"]*\)".*/\1/p' quickrss.koplugin/_meta.lua)
test -n "$version"
mkdir -p dist
out="dist/ReadRSS-v${version}.zip"
rm -f "$out"
zip -qr "$out" quickrss.koplugin LICENSE README.md 使用说明.txt
unzip -t "$out" >/dev/null
printf '%s\n' "$out"
