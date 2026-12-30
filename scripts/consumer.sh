#!/usr/bin/env bash
# Build the documented client against a locked, isolated Git snapshot.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work"/{lib,app}
cp -R src examples package.blood README.md PROTOCOL.md "$work/lib/"
git -C "$work/lib" init -q
git -C "$work/lib" add .
git -C "$work/lib" -c user.name=Test -c user.email=test@example.invalid commit -qm fixture
rev=$(git -C "$work/lib" rev-parse HEAD)
sed -n '/^```blood$/,/^```$/p' README.md | sed '1d;$d' > "$work/app/main.blood"
cat > "$work/app/package.blood" <<MANIFEST
Package {
    name: "app"
$(grep "toolchain:" "$work/lib/package.blood")
    caps: [.Net, .Clock, .Env, .Fs, .Random]
    ffi: .Some { value: Ffi {} }
    deps: [Dep { name: "bus", allow_ffi: true, source: .Git { url: "file://$work/lib", rev: "$rev" }, caps: [.Net, .Clock, .Env, .Fs, .Random] }]
}
MANIFEST
cd "$work/app"
export BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_PKG_CACHE="$work/cache"
blood pkg lock
blood --frozen check
blood --frozen build app.main -o client

# Check the public boundary from a different package.
sed -i '/result.check()/i\        result.serial = 9' main.blood
if blood --frozen check >diagnostic 2>&1; then
    echo "consumer was able to mutate a received serial" >&2
    exit 1
fi
grep -q "rejected sealed_field_write: serial" diagnostic || { cat diagnostic; exit 1; }
