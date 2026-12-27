# The desktop (RTX 4080, local LLM server) on CachyOS.
{ dotfilesLink, ... }:
{
  imports = [ ../noctalia.nix ../llama-utils.nix ../gdrive-sync.nix ../holo-wallpapers.nix ../flatpak-nvidia-sync.nix ];
  llama-utils.role = "server";
  gdrive-sync.paths = {
    "images/OC" = { };
    "images/wallpapers" = { };
    # Only passwords.kdbx, with the file Keepass2Android made in the Drive root (it can't see
    # documents/keepass there). First-time setup: scripts/keepass-sync init
    "documents/keepass".exec = "%h/scripts/keepass-sync";
    "videos/projects".watchQuiet = 120;   # renders write frames continuously
    "videos/art workshops".watchQuiet = 120;   # downloads are multi-GB; don't upload half of one
  };

  xdg.configFile."noctalia/host.toml".source = dotfilesLink ".config/noctalia/hosts/nhuto.toml";
  xdg.dataFile."noctalia/plugins/zmk-battery".source = dotfilesLink ".local/share/noctalia/plugins/zmk-battery";
}
