# Two-way Google Drive sync of folders under ~, each with the same path on
# gdrive: (scripts/gdrive-sync, every 10 min via gdrive-sync@<escaped path>.timer,
# and soon after local changes via gdrive-sync-watch@<escaped path>.service).
# The "gdrive" rclone remote and its token live in ~/.config/rclone/rclone.conf,
# which is not in this repo: on a new machine copy it over or run
#   rclone config create gdrive drive scope=drive client_id=... client_secret=...
{ config, lib, pkgs, dotfilesLink, ... }:
let
  cfg = config.gdrive-sync.paths;
  timer = dotfilesLink ".config/systemd/user/gdrive-sync@.timer";
  watcher = dotfilesLink ".config/systemd/user/gdrive-sync-watch@.service";
  # systemd-escape --path (enough for plain relative paths)
  escape = lib.replaceStrings [ "-" " " "/" ] [ "\\x2d" "\\x20" "-" ];
  unit = p: "gdrive-sync@${escape p}";
  watchUnit = p: "gdrive-sync-watch@${escape p}";
in {
  options.gdrive-sync.paths = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule {
      options.checksum = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Also compare checksums (slower: hashes every local file each run).";
      };
      options.watch = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Sync soon after local changes too (inotify), not only every 10 minutes.";
      };
      options.watchQuiet = lib.mkOption {
        type = lib.types.ints.positive;
        default = 20;
        description = ''
          Seconds without local changes before the watcher starts a sync. Raise it for folders
          that tools write into continuously (renders), so a sync doesn't copy half-written output.
        '';
      };
    });
    default = { };
    example = { "images/wallpapers".checksum = true; "videos/projects".watchQuiet = 120; };
    description = "Paths under ~ to keep in sync with the same path on gdrive:.";
  };

  config = lib.mkIf (cfg != { }) {
    xdg.configFile = {
      "rclone/gdrive-bisync.filter".source = dotfilesLink ".config/rclone/gdrive-bisync.filter";
      "systemd/user/gdrive-sync@.service".source =
        dotfilesLink ".config/systemd/user/gdrive-sync@.service";
      "systemd/user/gdrive-sync@.timer".source = timer;
      "systemd/user/gdrive-sync-watch@.service".source = watcher;
      "systemd/user/gdrive-sync-watch@.service.d/inotifywait.conf".text =
        "[Service]\nEnvironment=INOTIFYWAIT=${pkgs.inotify-tools}/bin/inotifywait\n";
    }
    // lib.mapAttrs' (p: _:
      lib.nameValuePair "systemd/user/timers.target.wants/${unit p}.timer" { source = timer; }
    ) cfg
    // lib.mapAttrs' (p: _:
      lib.nameValuePair "systemd/user/default.target.wants/${watchUnit p}.service" { source = watcher; }
    ) (lib.filterAttrs (_: o: o.watch) cfg)
    // lib.mapAttrs' (p: o:
      lib.nameValuePair "systemd/user/${watchUnit p}.service.d/quiet.conf" {
        text = "[Service]\nEnvironment=GDRIVE_SYNC_WATCH_QUIET=${toString o.watchQuiet}\n";
      }
    ) (lib.filterAttrs (_: o: o.watch && o.watchQuiet != 20) cfg)
    // lib.mapAttrs' (p: _:
      lib.nameValuePair "systemd/user/${unit p}.service.d/checksum.conf" {
        text = "[Service]\nEnvironment=GDRIVE_SYNC_CHECKSUM=1\n";
      }
    ) (lib.filterAttrs (_: o: o.checksum) cfg);
  };
}
