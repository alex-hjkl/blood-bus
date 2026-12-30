<h1><img src="docs/assets/logo-wordmark.svg" alt="blood-bus" height="120"></h1>

[![CI](https://github.com/alex-hjkl/blood-bus/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/alex-hjkl/blood-bus/actions/workflows/ci.yml)

A Linux [D-Bus](https://dbus.freedesktop.org/doc/dbus-specification.html) library
written in Blood. Call desktop services, watch signals, or export your own objects
and properties. A linear `bus.Connection` owns the socket and its bounded queues.
The package has no dependencies, C sources, background threads or event loop.

It targets local desktop buses and has not been audited. Blood itself is pre-alpha.
File descriptor passing and abstract sockets are unsupported. See
[protocol support](docs/protocol.md) for the full matrix and limits.

## Requirements

- [Blood 0.0.27](https://github.com/anomalyco/blood/releases/tag/v0.0.27)
- Linux on x86-64 or ARM64 with Clang 16 or later

ARM64 is covered by CI only.

## Try it locally

From the repository root, list the names on your session bus.

```sh
blood run examples.list.main
```

With [just](https://just.systems), playerctl and the D-Bus tools installed,
`just player` starts the example media player on a private bus and controls it
without touching your desktop session.

## Add to a project

The Blood package name is `bus`. Commit the resulting `package.lock`.

```sh
blood pkg add github:alex-hjkl/blood-bus@v0.6.0 --name bus --allow-ffi \
    --caps .Net --caps .Clock --caps .Env --caps .Fs --caps .Random
```

Your own `package.blood` needs the same `caps` and an empty `ffi: Ffi {}`. Blood
requires that declaration for the standard `std.os.Libc` service, which the
nonblocking Unix dialer uses. For local development, put both packages in one
workspace and use the [examples manifest](examples/package.blood).

## Five-minute client and service

To try the client here, save it as `examples/ring.blood` and change the first
line to `namespace examples.ring`. For a separate package named `app` in the
same workspace, use the code as shown.

```blood
namespace app

pub fn main() fails { bus.Error, std.sys.IoError } {
    provide { std.sys.Host, std.os.Libc } {
        let until = bus.timeout_ms(5000)
        let c = bus.session(until)?
        defer bus.Connection.close(move c)
        let bell = bus.Proxy {
            destination: "org.example.Bell",
            path: "/bell",
            interface: "org.example.Bell"
        }
        c.invoke(bell, "Ring", [], until)?
    }
}
```

From the checkout, build both programs and run them on a private bus.
For a separate `app` package, use `app.main` as the client entry point.

```sh
mkdir -p build
blood build examples.bell.main -o build/bell
blood build examples.ring.main -o build/client
dbus-run-session -- bash -ec '
    build/bell &
    service=$!
    gdbus wait --session --timeout 5 org.example.Bell
    build/client
    wait "$service"
'
```

The service prints `Ring!` and exits. [Walk through the service](docs/services.md)
or try [typed calls and properties](docs/calls.md). `timeout_ms` creates an
absolute deadline shared by the connection and call. `invoke` checks for an
empty return and raises `Error.Fault` for a remote error. Keep the deferred
close next to construction so every exit consumes the connection.

## Guides

- [Calls and signals](docs/calls.md) covers addresses, deadlines, properties,
  subscriptions and errors.
- [Exporting services](docs/services.md) covers objects, typed methods and
  managed object trees.
- [Event loops and recovery](docs/async.md) covers nonblocking calls,
  reconnection and TCP.
- [Protocol support](docs/protocol.md) lists wire types, limits and trust boundaries.
- [Troubleshooting](docs/troubleshooting.md) covers common setup and runtime errors.
- [Development](docs/development.md) covers tests, benchmarks and releases.

## API guide

Run `just api` to print the public signatures and summaries from source.
Use [just proxy](docs/calls.md#generate-a-proxy) to generate method calls,
property accessors and signal filters from introspection XML.

| Task | Functions |
| --- | --- |
| [Connect](src/connect.blood) | `session`, `system`, `connect`, `register`, `Subscription`, `Tcp` |
| [Client helpers](src/client.blood) | `timeout_ms`, `invoke`, `invoke_as`, `get_property`, `set_property`, `Match`, `subscribe`, `unsubscribe` |
| [Send and receive](src/transport.blood) | `request`, `pin`, `send`, `receive`, `try_receive` |
| [Schedule calls](src/dispatch.blood) | `submit`, `queue`, `flush`, `dispatch`, `cancel`, `next_deadline` |
| [Build messages](src/message.blood) | `Proxy`, `Event`, `Value`, `property`, `variant` |
| [Export objects](src/object.blood) | `Object`, `Manager`, `bind`, `Response` |
| [Use the codec alone](src/decode.blood) | `frame_size`, `decode`, `encode`, `Limits` |

## Examples

| Program | Shows |
| --- | --- |
| [bell](examples/bell.blood) | A one-call service for the README client |
| [list](examples/list.blood) | A driver call and an array reply |
| [mpris](examples/mpris.blood) | A media player service with in-memory state |
| [control](examples/control.blood) | Property access and change signals |
| [notify](examples/notify.blood) | A desktop notification |
| [tray](examples/tray.blood) | A one-shot KDE tray icon |

## License

[MIT](LICENSE)
