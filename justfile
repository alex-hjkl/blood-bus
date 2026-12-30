set positional-arguments
set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

# The peers need the distribution's GLib and dbus-python modules.
python := env("PYTHON", "/usr/bin/python3")

[private]
default:
    @just --list

# Fetch pinned packages. Blood installs a missing pinned compiler.
[group('tools')]
setup:
    BLOOD_TOOLCHAIN_AUTO=1 blood pkg fetch
    just doctor

[group('tools')]
doctor:
    #!/usr/bin/env bash
    set -euo pipefail
    expected=$(sed -n 's/.*toolchain: "\([^"]*\)".*/\1/p' workspace.blood)
    version=$(blood version)
    echo "$version"
    if [[ "$version " != "blood $expected "* ]]; then
        echo "Expected Blood $expected from workspace.blood. Run just setup or check BLOOD_TOOLCHAIN." >&2
        exit 1
    fi
    git --version
    "${BLOOD_CC:-clang}" --version

# Check the additional tools used by the private-bus integration suite.
[group('tools')]
doctor-integration: doctor
    "{{python}}" -c 'import dbus, gi'
    dbus-daemon --version | head -1
    for tool in dbus-run-session dbus-send gdbus busctl playerctl; do command -v "$tool" || { echo "Missing $tool (see docs/development.md)" >&2; exit 1; }; done

# Generate the public API reference from the current source.
[group('tools')]
api:
    @blood map src --sig --docs --limit 1000

# Generate a Blood client from local XML. Optionally replace an output file atomically.
[group('tools')]
proxy xml interface namespace output="":
    @"{{python}}" tools/proxy.py "$1" "$2" "$3" ${4:+--output "$4"}

# Check types, ownership and lint.
[group('verify')]
check:
    blood check
    blood lint

# Run Blood tests and forward filters.
[group('verify')]
test *args:
    blood test --timeout 30 "$@"

# Build the examples and test programs. Pass --release to optimize.
[group('run')]
build mode="--dev":
    mkdir -p build
    for name in bell list mpris control notify tray; do blood build "$1" "examples.$name.main" -o "build/$name"; done
    for name in desktop latency managed network pipeline roundtrip; do blood build "$1" "tests.$name.main" -o "build/$name"; done

# List the names on your session bus.
[group('run')]
dev:
    blood run --dev examples.list.main

# Control the example media player on a private bus.
[group('run')]
player: build
    dbus-run-session -- bash tests/player.sh

# Ask the running notification service for its capabilities. Read-only.
[group('run')]
desktop:
    blood run --dev tests.desktop.main

# Measure codec and object tree performance.
[group('verify')]
bench *args:
    blood bench --samples 20 --min-ms 25 "$@"

# Test against dbus-daemon, GLib, dbus-python and playerctl on private buses.
[group('verify')]
integration mode="--dev": (build mode)
    bash tests/tooling.sh
    bash tests/interop.sh
    bash tests/package.sh

# Test dbus-broker and TCP cookie authentication. Needs dbus-broker and libnss-wrapper.
[group('verify')]
extended: build
    timeout 20 "{{python}}" tests/broker.py
    timeout 15 "{{python}}" tests/tcp.py

[group('verify')]
sanitize:
    for mode in --asan --ubsan --tsan --guard --guard=underflow; do blood test "$mode" --timeout 30; done

[group('verify')]
fuzz count="500":
    blood test --skip-tag socket-seeds --fuzz "$1"
    blood test --tag socket-seeds --engine native --seeds "$1"

[group('verify')]
test-all: test
    blood test --release --timeout 30
    just fuzz

# Run the main CI checks locally.
[group('verify')]
ci: versions check test-all integration

# Verify a release locally without pushing.
[group('release')]
release-check: ci sanitize (integration "--release")

version := `sed -n 's/^ *version: "\([^"]*\)"/\1/p' package.blood`

# Install a compiler and preview migration edits without applying them.
[group('tools')]
upgrade-blood target:
    #!/usr/bin/env bash
    set -euo pipefail
    [[ "$1" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]
    current=$(sed -n 's/.*toolchain: "\([^"]*\)".*/\1/p' workspace.blood)
    test -n "$current"
    blood toolchain install "$1"
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    cp -R *.blood package.lock src examples tests "$tmp/"
    cd "$tmp"
    export BLOOD_TOOLCHAIN="$1"
    blood pkg update
    blood rewrite --from "$current" --to "$1"

[private]
versions:
    @grep -Fq "setup-blood@v$(sed -n 's/.*toolchain: "\([^"]*\)".*/\1/p' workspace.blood)" .github/workflows/ci.yml
    @grep -Fq 'blood-bus@v{{version}} ' README.md
    @if [[ "${GITHUB_REF_TYPE:-}" == tag ]]; then test "$GITHUB_REF_NAME" = "v{{version}}"; fi

# Update the package version and the installation example for review.
[group('release')]
bump next:
    #!/usr/bin/env bash
    set -euo pipefail
    [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
    {{python}} - "$1" '{{version}}' <<'PY'
    from pathlib import Path
    import sys
    new, old = sys.argv[1:]
    changes = {}
    for file, pattern in [('package.blood', 'version: "{}"'), ('README.md', 'blood-bus@v{} ')]:
        path = Path(file)
        text = path.read_text()
        if text.count(pattern.format(old)) != 1:
            sys.exit(f"Expected exactly one version marker in {file}")
        changes[path] = text.replace(pattern.format(old), pattern.format(new))
    for path, text in changes.items():
        path.write_text(text)
    PY
    just versions

# Push the checked tag. GitHub Actions creates a draft after both architectures pass.
[confirm]
[group('release')]
release: versions check test
    #!/usr/bin/env bash
    set -euo pipefail
    [[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] || {
        echo "Release requires a clean main branch" >&2
        exit 1
    }
    tag='v{{version}}'
    if git show-ref --verify --quiet "refs/tags/$tag" || [[ -n "$(git ls-remote origin "refs/tags/$tag")" ]]; then
        echo "Tag $tag already exists" >&2
        exit 1
    fi
    git push --atomic origin HEAD:refs/heads/main "HEAD:refs/tags/$tag"
    git fetch origin "refs/tags/$tag:refs/tags/$tag"
