# Tailscale Services on ohnezahn

Both profiles run a separate userspace daemon as `_tsservices`. Its socket,
state and logs live under `/var/lib/tailscale-services` (0700). It uses the
Homebrew binaries and a separate, persistent identity. The server profile
advertises all five Services. The laptop profile keeps only Paperless.

## Health checks

Run `ohnezahn-check --services` as your normal user. The full
`ohnezahn-check` includes the same probes. Each failure adds one to the
exit status. The checker reads the enabled routes from the profile's
`/etc/ohnezahn/services.json`. It never needs the private socket.

To check a build against the current machine without activating it, run
these commands from the dotfiles checkout.

```sh
system=$(nix build --no-link --print-out-paths --no-write-lock-file .#darwinConfigurations.ohnezahn-server.system)
OHNEZAHN_ETC="$system/etc/ohnezahn" "$system/sw/bin/ohnezahn-check" --services
```

| Result | What to check next |
| --- | --- |
| Primary node offline or ownership changed | Check the system Tailscale login and confirm ohnezahn still belongs to `maxRN@github`. |
| Daemon stopped or tagged peer offline | Check the system LaunchDaemon, then inspect the service user's status and tag using the commands below. |
| Reconciliation failed | Inspect the last exit code and reconciliation log. An idle job between minute intervals is expected. |
| Local HTTP fails | Check the app or local proxy first. GUI LaunchAgents and OrbStack may be unavailable before login. |
| Local passes but HTTPS fails | Check MagicDNS, the certificate, the grant, host approval and the actual Serve target. |

Each local probe uses the tailnet Host header on loopback. HTTPS uses
normal DNS and certificate validation from the primary node. Both require
HTTP 200 without following redirects. Grafana uses `/api/health`, Sonarr
and Radarr use `/ping`, Paperless uses `/accounts/login/` and Home Assistant
uses `/`. Also check from a second user-owned device. A successful probe
doesn't verify a fresh login, another user's denial or a working media mount.

## Route changes and recovery

1. Define the Service, grant only the intended user TCP 443 and extend
   the allow and deny tests. Keep host approval manual.
2. Add `<name>.port` under the server-only `services` block in
   `hosts/ohnezahn/default.nix`. Choose a safe HTTP 200 probe in
   `modules/server/check-services.sh` if the root redirects. Run
   `bash tests/ohnezahn-check.sh` and `bash tests/tailscale-services.sh`.
3. Build both profiles, switch the intended profile and approve only the
   tagged host. Compare Serve status with the expected loopback targets.
   Verify HTTPS and the existing LAN path from shredder.
4. To withdraw a route, disable it in Nix and switch. Check that the route
   disappears from Serve and the host stops advertising it. Revoke approval
   immediately if necessary. Remove grants and DNS definitions only when
   retirement is intentional. To roll back a routing change, restore the
   previous declaration, switch and recheck approval. See the separate
   Paperless recovery procedure before restoring its dedicated identity.

For a planned reboot test, record the tagged node's `.Self.ID` and Serve
status first. After FileVault unlock, check the daemon from SSH before GUI
login. After login, compare the ID, rerun the probes and verify app logins.
Schedule live withdrawal, backend outage and rollback tests separately.

## Local proxies

`svc:grafana` forwards to the monitoring Caddy frontend on `127.0.0.1:3030`.
The tailnet hostname is accepted only from loopback. LAN and tailnet requests
share the anonymous viewer policy. Keep Grafana's backend on 13030 private.

`svc:sonarr` forwards to a loopback Caddy listener on 18989, which proxies
to `http://127.0.0.1:8989` and keeps
Sonarr’s absolute login redirects on the HTTPS origin. The direct LAN path
bypasses Caddy. Compose, LAN access, the primary node and
Jellyfin stay independent. The access policy below only covers the Services.
Existing rules for direct access to application ports are independent.

## Home Assistant and Radarr

