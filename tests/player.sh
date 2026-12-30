#!/usr/bin/env bash
# Drive the example player with playerctl. Run inside dbus-run-session.
set -euo pipefail
build/mpris &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
gdbus wait --session --timeout 5 org.mpris.MediaPlayer2.blood
busctl --user tree org.mpris.MediaPlayer2.blood
playerctl -p blood play
playerctl -p blood status
playerctl -p blood metadata
build/control
busctl --user call org.mpris.MediaPlayer2.blood /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2 Quit
wait "$pid"
