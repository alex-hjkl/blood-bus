#!/usr/bin/env bash
# Install the pinned Linux x86-64 distribution into an untracked directory.
set -euo pipefail
version=$(sed -n 's/.*toolchain: "\([^"]*\)".*/\1/p' package.blood)
[[ $(uname -sm) == 'Linux x86_64' && "$version" == 0.0.26 ]]
archive=blood-$version-linux-x86_64.tar.gz
mkdir -p .tools
cd .tools
curl --fail --location --retry 3 "https://github.com/anomalyco/blood/releases/download/v$version/$archive" -o "$archive"
echo "48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6  $archive" | sha256sum --check
tar -xzf "$archive"
./blood -V
