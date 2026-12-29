#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
cleanup() {
    if [[ -n ${service:-} ]]; then kill "$service" 2>/dev/null || true; fi
    if [[ -n ${daemon:-} ]]; then kill "$daemon" 2>/dev/null || true; fi
    rm -rf "$tmp"
}
trap cleanup EXIT
daemon=$(dbus-daemon --session --fork --print-pid=1 --address="unix:path=$tmp/first")
# The second address belongs to the enclosing isolated session.
DBUS_SESSION_BUS_ADDRESS="unix:path=$tmp/first;$DBUS_SESSION_BUS_ADDRESS" bin/managed &
service=$!
gdbus wait --address "unix:path=$tmp/first" --timeout 4 org.example.Tree
gdbus call --address "unix:path=$tmp/first" -d org.example.Tree -o /app/item -m org.example.Item.Echo hello | grep -F hello
kill "$daemon"
daemon=
gdbus wait --session --timeout 4 org.example.Tree
gdbus introspect --session -d org.example.Tree -o /app --recurse | grep -F '  Changed('
busctl --user call org.example.Tree /app/item org.freedesktop.DBus.Peer GetMachineId | grep -Eq '^s "[0-9a-f]{32}"$'
busctl --user set-property org.example.Tree /app/item org.example.Item Label s updated
busctl --user call org.example.Tree /app org.freedesktop.DBus.ObjectManager GetManagedObjects | grep -F 'updated'
gdbus emit --session --object-path /app --signal org.example.Test.Stop
wait "$service"
service=
