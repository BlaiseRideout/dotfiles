#!/usr/bin/env python3
"""Keep the nwg-dock visible while the focused monitor's workspace is empty (what Noctalia's
smart_auto_hide dock did); with windows open it stays autohidden. Uses the patched dock's
peek.json in $NWG_DOCK_CONTROL_DIR (build/nwg-dock/session-control.patch): an output name
plus an expiry, refreshed here every second so a dead watcher lets the dock hide again."""
import json, os, socket, subprocess, sys, time

ctl = os.environ.get("NWG_DOCK_CONTROL_DIR")
if not ctl:
    sys.exit("NWG_DOCK_CONTROL_DIR not set")
rt = os.environ["XDG_RUNTIME_DIR"]
sig = os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
peek = os.path.join(ctl, "peek.json")


def hypr(cmd):
    return json.loads(subprocess.run(["hyprctl", "-j", cmd], capture_output=True, text=True).stdout)


def empty_output():
    try:
        mon = next(m for m in hypr("monitors") if m["focused"])
        ws = next(w for w in hypr("workspaces") if w.get("id") == mon["activeWorkspace"]["id"])
        return mon["name"] if ws["windows"] == 0 else None
    except (StopIteration, ValueError, KeyError, TypeError):
        return None


def publish(out):
    if out is None:
        try: os.unlink(peek)
        except FileNotFoundError: pass
        return
    tmp = peek + ".tmp"
    with open(tmp, "w") as f:
        json.dump({"output": out, "expires": time.time() + 3}, f)
    os.replace(tmp, peek)


os.makedirs(ctl, exist_ok=True)
s = socket.socket(socket.AF_UNIX)
s.connect(f"{rt}/hypr/{sig}/.socket2.sock")
s.settimeout(1)
try:
    while True:
        publish(empty_output())
        try:
            if not s.recv(4096):
                break
        except socket.timeout:
            pass
finally:
    publish(None)
