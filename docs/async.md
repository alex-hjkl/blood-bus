# Event loops and recovery

A single owner drives each connection. The library never spawns work, so your host
owns the loop and polls `c.socket()`.

## Read without blocking

Call `try_receive` until it returns `.Pending`, then wait for readability. Several
messages can arrive in one read, so waiting after the first `.Ready` can stall.
`.Progress` means call again. Each step makes at most one nonblocking read.

## Track several calls

```blood
    let id = c.submit(bus.driver("ListNames", "", []), until)?
    while c.wants_write() {
        // On .Pending, wait for the socket to become writable.
        let _ = c.flush()?
    }
    loop {
        match c.dispatch()? {
            .Reply(m) => { m.check()?; if m.reply() == id { break } },
            .Incoming(_) => continue,
            .Expired(_) => fail bus.Error.Timeout,
            // On .Pending, wait for the socket to become readable.
            .Progress | .Pending => continue,
        }
    }
```

- `submit` needs a unique destination, from `pin`, or the bus driver.
- `queue` sends an untracked frame. `queue_response` enqueues a reply and its
  property signal together or not at all.
- Wake at `c.next_deadline()` even without socket activity.
- `cancel` forgets a call and removes an unsent frame. A started frame must finish.
  A late reply arrives as `.Incoming`.
- While calls are tracked, `receive`, `try_receive` and `request` return
  `Error.Busy`. `dispatch` is the sole reader.
- A full queue raises `Error.Limit(.Queue)` and recovers after flushing. Keep a
  copy of a response you may need to retry.

## Reconnect

```blood
    let policy = bus.Subscription { address: bus.session_address()?, names: ["org.example.App"],
        rules: ["type='signal',interface='org.example.App'"] }
    let live = policy.open(until)?
    defer bus.Connection.close(move live)
    match policy.receive(mut live, until)? {
        .Incoming(m) => { let _ = m.kind() },
        .Reconnected => {},
    }
```

After a disconnect, `receive` opens one replacement and restores the names and rules.
On `.Reconnected`, register the new socket with your loop, pin proxies again and
reload state, since signals may have been lost. Cancel tracked calls first.
Untracked frames left on the dead stream are dropped. A failed attempt raises its
error, and the next `receive` tries again.

## TCP

`bus.Tcp` connects with DBUS_COOKIE_SHA1 and an optional nonce. It needs explicit,
trusted credentials and is never chosen from the environment. The stream is not
encrypted. Read [trust boundaries](protocol.md#transport-trust-boundaries) first
and see the [loopback client](../tests/network.blood).

For a bounded burst of reads, call `c.try_receive(8)?`. This stops at the
first complete message, would-block or error. The default budget is one.
A zero or exhausted budget returns `.Progress`. Schedule another pass before
sleeping since there may already be buffered input. See [bell](../examples/bell.blood).
