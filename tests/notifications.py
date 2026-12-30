"""Independent, test-only dbus-python notification server."""
import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib


class Notifications(dbus.service.Object):
    @dbus.service.method("org.freedesktop.Notifications",
                         in_signature="susssasa{sv}i", out_signature="u")
    def Notify(self, app, replaces, icon, title, body, actions, hints, timeout):
        assert (app, replaces, icon, title, body) == (
            "blood-bus", 0, "", "Night Bus", "Now playing")
        assert not actions and timeout == -1
        assert hints == {"urgency": 1} and isinstance(hints["urgency"], dbus.Byte)
        GLib.idle_add(loop.quit)
        return 42


DBusGMainLoop(set_as_default=True)
loop = GLib.MainLoop()
session = dbus.SessionBus()
service = Notifications(session, "/org/freedesktop/Notifications")
name = dbus.service.BusName("org.freedesktop.Notifications", bus=session)
loop.run()
