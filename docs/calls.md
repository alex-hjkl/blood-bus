# Calls and signals

The examples assume a `bus.Connection` named `c` and an absolute deadline named
`until`.

## Connect

- `bus.session` reads `DBUS_SESSION_BUS_ADDRESS` and falls back to
  `$XDG_RUNTIME_DIR/bus`.
- `bus.system` reads `DBUS_SYSTEM_BUS_ADDRESS` and falls back to
  `/run/dbus/system_bus_socket`.
- `bus.connect` takes an explicit address. Semicolons separate alternatives.
- `bus.register` adopts a connected but unauthenticated Unix stream.

Use `bus.Limits { .. }.connect(address, until)` to change frame, node and queue
budgets. Raising the frame limit leaves the node and queue limits unchanged.

## Make a call

```blood
    let player = c.pin(bus.Proxy {
        destination: "org.mpris.MediaPlayer2.blood",
        path: "/org/mpris/MediaPlayer2",
        interface: "org.mpris.MediaPlayer2.Player"
    }, until)?
    c.invoke(player, "Play", [], until)?
    let volume = c.get_property<f64>(player, "Volume", until)?
    c.set_property(player, "Volume", volume / 2.0, until)?
```

Use `invoke` for an empty return and `invoke_as<T>` for a typed reply. Both
infer the input signature and check for remote errors. For example, query the
bus ID without indexing a message body.

```blood
    let driver = bus.Proxy {
        destination: "org.freedesktop.DBus", path: "/org/freedesktop/DBus",
        interface: "org.freedesktop.DBus"
    }
    let _ = c.invoke_as<str>(driver, "GetId", [], until)?
```

These helpers use [Body](services.md#typed-methods). A property must have a
single complete type. Give numeric literals a suffix, as in
`c.set_property(player, "Volume", 0.5f64, until)?`. For empty arrays or
explicit input signatures, use `request` with `call_typed` or `set_typed`.

For a well-known name, `request` first resolves the owner and accepts a reply only
from it. This costs a round trip. `pin` resolves an existing owner once, without
activating the service. Pin again after the owner changes.

`request` returns the whole reply. Inspect `kind()`, `error()`, `sig()` and
`body()`, and check the signature before indexing the body. `into_property`
checks the contained signature and moves the value out. `bus.driver` builds calls
to the bus itself.

## Build values

`call`, `set` and `signal` infer signatures. The first element decides an array's
type, so an empty array needs an explicit signature.

| Operation | Inferred | Explicit |
| --- | --- | --- |
| Call | `proxy.call("Play", [])?` | `proxy.call_typed("Reset", "as", [.Array([])])` |
| Property | `proxy.set("Volume", .Double(0.5))?` | `proxy.set_typed("Names", "as", .Array([]))` |
| Signal | `event.signal([.Bool(true)])?` | `event.signal_typed("as", [.Array([])])` |

Use `.Bytes` for byte arrays, `.Entry` for dictionary pairs and `.Record` for
structs. See [wire values](protocol.md#wire-values).

## Receive signals

```blood
    let target = c.pin(bus.Proxy {
        destination: "org.mpris.MediaPlayer2.blood",
        path: "/org/mpris/MediaPlayer2", interface: "org.mpris.MediaPlayer2.Player"
    }, until)?
    let rule = bus.Match {
        sender: target.destination.clone(), path: target.path.clone(),
        interface: bus.PROPERTIES.clone(), member: "PropertiesChanged"
    }
    c.subscribe(rule, until)?
    loop {
        let m = c.receive(until)?
        if rule.matches(m) && m.changes_property(target.interface, "Volume") { break }
    }
    c.unsubscribe(rule, until)?
```

Use `rule.matches(m)` on receipt. It checks the signal kind and every specified
header. An empty sender accepts any peer. To identify a service, pin its owner
and use that unique sender. Local matching rejects well-known senders other
than the bus driver. Pin again and rebuild the rule after an ownership change.

`target.signal_match("Tick", "u")?` builds a rule for a pinned proxy. Its
signature check runs locally, including for `.Some("")` (no arguments).
`changes_property` checks the standard signal body for a changed or invalidated
key on the requested interface. Pair it with a rule that checks sender and path.

`Match.rule()` returns the daemon filter for `Subscription.rules` replay.
Use `set_match` for advanced raw filters.

`request` queues unrelated messages for a later `receive`. It cannot serve a
callback while it waits. A client that subscribes must also receive, or its queue
fills and the connection fails with `Error.Limit(.Queue)`.

## Deadlines and errors

`bus.timeout_ms(5000)` returns an absolute monotonic deadline five seconds from
now. Zero expires immediately. Very large durations saturate at `std.u64.MAX`.
One deadline spans every transfer in an operation. A timeout never cancels the
remote operation, so avoid blind retries of side effects.

- A read timeout keeps a partial frame for the next call.
- A send that expires before its first byte leaves the connection usable.
- A partial write, malformed frame, queue overflow or disconnect is terminal.
  Later calls raise `Error.Closed` after delivering messages already queued.

Protocol failures raise `bus.Error`. System failures raise `std.sys.IoError`.
`reply.check()?` raises `Error.Fault { name, reason }` for a remote error, where the
reason is the first string argument. `claim`, `pin` and `set_match` do this
themselves. Treat remote text as untrusted.

`InvalidBoolean`, `InvalidText`, `Padding` and `Truncated` carry byte offsets.
`HeaderField` names the offset and field code. `Mismatch` gives the signature
index with the expected and actual type codes. `Auth` names the handshake stage and
`Limit` the exhausted resource.

## Generate a proxy

For repeated calls, generate a Blood module from a trusted local introspection
XML file. The generator needs Python with `dbus-python` on the development
machine. The generated module uses only `bus` and the standard library.

```sh
just proxy tests/proxy.xml org.example.Bell app.bell /path/to/app/src/bell.blood
```

The optional last argument replaces the output file atomically after successful
generation. Omit it to print the module. Choose the namespace for your package.
With the example module, the README
client can call the bell as follows.

```blood
    let bell = bus.Proxy {
        destination: "org.example.Bell", path: "/bell", interface: app.bell.INTERFACE.clone()
    }
    app.bell.call_Ring(mut c, bell, until)?
```

The generator reads one interface from the root node.

- `call_NAME` takes a connection, a proxy, inputs in XML order and a deadline.
  Safe argument names are preserved. Missing, reserved or conflicting names
  fall back to positional names such as `arg0`.
- `get_NAME` and `set_NAME` follow the property's XML access mode.
- `match_NAME` takes a pinned proxy for the signal interface and returns a
  `bus.Match` with an exact signature. Subscribe and check it as above.

Strings, numbers and booleans use native types. Other inputs and property
values use `bus.Value` with the XML signature, including for empty arrays.
Multiple or complex method outputs return a checked `bus.Message`. Descriptor
types and methods marked `NoReply` are unsupported.

See the [generated client fixture](../tests/fixtures/generated.blood.in) for
an example that writes a property and receives its change signal.
