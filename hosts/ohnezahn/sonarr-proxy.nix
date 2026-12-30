{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.tailscaleServices;
  sonarr = cfg.services.sonarr or { };
  state = "/var/lib/sonarr-proxy";
  log = "/var/log/sonarr-proxy.log";
  # Sonarr in OrbStack generates absolute HTTP login redirects even with
  # X-Forwarded-Proto. Only rewrite its own origin on the Tailscale path.
  caddyfile = pkgs.writeText "sonarr-Caddyfile" ''
    {
      admin off
      persist_config off
      auto_https off
    }
    http://sonarr.diplodocus-barley.ts.net:${toString sonarr.port} {
      bind 127.0.0.1
      reverse_proxy 127.0.0.1:8989 {
        header_up X-Forwarded-Proto https
        header_down Location ^http://sonarr[.]diplodocus-barley[.]ts[.]net(:80)?/ https://sonarr.diplodocus-barley.ts.net/
      }
    }
  '';
in
{
  config = lib.mkIf (cfg.enable && (sonarr.enable or false)) {
    # launchd opens stderr after dropping privileges. Preserve existing logs.
    system.activationScripts.users.text = lib.mkAfter ''
      /usr/bin/install -d -m 0700 -o nobody -g nobody ${state}
      if [ ! -e ${log} ]; then
        /usr/bin/install -m 0600 -o nobody -g nobody /dev/null ${log}
      fi
    '';
    launchd.daemons.sonarr-proxy.serviceConfig = {
      Label = "dev.maxrn.sonarr-proxy";
      UserName = "nobody";
      EnvironmentVariables.HOME = state;
      ProgramArguments = [
        "${pkgs.caddy}/bin/caddy"
        "run"
        "--config"
        "${caddyfile}"
        "--adapter"
        "caddyfile"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 10;
      StandardErrorPath = log;
    };
  };
}
