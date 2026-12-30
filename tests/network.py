"""Independent loopback SASL peer with disposable cookie and GLib Hello."""
import hashlib
import os
import pathlib
import socket
import subprocess
import tempfile
from gi.repository import Gio, GLib


def run(nonce, context):
    with tempfile.TemporaryDirectory() as folder, socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(4)
        secret = os.urandom(32).hex()
        key = pathlib.Path(folder, "org_freedesktop_general")
        key.touch(mode=0o600)
        key.write_text(f"11 99 deadbeef\n42 100 {secret}\n")
        env = dict(os.environ, TEST_ADDRESS="127.0.0.1:%d" % listener.getsockname()[1],
                   TEST_KEYRING=folder)
        env.pop("TEST_NONCE", None)
        if nonce:
            env["TEST_NONCE"] = "1"
        with subprocess.Popen(["build/network"], env=env, stderr=subprocess.PIPE) as client:
            conn, _ = listener.accept()
            conn.settimeout(4)
            with conn, conn.makefile("rwb", buffering=0) as stream:
                if nonce:
                    assert conn.recv(16, socket.MSG_WAITALL) == bytes(range(16))
                assert stream.readline() == b"\0AUTH DBUS_COOKIE_SHA1 74657374\r\n"
                server = os.urandom(16).hex()
                challenge = f"{context} 42 {server}".encode().hex()
                conn.sendall(f"DATA {challenge}\r\n".encode())
                answer = stream.readline()
                if context != key.name:
                    assert not answer and client.wait(timeout=4) != 0
                    return
                assert answer.startswith(b"DATA ")
                random, digest = bytes.fromhex(answer[5:].decode()).decode().split()
                assert len(bytes.fromhex(random)) == 16
                assert digest == hashlib.sha1(f"{server}:{random}:{secret}".encode()).hexdigest()
                conn.sendall(b"OK 0123456789abcdef0123456789abcdef\r\n")
                assert stream.readline() == b"BEGIN\r\n"
                header = conn.recv(16, socket.MSG_WAITALL)
                size = Gio.DBusMessage.bytes_needed(header)
                caps = Gio.DBusCapabilityFlags.NONE
                call = Gio.DBusMessage.new_from_blob(header + conn.recv(size-16, socket.MSG_WAITALL), caps)
                assert call.get_member() == "Hello"
                reply = call.new_method_reply()
                reply.set_sender("org.freedesktop.DBus")
                reply.set_serial(1)
                reply.set_body(GLib.Variant("(s)", (":1.37",)))
                conn.sendall(bytes(reply.to_blob(caps)))
            assert client.wait(timeout=4) == 0, client.stderr.read()


run(False, "org_freedesktop_general")
run(True, "org_freedesktop_general")
run(False, "../other")
print("TCP, nonce-TCP and cookie context checks passed")
