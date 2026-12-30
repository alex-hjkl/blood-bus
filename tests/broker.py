"""Supply an isolated listener to dbus-broker without a user systemd instance."""
import os
from pathlib import Path
import socket
import subprocess
import tempfile
from gi.repository import Gio, GLib


def configure(control, listener):
    stream = Gio.UnixConnection(socket=Gio.Socket.new_from_fd(control.detach()))
    conn = Gio.DBusConnection.new_sync(stream, None, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT)
    # Broker controller API v37. Only the test user can reach this private directory.
    batch = "(bta(btbs)a(btssssuutt)a(btssssuutt))"
    rules = [(True, 1, "", "", "", "", 0, 0, 0, 0)]
    policy = GLib.Variant(f"(a(u{batch})a(buu{batch})a(ss)bs)",
                          ([(0xffffffff, (True, 1, [], rules, rules))], [], [], False, ""))
    fds = Gio.UnixFDList.new()
    args = GLib.Variant("(ohv)", ("/org/bus1/DBus/Listener/0", fds.append(listener.fileno()), policy))
    conn.call_with_unix_fd_list_sync(None, "/org/bus1/DBus/Broker", "org.bus1.DBus.Broker",
                                     "AddListener", args, None, Gio.DBusCallFlags.NONE, 3000, fds)
    return conn


with tempfile.TemporaryDirectory() as tmp, socket.socket(socket.AF_UNIX) as listener:
    path = tmp + "/bus"
    listener.bind(path)
    listener.listen()
    listener.setblocking(False)
    control, peer = socket.socketpair()
    peer.setblocking(False)
    machine = Path("/etc/machine-id").read_text().strip()
    with subprocess.Popen(["dbus-broker", f"--controller={peer.fileno()}", f"--machine-id={machine}"],
                          pass_fds=(peer.fileno(),)) as broker:
        peer.close()
        try:
            controller = configure(control, listener)
            env = dict(os.environ, DBUS_SESSION_BUS_ADDRESS="unix:path=" + path)
            subprocess.run(["build/pipeline"], check=True, env=env, timeout=12)
        finally:
            broker.kill()
