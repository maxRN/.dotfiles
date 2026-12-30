#!/usr/bin/env bash
# Run with bash and jq. No daemon, admin rights, or tailnet connection needed.
set -euo pipefail
cd "$(dirname "$0")/.."
targets=$(mktemp)
trap 'rm -f "$targets"' EXIT
export tag=tag:homelab-services targets node existing
echo '{"svc:sonarr":"http://127.0.0.1:8989"}' > "$targets"
good='{"BackendState":"Running","Self":{"Tags":["tag:homelab-services"]},"CurrentTailnet":{"MagicDNSSuffix":"example.ts.net"}}'
active='{"Services":{"svc:sonarr":{"TCP":{"443":{"HTTPS":true}},"Web":{"sonarr.example.ts.net:443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:8989"}}}}}}}'

ohnezahn-services() {
  case "$*" in
    "status --json --peers=false") echo "$node" ;;
    "serve status --json") echo "$existing" ;;
    *) echo "$*" ;;
  esac
}

export -f ohnezahn-services

reconcile() {
  bash -eu -o pipefail modules/tailscale-services-reconcile.sh
}

check() {
  local node="$1" existing="$2" expected="$3" actual
  actual=$(reconcile)
  if [[ $actual != "$expected" ]]; then
    printf 'Expected [%s], got [%s]\n' "$expected" "$actual" >&2
    exit 1
  fi
}

add='serve --yes --bg --service=svc:sonarr --https=443 http://127.0.0.1:8989'
check '{"BackendState":"NeedsLogin"}' '{}' ''
check "$good" '{}' "$add"
check "$good" 'null' "$add"
check "$good" "$active" 'serve advertise svc:sonarr'
check "$good" "${active/8989/8988}" $'serve clear svc:sonarr\n'"$add"
check "$good" '{"Web":{"host":{}},"Services":{"svc:old":{}}}' $'serve clear svc:old\n'"$add"
echo '{}' > "$targets"
check "$good" "$active" 'serve clear svc:sonarr'

# A switch to the laptop profile keeps Paperless on the same host.
echo '{"svc:paperless":"http://127.0.0.1:28981"}' > "$targets"
both=$(jq '.Services["svc:paperless"] = {
  TCP: {"443": {HTTPS: true}},
  Web: {"paperless.example.ts.net:443": {Handlers: {"/": {Proxy: "http://127.0.0.1:28981"}}}}
}' <<<"$active")
check "$good" "$both" $'serve clear svc:sonarr\nserve advertise svc:paperless'

node='{"BackendState":"Running","Self":{"Tags":null}}'
existing="$active"
if reconcile 2>/dev/null; then
  echo 'Expected untagged node to be rejected' >&2
  exit 1
fi
echo '9 reconciliation scenarios passed'
