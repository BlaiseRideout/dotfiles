# Two-way Google Drive sync of folders under ~/images, each with gdrive:images/<name>
# (scripts/gdrive-images-sync, every 10 min via gdrive-images-sync@<name>.timer).
# The "gdrive" rclone remote and its token live in ~/.config/rclone/rclone.conf,
# which is not in this repo: on a new machine copy it over or run
#   rclone config create gdrive drive scope=drive client_id=... client_secret=...
{ config, lib, dotfilesLink, ... }:
let
  timer = dotfilesLink ".config/systemd/user/gdrive-images-sync@.timer";
in {
  options.gdrive-images.folders = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    example = [ "wallpapers" ];
    description = "Folders under ~/images to keep in sync with gdrive:images/.";
  };

  config = lib.mkIf (config.gdrive-images.folders != [ ]) {
    xdg.configFile = {
      "rclone/images-bisync.filter".source = dotfilesLink ".config/rclone/images-bisync.filter";
      "systemd/user/gdrive-images-sync@.service".source =
        dotfilesLink ".config/systemd/user/gdrive-images-sync@.service";
      "systemd/user/gdrive-images-sync@.timer".source = timer;
    } // lib.listToAttrs (map (f:
      lib.nameValuePair "systemd/user/timers.target.wants/gdrive-images-sync@${f}.timer" { source = timer; }
    ) config.gdrive-images.folders);
  };
}
