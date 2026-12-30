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
