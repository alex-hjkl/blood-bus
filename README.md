# blood-bus

A Linux D-Bus library in Blood. Import the package as `bus`. The library has no package dependencies, application runtime, custom FFI, background worker, or event loop. The standalone [package manifest](package.blood) pins [Blood 0.0.27](https://github.com/anomalyco/blood/releases/tag/v0.0.27).

**Review status** — This is an initial implementation for local desktop buses. It has not had an independent audit. Blood's own [release README](https://github.com/anomalyco/blood/blob/v0.0.27/README.md) describes the compiler as pre-alpha and notes gaps in ownership checking. See the [support matrix and limits](PROTOCOL.md) and [local verification record](VERIFICATION.md) before deploying.

## Build and verify

On Linux x86-64 or ARM64, use a recent Clang and its matching compiler-rt. The following packages are for Ubuntu 24.04. Only the test suite uses playerctl, D-Bus tools, Python and GLib.

```sh
sudo apt-get install build-essential git curl clang-18 libclang-rt-18-dev lld-18 \
    dbus dbus-daemon libglib2.0-bin systemd playerctl python3-dbus python3-gi
scripts/toolchain.sh
export PATH="$PWD/.tools:$PATH" BLOOD_CC=clang-18
BLOOD_NO_VERDICT_CACHE=1 make verify
```

The installer verifies the release archive's SHA-256. If Blood 0.0.27 is already on PATH, skip the installer. Only Linux x86-64 has been exercised here.

| Command | Coverage |
| --- | --- |
| `make consumer` | Lock a local Git snapshot and build the README client as a separate application |
| `make check` | Compiler checks including ownership, effects, capabilities and lint |
| `make test` | Development and optimized tests |
| `make safety` | Both guard directions, ASan, UBSan and TSan |
| `make fuzz FUZZ=10000` | VM fuzz cases per codec target and native seeds per socket target |
| `make examples` | Build the five examples and verification tools under `bin/` |
| `make interop` | Build and test using a fresh `dbus-run-session` with a 30-second outer timeout |
| `make bench` | Optimized statistical codec and managed tree benchmarks |
| `make verify` | All of the above |
| `make extended` | Pipeline on dbus-broker and cookie authentication on a loopback dbus-daemon |
| `make desktop` | Optional read-only GetCapabilities on an already running desktop notification service |

The library stays a standalone package so the compiler pin lives in its manifest. Blood disallows pins on workspace members. [The example builder](scripts/examples.sh) copies the sources into a temporary workspace, moves the pin to that workspace's root, then builds a separate consumer. It removes the workspace on exit. Use `scripts/examples.sh --dev && scripts/interop.sh` for dev interoperability.

For the extended tests on Ubuntu, install `libnss-wrapper` and put `dbus-broker` on PATH. The following commands extract the broker locally so the desktop bus stays unchanged.

```sh
sudo apt-get install libnss-wrapper
apt-get download dbus-broker
dpkg-deb -x dbus-broker_*.deb .tools/broker
PATH="$PWD/.tools/broker/usr/bin:$PATH" make extended
```

## Version 0.4

- Pass `c.limits()` as the second argument to `Object.new` or `Manager.new` when using a custom connection policy. Both constructors default to the standard limits. A manager applies its own policy to objects it accepts.
- A manager now checks the full snapshot budget before adding objects or changing properties. Local overflow raises `Error.Limit`. Remote writes return `LimitsExceeded` and preserve the original value. Remove the trailing `?` from calls to `tree.snapshot()`.
- While tracked calls remain, `receive`, `try_receive` and `request` return `Error.Busy`. Drive `dispatch` until the last reply, expiry or cancellation. [The pipeline test](checks/pipeline.blood) shows reverse-order replies, backpressure and disconnect handling.
- Use `o.emit(iface, member, values)?` to build a signal from its declaration. The encoder checks the body against the declared signature.

## Version 0.3

The public package adds filesystem and random capabilities for the opt-in machine ID reader and network authentication. Existing Unix calls keep their original effects. Update dependency grants as shown below. New error variants cover busy streams and oversized arrays.

## Migrating from 0.1

Version 0.2 changes the public API. Calls, signals and responses produce an opaque `Outgoing`. A received `Message` exposes borrowed data through methods such as `body()` and `sender()`. Only the transport assigns serials. For standalone framing use `out.frame(1)?`. To set header flags use `out.with_flags(flags)`. To address a signal use `out.to(destination)?`.

| Operation | Inferred | Explicit |
| --- | --- | --- |
| Call | `proxy.call("Play", [])?` | `proxy.call_typed("Reset", "as", [.Array([])])` |
| Property | `proxy.set("Volume", .Double(0.5))?` | `proxy.set_typed("Names", "as", .Array([]))` |
| Signal | `event.signal([.Bool(true)])?` | `event.signal_typed("as", [.Array([])])` |

The first element determines the array signature. Empty arrays require explicit types except for `.Bytes([])`. Use `.Entry` for dictionary pairs and `.Record` for structs. The encoder checks all elements before writing the frame. Variants carry their own signature.

## Calling a service

Use a dependency named `bus`, granting `[.Net, .Clock, .Env, .Fs, .Random]` and `allow_ffi: true` as in [the example manifest](examples/package.blood). The local path form requires a workspace. For a Git dependency use a pinned revision and run `blood pkg lock`. Put host services at the application boundary. Blood requires the empty `ffi: .Some { value: Ffi {} }` declaration for the standard `std.os.Libc` service used by its nonblocking Unix dialer. The package declares no foreign symbols, native libraries or C sources.

```blood
namespace app

pub fn main() fails { bus.Error, std.sys.IoError } {
    provide { std.sys.Host, std.os.Libc } {
        let until = std.sys.Clock.now() + 5_000_000_000
        let c = bus.session(until)?
        defer bus.Connection.close(move c)
        let proxy = bus.Proxy {
            destination: "org.mpris.MediaPlayer2.blood",
            path: "/org/mpris/MediaPlayer2",
            interface: "org.mpris.MediaPlayer2.Player"
        }
        let result = c.request(proxy.call("Play", [])?, until)?
        result.check()?
    }
}
```

- `session` reads `DBUS_SESSION_BUS_ADDRESS`. `system` reads `DBUS_SYSTEM_BUS_ADDRESS` with a default of `unix:path=/run/dbus/system_bus_socket`. `connect` takes an explicit address. `register` consumes an already connected, unauthenticated Unix stream.
- Use absolute deadlines from `std.sys.Clock.now()` in nanoseconds. A deadline spans every transfer in the operation. The initial dial fails promptly with an I/O error if the Unix listener backlog is full. A read timeout retains partial bytes. Reconnect after write failure, decoding failure, queue overflow or disconnect. A timeout does not cancel a remote operation. Avoid blind retries of side effects.
- `request` returns the complete reply. Inspect `kind()`, `error()`, `sig()` and `body()`. A remote error is a `Kind.Fault` message. Protocol failures raise `bus.Error`, system failures raise `std.sys.IoError`. For well-known services, `request` first resolves and pins the owner. This adds a driver round trip and can return a lookup or activation error before the method is sent. Pass a known unique destination to skip resolution. For repeated calls use `let pinned = c.pin(proxy, until)?`. This resolves an existing owner once, without activation. Pin again after an owner change.
- Use `proxy.get("Volume")` and consume the reply with `reply.into_property("d")?` to check the contained signature and take ownership of the value. Use `proxy.get_all()` and `proxy.set("Volume", .Double(0.5))?` to build property calls. `bus.driver` builds standard daemon calls. `set_match` adds or removes a literal match rule. Validate the received sender, path, interface, member and signature for your application.
- For interleaved calls and services, use `send` and `receive`. Match the returned serial against `reply()` on returns and errors. The synchronous `request` queues unrelated traffic, so it cannot service a reentrant callback while waiting. A single owner must drive each connection. A borrowed socket is available through `socket()`. Use `try_receive()` until `.Pending` before waiting for readability. Process `.Ready(m)` and retry on `.Progress`, yielding to other work as needed. Each step attempts at most one nonblocking read. Sends can wait for writability. The pure codec is available for applications supplying their own transport.

## Scheduling calls without blocking

1. Resolve a well-known destination once with `pin` or use a unique name. Pass the built call to `c.submit(move call, until)?` and retain the serial. Use `queue` for untracked frames or `queue_response` to enqueue a service reply and its optional notification atomically.
2. While `c.wants_write()`, call `c.flush()?`. Retry on `.Progress`, yielding as needed. On `.Pending` wait for socket writability. A synchronous send fails with `Error.Busy` while writes remain queued.
3. Use `c.dispatch()?` as the sole reader. Handle `.Reply(m)` by `m.reply()`, route `.Incoming(m)` normally, retry on `.Progress` and wait for readability on `.Pending`. The host owns the event loop and can borrow `c.socket()`.
4. Wake at `c.next_deadline()` even without socket activity. Either step can return `.Expired(serial)`. Calling `c.cancel(serial)?` forgets the call and removes an unsent frame. A partial write finishes to keep the stream valid. Late replies arrive as ordinary incoming messages. Neither cancellation nor timeout undoes remote work.

Queue exhaustion during submission raises `Error.Limit(.Queue)`. Keep a copy of any response required for retry. Local property mutations have already happened. Use `bus.Limits { frame: 16_777_216, queue_bytes: 16_777_216 }` with its `connect`, `register`, `frame_size`, `decode`, `encode` and `build` methods to change budgets. Raising the frame limit alone leaves separate node and queue limits in place.

## Reconnection and network endpoints

Unix addresses can contain semicolon-separated alternatives. For automatic recovery use a `bus.Subscription` with an address, names and literal match rules. Call `open` then `receive` on the policy as in [the managed service](checks/managed.blood). On EOF it opens a replacement once and restores the rules and names. On `.Reconnected`, register the new socket, invalidate pinned proxies and resynchronize application state. Events may have been lost. Pending async work prevents replacement. Failed recovery propagates to the caller.

TCP requires an explicit `bus.Tcp` and trusted credentials. See [the loopback client](checks/network.blood) and [transport trust boundaries](PROTOCOL.md#transport-trust-boundaries). Never send credentials to an untrusted endpoint.

## Diagnostics

Call `reply.check()?` to raise `Error.Fault { name, reason }` on remote errors. The reason is the first string argument if present. Inspect the original message for other error data. `claim`, `pin` and `set_match` propagate driver faults. `Error.Remote` indicates an unexpected result.

`InvalidBoolean`, `InvalidText`, `Padding` and `Truncated` carry byte offsets. `HeaderField` identifies the field offset and code. `Mismatch` gives the index within the current signature and the expected and actual type codes. `Auth` identifies the handshake stage and `Limit` identifies the exhausted resource. Treat remote error text as untrusted.

## Exporting an object

1. Claim a name with `c.claim(name, until)?`. The helper requests immediate ownership without queuing.
2. Create `bus.Object.new(path)?`. Use `o.command(iface, "Play")?` for a no-argument command or `method` for typed input/output declarations. Use `o.property(iface, "Volume", .Double(0.5), .ReadWrite)?` for an inferred property or `define` for an explicit signature. A property has one complete signature and a writable flag. `update` allows local changes to read-only properties and returns a signal to send.
3. For each incoming call, select the object by path and apply your authorization and domain checks. Pass the call to `route`. A `.Some(response)` contains the standard result or error. `.None` selects a declared application method with a matching input signature. Implement that method and return `m.success()`, `m.failure(name)`, `m.changed(notification)` or `o.answer(m, values)?` using the declared output type.
4. Send with `c.respond(m, move response, deadline)?`. This honors the no-reply flag and sends pending property notifications. A property change commits before network delivery. For custom signals, construct a `bus.Event`, call `.signal(values)?`, then `send`.

The application owns the object registry, access decisions, method behavior and output types. Never treat a claimed name or a match rule as authorization. See [the server example](examples/mpris.blood) and [property tests](src/object_tests.blood).

## Typed methods and object trees

Use `bus.bind<str, str>("org.example.Item", "Echo")?` on both sides. Call `declare` to register the method, `input` to decode a routed call and `answer` to supply a typed result. Clients use `call` followed by `result` on the matching response. The library implements `bus.Body` for `bus.Empty`, `str`, `bool`, `u8`, `i16`, `u16`, `i32`, `u32`, `i64`, `u64` and `f64`. Implement it on an application record with a signature, packer and checked unpacker for other argument lists. The wire encoder still validates the packed values.

Declare custom signals with `Object.signal`, child names with `child` and metadata with `annotate` or `annotate_member`. Enable Peer.GetMachineId with `o.machine_id(bus.local_machine_id()?)?` or pass a trusted machine ID. For a managed subtree use `Manager.new`, add objects in parent-first order and send the signal returned by each `add` or `remove`. Its `route` handles discovery and standard calls. Use `Proxy.managed()` to request a snapshot. [The integration service](checks/managed.blood) combines these APIs.

## Examples

| Program | What it exercises |
| --- | --- |
| [list](examples/list.blood) | Driver calls and an array reply |
| [mpris](examples/mpris.blood) | In-memory media controls, metadata, writable volume, introspection and Quit. No audio backend or advancing playback clock |
| [control](examples/control.blood) | Property writes, reads, subscription and removal against the MPRIS example |
| [notify](examples/notify.blood) | Desktop Notifications Notify with typed hints |
| [tray](examples/tray.blood) | A one-shot KDE StatusNotifierItem with a pixmap, tooltip and Activate. Requires a watcher |

Try the player without touching the desktop session.

```sh
make examples
dbus-run-session -- bash -ec '
  bin/mpris & pid=$!
  gdbus wait --session --timeout 5 org.mpris.MediaPlayer2.blood
  playerctl -p blood play
  playerctl -p blood status
  playerctl -p blood metadata
  bin/control
  busctl --user call org.mpris.MediaPlayer2.blood /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2 Quit
  wait "$pid"
'
```

[The interoperability script](scripts/interop.sh) also checks access errors, changes observed by an independent signal monitor, and interoperability with test-only dbus-python services. The tray and notification fixtures do not verify a particular desktop shell.
