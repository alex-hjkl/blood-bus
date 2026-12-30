"""Compare the Blood codec with GLib's independent D-Bus marshaller."""
import random
import subprocess
from gi.repository import Gio, GLib

rng = random.Random(389)
caps = Gio.DBusCapabilityFlags.NONE
frames = []
bodies = []
for i in range(256):
    payload = bytes(rng.randbytes(i))
    body = GLib.Variant("(ybnqiuxtdsoga{sv}a(iiay))", (
        i, bool(i % 2), -i, i, -i, i, -(1 << 60) + i, (1 << 63) + i,
        rng.random(), "街 café", "/example", "a(ayv)",
        {"blob": GLib.Variant("ay", payload),
         "nested": GLib.Variant("v", GLib.Variant("as", ["a"] * (i % 5)))},
        [(i, -i, payload)] * (i % 4)))
    message = Gio.DBusMessage.new_method_call("org.example.Test", "/example",
                                               "org.example.Test", "Echo")
    message.set_serial(i + 1)
    message.set_body(body)
    if i % 2:
        message.set_byte_order(Gio.DBusMessageByteOrder.BIG_ENDIAN)
    frames.append(bytes(message.to_blob(caps)))
    bodies.append(body)
out = subprocess.check_output(["build/roundtrip"], input=b"".join(frames), timeout=10)
pos = 0
for serial, body in enumerate(bodies, 1):
    size = Gio.DBusMessage.bytes_needed(out[pos:pos+16])
    parsed = Gio.DBusMessage.new_from_blob(out[pos:pos+size], caps)
    assert parsed.get_serial() == serial and parsed.get_member() == "Echo"
    assert parsed.get_body().equal(body), serial
    pos += size
assert pos == len(out)
print("256 GLib differential frames passed")
