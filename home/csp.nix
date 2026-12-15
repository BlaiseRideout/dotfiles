# Clip Studio Paint under Wine (Bottles): the launcher, the session switcher and a
# menu entry, linked from csp/ (notes in csp/clip-studio.md). The bottle itself is
# set up by the csp role in ansible/setup.yaml (-e csp_enable=true).
{ config, dotfilesLink, ... }:
{
  home.file.".local/bin/clip-studio-paint".source = dotfilesLink "csp/bin/clip-studio-paint";
  # menu for switching its saved sessions (accounts, a fresh one)
  home.file.".local/bin/csp-profiles".source = dotfilesLink "csp/bin/csp-profiles";

  xdg.dataFile."applications/clip-studio-paint.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Clip Studio Paint
    GenericName=Digital Painting
    Comment=Clip Studio Paint, run with Bottles (Wine)
    Exec=${config.home.homeDirectory}/.local/bin/clip-studio-paint
    Icon=applications-graphics
    Terminal=false
    Categories=Graphics;2DGraphics;RasterGraphics;
    Keywords=drawing;painting;manga;comic;csp;celsys;
    StartupNotify=true
    StartupWMClass=clipstudiopaint.exe
    Actions=Compatibility;SoftwareOpenGL;

    [Desktop Action Compatibility]
    Name=Launch in Compatibility Mode (WebView2)
    Exec=${config.home.homeDirectory}/.local/bin/clip-studio-paint --compat

    [Desktop Action SoftwareOpenGL]
    Name=Launch with Software OpenGL
    Exec=${config.home.homeDirectory}/.local/bin/clip-studio-paint --software-gl
  '';
}
