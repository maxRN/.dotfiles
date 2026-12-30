{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = config.users.users.${config.system.primaryUser}.home;
  root = "${home}/paperless";
  app = pkgs.paperless-ngx;
  url = "https://paperless.diplodocus-barley.ts.net";
  port = "28981";
  env = ''
    set -eu
    umask 077
    cd '${root}'
    export PATH=${app.path}:/usr/bin:/bin
    export PAPERLESS_DATA_DIR="$PWD/data" PAPERLESS_MEDIA_ROOT="$PWD/media"
    export PAPERLESS_CONSUMPTION_DIR="$PWD/consume" PAPERLESS_LOGGING_DIR="$PWD/logs"
    export PAPERLESS_REDIS="unix://$PWD/redis/redis.sock"
    export PAPERLESS_URL='${url}' PAPERLESS_TIME_ZONE=Europe/Berlin
    export PAPERLESS_OCR_LANGUAGE=deu+eng PAPERLESS_NLTK_DIR=${app.nltkDataDir}
    export PAPERLESS_THUMBNAIL_FONT_NAME=${pkgs.liberation_ttf}/share/fonts/truetype/LiberationSerif-Regular.ttf
    export PAPERLESS_TASK_WORKERS=1 PAPERLESS_THREADS_PER_WORKER=2
    export PAPERLESS_CONSUMER_POLLING=10
    test -s data/db.sqlite3 && test -s secrets/key || exit 1
    PAPERLESS_SECRET_KEY=$(<secrets/key)
    export PAPERLESS_SECRET_KEY
    test -n "$PAPERLESS_SECRET_KEY"

    # Only linked Pocket ID accounts can sign in. Never fall back to passwords.
    export PAPERLESS_DISABLE_REGULAR_LOGIN=true
    export PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS=false PAPERLESS_SOCIAL_AUTO_SIGNUP=false
    if [[ -s secrets/pocket-id-client && -s secrets/pocket-id-secret ]]; then
      export PAPERLESS_APPS=allauth.socialaccount.providers.openid_connect
      export PAPERLESS_ACCOUNT_DEFAULT_HTTP_PROTOCOL=https
      export PAPERLESS_PROXY_SSL_HEADER='["HTTP_X_FORWARDED_PROTO","https"]'
      PAPERLESS_SOCIALACCOUNT_PROVIDERS=$(${lib.getExe pkgs.jq} -cn \
        --rawfile client secrets/pocket-id-client --rawfile secret secrets/pocket-id-secret '
        {openid_connect: {APPS: [{
          provider_id: "pocketid", name: "Pocket ID",
          client_id: ($client | rtrimstr("\n")), secret: ($secret | rtrimstr("\n")),
          settings: {server_url: "https://auth.maxrn.dev", oauth_pkce_enabled: true}
        }]}}')
      export PAPERLESS_SOCIALACCOUNT_PROVIDERS
    fi
  '';
  manage = pkgs.writeShellScriptBin "paperless-manage" ''
    ${env}
    exec ${app}/bin/paperless-ngx "$@"
  '';
  start = pkgs.writeShellScript "paperless-start" ''
    ${env}
    mkdir -p redis logs consume
    # Keep Redis private and migrate before any process starts using SQLite.
    ${pkgs.redis}/bin/redis-server --port 0 --unixsocket "$PWD/redis/redis.sock" \
      --unixsocketperm 700 --dir "$PWD/redis" --appendonly yes &
    redis=$!
    stop() {
      trap - EXIT INT TERM
      for pid in $(jobs -pr); do kill -TERM "$pid" 2>/dev/null || true; done
      wait
    }
    trap stop EXIT
    trap 'exit 0' TERM INT
    until ${pkgs.redis}/bin/redis-cli -s "$PWD/redis/redis.sock" ping 2>/dev/null | grep -q PONG; do
      kill -0 "$redis" || exit 1
      sleep 1
    done
    ${app}/bin/paperless-ngx migrate --noinput
    # Avoid forking a multithreaded Python process on macOS.
    ${app}/bin/celery --app paperless worker --pool=solo --loglevel INFO &
    ${app}/bin/celery --app paperless beat --loglevel INFO &
    ${app}/bin/paperless-ngx document_consumer &
    export PYTHONPATH=${app.python.pkgs.makePythonPath app.dependencies}:${app}/lib/paperless-ngx/src
    ${lib.getExe app.python.pkgs.granian} --interface asginl --ws --host 127.0.0.1 --port ${port} paperless.asgi:application &
    wait -n
    exit 1
  '';
  ts = pkgs.writeShellScript "paperless-tailscale" ''
    set -eu
    umask 077
    dir='${home}/paperless-tailscale'
    mkdir -p "$dir"
    socket="$dir/tailscaled.sock"
    ts() { /opt/homebrew/bin/tailscale --socket="$socket" "$@"; }
    (
      until [ -S "$socket" ] && ts up --hostname=paperless --accept-dns=false --accept-routes=false; do sleep 5; done
      until ts serve --bg --https=443 http://127.0.0.1:${port}; do sleep 5; done
    ) &
    exec /opt/homebrew/bin/tailscaled --tun=userspace-networking --statedir="$dir" --socket="$socket" --port=0
  '';
  agent = name: script: {
    serviceConfig = {
      Label = "dev.maxrn.${name}";
      ProgramArguments = [ "${script}" ];
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 30;
      ExitTimeOut = 60;
      StandardOutPath = "${root}/logs/${name}-stdout.log";
      StandardErrorPath = "${root}/logs/${name}-stderr.log";
    };
  };
in
{
  environment.systemPackages = [ manage ];
  launchd.user.agents.paperless = agent "paperless" start;
  launchd.user.agents.paperless-tailscale = agent "paperless-tailscale" ts;
}
