{ config, lib, dotfilesLink, ... }:
let
  component = path: dotfilesLink "vendor/llama-utils/${path}";
  server = config.llama-utils.role == "server";
  programs = [ "llama-ask" "llama-current-model" "opencode" "opencode-llama-sync" ]
    ++ lib.optionals server [ "llama-key" "llama-state" "llama-tokens" "sbx-llama" ];
  unit = component ".config/systemd/user/llama-serve.service";
  tokensTimer = component ".config/systemd/user/llama-tokens.timer";
in {
  options.llama-utils.role = lib.mkOption {
    type = lib.types.enum [ "server" "client" ];
    description = "Use the local llama router or connect to the desktop over the tailnet.";
  };

  config = {
    home.file = lib.genAttrs (map (name: ".local/bin/${name}") programs ++ [
      ".pi/agent/extensions/llama-current-model.ts"
      ".local/lib/llama.sh"
    ]) (path: { source = component path; });

    xdg.configFile = if server then {
      "llama-serve".source = component ".config/llama-serve";
      "systemd/user/llama-serve.service".source = unit;
      "systemd/user/default.target.wants/llama-serve.service".source = unit;
      "systemd/user/llama-tokens.service".source = component ".config/systemd/user/llama-tokens.service";
      "systemd/user/llama-tokens.timer".source = tokensTimer;
      "systemd/user/timers.target.wants/llama-tokens.timer".source = tokensTimer;
    } else {
      "environment.d/llama-remote.conf".source = component ".config/environment.d/llama-remote.conf";
    };
    xdg.dataFile."noctalia/plugins/llama-meter" = lib.mkIf server {
      source = component ".local/share/noctalia/plugins/llama-meter";
    };
  };
}
