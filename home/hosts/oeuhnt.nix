# Second desktop (GTX 1080): nhuto.nix's setup, but a llama.cpp client of nhuto
# over the tailnet rather than a server.
{ dotfilesLink, ... }:
{
  imports = [ ../noctalia.nix ../llama-utils.nix ../gdrive-sync.nix ../holo-wallpapers.nix ../flatpak-nvidia-sync.nix ];
  llama-utils.role = "client";
  gdrive-sync.paths = {
    # ~/audio, documents, images, prog and videos are hand-made links to the ZFS pools in /tank,
    # which are locked after a boot. Wallpapers and KeePass stay on the system drive, in ~/ssd,
    # linked from images/ and documents/ (also under the unmounted /tank, so they open when locked).
    "images/OC".dataset = "tank/images";
    "images/wallpapers" = { };
    # Only passwords.kdbx, with the file Keepass2Android made in the Drive root, as on nhuto.
    # First-time setup: download it, then scripts/keepass-sync init
    "documents/keepass".exec = "/usr/bin/env KEEPASS_SYNC_LOCAL=%h/ssd/keepass/passwords.kdbx %h/scripts/keepass-sync";
    # quiet: renders write frames continuously, and workshop downloads are multi-GB
    "videos/projects" = { dataset = "tank/videos/projects"; watchQuiet = 120; };
    "videos/art workshops" = { dataset = "tank/videos/art workshops"; watchQuiet = 120; };
  };

  # inkwire is the one project kept on the system drive (~/ssd/inkwire, linked from ~/prog); the rest
  # of ~/prog is on the pool. scripts/ssd-backup skips quietly while the pools are locked or if the
  # last good backup is under 20 hours old, so hourly means "once a day, whenever that's possible".
  xdg.configFile."ssd-backup/inkwire.exclude".text = ''
    # Build output, and settings Android tools make for each computer. Paths start at the inkwire folder.
    /host/target/
    /android/.gradle/
    /android/build/
    /android/app/build/
    /android/app/.cxx/
    /android/local.properties
  '';
  systemd.user.services.ssd-backup-inkwire = {
    Unit.Description = "Back up ~/ssd/inkwire to the prog pool";
    Service = { Type = "oneshot"; Nice = 19; IOSchedulingClass = "idle"; ExecStart = "%h/scripts/ssd-backup inkwire"; };
  };
  systemd.user.timers.ssd-backup-inkwire = {
    Unit.Description = "Back up ~/ssd/inkwire once a day";
    Timer = { OnStartupSec = "20min"; OnUnitInactiveSec = "1h"; };
    Install.WantedBy = [ "timers.target" ];
  };

  xdg.configFile."noctalia/host.toml".source = dotfilesLink ".config/noctalia/hosts/oeuhnt.toml";
  xdg.dataFile."noctalia/plugins/zmk-battery".source = dotfilesLink ".local/share/noctalia/plugins/zmk-battery";
}
