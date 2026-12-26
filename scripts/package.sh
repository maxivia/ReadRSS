#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
version=$(sed -n 's/.*version = "\([^"]*\)".*/\1/p' readrss.koplugin/_meta.lua)
test -n "$version"
mkdir -p dist
out="dist/readrss.koplugin-v${version}.zip"
rm -f "$out"
zip -qr "$out" readrss.koplugin LICENSE README.md README.zh-CN.md 使用说明.txt
unzip -t "$out" >/dev/null
printf '%s\n' "$out"
