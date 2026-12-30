#!/usr/bin/env bash
# Exercise Git dependency resolution outside the development workspace.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/library" "$tmp/app"
cp -R src examples tests package.blood package.lock workspace.blood "$tmp/library"
(
    cd "$tmp/library"
    git init -q
    git add .
    git -c user.name=Test -c user.email=test@example.invalid commit -qm snapshot
    git tag v0.1.0
)
"${PYTHON:-/usr/bin/python3}" tests/docs.py "$tmp/app"
toolchain=$(grep -o 'toolchain: "[^"]*"' workspace.blood)
cat >"$tmp/app/package.blood" <<MANIFEST
Package {
    name: "app"
    $toolchain
    caps: [.Net, .Clock, .Env, .Fs, .Random]
    ffi: Ffi {}
}
MANIFEST
cd "$tmp/app"
export BLOOD_PKG_CACHE="$tmp/cache"
blood pkg add "file://$tmp/library" --name bus --tag v0.1.0 --allow-ffi \
    --caps .Net --caps .Clock --caps .Env --caps .Fs --caps .Random
blood --frozen check
blood --frozen build app.main -o client

# A consumer cannot leak a connection, use it after close, or forge received data.
reject() {
    cat >misuse.blood <<BLOOD
namespace app.misuse
fn misuse(until: u64) needs { std.os.Libc, std.sys.Clock, std.sys.Env, std.sys.Net, std.sys.Poll } fails { bus.Error, std.sys.IoError } {
    let c = bus.session(until)?
    $1
}
BLOOD
    if blood --frozen check >diagnostic 2>&1; then
        echo "Unexpectedly accepted $1" >&2
        exit 1
    fi
    grep -q "$2" diagnostic || { cat diagnostic >&2; exit 1; }
}
reject 'let _ = c.receive(until)?' linear_not_consumed
reject 'bus.Connection.close(move c); let _ = c.receive(until)?' use_after_move
reject 'defer bus.Connection.close(move c); let m = c.receive(until)?; m.serial = 9' sealed_field_write
echo 'External consumer and ownership checks passed'
