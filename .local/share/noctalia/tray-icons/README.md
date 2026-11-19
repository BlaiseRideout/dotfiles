# Flat tray icons

Noctalia 5.4.1 cannot override individual tray icons. This adapter republishes
Dropbox, Discord, Zoom, Antigravity, Deluge and Tailscale's StatusNotifierItems using flat white SVG artwork.
Dropbox and Discord reuse the artwork from `.config/waybar/icons`.
The bar hides Discord, Antigravity and Zoom by their stable IDs and Dropbox by
its stock icon names (matching Dropbox's ID also hides the proxy by its title).
Clicks and dbusmenu calls/signals are forwarded to the original applications.
Hover tooltips retain the original applications' text and update with their state.
Like the Waybar overrides, the artwork stays fixed through sync/unread states, except Tailscale,
which swaps to an all-dim dot grid while disconnected (read from the original's centre dot).
Deluge is hidden by its stock `deluge-panel` icon name (hiding its ID would also hide the
proxy, which keeps the original title).
Tailscale is hidden by its ID (`tailscale`); its proxy takes another, keeping the status title.
Zoom's proxy uses a distinct ID/title so hiding `zoom` does not hide its
replacement; its original tooltip and menu are preserved. Other tray items are untouched.

The CachyOS user service uses `/usr/bin/python`, `python-dbus`, and
`python-gobject`. Home Manager links the files and enables the service for the
graphical session. Discovery runs every three seconds to handle application
restarts and Noctalia restarts. Missing applications become passive.

To remove this workaround, stop and disable `noctalia-flat-tray.service` and
remove the corresponding `widget.tray.hidden` entries in `dotfiles/bar.toml`.
