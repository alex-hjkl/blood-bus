#!/usr/bin/env bash
set -euo pipefail
if [[ ${1:-} != isolated ]]; then
    exec timeout 30 dbus-run-session -- bash "$0" isolated
fi

python=${PYTHON:-/usr/bin/python3}
"$python" tests/differential.py
build/list | grep -Fx org.freedesktop.DBus
build/pipeline
"$python" tests/backlog.py
"$python" tests/network.py
bash tests/managed.sh
DBUS_SESSION_BUS_ADDRESS="unix:path=/missing/bus;$DBUS_SESSION_BUS_ADDRESS" build/list | grep -Fx org.freedesktop.DBus
name=org.mpris.MediaPlayer2.blood
path=/org/mpris/MediaPlayer2
iface=org.mpris.MediaPlayer2.Player
props=org.freedesktop.DBus.Properties
tmp=$(mktemp -d)
build/mpris &
pid=$!
cleanup() {
    if [[ -n ${watcher:-} ]]; then kill "$watcher" 2>/dev/null || true; fi
    if [[ -n ${notifications:-} ]]; then kill "$notifications" 2>/dev/null || true; fi
    if [[ -n ${monitor:-} ]]; then kill "$monitor" 2>/dev/null || true; fi
    if [[ -n ${pid:-} ]]; then kill "$pid" 2>/dev/null || true; fi
    rm -rf "$tmp"
}
trap cleanup EXIT
"$python" tests/notifications.py &
notifications=$!
gdbus wait --session --timeout 5 org.freedesktop.Notifications
[[ $(build/notify) == 42 ]]
wait "$notifications"
notifications=
"$python" tests/watcher.py &
watcher=$!
gdbus wait --session --timeout 5 org.kde.StatusNotifierWatcher
build/tray
wait "$watcher"
watcher=
gdbus wait --session --timeout 5 "$name"
gdbus introspect --session -d "$name" -o "$path" > "$tmp/xml"
grep -q "readwrite d Volume" "$tmp/xml"
busctl --user call "$name" "$path" "$props" GetAll s org.freedesktop.DBus.Peer | grep -Fx "a{sv} 0"
busctl --user call "$name" "$path" "$props" Get ss "" Volume | grep -Fx "v d 0.5"
busctl --user tree --list "$name" | grep -Fx "$path"
busctl --user call "$name" / org.freedesktop.DBus.Peer Ping
socket=${DBUS_SESSION_BUS_ADDRESS#unix:path=}
ln -s "${socket%%,*}" "$tmp/bus"
env -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$tmp" build/list | grep -Fx "$name"
build/latency
player() { playerctl -p blood "$@"; }
[[ $(player status) == Stopped ]]
[[ $(player metadata xesam:title) == 'Night Bus' ]]
[[ $(player metadata xesam:artist) == Blood ]]
stdbuf -oL gdbus monitor --session --dest "$name" --object-path "$path" > "$tmp/signals" &
monitor=$!
for i in {1..100}; do
    if grep -q 'owned by' "$tmp/signals"; then break; fi
    sleep .02
done
grep -q 'owned by' "$tmp/signals"
player play
[[ $(player status) == Playing ]]
player play-pause
[[ $(player status) == Paused ]]
player volume 0.75
[[ $(player volume) == 0.750000 ]]
busctl --user get-property "$name" "$path" "$iface" Volume | grep -Fx 'd 0.75'
busctl --user set-property "$name" "$path" "$iface" Volume d 0.25
[[ $(player volume) == 0.250000 ]]
if gdbus call --session -d "$name" -o "$path" -m "$props.Set" "$iface" Volume "<'bad'>" 2>"$tmp/error"; then exit 1; fi
grep -q InvalidArgs "$tmp/error"
[[ $(player volume) == 0.250000 ]]
if gdbus call --session -d "$name" -o "$path" -m "$props.Set" "$iface" PlaybackStatus "<'bad'>" 2>"$tmp/error"; then exit 1; fi
grep -q PropertyReadOnly "$tmp/error"
[[ $(build/control) == 0.375 ]]
dbus-send --session --print-reply --dest="$name" "$path" "$iface.Stop"
[[ $(player status) == Stopped ]]
grep -q 'PropertiesChanged.*PlaybackStatus.*Playing' "$tmp/signals"
grep -q 'PropertiesChanged.*Volume.*0.75' "$tmp/signals"
busctl --user call "$name" "$path" org.mpris.MediaPlayer2 Quit
wait "$pid"
pid=
echo 'Isolated D-Bus interoperability passed'
