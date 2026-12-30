"""Check viewer permissions and query each Serverschrank panel through Caddy."""

import argparse
import json
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen


def fetch(origin, path, body=None):
    request = Request(
        origin + path,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Content-Type": "application/json", "Origin": origin},
    )
    with urlopen(request, timeout=10) as response:
        assert response.url.startswith(origin + "/"), response.url
        assert "Set-Cookie" not in response.headers, path
        return json.load(response)


def check(origin):
    for path in ("/login", "/login/generic_oauth", "/signup", "/user/password/reset"):
        try:
            with urlopen(origin + path, timeout=10):
                raise AssertionError(f"{path} should return 403")
        except HTTPError as error:
            if error.code != 403 or error.url != origin + path:
                raise

    health = fetch(origin, "/api/datasources/uid/rack-prom/health")
    assert health["status"] == "OK", health
    result = fetch(origin, "/api/dashboards/uid/serverschrank")
    for permission in ("canAdmin", "canEdit", "canSave", "canDelete"):
        assert result["meta"][permission] is False, permission

    panels = result["dashboard"]["panels"]
    assert panels, "Dashboard has no panels"
    now = int(time.time() * 1000)
    for panel in panels:
        queries = [
            dict(target, intervalMs=30000, maxDataPoints=600)
            for target in panel["targets"]
        ]
        payload = {"queries": queries, "from": str(now - 3600000), "to": str(now)}
        results = fetch(origin, "/api/ds/query", payload)["results"]
        for query in queries:
            data = results[query["refId"]]
            assert not data.get("error"), (panel["title"], data["error"])
            frames = data.get("frames", [])
            assert any(frame["data"]["values"] for frame in frames), panel["title"]
    print(f"{origin} passed viewer checks and queries for {len(panels)} panels")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(prog="grafana-check", description=__doc__)
    target = parser.add_mutually_exclusive_group()
    target.add_argument("--internal", dest="origin", action="store_const", const="@internalUrl@",
                        help="Check the LAN DNS name")
    target.add_argument("--tailnet", dest="origin", action="store_const", const="@tailnetUrl@",
                        help="Check the Tailscale HTTPS endpoint")
    args = parser.parse_args()
    check(args.origin or "@lanUrl@")
