"""Merge the CSP settings into an existing Bottles configuration."""
import sys
from pathlib import Path

import yaml


(path, runner, renderer, dxvk, vkd3d, sync,
 dxvk_version, vkd3d_version, software_gl, webview_software_raster, gl_no_vsync) = sys.argv[1:]
path = Path(path)
config = yaml.safe_load(path.read_text())
if config.get("Runner") != runner:
    sys.exit(f"{path}: expected runner {runner}, found {config.get('Runner')}")

config["Windows"] = "win10"
if dxvk == "true" and not config.get("DXVK"):
    config["DXVK"] = dxvk_version
config["VKD3D"] = vkd3d_version
config["Parameters"].update(
    dxvk=dxvk == "true",
    vkd3d=vkd3d == "true",
    renderer=renderer,
    sync=sync,
    wayland=False,
    virtual_desktop=False,
)
env = config["Environment_Variables"]
env.setdefault("WINEDEBUG", "-all")
if gl_no_vsync == "true":
    env["__GL_SYNC_TO_VBLANK"] = "0"
elif env.get("__GL_SYNC_TO_VBLANK") == "0":
    del env["__GL_SYNC_TO_VBLANK"]
software_settings = {"__GLX_VENDOR_LIBRARY_NAME": "mesa", "LIBGL_ALWAYS_SOFTWARE": "1"}
if software_gl == "true":
    env.update(software_settings)
else:
    for key, value in software_settings.items():
        if env.get(key) == value:
            del env[key]
webview_args = "--no-sandbox --in-process-gpu"
if webview_software_raster == "true":
    webview_args += " --disable-gpu-rasterization --disable-oop-rasterization"
env["WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS"] = webview_args
# Keep mscoree=d in DLL_Overrides (concatenated by Bottles) rather than Environment_Variables
# (which overwrites inherited WINEDLLOVERRIDES), so --compat and --software-gl can override DXVK.
dll_overrides = config.setdefault("DLL_Overrides", {})
dll_overrides["mscoree"] = "d"
remaining = [item for item in env.get("WINEDLLOVERRIDES", "").split(";") if item and item != "mscoree=d"]
if remaining:
    env["WINEDLLOVERRIDES"] = ";".join(remaining)
else:
    env.pop("WINEDLLOVERRIDES", None)
inherit = config.setdefault("Inherited_Environment_Variables", [])
for variable in ("LD_PRELOAD", "WINEDLLOVERRIDES", *software_settings):
    if variable not in inherit:
        inherit.append(variable)

if config != yaml.safe_load(path.read_text()):
    updated = path.with_suffix(".csp-new")
    updated.write_text(yaml.safe_dump(config, sort_keys=False))
    updated.chmod(path.stat().st_mode & 0o777)
    updated.replace(path)
    print("CSP changed: updated bottle settings")
