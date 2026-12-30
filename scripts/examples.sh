#!/usr/bin/env bash
set -euo pipefail
# Workspace members cannot carry a toolchain pin in Blood 0.0.27.
# Preserve the standalone release manifest and move its pin to a temporary root.
root=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p bin
cp -R src examples "$work/"
cp checks/*.blood "$work/examples/"
sed '/toolchain:/d' package.blood > "$work/package.blood"
{ echo 'Workspace { members: [".", "examples"]'; grep 'toolchain:' package.blood; echo '}'; } > "$work/workspace.blood"
cd "$work"
blood check
if [[ ${1:-} == --bench ]]; then
    shift
    blood bench "$@"
    exit 0
fi
for example in list mpris notify control tray roundtrip latency desktop network managed pipeline; do
    blood build "demo.$example.main" "$@" -o "$root/bin/$example"
done
