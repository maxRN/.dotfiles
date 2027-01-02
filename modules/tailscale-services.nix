{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.tailscaleServices;
  user = "_tsservices";
  id = 450;
  state = "/var/lib/tailscale-services";
  socket = "${state}/tailscaled.sock";
  label = "dev.maxrn.tailscale-services";
  active = lib.filterAttrs (_: srv: srv.enable) cfg.services;
  targets = pkgs.writeText "tailscale-services.json" (
    builtins.toJSON (
      lib.mapAttrs' (
        name: srv: lib.nameValuePair "svc:${name}" "http://127.0.0.1:${toString srv.port}"
      ) active
    )
  );

  # Never fall back to ohnezahn's system socket. Enrollment is interactive and
  # deliberately separate from boot, so login links don't end up in the log.
  client = pkgs.writeShellScriptBin "ohnezahn-services" ''
    set -eu
    if [ "$(id -u)" != ${toString id} ]; then
      echo "Run with sudo -u ${user} -H $0 <command>" >&2
      exit 1
    fi
    if [ "''${1:-}" = enroll ]; then
      set -- up --hostname=${lib.escapeShellArg cfg.hostname} \
        --advertise-tags=${lib.escapeShellArg cfg.tag} --accept-dns=false --accept-routes=false
    fi
    exec /opt/homebrew/bin/tailscale --socket=${socket} "$@"
  '';
  start = pkgs.writeShellScript "tailscale-services-start" ''
    set -eu
    umask 077
    exec /opt/homebrew/bin/tailscaled --tun=userspace-networking \
      --statedir=${state} --socket=${socket} --port=0 2>>${state}/daemon.log
  '';
  reconcile = pkgs.writeShellApplication {
    name = "tailscale-services-reconcile";
    runtimeInputs = [
      client
      pkgs.jq
    ];
    text = ''
      umask 077
      exec >>${state}/reconcile.log 2>&1
      [ -S ${socket} ] || exit 0
      targets=${targets}
      tag=${lib.escapeShellArg cfg.tag}
      ${builtins.readFile ./tailscale-services-reconcile.sh}
    '';
  };
  common = {
    UserName = user;
    GroupName = user;
    EnvironmentVariables.HOME = state;
    RunAtLoad = true;
  };
in
{
  options.tailscaleServices = {
    enable = lib.mkEnableOption "a dedicated userspace Tailscale Service host";
    hostname = lib.mkOption { type = lib.types.nonEmptyStr; };
    tag = lib.mkOption { type = lib.types.strMatching "tag:[a-zA-Z][a-zA-Z0-9-]*"; };
    services = lib.mkOption {
      default = { };
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
            };
            port = lib.mkOption { type = lib.types.port; };
          };
        }
      );
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.all (
          name:
          builtins.stringLength name <= 63 && builtins.match "[a-z0-9]([a-z0-9-]*[a-z0-9])?" name != null
        ) (builtins.attrNames active);
        message = "Tailscale Service names must be lowercase DNS labels.";
      }
    ];
    users = {
      knownGroups = [ user ];
      knownUsers = [ user ];
      groups.${user} = {
        gid = id;
        description = "Tailscale Services";
      };
      users.${user} = {
        uid = id;
        gid = id;
        home = state;
        isHidden = true;
        description = "Tailscale Services";
      };
    };
    # Run after account creation and before launchd loads either job.
    system.activationScripts.users.text = lib.mkAfter ''
      test "$(id -u ${user})" = ${toString id}
      test "$(id -g ${user})" = ${toString id}
      /usr/bin/install -d -m 0700 -o ${user} -g ${user} ${state}
    '';
    environment.systemPackages = [ client ];
    launchd.daemons.tailscale-services = {
      command = toString start;
      serviceConfig = common // {
        Label = label;
        KeepAlive = true;
        ThrottleInterval = 10;
      };
    };
    # Endpoint updates must not restart the host or wait for an app to start.
    launchd.daemons.tailscale-services-reconcile = {
      command = lib.getExe reconcile;
      serviceConfig = common // {
        Label = "${label}-reconcile";
        StartInterval = 60;
      };
    };
  };
}
