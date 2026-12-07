# Two-way Google Drive sync of folders under ~, each with the same path on
# gdrive: (scripts/gdrive-sync, every 10 min via gdrive-sync@<escaped path>.timer).
# The "gdrive" rclone remote and its token live in ~/.config/rclone/rclone.conf,
# which is not in this repo: on a new machine copy it over or run
#   rclone config create gdrive drive scope=drive client_id=... client_secret=...
{ config, lib, dotfilesLink, ... }:
let
  cfg = config.gdrive-sync.paths;
  timer = dotfilesLink ".config/systemd/user/gdrive-sync@.timer";
  # systemd-escape --path (enough for plain relative paths)
  escape = lib.replaceStrings [ "-" " " "/" ] [ "\\x2d" "\\x20" "-" ];
  unit = p: "gdrive-sync@${escape p}";
in {
  options.gdrive-sync.paths = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule {
      options.checksum = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Also compare checksums (slower: hashes every local file each run).";
      };
    });
    default = { };
    example = { "images/wallpapers".checksum = true; "videos/projects" = { }; };
    description = "Paths under ~ to keep in sync with the same path on gdrive:.";
  };

  config = lib.mkIf (cfg != { }) {
    xdg.configFile = {
      "rclone/gdrive-bisync.filter".source = dotfilesLink ".config/rclone/gdrive-bisync.filter";
      "systemd/user/gdrive-sync@.service".source =
        dotfilesLink ".config/systemd/user/gdrive-sync@.service";
      "systemd/user/gdrive-sync@.timer".source = timer;
    }
    // lib.mapAttrs' (p: _:
      lib.nameValuePair "systemd/user/timers.target.wants/${unit p}.timer" { source = timer; }
    ) cfg
    // lib.mapAttrs' (p: _:
      lib.nameValuePair "systemd/user/${unit p}.service.d/checksum.conf" {
        text = "[Service]\nEnvironment=GDRIVE_SYNC_CHECKSUM=1\n";
      }
    ) (lib.filterAttrs (_: o: o.checksum) cfg);
  };
}
