# Included by writeShellApplication with targets and tag set by Nix.
status=$(ohnezahn-services status --json --peers=false)
jq -e '.BackendState == "Running"' <<<"$status" >/dev/null || exit 0
if ! jq -e --arg tag "$tag" '(.Self.Tags // []) | index($tag) != null' <<<"$status" >/dev/null; then
  echo "Refusing to serve without $tag on this node" >&2
  exit 1
fi

current=$(ohnezahn-services serve status --json)
suffix=$(jq -er '.CurrentTailnet.MagicDNSSuffix' <<<"$status")
# This socket belongs exclusively to this module. Leave node-level Serve alone.
stale=$(jq -r --slurpfile wanted "$targets" '(.Services // {} | keys) - ($wanted[0] | keys) | .[]' <<<"$current")
while read -r name; do
  [[ -n $name ]] || continue
  ohnezahn-services serve clear "$name"
done <<<"$stale"

# set-config uses one scheme for both hops. Explicit HTTPS termination allows
# the app itself to keep speaking plaintext HTTP over IPv4 loopback.
while read -r name target; do
  host="${name#svc:}.$suffix:443"
  if jq -e --arg name "$name" --arg host "$host" --arg target "$target" '
      .Services[$name] |
      .TCP == {"443":{"HTTPS":true}} and
      .Web == {($host):{"Handlers":{"/":{"Proxy":$target}}}}
    ' <<<"$current" >/dev/null; then
    # This is a no-op if the advertisement is already present.
    ohnezahn-services serve advertise "$name"
  else
    if jq -e --arg name "$name" '.Services[$name]' <<<"$current" >/dev/null; then
      ohnezahn-services serve clear "$name"
    fi
    ohnezahn-services serve --yes --bg --service="$name" --https=443 "$target"
  fi
done < <(jq -r 'to_entries[] | [.key, .value] | @tsv' "$targets")
