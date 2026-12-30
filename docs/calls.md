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
    let reply = c.request(player.get("Volume"), until)?
    let .Double(volume) = reply.into_property("d")? else { fail bus.Error.Type }
    c.request(player.set("Volume", .Double(volume / 2.0))?, until)?.check()?
```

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
    let rule = "type='signal',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'"
    c.set_match(rule, true, until)?
    loop {
        let m = c.receive(until)?
        if m.kind() is .Signal && m.member() == "PropertiesChanged" && m.sig() == "sa{sv}as" { break }
    }
```

Match rules are sent verbatim, so escape dynamic text. A rule is a filter, not
authorization. Check the sender, path, interface, member and signature yourself.

`request` queues unrelated messages for a later `receive`. It cannot serve a
callback while it waits. A client that subscribes must also receive, or its queue
fills and the connection fails with `Error.Limit(.Queue)`.

## Deadlines and errors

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
