# Local verification record

Run on 2026-12-30 on Ubuntu 26.04, Linux x86-64, Blood 0.0.27 (#b574eb11), Clang 21.1.8, dbus-daemon 1.16.2, systemd 259 and playerctl 2.4.1. The Linux x86-64 Blood release archive matched the publisher's SHA-256. Clang and lld came from a locally available toolchain. The playerctl and compiler-rt packages were extracted locally. These tools are only used during development.

| Check | Observed result |
| --- | --- |
| Compiler and lint | Passed, zero lint findings |
| Debug and optimized | 51/51 in each mode with verdict caching disabled |
| Guard pages, both directions | 51/51 in each mode |
| AddressSanitizer, UndefinedBehaviorSanitizer, ThreadSanitizer | 51/51 in each mode |
| Blood VM fuzz | 5,000 cases each for mutated/arbitrary frames, generated container shapes, malformed nested array lengths and numerical bit patterns |
| Isolated bus | The isolated acceptance suite passed in both dev and optimized builds |
| Locked Git dependency | Checked and built the README client against a local Git snapshot with a fresh package cache. A negative compilation test rejected a write to a received serial |

The sanitizer results describe Blood's test modes. Blood documents UBSan coverage for C/Objective-C, with Blood's own arithmetic and bounds checks separate. The library has no custom C code. The single-owner tests provide little evidence about threaded hosts. Fuzzing is bounded sampling, not an exhaustive safety proof.

The nested property test measured zero additional heap allocations when moving a decoded dictionary out of a Properties.Get reply with `Box.into_inner`. It also checked a mismatched empty array signature and remote error propagation.

The tests cover every prefix of a nested frame, invalid UTF-8, nested lengths and alignment, invalid signatures, noncanonical booleans, both endiannesses, resource budgets, unknown messages, EOF, timeouts, one-byte reads, serial correlation, no-reply calls, queue overflow and repeated failed registration. A Linux /proc/self/fd count was stable across 64 failed registrations.

The review regression tests cover terminal arrays at depth 65, property lookup across interfaces, reply destinations, owner pinning and activation using simulated driver responses. A saturated Unix listener produced an I/O failure within the two-second test deadline.

The acceptance script used a fresh daemon. It exercised discovery, metadata, playback controls, volume reads and writes, invalid and read-only writes, property signals, introspection and graceful exit. The independent participants included playerctl, gdbus, busctl, dbus-send and two dbus-python fixtures. A separate read-only test on the live desktop queried an existing notification service and received six capabilities. It did not display notifications or test tray rendering. The live system bus was not tested.

The GLib differential check generated 256 messages across both byte orders. The standalone Blood codec decoded and re-encoded them, then GLib compared each body and checked its serial and member. Tests also exercised 2,048 signals interleaved with 64 calls, queue budget recovery, rejection of excessive expanded nodes and a stalled writer.

The managed service ran against two isolated daemons. After an Echo call, the first daemon exited. The service connected to the second address and reclaimed its name. Recursive gdbus introspection found the declared signal. busctl read the machine ID, changed the Label property and saw the update in GetManagedObjects. A broadcast signal reached the restored subscription and stopped the service.

An independent Python loopback peer checked the TCP and nonce-TCP client preambles, a challenge against a disposable private keyring, the response digest and the Hello exchange with GLib. An unexpected context failed before a proof was sent. These checks did not use a production TCP daemon. Unit tests covered out-of-order replies, unexpected senders, expiry, cancellation after starting a 4 MiB frame, atomic response queuing and typed method dispatch. Protocol ceiling tests used synthetic lengths, without allocating a complete 128 MiB message.

## Benchmarks

Blood's optimized harness, 20 samples, 25 ms minimum, one local run alongside fuzz testing. These measure message processing, excluding the daemon and transport. Timing depends on CPU and system load.

| Operation | Median ns/iteration | p95 ns/iteration |
| --- | ---: | ---: |
| Decode a nested MPRIS metadata change | 894.0 | 1,126.5 |
| Encode the metadata change | 514.1 | 521.9 |
| Encode ListNames | 173.5 | 175.4 |
| Encode 256 nested records | 9,237.6 | 9,334.1 |

Before indexing type boundaries, a separate 10-sample run measured 16,172 ns for the same record array. Small-message results varied. For example, metadata decoding measured 781 ns in that earlier run.

The optimized latency probe made 500 synchronous Peer.Ping calls per mode against the example under an isolated daemon. A well-known destination averaged 67,834 ns per call and 4,500 total client allocations. A proxy pinned once before timing averaged 37,782 ns and 1,500 allocations. Peak client RSS across both modes was 2,256,896 bytes. These figures include scheduling and process overhead. They are local observations, not performance guarantees.

Reproduce with `BLOOD_NO_VERDICT_CACHE=1 make verify` and `scripts/examples.sh --dev && scripts/interop.sh`. The CI workflow targets Ubuntu 24.04 on x86-64 and ARM64 with Clang 18. Only x86-64 ran locally. It has not been run on GitHub Actions. See [protocol limits](PROTOCOL.md) for deployment considerations.
