{
  pkgs,
  inventory,
  stateDir,
  adminFile,
  secretFile,
}:
let
  inherit (pkgs) lib grafana caddy;
  endpoints = import ./endpoints.nix;
  plugin = pkgs.fetchurl {
    name = "grafana-prometheus-13.3.2.zip";
    url = "https://grafana.com/api/plugins/prometheus/versions/13.3.2/download?os=darwin&arch=arm64";
    sha256 = "91212c35e08d2e9c23345b40edf1b1b36a6c14148ea596a5166c20282b2f0b91";
  };
  plugins = pkgs.runCommand "grafana-prometheus-13.3.2" { } ''
    ${pkgs.unzip}/bin/unzip -q ${plugin} -d "$out"
    test -x "$out/prometheus/gpx_grafana-prometheus-datasource_darwin_arm64"
  '';

  # Keep the dashboard definition here and read device names from the same
  # pinned collector that supplies the metrics. No runtime data enters Nix.
  dashboards = pkgs.runCommand "rack-dashboards" { } ''
    cp ${./dashboard.py} dashboard.py
    mkdir dashboards
    PYTHONPATH=${inventory} ${pkgs.python3}/bin/python3 -B dashboard.py
    mv dashboards "$out"
  '';
  provisioning = pkgs.runCommand "rack-provisioning" { } ''
    mkdir -p "$out"/{dashboards,datasources,plugins,alerting,access-control}
    cat > "$out/dashboards/rack.yml" <<'YAML'
    apiVersion: 1
    providers:
      - name: Heimnetz
        type: file
        disableDeletion: true
        allowUiUpdates: false
        updateIntervalSeconds: 15
        options:
          path: ${dashboards}
    YAML
    cat > "$out/datasources/prometheus.yml" <<'YAML'
    apiVersion: 1
    datasources:
      - name: Prometheus
        uid: rack-prom
        type: prometheus
        access: proxy
        url: http://127.0.0.1:19090
        isDefault: true
        editable: false
        jsonData:
          timeInterval: 30s
          httpMethod: POST
    YAML
  '';
  ini = (pkgs.formats.ini { }).generate "grafana.ini" {
    paths = {
      data = "${stateDir}/data/grafana";
      logs = "${stateDir}/logs";
      plugins = toString plugins;
      provisioning = toString provisioning;
    };
    server = {
      http_addr = "127.0.0.1";
      http_port = endpoints.backendPort;
      root_url = endpoints.rootUrl;
    };
    security = {
      admin_password = "$__file{${adminFile}}";
      secret_key = "$__file{${secretFile}}";
      disable_gravatar = true;
      data_source_proxy_whitelist = "127.0.0.1:19090";
    };
    analytics = {
      reporting_enabled = false;
      check_for_updates = false;
      check_for_plugin_updates = false;
    };
    users = {
      allow_sign_up = false;
      default_language = "de-DE";
      default_theme = "dark";
    };
    "auth.anonymous" = {
      enabled = true;
      org_role = "Viewer";
      hide_version = true;
    };
    dashboards.default_home_dashboard_path = "${dashboards}/rack.json";
    plugins.preinstall_disabled = true;
    snapshots.external_enabled = false;
    log = {
      mode = "console";
      level = "warn";
    };
  };
  # launchd retries if sops-nix has not made the files available yet.
  start = pkgs.writeShellScript "rack-start" ''
    for file in ${
      lib.escapeShellArgs [
        adminFile
        secretFile
      ]
    }; do
      if ! test -r "$file" || ! test -s "$file"; then
        echo "Waiting for $file" >&2
        exit 1
      fi
    done
    exec "$@"
  '';
  caddyfile = pkgs.replaceVars ./Caddyfile {
    inherit (endpoints)
      lanHost
      internalHost
      bonjourHost
      tailnetHost
      ;
    viewerPort = toString endpoints.viewerPort;
    backendPort = toString endpoints.backendPort;
  };
  viewer = pkgs.runCommand "grafana-Caddyfile" { } ''
    export HOME="$TMPDIR"
    ${caddy}/bin/caddy validate --config ${caddyfile} --adapter caddyfile
    cp ${caddyfile} "$out"
  '';
  job = name: args: {
    Label = "dev.maxrn.rack.${name}";
    ProgramArguments = args;
    WorkingDirectory = stateDir;
    RunAtLoad = true;
    KeepAlive = true;
    ThrottleInterval = 20;
    EnvironmentVariables.PATH = "/usr/bin:/bin:/usr/sbin:/sbin";
    StandardOutPath = "${stateDir}/logs/${name}.log";
    StandardErrorPath = "${stateDir}/logs/${name}.log";
  };
in
{
  grafana = job "grafana" [
    (toString start)
    "${grafana}/bin/grafana"
    "server"
    "--config"
    (toString ini)
    "--homepath"
    "${grafana}/share/grafana"
  ];
  proxy = job "proxy" [
    "${caddy}/bin/caddy"
    "run"
    "--config"
    (toString viewer)
    "--adapter"
    "caddyfile"
  ];
}
