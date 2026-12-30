# Development

Start with the [build requirements](../README.md#requirements) and install
[just](https://just.systems). Run `just setup` from the repository root to fetch
packages and verify the pinned Blood version, Git and Clang. That is enough
for `just check` and `just test`.

Integration tests also use the following packages, named as on Ubuntu 24.04.

```sh
sudo apt-get install dbus dbus-daemon libglib2.0-bin systemd playerctl \
    python3-dbus python3-gi clang-18 lld-18 libclang-rt-18-dev
just doctor-integration
```

Set `BLOOD_CC=clang-18` for the sanitizers, and `PYTHON` if the system Python with
GLib is not `/usr/bin/python3`. Set `BLOOD_NO_VERDICT_CACHE=1` to rerun unchanged tests.

## Commands

| Command | Checks |
| --- | --- |
| `just doctor` | Check the workspace compiler pin, Git and Clang |
| `just doctor-integration` | Also check Python modules and private-bus tools |
| `just api` | Print public signatures and documentation summaries from source |
| `just check` | Types, ownership, capabilities and lint |
| `just test` | Blood tests. Narrow them with `just test -k TEXT` or `just test --failed` |
| `just fuzz 5000` | Fuzz the codec in the VM and sweep seeds through the socket tests |
| `just sanitize` | ASan, UBSan, TSan and guard pages in both directions |
| `just integration` | Private buses with GLib, dbus-python, busctl and playerctl, then a fresh consumer package that compiles every documentation example |
| `just extended` | dbus-broker and TCP cookie authentication |
| `just ci` | Versions, checks, tests in both modes, fuzzing and integration. CI adds `just extended` |
| `just bench` | Codec and object tree benchmarks |
| `just desktop` | A read-only query to your running notification service |

`just extended` also needs `libnss-wrapper` and `dbus-broker`. Extract the broker
instead of installing it, which would replace the bus on some systems.

```sh
apt-get download dbus-broker
dpkg-deb -x dbus-broker_*.deb .tools/broker
PATH="$PWD/.tools/broker/usr/bin:$PATH" just extended
```

## How the tests are built

- `src/fault_tests.blood` runs the real handshake, framing and queues over Blood's
  simulated network on virtual time. Seeds choose short transfers, spurious EAGAIN,
  jitter and resets.
- Tests tagged `socket-seeds` accept `--seeds START:COUNT`. Rerun one failure with
  `--seeds N:1`, or pass the reported token to `blood test --replay TOKEN`.
- Allocation budgets on codec tests catch hidden clones.
- `tests/differential.py` compares the codec with GLib in both byte orders.
- UBSan covers C only, and this package has none. TSan has little to observe in a
  single-owner library.

## Performance

Decoding a nested metadata signal takes about 0.9 µs and encoding it 0.5 µs on the
author's x86-64 machine. A pinned round trip through dbus-daemon takes about 36 µs with one
client allocation. The owner lookup for a well-known name raises that to about 63 µs.

`request` keeps the lookup because the stock dbus-daemon session policy delivers a
reply forged by an unrelated client. dbus-broker drops it.

## Update Blood

`just upgrade-blood X.Y.Z` installs that toolchain and previews the bundled rewrites
in a temporary copy. Review the output, then update workspace.blood, the CI setup
action, the CI ARM64 archive digest and the README together and run `just ci`.

## Release

Main pushes run on x86-64. Pull requests, manual runs, nightly runs and version tags
also run on ARM64.

1. Run `just bump X.Y.Z`. Review the manifest and installation example, then commit.
2. On clean main, run `just release`. It checks the version, runs local checks and
   tests, rejects an existing tag, then pushes main and the tag together. For a full
   local rehearsal use `just release-check`.
3. GitHub Actions verifies the tag. Only a successful matrix creates a draft with
   generated notes. Review it and select **Publish release**. The tag itself is
   visible immediately after the push.
