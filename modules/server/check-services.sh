# Included in ohnezahn-check. Each probe reports independently so a failed
# backend never hides the state of the shared host or another Service.
probe_http() {
  local label=$1 code
  shift
  if code=$(curl -q -sS --noproxy '*' --connect-timeout 2 --max-time 5 \
      -o /dev/null -w '%{http_code}' "$@"); then
    expect "$label HTTP 200" "$label HTTP $code" [ "$code" = 200 ]
  else
    fail "$label curl exit $?"
  fi
}

check_services() {
  local manifest=$1 status=$2 host tag suffix daemon job name port url_path fqdn
  if ! jq -e '(.enable | type == "boolean") and (.ports | type == "object")
      and .hostname and .tag and .suffix' "$manifest" >/dev/null; then
    fail "missing or invalid Service expectations in $manifest"
    return
  fi
  if ! jq -e '.enable' "$manifest" >/dev/null; then
    warn "Tailscale Services disabled in this profile"
    return
  fi
  host=$(jq -r .hostname "$manifest")
  tag=$(jq -r .tag "$manifest")
  suffix=$(jq -r .suffix "$manifest")
  expect "primary node user-owned" "primary node ownership changed or unknown" \
    quiet jq -e '(.Self.Tags // [] | length == 0) and (.User[.Self.UserID | tostring].LoginName == "maxRN@github")' <<<"$status"
  daemon=$(launchctl print system/dev.maxrn.tailscale-services 2>/dev/null || true)
  expect "Services daemon running" "Services daemon missing or stopped" \
    grep -Eq '^[[:space:]]*state = running$' <<<"$daemon"
  job=$(launchctl print system/dev.maxrn.tailscale-services-reconcile 2>/dev/null || true)
  expect "Services reconciliation last exit 0" "Services reconciliation missing, failed or never completed" \
    grep -Eq '^[[:space:]]*last exit code = 0$' <<<"$job"
  # shellcheck disable=SC2016 # jq variables supplied with --arg
  expect "$host online with $tag" "$host missing, offline or missing $tag" \
    quiet jq -e --arg dns "$host.$suffix." --arg tag "$tag" \
      'any(.Peer[]?; .DNSName == $dns and .Online and ((.Tags // []) | index($tag) != null))' <<<"$status"

  while read -r name port; do
    fqdn="$name.$suffix"
    case "$name" in
      grafana) url_path=/api/health ;;
      sonarr|radarr) url_path=/ping ;;
      paperless) url_path=/accounts/login/ ;;
      *) url_path=/ ;;
    esac
    # Caddy routes by Host. Probe the same listener Serve uses.
    probe_http "$name local :$port" -H "Host: $fqdn" -H 'X-Forwarded-Proto: https' \
      "http://127.0.0.1:$port$url_path"
    probe_http "$name tailnet HTTPS" "https://$fqdn$url_path"
  done < <(jq -r '.ports | to_entries[] | [.key, .value] | @tsv' "$manifest")
}
