"""A full Unix listener must fail promptly instead of blocking connect."""
import os
import socket
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as folder, socket.socket(socket.AF_UNIX) as server:
    path = folder + "/bus"
    server.bind(path)
    server.listen(0)
    with socket.socket(socket.AF_UNIX) as occupant:
        occupant.connect(path)
        result = subprocess.run(
            ["build/list"], timeout=2, capture_output=True,
            env=dict(os.environ, DBUS_SESSION_BUS_ADDRESS="unix:path=" + path),
        )
        assert result.returncode == 1, result
        assert b"std.sys.IoError" in result.stderr, result
