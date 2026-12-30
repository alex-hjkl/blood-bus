# blood-bus

Use the Blood version pinned in workspace.blood. Run `just check`, `just test`, then
`just ci` for release, fuzz, integration and external consumer checks. Run
`just sanitize` and `just extended` after transport, authentication or codec edits.

- Keep the library pure Blood: no C sources, foreign symbols or package dependencies.
- Bound every allocation driven by a peer. Check limits before allocating and before
  changing state.
- Set `broken` whenever the stream position becomes unknown, and only then.
- Keep the owner lookup and sender check in `request`. dbus-daemon can deliver forged
  replies.
- Add a failing test with each fix. Use the simulated network in
  src/fault_tests.blood for timing and I/O faults.
- Test on private buses. Never send notifications to or claim names on the user's
  desktop session.
- Documentation examples are compiled by tests/package.sh. Keep them short.
- Use `just bump VERSION` for a reviewed version change. Only run `just release` when
  asked to push a tag for a CI draft.
