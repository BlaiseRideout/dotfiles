#!/usr/bin/python3
"""Tray icon for T3 Code under Hyprland (the app has none of its own).

Click: show the window (or focus it), starting T3 Code if it isn't running. Middle click:
toggle. Right click: menu. The window handling is in hyprland.lua (scratch_show and
scratch_toggle), which also makes the minimize button hide the window.

The tray item is hand-written StatusNotifierItem + dbusmenu: libayatana-appindicator has no
Activate method, so a left click would do nothing.
"""
import os
import subprocess
import threading

from gi.repository import Gio, GLib

# The white icon, to match the other flat tray icons
ICON = os.path.expanduser("~/.config/waybar/icons/t3code.png")
ITEM_PATH = "/StatusNotifierItem"
MENU_PATH = "/MenuBar"


def hypr(function):
    subprocess.run(["hyprctl", "-q", "eval", f"{function}('t3code')"])


def reveal():
    hypr("scratch_show")


def toggle():
    hypr("scratch_toggle")


def quit_app():
    hypr("scratch_close")


SNI_XML = """<node><interface name="org.kde.StatusNotifierItem">
  <property name="Category" type="s" access="read"/>
  <property name="Id" type="s" access="read"/>
  <property name="Title" type="s" access="read"/>
  <property name="Status" type="s" access="read"/>
  <property name="WindowId" type="u" access="read"/>
  <property name="IconName" type="s" access="read"/>
  <property name="IconThemePath" type="s" access="read"/>
  <property name="OverlayIconName" type="s" access="read"/>
  <property name="AttentionIconName" type="s" access="read"/>
  <property name="ToolTip" type="(sa(iiay)ss)" access="read"/>
  <property name="ItemIsMenu" type="b" access="read"/>
  <property name="Menu" type="o" access="read"/>
  <method name="Activate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
  <method name="SecondaryActivate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
  <method name="ContextMenu"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
  <method name="Scroll"><arg type="i" direction="in"/><arg type="s" direction="in"/></method>
</interface></node>"""

MENU_XML = """<node><interface name="com.canonical.dbusmenu">
  <property name="Version" type="u" access="read"/>
  <property name="TextDirection" type="s" access="read"/>
  <property name="Status" type="s" access="read"/>
  <property name="IconThemePath" type="as" access="read"/>
  <method name="GetLayout">
    <arg type="i" direction="in"/><arg type="i" direction="in"/><arg type="as" direction="in"/>
    <arg type="u" direction="out"/><arg type="(ia{sv}av)" direction="out"/></method>
  <method name="GetGroupProperties">
    <arg type="ai" direction="in"/><arg type="as" direction="in"/><arg type="a(ia{sv})" direction="out"/></method>
  <method name="GetProperty">
    <arg type="i" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
  <method name="Event">
    <arg type="i" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="in"/><arg type="u" direction="in"/></method>
  <method name="EventGroup"><arg type="a(isvu)" direction="in"/><arg type="ai" direction="out"/></method>
  <method name="AboutToShow"><arg type="i" direction="in"/><arg type="b" direction="out"/></method>
  <method name="AboutToShowGroup">
    <arg type="ai" direction="in"/><arg type="ai" direction="out"/><arg type="ai" direction="out"/></method>
  <signal name="LayoutUpdated"><arg type="u"/><arg type="i"/></signal>
</interface></node>"""

MENU_ITEMS = {1: ("Show T3 Code", reveal), 2: ("Hide / show T3 Code", toggle), 3: ("Quit T3 Code", quit_app)}


def item_props(i):
    return {"label": GLib.Variant("s", MENU_ITEMS[i][0]), "enabled": GLib.Variant("b", True),
            "visible": GLib.Variant("b", True)}


def sni_property(_conn, _sender, _path, _iface, name):
    return {
        "Category": GLib.Variant("s", "ApplicationStatus"),
        "Id": GLib.Variant("s", "t3code"),
        "Title": GLib.Variant("s", "T3 Code"),
        "Status": GLib.Variant("s", "Active"),
        "WindowId": GLib.Variant("u", 0),
        "IconName": GLib.Variant("s", ICON),
        "IconThemePath": GLib.Variant("s", ""),
        "OverlayIconName": GLib.Variant("s", ""),
        "AttentionIconName": GLib.Variant("s", ""),
        "ToolTip": GLib.Variant("(sa(iiay)ss)", ("", [], "T3 Code", "Click to show the window")),
        "ItemIsMenu": GLib.Variant("b", False),
        "Menu": GLib.Variant("o", MENU_PATH),
    }[name]


def sni_call(_conn, _sender, _path, _iface, method, _params, invocation):
    # Run on a thread: reveal() shells out to hyprctl and must not block the D-Bus main loop
    action = {"Activate": reveal, "SecondaryActivate": toggle}.get(method)
    if action:
        threading.Thread(target=action, daemon=True).start()
    invocation.return_value(None)


def menu_property(_conn, _sender, _path, _iface, name):
    return {
        "Version": GLib.Variant("u", 3),
        "TextDirection": GLib.Variant("s", "ltr"),
        "Status": GLib.Variant("s", "normal"),
        "IconThemePath": GLib.Variant("as", []),
    }[name]


def menu_call(_conn, _sender, _path, _iface, method, params, invocation):
    if method == "GetLayout":
        children = [GLib.Variant("(ia{sv}av)", (i, item_props(i), [])) for i in MENU_ITEMS]
        root = (0, {"children-display": GLib.Variant("s", "submenu")}, children)
        invocation.return_value(GLib.Variant("(u(ia{sv}av))", (1, root)))
    elif method == "GetGroupProperties":
        ids = params.unpack()[0] or list(MENU_ITEMS)
        invocation.return_value(GLib.Variant("(a(ia{sv}))", ([(i, item_props(i)) for i in ids if i in MENU_ITEMS],)))
    elif method == "GetProperty":
        i, name = params.unpack()
        invocation.return_value(GLib.Variant("(v)", (item_props(i)[name],)))
    elif method in ("Event", "EventGroup"):
        events = [params.unpack()] if method == "Event" else params.unpack()[0]
        for i, kind, _data, _ts in events:
            if kind == "clicked" and i in MENU_ITEMS:
                threading.Thread(target=MENU_ITEMS[i][1], daemon=True).start()
        invocation.return_value(GLib.Variant("(ai)", ([],)) if method == "EventGroup" else None)
    elif method == "AboutToShow":
        invocation.return_value(GLib.Variant("(b)", (False,)))
    elif method == "AboutToShowGroup":
        invocation.return_value(GLib.Variant("(aiai)", ([], [])))
    else:
        invocation.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)


def main():
    conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    conn.register_object(ITEM_PATH, Gio.DBusNodeInfo.new_for_xml(SNI_XML).interfaces[0], sni_call, sni_property, None)
    conn.register_object(MENU_PATH, Gio.DBusNodeInfo.new_for_xml(MENU_XML).interfaces[0], menu_call, menu_property, None)

    name = f"org.kde.StatusNotifierItem-{os.getpid()}-1"
    Gio.bus_own_name_on_connection(conn, name, Gio.BusNameOwnerFlags.NONE, None, None)

    def register(*_):
        # Noctalia owns the watcher, so this also runs again each time it restarts
        conn.call_sync("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher",
                       "RegisterStatusNotifierItem", GLib.Variant("(s)", (name,)), None, Gio.DBusCallFlags.NONE, -1)

    Gio.bus_watch_name_on_connection(conn, "org.kde.StatusNotifierWatcher", Gio.BusNameWatcherFlags.NONE, register, None)

    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
