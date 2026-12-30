# Troubleshooting

Run `just doctor` for compiler and build issues or `just doctor-integration`
for missing private-bus tools. Set `PYTHON` to an interpreter with both
`dbus` and `gi` installed. Run `just api` to see the signatures in this checkout.

Use `error.describe()` for a readable diagnostic and match on `bus.Error` for
recovery. Treat remote error text as untrusted input.

| Symptom | What to check |
| --- | --- |
| `Address` | Check the bus address and the socket path. For isolated tests, start the service and client under the same `dbus-run-session`. |
| `Fault` | Inspect the remote name and reason. For a missing owner, check the service name and wait for it to be claimed before calling. |
| `InvalidPath` | Check the zero-based byte offset. Use a leading slash and avoid empty components or a trailing slash except for the root. |
| `UnexpectedSignature` | Compare the expected and received signatures with the service's introspection data. Use `invoke_as<T>` when a method returns a value. |
| `AmbiguousArray` | Supply an explicit signature with `call_typed`, `signal_typed` or `set_typed`. |
| `Busy` | Dispatch outstanding tracked calls and flush queued writes before switching to synchronous requests. |
| `Timeout` | Create a fresh deadline for each independent operation. A timed-out call may already have run on the service. |
| `Limit(.Queue)` | Drain incoming messages regularly. Reconnect after incoming overflow. For outgoing backpressure, flush before queueing more. |
| No signals | Subscribe before the change, verify the filter and check whether the pinned owner changed. |

See [calls and signals](calls.md) for reply handling and [event loops](async.md)
for connection recovery.
