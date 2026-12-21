# Second desktop (GTX 1080): nhuto.nix's setup, but a llama.cpp client of nhuto
# over the tailnet rather than a server.
{ dotfilesLink, ... }:
{
  imports = [ ../noctalia.nix ../llama-utils.nix ../gdrive-sync.nix ../holo-wallpapers.nix ../flatpak-nvidia-sync.nix ];
  llama-utils.role = "client";
  gdrive-sync.paths = {
    "images/OC" = { };
    "images/wallpapers" = { };
    "videos/projects".watchQuiet = 120;   # renders write frames continuously
    "videos/art workshops".watchQuiet = 120;   # downloads are multi-GB; don't upload half of one
  };

  xdg.configFile."noctalia/host.toml".source = dotfilesLink ".config/noctalia/hosts/oeuhnt.toml";
  xdg.dataFile."noctalia/plugins/zmk-battery".source = dotfilesLink ".local/share/noctalia/plugins/zmk-battery";
}
