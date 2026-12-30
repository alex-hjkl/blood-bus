# blood-bus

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
blood pkg add github:alex-hjkl/blood-bus@v0.5.0 --name bus --allow-ffi \
    --caps .Net --caps .Clock --caps .Env --caps .Fs --caps .Random
```

Your own `package.blood` needs the same `caps` and an empty `ffi: Ffi {}`. Blood
requires that declaration for the standard `std.os.Libc` service, which the
nonblocking Unix dialer uses. For local development, put both packages in one
workspace and use the [examples manifest](examples/package.blood).

## Call a service

Save this as `main.blood` in a package named `app`. It asks a media player to play.

```blood
namespace app

pub fn main() fails { bus.Error, std.sys.IoError } {
    provide { std.sys.Host, std.os.Libc } {
        let until = std.sys.Clock.now() + 5_000_000_000
        let c = bus.session(until)?
        defer bus.Connection.close(move c)
        let player = bus.Proxy {
            destination: "org.mpris.MediaPlayer2.blood",
            path: "/org/mpris/MediaPlayer2",
            interface: "org.mpris.MediaPlayer2.Player"
        }
        c.request(player.call("Play", [])?, until)?.check()?
    }
}
```

Deadlines are absolute, in nanoseconds from `std.sys.Clock.now()`. `check` turns a
remote error reply into `Error.Fault`. Keep the deferred close next to
construction. Blood checks that every exit consumes the connection.

## Guides

- [Calls and signals](docs/calls.md) covers addresses, deadlines, properties,
  subscriptions and errors.
- [Exporting services](docs/services.md) covers objects, typed methods and
  managed object trees.
- [Event loops and recovery](docs/async.md) covers nonblocking calls,
  reconnection and TCP.
- [Protocol support](docs/protocol.md) lists wire types, limits and trust boundaries.
- [Development](docs/development.md) covers tests, benchmarks and releases.

## API guide

| Task | Functions |
| --- | --- |
| [Connect](src/connect.blood) | `session`, `system`, `connect`, `register`, `Subscription`, `Tcp` |
| [Send and receive](src/transport.blood) | `request`, `pin`, `send`, `receive`, `try_receive` |
| [Schedule calls](src/dispatch.blood) | `submit`, `queue`, `flush`, `dispatch`, `cancel`, `next_deadline` |
| [Build messages](src/message.blood) | `Proxy`, `Event`, `Value`, `property`, `variant` |
| [Export objects](src/object.blood) | `Object`, `Manager`, `bind`, `Response` |
| [Use the codec alone](src/decode.blood) | `frame_size`, `decode`, `encode`, `Limits` |

## Examples

| Program | Shows |
| --- | --- |
| [list](examples/list.blood) | A driver call and an array reply |
| [mpris](examples/mpris.blood) | A media player service with in-memory state |
| [control](examples/control.blood) | Property access and change signals |
| [notify](examples/notify.blood) | A desktop notification |
| [tray](examples/tray.blood) | A one-shot KDE tray icon |

## License

[MIT](LICENSE)
