"""Run on a disposable bus with a mock org.bluez, never on the real system bus."""
import os
from pathlib import Path
import subprocess
import tempfile

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
assert os.environ.get("DAEVOX_MOCK_BLUEZ") == "1"
name = dbus.service.BusName("org.bluez", bus, do_not_queue=True)
path = "/org/bluez/hci0/dev_00_11_22_33_44_55"
manager = "org.bluez.AgentManager1"
loop = GLib.MainLoop()
events = []


class Manager(dbus.service.Object):
    @dbus.service.method(manager, in_signature="os", sender_keyword="sender")
    def RegisterAgent(self, object_path, capability, sender):
        assert capability == "KeyboardDisplay"
        self.agent = dbus.Interface(bus.get_object(sender, object_path, introspect=False), "org.bluez.Agent1")
        self.sender = sender
        events.append("register")
        if events.count("register") == 2:
            loop.quit()

    @dbus.service.method(manager, in_signature="o")
    def RequestDefaultAgent(self, agent):
        events.append("unexpected default")

    @dbus.service.method(manager, in_signature="o")
    def UnregisterAgent(self, agent):
        pass


class Controller(dbus.service.Object):
    @dbus.service.method("org.bluez.Device1", sender_keyword="sender")
    def Pair(self, sender):
        assert sender == service.sender
        events.append("pair")
        GLib.idle_add(probe)


def probe():
    agent = service.agent
    device = dbus.ObjectPath(path)
    agent.RequestConfirmation(device, dbus.UInt32(42), timeout=2)
    assert agent.RequestPinCode(device, timeout=2) == "0012"
    assert agent.RequestPasskey(device, timeout=2) == 123
    agent.DisplayPasskey(device, dbus.UInt32(42), dbus.UInt16(2), timeout=2)
    agent.Cancel(timeout=2)
    events.append("codes")
    for method, args in [(agent.AuthorizeService, (device, "hid")),
                         (agent.RequestAuthorization, (device,)),
                         (agent.RequestConfirmation, (device, dbus.UInt32(42)))]:
        try:
            method(*args, timeout=2)
        except dbus.DBusException as error:
            assert error.get_dbus_name() == "org.bluez.Error.Rejected"
            events.append("denied")
    bus.release_name("org.bluez")
    GLib.timeout_add(150, restart)
    return False


def restart():
    bus.request_name("org.bluez")
    return False


service = Manager(bus, "/org/bluez")
controller = Controller(bus, path)
root = Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory() as config:
    env = dict(os.environ, DBUS_SYSTEM_BUS_ADDRESS=os.environ["DBUS_SESSION_BUS_ADDRESS"],
               QML_IMPORT_PATH=str(root), QT_QPA_PLATFORM="offscreen", XDG_CONFIG_HOME=config)
    proc = subprocess.Popen(["qs", "--no-color", "--path", str(Path(__file__).with_suffix(".qml"))], env=env)
    try:
        GLib.timeout_add_seconds(8, loop.quit)
        loop.run()
        assert events == ["register", "pair", "codes", "denied", "denied", "denied", "register"], events
        print("PASS", events)
    finally:
        proc.terminate()
        proc.wait(timeout=4)
