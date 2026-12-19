# Krita on native Wayland: a `krita` wrapper ahead of /usr/bin in PATH, so the
# launcher, file associations (Exec=krita %F) and the shell all use it. The
# script explains why.
{ dotfilesLink, ... }:
{
  home.file.".local/bin/krita".source = dotfilesLink ".local/libexec/krita/launch.sh";
}
