# The desktop (RTX 4080, local LLM server), whatever the distro: imported by
# nhuto-Mint.nix (Linux Mint) and used as is by the CachyOS install.
{ dotfilesLink, ... }:
{
  imports = [ ../noctalia.nix ../llama-utils.nix ];
  llama-utils.role = "server";

  xdg.configFile."noctalia/host.toml".source = dotfilesLink ".config/noctalia/hosts/nhuto.toml";
  xdg.dataFile."noctalia/plugins/zmk-battery".source = dotfilesLink ".local/share/noctalia/plugins/zmk-battery";
}
