#!/usr/bin/env bash
# Install the pinned Linux distribution into an untracked directory.
set -euo pipefail
version=$(sed -n 's/.*toolchain: "\([^"]*\)".*/\1/p' package.blood)
[[ "$version" == 0.0.26 ]]
case "$(uname -sm)" in
    "Linux x86_64") arch=x86_64; digest=48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6 ;;
    "Linux aarch64") arch=arm64; digest=5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870 ;;
    *) echo "Unsupported system" >&2; exit 1 ;;
esac
archive=blood-$version-linux-$arch.tar.gz
mkdir -p .tools
cd .tools
curl --fail --location --retry 3 "https://github.com/anomalyco/blood/releases/download/v$version/$archive" -o "$archive"
echo "$digest  $archive" | sha256sum --check
tar -xzf "$archive"
./blood -V
