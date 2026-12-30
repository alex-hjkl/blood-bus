# Local verification record

Run on 2026-12-30 on Ubuntu 26.04, Linux x86-64, Blood 0.0.27 (#b574eb11), Clang 21.1.8, dbus-daemon 1.16.2, dbus-broker 37, systemd 259 and playerctl 2.4.1. The Linux x86-64 Blood release archive matched the publisher's SHA-256. Clang and lld came from a locally available toolchain. The playerctl and compiler-rt packages were extracted locally. These tools are only used during development.

| Check | Observed result |
| --- | --- |
| Compiler and lint | Passed, zero lint findings |
| Debug and optimized | 57/57 in each mode with verdict caching disabled |
| Guard pages, both directions | 57/57 in each mode |
| AddressSanitizer, UndefinedBehaviorSanitizer, ThreadSanitizer | 57/57 in each mode |
| Blood VM fuzz | 5,000 cases each for mutated/arbitrary frames, generated container shapes, malformed nested array lengths and numerical bit patterns |
| Native socket tests | 5,000 seeds each for authentication truncation with descriptor checks and randomized submit, cancel, flush and dispatch sequences |
| Isolated bus | The isolated acceptance suite passed in both dev and optimized builds |
| Locked Git dependency | Checked and built the README client against a local Git snapshot with a fresh package cache. A negative compilation test rejected a write to a received serial |

The sanitizer results describe Blood's test modes. Blood documents UBSan coverage for C/Objective-C, with Blood's own arithmetic and bounds checks separate. The library has no custom C code. The single-owner tests provide little evidence about threaded hosts. Fuzzing is bounded sampling, not an exhaustive safety proof.

The nested property test measured zero additional heap allocations when moving a decoded dictionary out of a Properties.Get reply with `Box.into_inner`. It also checked a mismatched empty array signature and remote error propagation.

The tests cover every prefix of a nested frame, invalid UTF-8, nested lengths and alignment, invalid signatures, noncanonical booleans, both endiannesses, resource budgets, unknown messages, EOF, timeouts, one-byte reads, serial correlation, no-reply calls, queue overflow and repeated failed registration. A Linux /proc/self/fd count was stable across 64 failed registrations.

The review regression tests cover terminal arrays at depth 65, property lookup across interfaces, reply destinations, owner pinning and activation using simulated driver responses. A saturated Unix listener produced an I/O failure within the two-second test deadline.

The acceptance script used a fresh daemon. It exercised discovery, metadata, playback controls, volume reads and writes, invalid and read-only writes, property signals, introspection and graceful exit. The independent participants included playerctl, gdbus, busctl, dbus-send and two dbus-python fixtures. A separate read-only test on the live desktop queried an existing notification service and received six capabilities. It did not display notifications or test tray rendering. The live system bus was not tested.

The GLib differential check generated 256 messages across both byte orders. The standalone Blood codec decoded and re-encoded them, then GLib compared each body and checked its serial and member. Tests also exercised 2,048 signals interleaved with 64 calls, queue budget recovery, rejection of excessive expanded nodes and a stalled writer.

The managed service ran against two isolated daemons. After an Echo call, the first daemon exited. The service connected to the second address and reclaimed its name. Recursive gdbus introspection found the declared signal. busctl read the machine ID, changed the Label property and saw the update in GetManagedObjects. A broadcast signal reached the restored subscription and stopped the service.

An independent Python loopback peer checked the TCP and nonce-TCP client preambles, a challenge against a disposable private keyring, the response digest and the Hello exchange with GLib. An unexpected context failed before a proof was sent. A separate loopback dbus-daemon accepted DBUS_COOKIE_SHA1, Hello and ListNames. Its temporary NSS identity and keyring were isolated with libnss-wrapper. AppArmor mediation was disabled only in that test daemon’s configuration because the local daemon could not query peer confinement over TCP. Nonce-TCP was tested with the Python peer only. Unit tests covered out-of-order replies, unexpected senders, expiry, cancellation after starting a 4 MiB frame, atomic response queuing and typed method dispatch. Protocol ceiling tests used synthetic lengths, without allocating a complete 128 MiB message.

The pipeline fixture used two Blood clients on each of dbus-daemon and dbus-broker. It queued eight calls per batch, checked overflow on a ninth, cancelled one after delivery, answered in reverse order and distinguished late returns from tracked replies. A third connection closed without answering and the client received a driver fault. Regression tests checked mixed reader rejection and aggregate ObjectManager byte and node admission, including rollback on a remote Set and capacity recovery after removal.

## Benchmarks

Blood's optimized harness, 20 samples, 25 ms minimum, one local run. These measure message processing, excluding the daemon and transport. Timing depends on CPU and system load.

| Operation | Median ns/iteration | p95 ns/iteration |
| --- | ---: | ---: |
| Decode a nested MPRIS metadata change | 850.5 | 856.4 |
| Encode the metadata change | 501.0 | 505.3 |
| Encode ListNames | 166.4 | 171.5 |
| Encode 256 nested records | 8,768.9 | 8,917.4 |
| Build a snapshot of 256 objects with one property each | 97,240 | 131,526 |

Before indexing type boundaries, a separate 10-sample run measured 16,172 ns for the same record array. Small-message results varied. For example, metadata decoding measured 781 ns in that earlier run.

The optimized latency probe made 500 synchronous Peer.Ping calls per mode against the example under an isolated daemon. A well-known destination averaged 64,186 ns per call and 4,500 total client allocations. A proxy pinned once before timing averaged 40,601 ns and 1,500 allocations. Peak client RSS across both modes was 2,260,992 bytes. These figures include scheduling and process overhead. They are local observations, not performance guarantees.

The optimized pipeline fixture averaged 16,502 ns per call on dbus-daemon and 13,682 ns on dbus-broker over 800 calls each. This measures batch throughput including both clients, queue checks and cancellation.

Reproduce with `BLOOD_NO_VERDICT_CACHE=1 make verify extended` and `scripts/examples.sh --dev && scripts/interop.sh`. The CI workflow targets Ubuntu 24.04 on x86-64 and ARM64 with Clang 18. Only x86-64 ran locally. It has not been run on GitHub Actions. See [protocol limits](PROTOCOL.md) for deployment considerations.
