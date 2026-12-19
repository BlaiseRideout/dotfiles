#!/bin/sh
# Krita 6 picks Qt's xcb (X11) backend even in a Wayland session, so it aborts
# whenever Xwayland is down (seen on nhuto 2026-12-14). Its native Wayland
# backend works, so use that whenever there's a Wayland display. An explicit
# QT_QPA_PLATFORM still wins, e.g. QT_QPA_PLATFORM=xcb krita to go back to X11.
if [ -n "$WAYLAND_DISPLAY" ] && [ -z "$QT_QPA_PLATFORM" ]; then
    export QT_QPA_PLATFORM=wayland
fi
exec /usr/bin/krita "$@"
