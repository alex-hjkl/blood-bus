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
| Linux transport | Ordered Unix pathname alternatives with percent escapes and optional GUID, adopted Unix streams, explicit TCP and nonce-TCP | No abstract names, autolaunch or Windows. TCP uses a supplied socket address and optional nonce bytes. Environment discovery stays Unix-only |
| Authentication | Client EXTERNAL on Unix, explicit DBUS_COOKIE_SHA1 on TCP, GUID checks | No anonymous or automatic cookie fallback. A GUID is public. TCP has no encryption or server authentication |
| Connection management | Hello, unique name, RequestName with DO_NOT_QUEUE, match installation and removal, opt-in EOF recovery | Subscription restores declared names and rules under a shared deadline. No method replay. Other driver methods through `driver` |
| Dispatch | Linear connection, synchronous request, split send/receive, nonblocking reads and writes, multiple tracked calls | Single owner drives readiness and timers. Tracked calls require a unique destination or the driver. Cancellation is local. Raw reads and synchronous requests return Busy until all tracked calls finish |
| Local objects | Method and signal declarations, typed bindings, child nodes, interface and member annotations, Peer on every path, Introspect on ancestor paths, optional GetMachineId, Get, GetAll, Set, PropertiesChanged | Method dispatch requires an explicit interface. Empty property interface selects the first registration for each name. Annotation values allow up to 4096 printable ASCII bytes. No argument annotations or generated proxies |
| ObjectManager | GetManagedObjects, InterfacesAdded, InterfacesRemoved, child routing and introspection | Add whole objects parent first and remove leaves first. Send the returned signals. Root is excluded from snapshots. The manager checks aggregate snapshot costs before insertion and property changes |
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

- D-Bus permits up to 128 MiB per frame and 64 MiB per array. The default is 8 MiB per complete frame. A checked `Limits` policy can raise it to 128 MiB. The 64 MiB ceiling applies independently to each array, including the header fields. It checks lengths as widened integers before allocation and bounds each nested array by its parent's end. The alignment gap before the first element lies outside the declared array length, including for empty arrays. All padding must be zero.
- By default at most 65,536 decoded value nodes per frame, with compact byte arrays charged as one. A maximum of 255 signature bytes, 32 nested array types, 32 nested records and 64 dynamic container levels protects recursive processing. The expansion cap is separate from the byte limit. Peak heap includes decoded values, input storage and intermediate allocations.
- Pathname length is at most 107 bytes. The address parser accepts at most 4,096 bytes and 32 alternatives sharing one deadline. An authentication response line including CRLF is limited to 512 bytes. The initial dial uses `std.os.unix_connect_nonblocking` and fails immediately on a saturated backlog. Blood requires `std.os.Libc` authority and the FFI grant for this standard API. No custom foreign symbols are declared. Supply an already connected descriptor through `register` if the host manages dialing.
- Each read step requests the missing bytes or up to 4 KiB of read-ahead, whichever is larger. Complete buffered frames need no system call. Incoming queued traffic defaults to 64 frames, 8 MiB aggregate wire bytes and 65,536 aggregate value nodes. The FIFO owns decoded messages, so delivery requires no second decode. Poll events and receive storage are reused. Incoming queue exhaustion poisons the connection. The outgoing FIFO independently enforces the frame count and byte budgets. Its backpressure is recoverable. Tracked calls have a separate count using the same queue limit. Multiple independent loops must not share the descriptor.
- A write failure may follow a partial write. Close the connection instead of retrying on that stream. Expiry before the first byte is the exception and leaves the stream intact. Resets and broken pipes are reported as `Closed`. Frame decoding errors are terminal. `defer` and `errdefer` consume the descriptor and close the poller. Cleanup deliberately ignores close errors. A response timeout leaves any future reply visible through normal receive.
- Calls to the driver require the driver as sender. Calls to unique names require that sender or a driver error. For other well-known names, `request` asks the driver for the unique owner and addresses the call to that owner. If there is no owner, it requests activation and repeats the lookup unless NO_AUTO_START is set. Lookup and activation errors retain their own reply serials. All exchanges share the original deadline. The sender check matters: the stock dbus-daemon session policy delivers a reply forged by an unrelated client, while dbus-broker drops it. Ownership changes after resolution do not redirect the call. Applications using raw `send` and `receive` must check senders themselves. Use trusted buses. No peer access-control framework is included.
- Property admission reserves 2,048 bytes for envelopes plus the path and accounts for alignment, dictionary wrappers and value nodes. The manager also reserves space for the root path, each object and each interface in the snapshot. Conservative estimates can reject some values near a ceiling. Pass the connection policy to the constructor. Queue backpressure and transport failures can still prevent delivery after a successful update. `Object.read` borrows the stored value. Replies and signals carry owned copies. Caps on locally declared schemas, the number of objects and per-client rate limits remain the host's responsibility.

## Transport trust boundaries

The Unix client sends a NUL and uses EXTERNAL with an empty challenge response. It never uses network credentials when parsing environment addresses. Set a GUID to check the advertised bus ID. Fallback tries alternatives after unsupported addresses, socket errors, disconnects or authentication failures. A deadline or malformed binary frame stops the operation.

Use `Tcp.connect` only with a trusted endpoint and a private, trusted absolute keyring directory. Supply the username and optional 16-byte nonce yourself. The server must request the configured context (default `org_freedesktop_general`), a decimal ID and a hexadecimal challenge. The client checks private directory and file modes, opens the file without following its final symlink and reads at most 64 KiB. It uses standard host randomness and Blood's legacy SHA-1 implementation. It wipes the keyring buffer on exit. The caller must establish ownership and security of the path and its ancestors. Filesystem reads are synchronous and can outlast the network deadline. No encryption, protection against a malicious endpoint or independent cryptographic audit is implied.

Blood 0.0.27 provides a pathname Unix dialer and stream I/O. We found no public standard API for dialing Linux abstract names or transferring SCM_RIGHTS with reliable descriptor ownership and truncation checks. These remain unsupported under the pure Blood constraint.

## References for review

- [Protocol type system and marshalling](https://dbus.freedesktop.org/doc/dbus-specification.html#type-system), [message protocol](https://dbus.freedesktop.org/doc/dbus-specification.html#message-protocol), [authentication](https://dbus.freedesktop.org/doc/dbus-specification.html#auth-protocol) and [standard interfaces](https://dbus.freedesktop.org/doc/dbus-specification.html#standard-interfaces).
- [sd-bus socket code](https://github.com/systemd/systemd/blob/main/src/libsystemd/sd-bus/bus-socket.c) for EXTERNAL challenge behavior. [Blood Unix](https://github.com/anomalyco/blood/blob/v0.0.27/std/sys/unix.blood), [Net](https://github.com/anomalyco/blood/blob/v0.0.27/std/sys/net.blood), [Poll](https://github.com/anomalyco/blood/blob/v0.0.27/std/sys/poll.blood) and [HTTP deadlines](https://github.com/anomalyco/blood/blob/v0.0.27/pkg/http/h1/fetch.blood) for ownership and I/O conventions.
- [MPRIS Player](https://specifications.freedesktop.org/mpris/latest/Player_Interface.html), [Desktop Notifications](https://specifications.freedesktop.org/notification-spec/latest/protocol.html) and [KDE item XML](https://github.com/KDE/kstatusnotifieritem/blob/master/src/org.kde.StatusNotifierItem.xml) for example interfaces.
