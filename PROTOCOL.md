# Protocol support and engineering notes

The normative reference is the [D-Bus specification](https://dbus.freedesktop.org/doc/dbus-specification.html). This package implements a bounded subset for desktop bus connections. It is neither a message bus daemon nor an authentication server.

## Support matrix

| Area | Support | Boundaries |
| --- | --- | --- |
| Protocol version 1 | Encode little endian, decode either byte order | Unknown major versions fail. Unknown nonzero message types are validated and skipped by the transport. The codec exposes `Kind.Unknown` on decode only |
| Message kinds | Calls, returns, errors and signals | Header flags preserved. Use `respond` to suppress replies when requested. Error messages retain remote name and body |
| Header fields | Path, interface, member, error, reply serial, destination, sender, signature | Checks required fields, known field types, duplicates, zero serial, reserved local calls/signals and identifier syntax. Unknown fields are decoded and discarded |
| Basic types | `y b n q i u x t d s o g` | Boolean values must be 0 or 1. Strings are UTF-8, NUL-free and terminated. Paths and signatures have separate grammars |
| Containers | Arrays, structs, dictionary entries, variants | Retains dictionary order and duplicates. Applications must resolve or reject duplicate keys if relevant. No automatic mapping to Blood structs |
| File descriptors | Unsupported | No negotiation, no SCM_RIGHTS handling. Rejects nonzero UNIX_FDS and actual `h` values. A signature can still describe that type |
| Linux transport | One absolute UTF-8 `unix:path=` endpoint with percent escapes and optional GUID, or an adopted Unix stream | No abstract name, address alternatives, autolaunch, TCP, nonce transport or Windows support |
| Authentication | Client EXTERNAL with initial NUL, DATA challenge, empty response, OK, server-ID check and BEGIN | No anonymous or cookie fallback. An ID is not a cryptographic identity. Use trusted socket locations and environment variables |
| Connection management | Hello, unique name, RequestName with DO_NOT_QUEUE, match installation and removal | Other driver methods through `driver`. No automatic reconnection or name reacquisition |
| Dispatch | Linear connection, synchronous request, split send/receive, nonblocking read steps | No implicit threads, callbacks or concurrent writers. Sends wait up to the supplied deadline. Applications manage outstanding requests and decide when to yield |
| Local objects | Method declaration, routing, introspection XML, Peer.Ping, Get, GetAll, Set, PropertiesChanged, explicit signals | Method dispatch requires an explicit interface. Property lookup with an empty interface uses the first registration for each name. No automatic child enumeration, custom signal XML, GetMachineId or ObjectManager. Application supplies method implementations, validates output and controls access |
| Desktop protocols | Tested examples for MPRIS, notifications and KDE StatusNotifierItem | These are subsets. No full media engine, notification daemon, watcher implementation or DBusMenu service in the library |

## Wire values

The signature drives both directions. Use one `Value` per top-level complete type. An empty body has signature `""` and values `[]`. The library checks outbound shape before writing a frame. A variant carries its own single complete signature.

| Signature | Blood expression in a Value context |
| --- | --- |
| `y b n q i u x t d` | `.Byte(1)`, `.Bool(true)`, `.I16(-1)`, `.U16(2)`, `.I32(-3)`, `.U32(4)`, `.I64(-5)`, `.U64(6)`, `.Double(0.5)` |
| `s o g` | `.Text("title")`, `.Path("/app")`, `.Sig("a{sv}")` |
| `ay` | `.Bytes([0, 1, 255])` |
| `as` | `.Array([.Text("one"), .Text("two")])` |
| `(is)` | `.Record([.I32(1), .Text("one")])` |
| `v` | `bus.variant("s", .Text("one"))` |
| `a{sv}` | `.Array([bus.property("Title", "s", .Text("one"))])` |
| `a{su}` | `.Array([.Entry([.Text("one"), .U32(1)])])` |

For an external transport, `frame_size` checks the fixed 16-byte prefix and computes a bounded total. Supply exactly that many bytes to `decode`. Use `Outgoing.frame(serial)` with a nonzero serial for standalone output. Use `encode` to reserialize a decoded message. A `Connection` supplies its own serial and never reuses it. The public API keeps received fields read-only. Check the signature before indexing a body. The codec builds a fixed 255-byte table of end positions for each signature and reuses it across array elements.

## Resource policy and failure behavior

- D-Bus permits up to 128 MiB per frame and 64 MiB per array. This library accepts at most 8 MiB per complete frame. It checks lengths as widened integers before allocation and bounds each nested array by its parent's end. The alignment gap before the first element lies outside the declared array length, including for empty arrays. All padding must be zero.
- At most 65,536 decoded value nodes per frame, with compact byte arrays charged as one. A maximum of 255 signature bytes, 32 nested array types, 32 nested records and 64 dynamic container levels protects recursive processing. The expansion cap is separate from the byte limit. Peak heap includes decoded values, input storage and intermediate allocations.
- Pathname length is at most 107 bytes. The address parser accepts at most 4,096 bytes. An authentication response line including CRLF is limited to 512 bytes. The initial dial uses `std.os.unix_connect_nonblocking` and fails immediately on a saturated backlog. Blood requires `std.os.Libc` authority and the FFI grant for this standard API. No custom foreign symbols are declared. Supply an already connected descriptor through `register` if the host manages dialing.
- Each read step requests only missing bytes. Queued traffic has independent limits of 64 frames, 8 MiB aggregate wire bytes and 65,536 aggregate value nodes. The FIFO owns decoded messages, so delivery requires no second decode. Poll events and receive storage are reused. Queue exhaustion poisons the connection. Multiple independent loops must not share the descriptor.
- A write failure may follow a partial write. Close the connection instead of retrying on that stream. Frame decoding errors are terminal. `defer` and `errdefer` consume the descriptor and close the poller. Cleanup deliberately ignores close errors. A response timeout leaves any future reply visible through normal receive.
- Calls to the driver require the driver as sender. Calls to unique names require that sender or a driver error. For other well-known names, `request` asks the driver for the unique owner and addresses the call to that owner. If there is no owner, it requests activation and repeats the lookup unless NO_AUTO_START is set. Lookup and activation errors retain their own reply serials. All exchanges share the original deadline. Ownership changes after resolution do not redirect the call. Applications using raw `send` and `receive` must check senders themselves. Use trusted local buses. No peer access-control framework is included.
- Properties are budgeted before mutation, including room for dictionary wrapping, alignment and notifications. `Object.read` borrows the stored value. Replies and signals carry owned copies. Caps on locally declared schemas, the number of objects and per-client rate limits remain the host's responsibility.

## References for review

- [Protocol type system and marshalling](https://dbus.freedesktop.org/doc/dbus-specification.html#type-system), [message protocol](https://dbus.freedesktop.org/doc/dbus-specification.html#message-protocol), [authentication](https://dbus.freedesktop.org/doc/dbus-specification.html#auth-protocol) and [standard interfaces](https://dbus.freedesktop.org/doc/dbus-specification.html#standard-interfaces).
- [sd-bus socket code](https://github.com/systemd/systemd/blob/main/src/libsystemd/sd-bus/bus-socket.c) for EXTERNAL challenge behavior. [Blood Unix](https://github.com/anomalyco/blood/blob/v0.0.26/std/sys/unix.blood), [Net](https://github.com/anomalyco/blood/blob/v0.0.26/std/sys/net.blood), [Poll](https://github.com/anomalyco/blood/blob/v0.0.26/std/sys/poll.blood) and [HTTP deadlines](https://github.com/anomalyco/blood/blob/v0.0.26/pkg/http/h1/fetch.blood) for ownership and I/O conventions.
- [MPRIS Player](https://specifications.freedesktop.org/mpris/latest/Player_Interface.html), [Desktop Notifications](https://specifications.freedesktop.org/notification-spec/latest/protocol.html) and [KDE item XML](https://github.com/KDE/kstatusnotifieritem/blob/master/src/org.kde.StatusNotifierItem.xml) for example interfaces.
