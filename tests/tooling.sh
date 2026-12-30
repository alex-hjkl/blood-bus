#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# A custom interpreter must run even when the distribution Python is available.
printf '#!/bin/sh\nexit 42\n' > "$tmp/custom python"
chmod +x "$tmp/custom python"
status=0
PYTHON="$tmp/custom python" bash tests/interop.sh || status=$?
[[ $status == 42 ]] || { echo "interop ignored PYTHON (exit $status)" >&2; exit 1; }

# Reject unsupported declarations before printing a partial module.
for type in h su; do
    echo "<node><interface name='org.test.A'><method name='Test'><arg type='$type'/></method></interface></node>" > "$tmp/input.xml"
    if "${PYTHON:-/usr/bin/python3}" tools/proxy.py "$tmp/input.xml" org.test.A app.test > "$tmp/code" 2> "$tmp/error"; then
        exit 1
    fi
    grep -q 'unsupported argument' "$tmp/error"
    test ! -s "$tmp/code"
done

# Preserve argument names when safe and respect property access modes.
just proxy tests/proxy.xml org.example.Bell app.bell "$tmp/out.blood"
grep -Fq 'move message: str, move arg1: u32' "$tmp/out.blood"
just proxy tests/proxy.xml org.mpris.MediaPlayer2.Player app.player "$tmp/out.blood"
grep -q 'set_Settings' "$tmp/out.blood"
if grep -Eq 'get_Settings|set_Metadata' "$tmp/out.blood"; then exit 1; fi

# A bad direction should identify the declaration and leave existing output intact.
cp "$tmp/out.blood" "$tmp/original"
sed 's/direction="in"/direction="sideways"/' tests/proxy.xml > "$tmp/bad.xml"
if just proxy "$tmp/bad.xml" org.example.Bell app.bell "$tmp/out.blood" 2>"$tmp/error"; then exit 1; fi
grep -q 'Echo.*direction.*sideways' "$tmp/error"
cmp "$tmp/original" "$tmp/out.blood"
