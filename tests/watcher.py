"""Check the tray example with a test-only StatusNotifierWatcher."""
import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib


class Watcher(dbus.service.Object):
    @dbus.service.method("org.kde.StatusNotifierWatcher", in_signature="s",
                         out_signature="", sender_keyword="sender")
    def RegisterStatusNotifierItem(self, path, sender=None):
        assert path == "/StatusNotifierItem"
        GLib.idle_add(check_item, sender, str(path))


def check_item(sender, path):
    item = session.get_object(sender, path)
    props = dbus.Interface(item, "org.freedesktop.DBus.Properties")
    values = props.GetAll("org.kde.StatusNotifierItem", byte_arrays=True)
    assert values["ToolTip"][2] == "Blood Bus"
    width, height, image = values["IconPixmap"][0]
    assert (width, height) == (16, 16)
    assert bytes(image) == bytes([255, 190, 30, 60]) * 256
    dbus.Interface(item, "org.kde.StatusNotifierItem").Activate(11, -7)
    loop.quit()


DBusGMainLoop(set_as_default=True)
session = dbus.SessionBus()
loop = GLib.MainLoop()
service = Watcher(session, "/StatusNotifierWatcher")
name = dbus.service.BusName("org.kde.StatusNotifierWatcher", bus=session)
loop.run()
