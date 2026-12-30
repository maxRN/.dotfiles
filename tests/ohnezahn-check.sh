#!/usr/bin/env bash
# Simulate independent failures without accessing launchd, Tailscale or apps.
set -euo pipefail
cd "$(dirname "$0")/.."
etc=$(mktemp -d)
trap 'rm -rf "$etc"' EXIT
export OHNEZAHN_ETC="$etc"
echo server > "$etc/profile"
echo '{"enable":true,"hostname":"shared","tag":"tag:apps","suffix":"example.ts.net","ports":{"grafana":3030,"paperless":28981}}' > "$etc/services.json"

fake_tailscale() {
  echo '{"BackendState":"Running","Self":{"Online":true,"UserID":1},
    "User":{"1":{"LoginName":"maxRN@github"}},
    "Peer":{"peer":{"DNSName":"shared.example.ts.net.","Online":true,"Tags":["tag:apps"]}}}'
}
launchctl() {
  case "$2" in
    system/dev.maxrn.tailscale-services) echo "state = running" ;;
    system/dev.maxrn.tailscale-services-reconcile) echo "last exit code = $job_exit" ;;
    *) return 1 ;;
  esac
}
curl() {
  case "${!#}" in
    http://127.0.0.1:3030/api/health) echo "$local_code" ;;
    https://grafana.example.ts.net/api/health) [ "$tls_ok" = yes ] || return 60; echo 200 ;;
    http://127.0.0.1:28981/accounts/login/|https://paperless.example.ts.net/accounts/login/) echo 200 ;;
    *) return 3 ;;
  esac
}

check() {
  local expected=$1 local_code=$2 tls_ok=$3 job_exit=$4 rc=0
  # Override only the absolute CLI path. Source the same two scripts as Nix.
  (
    set -- --services
    source modules/server/check-services.sh
    # shellcheck source=/dev/null
    source <(sed 's|^ts=/opt/homebrew/bin/tailscale$|ts=fake_tailscale|' modules/server/ohnezahn-check.sh)
  ) > "$etc/report" || rc=$?
  if [ "$rc" != "$expected" ] || ! grep -q '^PASS  paperless tailnet HTTPS' "$etc/report"; then
    cat "$etc/report" >&2
    exit 1
  fi
}

check 0 200 yes 0
check 1 503 yes 0
grep -q '^FAIL  grafana local :3030 HTTP 503' "$etc/report"
check 1 200 no 0
grep -q '^FAIL  grafana tailnet HTTPS curl exit 60' "$etc/report"
check 1 200 yes 1
grep -q '^FAIL  Services reconciliation' "$etc/report"
sed 's/tag:apps/tag:wrong/;s/"grafana":3030,//' "$etc/services.json" > "$etc/laptop"
mv "$etc/laptop" "$etc/services.json"
echo laptop > "$etc/profile"
check 1 503 no 0
grep -q '^FAIL  shared missing' "$etc/report"
if grep -q grafana "$etc/report"; then exit 1; fi
echo '5 Service health scenarios passed'
