{
  config,
  lib,
  pkgs,
  pkgs-paperless,
  ...
}:
let
  home = config.users.users.${config.system.primaryUser}.home;
  root = "${home}/paperless";
  app = pkgs-paperless.paperless-ngx;
  url = "https://paperless.diplodocus-barley.ts.net";
  port = 28981;
  # Django natural keys keep the group stable across migrations and restarts.
  # UI preferences use GET and POST. Document permissions stay separate.
  uiGroup = "PocketID-UI";
  groups = pkgs.writeText "paperless-pocket-id.json" (
    builtins.toJSON [
      {
        model = "auth.group";
        fields = {
          name = uiGroup;
          permissions =
            map
              (action: [
                "${action}_uisettings"
                "documents"
                "uisettings"
              ])
              [
                "view"
                "add"
              ];
        };
      }
    ]
  );
  env = ''
    set -eu
    umask 077
    cd '${root}'
    export PATH=${app.path}:/usr/bin:/bin
    export PAPERLESS_DATA_DIR="$PWD/data" PAPERLESS_MEDIA_ROOT="$PWD/media"
    export PAPERLESS_CONSUMPTION_DIR=/Volumes/storage/paperless-ingest PAPERLESS_LOGGING_DIR="$PWD/logs"
    export PAPERLESS_REDIS="unix://$PWD/redis/redis.sock"
    export PAPERLESS_URL='${url}' PAPERLESS_TIME_ZONE=Europe/Berlin
    export PAPERLESS_OCR_LANGUAGE=deu+eng
    export PAPERLESS_THUMBNAIL_FONT_NAME=${pkgs.liberation_ttf}/share/fonts/truetype/LiberationSerif-Regular.ttf
    export PAPERLESS_TASK_WORKERS=1 PAPERLESS_THREADS_PER_WORKER=2
    export PAPERLESS_CONSUMER_POLLING_INTERVAL=10
    test -s data/db.sqlite3 && test -s secrets/key || exit 1
    PAPERLESS_SECRET_KEY=$(<secrets/key)
    export PAPERLESS_SECRET_KEY
    test -n "$PAPERLESS_SECRET_KEY"

    # Pocket ID controls client access. Keep local signup and passwords off.
    export PAPERLESS_DISABLE_REGULAR_LOGIN=true PAPERLESS_ACCOUNT_ALLOW_SIGNUPS=false
    export PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS=false PAPERLESS_SOCIAL_AUTO_SIGNUP=false
    if [[ -s secrets/pocket-id-client && -s secrets/pocket-id-secret ]]; then
      export PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS=true PAPERLESS_SOCIAL_AUTO_SIGNUP=true
      export PAPERLESS_SOCIAL_ACCOUNT_DEFAULT_GROUPS=${uiGroup}
      export PAPERLESS_SOCIAL_ACCOUNT_SYNC_GROUPS=false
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
    mkdir -p redis logs data/index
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
    ${app}/bin/paperless-ngx document_index reindex --if-needed --no-progress-bar
    if [[ "$PAPERLESS_SOCIAL_AUTO_SIGNUP" == true ]]; then
      # On an empty installation the first signup would become a superuser.
      test "$(${pkgs.sqlite}/bin/sqlite3 -readonly data/db.sqlite3 'SELECT EXISTS(SELECT 1 FROM auth_user WHERE is_superuser AND is_active)')" = 1
      ${app}/bin/paperless-ngx loaddata ${groups}
    fi
    # Avoid forking a multithreaded Python process on macOS.
    ${app}/bin/celery --app paperless worker --pool=solo --loglevel INFO &
    ${app}/bin/celery --app paperless beat --loglevel INFO &
    ${app}/bin/paperless-ngx document_consumer &
    export PYTHONPATH=${app.python.pkgs.makePythonPath app.dependencies}:${app}/lib/paperless-ngx/src
    ${lib.getExe app.python.pkgs.granian} --interface asginl --ws --host 127.0.0.1 --port ${toString port} paperless.asgi:application &
    wait -n
    exit 1
  '';
in
{
  environment.systemPackages = [ manage ];
  tailscaleServices.services.paperless.port = port;
  launchd.user.agents.paperless.command = toString start;
  launchd.user.agents.paperless.serviceConfig = {
    Label = "dev.maxrn.paperless";
    RunAtLoad = true;
    KeepAlive = true;
    ThrottleInterval = 30;
    ExitTimeOut = 60;
    StandardOutPath = "${root}/logs/paperless-stdout.log";
    StandardErrorPath = "${root}/logs/paperless-stderr.log";
  };
}
