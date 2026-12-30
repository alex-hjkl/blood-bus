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
"${PYTHON:-/usr/bin/python3}" tools/proxy.py tests/proxy.xml org.example.Bell app.bell > "$tmp/app/proxy.blood"
toolchain=$(grep -o 'toolchain: "[^"]*"' workspace.blood)
cat >"$tmp/app/package.blood" <<MANIFEST
Package {
    name: "app"
    $toolchain
    caps: [.Net, .Clock, .Env, .Fs, .Random]
    ffi: Ffi {}
}
MANIFEST
cp build/bell "$tmp/app/bell"
cd "$tmp/app"
export BLOOD_PKG_CACHE="$tmp/cache"
blood pkg add "file://$tmp/library" --name bus --tag v0.1.0 --allow-ffi \
    --caps .Net --caps .Clock --caps .Env --caps .Fs --caps .Random
blood --frozen check
blood --frozen build app.main -o client
cat >generated.blood <<'BLOOD'
namespace app.generated
pub fn main() fails { bus.Error, std.sys.IoError } {
    provide { std.sys.Host, std.os.Libc } {
        let until = bus.timeout_ms(5000)
        let c = bus.session(until)?
        defer bus.Connection.close(move c)
        let p = bus.Proxy { destination: "org.example.Bell", path: "/bell", interface: app.bell.INTERFACE.clone() }
        app.bell.call_Ring(mut c, p, until)?
    }
}
BLOOD
blood --frozen build app.generated.main -o generated
for client in client generated; do
    timeout 15 dbus-run-session -- bash -ec '
        ./bell &
        service=$!
        gdbus wait --session --timeout 5 org.example.Bell
        "./$1"
        wait "$service"
    ' bash "$client" | grep -Fx 'Ring!'
done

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
