#!/usr/bin/env bash
# Install the pinned Linux distribution into an untracked directory.
set -euo pipefail
version=$(sed -n 's/.*toolchain: "\([^"]*\)".*/\1/p' package.blood)
[[ "$version" == 0.0.27 ]]
case "$(uname -sm)" in
    "Linux x86_64") arch=x86_64; digest=cf8ed8424b7a6bf28425c3464ba9f4d4c005bd0a3c424a14df612ece0e28878a ;;
    "Linux aarch64") arch=arm64; digest=ad4bcbe4fe12e65ca046b0d20f3ee0da6071c7149c9a466cf1626da9133971a8 ;;
    *) echo "Unsupported system" >&2; exit 1 ;;
esac
archive=blood-$version-linux-$arch.tar.gz
mkdir -p .tools
cd .tools
curl --fail --location --retry 3 "https://github.com/anomalyco/blood/releases/download/v$version/$archive" -o "$archive"
echo "$digest  $archive" | sha256sum --check
tar -xzf "$archive"
./blood -V
