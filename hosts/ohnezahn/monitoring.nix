monitoring:
{ config, lib, ... }:
let
  user = config.system.primaryUser;
  # Keep the existing application versions and Home Manager activation.
  # Only the collector and Prometheus jobs come from the private stack.
  system = "aarch64-darwin";
  pkgs = monitoring.inputs.nixpkgs.legacyPackages.${system};
  mkStack =
    stateDir: credentials:
    let
      upstream = import "${monitoring}/stack.nix" {
        inherit pkgs stateDir credentials;
        packages = monitoring.packages.${system};
      };
      grafana = import ./grafana {
        inherit pkgs stateDir;
        inventory = monitoring.outPath;
        adminFile = credentials.grafanaAdminPasswordFile;
        secretFile = credentials.grafanaSecretKeyFile;
      };
    in
    {
      jobs = {
        inherit (upstream.jobs) collector prometheus;
      }
      // grafana;
    };
  secret = {
    sopsFile = ../../secrets/ohnezahn-monitoring.yaml;
    owner = user;
    mode = "0400";
  };
in
{
  sops.secrets = lib.mkIf config.server.enable {
    monitoring_unifi_key = secret;
    monitoring_grafana_admin = secret;
    monitoring_grafana_secret = secret;
  };

  home-manager.users.${user} = { osConfig, ... }: {
    imports = [ (import "${monitoring}/home-manager.nix" { inherit pkgs mkStack; }) ];
    services.homelab-monitoring = lib.mkIf osConfig.server.enable {
      enable = true;
      unifiKeyFile = osConfig.sops.secrets.monitoring_unifi_key.path;
      grafanaAdminPasswordFile = osConfig.sops.secrets.monitoring_grafana_admin.path;
      grafanaSecretKeyFile = osConfig.sops.secrets.monitoring_grafana_secret.path;
    };
  };
}
