# Crops new wallpapers in ~/images/wallpapers/holo/wide into dualwide/ultrawide/vertical with a local
# vision model (llama-serve) and waifu2x (scripts/holo-wallpapers). Run when wide/ changes and hourly.
# waifu2x (nunif + a CUDA PyTorch venv) lives in ~/.local/share/holo-wallpapers, outside this repo:
# see the setup notes at the end of scripts/holo-wallpapers. First time on a machine, record the
# existing wallpapers as handled so only new ones are cropped:  ~/scripts/holo-wallpapers --mark-existing
{ dotfilesLink, ... }:
let
  unit = n: dotfilesLink ".config/systemd/user/${n}";
in {
  xdg.configFile = {
    "systemd/user/holo-wallpapers.service".source = unit "holo-wallpapers.service";
    "systemd/user/holo-wallpapers.path".source = unit "holo-wallpapers.path";
    "systemd/user/holo-wallpapers.timer".source = unit "holo-wallpapers.timer";
    "systemd/user/paths.target.wants/holo-wallpapers.path".source = unit "holo-wallpapers.path";
    "systemd/user/timers.target.wants/holo-wallpapers.timer".source = unit "holo-wallpapers.timer";
    # character priority (who is kept whole when not everyone fits); edits apply on the next run
    "holo-wallpapers/characters.toml".source = dotfilesLink ".config/holo-wallpapers/characters.toml";
  };
}
