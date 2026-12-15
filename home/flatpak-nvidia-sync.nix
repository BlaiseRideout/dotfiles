# Keeps user Flatpak NVIDIA GL/GL32 runtimes matched to /sys/module/nvidia/version
# so Flatpak apps (like Bottles / Clip Studio Paint) never silently fall back to llvmpipe
# after a host NVIDIA driver update.
{ dotfilesLink, ... }:
let
  unit = n: dotfilesLink ".config/systemd/user/${n}";
in {
  xdg.configFile = {
    "systemd/user/flatpak-nvidia-sync.service".source = unit "flatpak-nvidia-sync.service";
    "systemd/user/flatpak-nvidia-sync.timer".source = unit "flatpak-nvidia-sync.timer";
    "systemd/user/timers.target.wants/flatpak-nvidia-sync.timer".source = unit "flatpak-nvidia-sync.timer";
  };
}
