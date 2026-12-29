monitoring:
{ config, lib, ... }:
let
  user = config.system.primaryUser;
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
    imports = [ monitoring.homeManagerModules.default ];
    services.homelab-monitoring = lib.mkIf osConfig.server.enable {
      enable = true;
      unifiKeyFile = osConfig.sops.secrets.monitoring_unifi_key.path;
      grafanaAdminPasswordFile = osConfig.sops.secrets.monitoring_grafana_admin.path;
      grafanaSecretKeyFile = osConfig.sops.secrets.monitoring_grafana_secret.path;
    };
  };
}
