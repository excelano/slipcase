#!/usr/bin/env python3
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)
"""A stand-in org.freedesktop.Notifications on the session bus.

It declares the four methods of the Desktop Notifications Specification with
their exact signatures and refuses any call whose arguments do not match
them, as a real service would. Nothing is shown. Runs until killed.
"""

import itertools

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

NAME = "org.freedesktop.Notifications"
PATH = "/org/freedesktop/Notifications"


def signed(message, wanted: str) -> None:
    got = message.get_signature()
    if got != wanted:
        raise dbus.exceptions.DBusException(
            f"called with signature {got}, not {wanted}",
            name="org.freedesktop.DBus.Error.InvalidArgs")


class Notifications(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(dbus.service.BusName(NAME, bus), PATH)
        self.ids = itertools.count(1)

    @dbus.service.method(NAME, in_signature="", out_signature="as")
    def GetCapabilities(self):
        return ["actions", "body", "persistence"]

    @dbus.service.method(NAME, in_signature="susssasa{sv}i", out_signature="u",
                         message_keyword="message")
    def Notify(self, app_name, replaces_id, app_icon, summary, body, actions, hints, timeout,
               message):
        signed(message, "susssasa{sv}i")
        return replaces_id or next(self.ids)

    @dbus.service.method(NAME, in_signature="u", out_signature="", message_keyword="message")
    def CloseNotification(self, notification_id, message):
        signed(message, "u")
        self.NotificationClosed(notification_id, 3)

    @dbus.service.method(NAME, in_signature="", out_signature="ssss")
    def GetServerInformation(self):
        return ["stand-in", "slipcase", "1", "1.2"]

    @dbus.service.signal(NAME, signature="uu")
    def NotificationClosed(self, notification_id, reason):
        pass

    @dbus.service.signal(NAME, signature="us")
    def ActionInvoked(self, notification_id, action_key):
        pass


if __name__ == "__main__":
    DBusGMainLoop(set_as_default=True)
    service = Notifications(dbus.SessionBus())
    GLib.MainLoop().run()
