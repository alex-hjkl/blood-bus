# Exporting services

The examples assume a `bus.Connection` named `c` and an absolute deadline named
`until`. The [media player](../examples/mpris.blood) is a complete service.

## Start with one method

Run the [README tutorial](../README.md#five-minute-client-and-service) and open
[bell.blood](../examples/bell.blood). The service registers `Ring` on the object
at `/bell` before claiming the name. Once the name is visible, the client can call.

The loop skips signals. `route` handles introspection and invalid requests, so
only a valid `Ring` reaches `m.success()`. The service sends its reply and exits.
To serve more calls, remove the final `break`. Keep the fresh reply deadline
inside the loop so idle time does not consume it.

## Export an object

```blood
    let o = bus.Object.new("/org/example/Lamp")?
    o.command("org.example.Lamp", "Toggle")?
    o.property("org.example.Lamp", "On", .Bool(false), .Read)?
    c.claim("org.example.Lamp", until)?
    loop {
        let m = c.receive(until)?
        if !(m.kind() is .Call) { continue }
        if move o.route(m)? is .Some(response) {
            c.respond(m, move response, until)?
            continue
        }
        let on = o.read("org.example.Lamp", "On")? is .Bool(true)
        let change = o.update("org.example.Lamp", "On", .Bool(!on))?
        c.respond(m, m.changed(move change), until)?
    }
```

- `claim` asks for immediate ownership and fails if another service has the name.
- `property` infers a signature and `define` takes one. `update` may change
  read-only properties and returns the signal to send.
- `route` answers properties, introspection, Peer calls and errors. `.None` means a
  declared method with matching input, which your code implements.
- Return `m.success()`, `m.failure(name)`, `m.changed(signal)` or
  `o.answer(m, values)?`.
- `respond` honors the no-reply flag and sends the property signal. The property
  changes before delivery, so a failed send does not undo it.

Forward calls for unknown paths too. The object answers introspection on its
ancestors, which lets tools such as `busctl tree` find it.

Your application decides who may call. Owning a name authorizes nothing.

## Typed methods

A binding shares one declaration between both sides.

```blood
    let echo = bus.bind<str, str>("org.example.Item", "Echo")?
    let o = bus.Object.new("/org/example/Item")?
    echo.declare(mut o)?
    let m = c.receive(until)?
    if move o.route(m)? is .Some(response) { c.respond(m, move response, until)? } else {
        c.respond(m, echo.answer(m, echo.input(m)?)?, until)?
    }
```

Clients use `echo.call(proxy, text)?` and `echo.result(reply)?`. Strings, booleans,
integers, `f64` and `bus.Empty` work out of the box. Implement `bus.Body` on a record
for other argument lists.

## Object trees

Use a `Manager` for several objects. It implements ObjectManager.

```blood
    let tree = bus.Manager.new("/org/example", c.limits())?
    let item = bus.Object.new("/org/example/one")?
    item.property("org.example.Item", "Label", .Text("one"), .ReadWrite)?
    item.signal(bus.Signal { interface: "org.example.Item", member: "Used", sig: "s" })?
    let _ = c.send(tree.add(move item)?, until)?
    let _ = c.send(tree.update("/org/example/one", "org.example.Item", "Label", .Text("two"))?, until)?
    let used = tree.object("/org/example/one")?.emit("org.example.Item", "Used", [.Text("now")])?
    let _ = c.send(move used, until)?
```

Add parents before children and remove leaves first. Send the signal that each
change returns. `tree.route` serves every object, and `Proxy.managed` requests a
snapshot from a client.

Changes that would push a snapshot past the limits fail before anything is modified.
Pass the connection's limits when you customize them. A remote write then gets
`LimitsExceeded`.

`annotate`, `annotate_member` and `child` add introspection data. Enable
`Peer.GetMachineId` with `o.machine_id(bus.local_machine_id()?)?`.

## Local updates and remote writes

Use `o.refresh(iface, name, value)?` for a computed property whose changes
do not emit signals. It checks the signature and object limits like `update`.
For a coherent notification on one interface, use a nonempty batch with
distinct names. The final object must fit the limits. Invalid batches leave
all properties untouched. Send the returned signal once.

```blood
let o = bus.Object.new("/job")?
o.property("org.example.Job", "Progress", .U32(0), .Read)?
o.property("org.example.Job", "Done", .Bool(false), .Read)?
o.refresh("org.example.Job", "Progress", .U32(90))?
let change = o.update_many("org.example.Job", [
    bus.Change { name: "Progress", value: .U32(100) },
    bus.Change { name: "Done", value: .Bool(true) }
])?
let _ = c.send(move change, until)?
```

To defer a remote write, match `move o.inspect_set(m)` before routing.
Pass `.Other` to normal routing, respond with the supplied response for
`.Rejected`, and apply application policy to `.Write { interface, name, value }`.
It checks path, interface, writability and signature without changing the table.
Return `m.success()` to acknowledge a queued request, or `m.failure(name)` to
decline it. Do not route the same write again. See [the player](../examples/mpris.blood).
