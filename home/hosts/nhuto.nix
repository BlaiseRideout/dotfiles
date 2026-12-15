# The desktop (RTX 4080, local LLM server), whatever the distro: imported by
# nhuto-Mint.nix (Linux Mint) and used as is by the CachyOS install.
{ dotfilesLink, ... }:
{
  imports = [ ../noctalia.nix ../llama-utils.nix ../gdrive-sync.nix ../holo-wallpapers.nix ../flatpak-nvidia-sync.nix ];
  llama-utils.role = "server";
  gdrive-sync.paths = {
    "images/OC" = { };
    "images/wallpapers" = { };
    "videos/projects".watchQuiet = 120;   # renders write frames continuously
    "videos/art workshops".watchQuiet = 120;   # downloads are multi-GB; don't upload half of one
  };

  xdg.configFile."noctalia/host.toml".source = dotfilesLink ".config/noctalia/hosts/nhuto.toml";
  xdg.dataFile."noctalia/plugins/zmk-battery".source = dotfilesLink ".local/share/noctalia/plugins/zmk-battery";
}
