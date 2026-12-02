"""Merge the CSP settings into an existing Bottles configuration."""
import sys
from pathlib import Path

import yaml


(path, runner, renderer, dxvk, vkd3d, sync,
 dxvk_version, vkd3d_version, software_gl, webview_software_raster) = sys.argv[1:]
path = Path(path)
config = yaml.safe_load(path.read_text())
if config.get("Runner") != runner:
    sys.exit(f"{path}: expected runner {runner}, found {config.get('Runner')}")

config["Windows"] = "win10"
if dxvk == "true":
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
overrides = env.get("WINEDLLOVERRIDES", "").split(";")
if "mscoree=d" not in overrides:
    env["WINEDLLOVERRIDES"] = ";".join(filter(None, [*overrides, "mscoree=d"]))
inherit = config.setdefault("Inherited_Environment_Variables", [])
for variable in ("LD_PRELOAD", *software_settings):
    if variable not in inherit:
        inherit.append(variable)

if config != yaml.safe_load(path.read_text()):
    updated = path.with_suffix(".csp-new")
    updated.write_text(yaml.safe_dump(config, sort_keys=False))
    updated.chmod(path.stat().st_mode & 0o777)
    updated.replace(path)
    print("CSP changed: updated bottle settings")