[Home Assistant](https://homeassistant.diplodocus-barley.ts.net/) runs under
`io.home-assistant.core` on 8123. Its HTTP settings trust X-Forwarded-For
only from `127.0.0.1/32`. The installed version has migrated HTTP settings
to storage. Use the HTTP integration in the UI for future changes. Keep
the existing local URL when adding the HTTPS URL to the companion app.

[Radarr](https://radarr.diplodocus-barley.ts.net/) runs under Compose on
7878. If OrbStack starts before the storage disk mounts, check that
`/Volumes/storage/media/movies` is on the mounted disk before running
`docker compose start radarr` in `~/media-stack`. Verify library access
as the container user `abc` and check `/ping`. Radarr has no application
authentication configured. The Tailscale grant does not protect its LAN port.

## Paperless on both profiles

[Paperless](https://paperless.diplodocus-barley.ts.net/) runs under
`dev.maxrn.paperless` on `127.0.0.1:28981`. The app and its Service share the
port declared in `hosts/ohnezahn/paperless.nix`. Keep `PAPERLESS_URL` and the
Pocket ID redirect URI unchanged. Check the existing dashboard session
and start a new sign-in. The redirect to `auth.maxrn.dev` must specify
`https://paperless.diplodocus-barley.ts.net/accounts/oidc/pocketid/login/callback/`.

Keep the offline device `paperless-legacy` and its private state in
`~/paperless-tailscale` for at least seven days after migration. To roll
back, revoke approval for the Paperless host, withdraw its Service route
and release the Service name in the console. Restore
`tailscaleSidecars.paperless.port = port;` in place of the Service in
`paperless.nix` and switch. The restored agent requests the original
hostname using its saved identity. Verify MagicDNS, HTTPS and the Pocket ID
redirect again. Remove stale Service references from the policy if retired.

## Grafana on the server profile

Edit `hosts/ohnezahn/grafana/` in the dotfiles checkout. The Nix module owns
the Grafana settings, provisioning, plugin pin and both viewer jobs.
`dashboard.py` generates the Serverschrank dashboard at build time.
`endpoints.nix` defines the viewer addresses and ports for Caddy, Grafana,
the Tailscale route and the check. Nix renders the Caddyfile and packages
the check with its own Python interpreter.
`Caddyfile` applies the login blocks and strips credentials and cookies.
Use the usual `#ohnezahn-server` switch for changes in this directory.

The private monitoring input supplies the collector, device inventory,
Prometheus and the Home Manager integration. Its standalone Grafana defaults
are unused on ohnezahn. Existing data and logs stay in
`~/code/homelab/monitoring`, and sops-nix supplies the two secret files.
The LaunchAgents require a GUI login even when the Tailscale host is up.

Open [Serverschrank on Tailscale](https://grafana.diplodocus-barley.ts.net/d/serverschrank/serverschrank)
or [on the LAN](http://ohnezahn.internal:3030/d/serverschrank/serverschrank).
The [LAN IP](http://10.10.10.175:3030/d/serverschrank/serverschrank) also
works if local DNS is unavailable.

## Manual tailnet setup

In the [admin console](https://console.tailscale.com/admin/services), define
`sonarr`, `grafana`, `homeassistant`, `radarr` and `paperless` on `tcp:443`.
Keep host approval manual. Merge these entries into the
existing policy, preserving other owners, grants and tests.

```json
{
  "tagOwners": {
    "tag:homelab-services": ["maxRN@github"]
  },
  "grants": [
    {
      "src": ["maxRN@github"],
      "dst": ["svc:sonarr", "svc:grafana", "svc:homeassistant", "svc:radarr", "svc:paperless"],
      "ip": ["tcp:443"]
    }
  ],
  "tests": [
    {"src": "maxRN@github", "accept": ["svc:sonarr:443", "svc:grafana:443", "svc:homeassistant:443", "svc:radarr:443", "svc:paperless:443"]},
    {"src": "tag:pi", "deny": ["svc:sonarr:443", "svc:grafana:443", "svc:homeassistant:443", "svc:radarr:443", "svc:paperless:443"]},
    {"src": "tag:homelab-services", "deny": ["svc:sonarr:443", "svc:grafana:443", "svc:homeassistant:443", "svc:radarr:443", "svc:paperless:443"]}
  ]
}
```

Check for overlapping grants, ACLs and auto-approvers. Test denial for other
actual tailnet members as well. Resolve any broader access before approving
the host. Keep ohnezahn itself user-owned.

## Enrollment and checks

Use `#ohnezahn-server` explicitly when switching. Once the daemon is running,
enroll it once as the service user. Open the printed login URL privately.
Never run a bare `tailscale up` for this host.

```sh
sudo -u _tsservices -H /run/current-system/sw/bin/ohnezahn-services enroll
sudo -u _tsservices -H /run/current-system/sw/bin/ohnezahn-services status --json --peers=false |
  jq '{BackendState, host: .Self.DNSName, tags: .Self.Tags, services: .Self.CapMap["service-host"]}'
sudo -u _tsservices -H /run/current-system/sw/bin/ohnezahn-services serve status --json
```

The reconciliation job runs at load and every minute. It waits for the
tagged identity, removes stale Services on its own socket and applies the
enabled routes. Approve only `ohnezahn-services` for these Services. From a
user-owned client, verify the certificate, sign in, load the calendar and
check live updates at https://sonarr.diplodocus-barley.ts.net. Verify the
existing LAN URL still works. A redirect to Sonarr's login page is expected
for an anonymous request.

```sh
sudo launchctl print system/dev.maxrn.tailscale-services
sudo launchctl print system/dev.maxrn.tailscale-services-reconcile
sudo launchctl print system/dev.maxrn.sonarr-proxy
sudo tail -40 /var/lib/tailscale-services/reconcile.log
curl -sS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8989/
curl -fsSL --proto '=https' -o /dev/null -w '%{http_code}\n' https://sonarr.diplodocus-barley.ts.net/
cd ~/code/.dotfiles
nix run .#grafana-check
nix run .#grafana-check -- --internal
nix run .#grafana-check -- --tailnet
```

For endpoint changes edit `tailscaleServices.services` in the host module.
To withdraw Sonarr, set `services.sonarr.enable = false` under
`tailscaleServices`, switch the server profile and verify removal before
disabling the whole module. A manual drain alone is temporary because the
job re-advertises desired routes. For immediate rollback revoke approval
in the console first. Keep the state directory for reuse.
