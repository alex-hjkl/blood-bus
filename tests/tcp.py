"""Run libdbus cookie authentication with a throwaway NSS home."""
import os
from pathlib import Path
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    passwd, group = home / "passwd", home / "group"
    passwd.write_text(f"busfixture:x:{os.getuid()}:{os.getgid()}::" + tmp + ":/bin/false\n")
    group.write_text(f"busfixture:x:{os.getgid()}:\n")
    env = dict(os.environ, LD_PRELOAD="libnss_wrapper.so", HOME=tmp,
               NSS_WRAPPER_PASSWD=str(passwd), NSS_WRAPPER_GROUP=str(group))
    assert subprocess.check_output(["getent", "passwd", str(os.getuid())], env=env,
                                   text=True).split(":")[5] == tmp
    config = home / "bus.conf"
    config.write_text("""<busconfig>
      <apparmor mode="disabled"/><type>session</type><listen>tcp:host=127.0.0.1,port=0</listen>
      <auth>DBUS_COOKIE_SHA1</auth>
      <policy context="default"><allow send_destination="*"/><allow receive_sender="*"/></policy>
    </busconfig>""")
    with subprocess.Popen(["dbus-daemon", "--nofork", "--print-address=1", "--config-file", config],
                          stdout=subprocess.PIPE, text=True, env=env) as daemon:
        try:
            address = daemon.stdout.readline()
            port = address.split("port=")[1].split(",")[0]
            subprocess.run(["build/network"], timeout=5, check=True, env=dict(
                os.environ, TEST_ADDRESS="127.0.0.1:" + port, TEST_USER="busfixture",
                TEST_KEYRING=str(home / ".dbus-keyrings")))
        finally:
            daemon.terminate()
print("Real TCP daemon cookie authentication and ListNames passed")
