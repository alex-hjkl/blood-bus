# Local verification record

Run on 2026-12-29 on Ubuntu 26.04, Linux x86-64, Blood 0.0.26 (#9278c48e), Clang 21.1.8, dbus-daemon 1.16.2, systemd 259 and playerctl 2.4.1. The Linux x86-64 Blood release archive matched the publisher's SHA-256. Clang and lld came from a locally available toolchain. The playerctl and compiler-rt packages were extracted locally. These tools are only used during development.

| Check | Observed result |
| --- | --- |
| Compiler and lint | Passed, zero lint findings |
| Debug and optimized | 37/37 in each mode with verdict caching disabled |
| Guard pages, both directions | 37/37 in each mode |
| AddressSanitizer, UndefinedBehaviorSanitizer, ThreadSanitizer | 37/37 in each mode |
| Blood VM fuzz | 5,000 cases each for mutated/arbitrary frames, generated container shapes and numerical bit patterns |
| Isolated bus | All five programs passed in both dev and optimized builds |
| Locked Git dependency | Built the README client against a separate local Git snapshot with a fresh package cache |

The sanitizer results describe Blood's test modes. Blood documents UBSan coverage for C/Objective-C, with Blood's own arithmetic and bounds checks separate. The library has no custom C code. The single-owner tests provide little evidence about threaded hosts. Fuzzing is bounded sampling, not an exhaustive safety proof.

The tests cover every prefix of a nested frame, invalid UTF-8, nested lengths and alignment, invalid signatures, noncanonical booleans, both endiannesses, resource budgets, unknown messages, EOF, timeouts, one-byte reads, serial correlation, no-reply calls, queue overflow and repeated failed registration. A Linux /proc/self/fd count was stable across 64 failed registrations.

The review regression tests cover terminal arrays at depth 65, property lookup across interfaces, reply destinations, owner pinning and activation using simulated driver responses. A saturated Unix listener produced an I/O failure within the two-second test deadline.

The acceptance script used a fresh daemon. It exercised discovery, metadata, playback controls, volume reads and writes, invalid and read-only writes, property signals, introspection and graceful exit. The independent participants included playerctl, gdbus, busctl, dbus-send and two dbus-python fixtures. No live system bus or graphical desktop was tested.

## Benchmarks

Blood's optimized harness, 20 samples, 25 ms minimum, one local run. These measure message processing, excluding the daemon and transport. Timing depends on CPU and system load.

| Operation | Median ns/iteration | p95 ns/iteration |
| --- | ---: | ---: |
| Decode a nested MPRIS metadata change | 786.4 | 795.3 |
| Encode the metadata change | 470.6 | 477.6 |
| Encode ListNames | 177.4 | 181.0 |

Reproduce with `BLOOD_NO_VERDICT_CACHE=1 make verify` and `scripts/examples.sh --dev && scripts/interop.sh`. The CI workflow targets Ubuntu 24.04 with Clang 18. It has not been run on GitHub Actions. See [protocol limits](PROTOCOL.md) for deployment considerations.
