{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = config.users.users.${config.system.primaryUser}.home;
  mkAgent =
    name:
    { port, ... }:
    let
      label = "${name}-tailscale";
      # Keep each enrolled identity independent of the host and other services.
      start = pkgs.writeShellScript label ''
        set -eu
        umask 077
        dir=${lib.escapeShellArg "${home}/${label}"}
        mkdir -p "$dir"
        socket="$dir/tailscaled.sock"
        ts() { /opt/homebrew/bin/tailscale --socket="$socket" "$@"; }
        (
          until [ -S "$socket" ] && ts up --hostname=${lib.escapeShellArg name} --accept-dns=false --accept-routes=false; do
            sleep 5
          done
          until ts serve --bg --https=443 http://127.0.0.1:${toString port}; do sleep 5; done
        ) &
        exec /opt/homebrew/bin/tailscaled --tun=userspace-networking \
          --statedir="$dir" --socket="$socket" --port=0
      '';
    in
    lib.nameValuePair label {
      serviceConfig = {
        Label = "dev.maxrn.${label}";
        ProgramArguments = [ "${start}" ];
        KeepAlive = true;
        ThrottleInterval = 10;
        # First enrollment prints the approval link here.
        StandardErrorPath = "${home}/Library/Logs/${label}.log";
      };
    };
in
{
  options.tailscaleSidecars = lib.mkOption {
    description = "Dedicated userspace Tailscale nodes serving local HTTP ports over tailnet HTTPS.";
    default = { };
    type = lib.types.attrsOf (
      lib.types.submodule {
        options.port = lib.mkOption { type = lib.types.port; };
      }
    );
  };
  config.launchd.user.agents = lib.mapAttrs' mkAgent config.tailscaleSidecars;
}
