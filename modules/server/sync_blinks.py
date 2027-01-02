"""One-way sync: Obsidian Clippings -> blinks (maxRN/blinks).
Unfinished clippings are imported unread; once a clipping has finished_at,
the link is marked read. blinks never gets marked unread from here.
--import-linkding FILE  one-off migration of a linkding JSON export.
--dry-run               parse only, no network."""

import json
import os
import pathlib
import sys
import time

import requests
import yaml

VAULT = (
    pathlib.Path.home()
    / "Library/Mobile Documents/iCloud~md~obsidian/Documents/Notie/Clippings"
)
BASE = os.environ.get("BLINKS_URL", "https://links.maxrn.dev").rstrip("/")
KEY_FILE = pathlib.Path.home() / ".config/blinks-sync/api_key"
DRY = "--dry-run" in sys.argv


def req(s, method, path, **kw):
    for attempt in range(4):
        try:
            r = s.request(method, BASE + path, timeout=60, **kw)
            if r.status_code not in (502, 503, 504):
                if r.status_code >= 400:
                    raise RuntimeError(
                        f"{method} {path}: {r.status_code} {r.text[:300]}"
                    )
                return r.json()
        except (requests.ConnectionError, requests.Timeout):
            if attempt == 3:
                raise
        if attempt == 3:
            raise RuntimeError(f"{method} {path}: {r.status_code}")
        time.sleep(5 * 2**attempt)


def front(p):
    try:
        t = p.read_text(encoding="utf-8", errors="replace")
    except OSError as e:
        print(f"skip {p.name}: {e}", file=sys.stderr)
        return None
    if not t.startswith("---"):
        return None
    try:
        return yaml.safe_load(t.split("---", 2)[1]) or {}
    except Exception:
        return None


def iso(v):
    """Frontmatter date/datetime or ISO string -> RFC3339 UTC, else None."""
    import datetime as dt

    if v is None:
        return None
    if isinstance(v, dt.datetime):
        d = v
    elif isinstance(v, dt.date):
        d = dt.datetime(v.year, v.month, v.day)
    else:
        try:
            d = dt.datetime.fromisoformat(str(v).strip().replace("Z", "+00:00"))
        except ValueError:
            return None
    if d.tzinfo is None:
        d = d.astimezone()
    return d.astimezone(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def added(p, fm):
    """When the clipping was added: the file's creation time (exact) if it falls
    on the frontmatter `created` day, else that day, else the creation time."""
    import datetime as dt

    try:
        born = dt.datetime.fromtimestamp(os.stat(p).st_birthtime).astimezone()
    except (OSError, AttributeError):
        born = None
    day = iso(fm.get("created"))
    if born and (not day or str(fm.get("created"))[:10] == born.strftime("%Y-%m-%d")):
        return iso(born)
    return day or (iso(born) if born else None)


def clippings():
    out = []
    for p in sorted(VAULT.glob("*.md")):
        fm = front(p)
        if fm and fm.get("source"):
            out.append(
                {
                    "url": str(fm["source"]).strip(),
                    "title": str(fm.get("title") or p.stem).strip(),
                    "read": bool(fm.get("finished_at")),
                    "created_at": added(p, fm),
                }
            )
    return out


def linkding(path):
    return [
        {
            "url": b["url"].strip(),
            "title": (b.get("title") or "").strip(),
            "read": not b.get("unread", False),
            "created_at": iso(b.get("date_added")),
        }
        for b in json.load(open(path))
    ]


def push(s, items):
    created = existing = marked = 0
    for i in range(0, len(items), 500):
        batch = items[i : i + 500]
        res = req(
            s,
            "POST",
            "/api/links",
            json=[
                {k: x[k] for k in ("url", "title", "created_at") if x.get(k)}
                for x in batch
            ],
        )
        created += res["created"]
        existing += res["existing"]
        for x, r in zip(batch, res["items"]):
            if x["read"] and r["link"]["read_at"] is None:
                req(s, "POST", f"/api/links/{r['link']['id']}/read")
                marked += 1
    return created, existing, marked


def main():
    if "--import-linkding" in sys.argv:
        items = linkding(sys.argv[sys.argv.index("--import-linkding") + 1])
    else:
        items = clippings()
    seen, uniq = set(), []
    for x in items:
        if x["url"] not in seen:
            seen.add(x["url"])
            uniq.append(x)
    print(f"{len(uniq)} links ({sum(x['read'] for x in uniq)} read)")
    if DRY:
        return
    key = os.environ.get("BLINKS_API_KEY") or KEY_FILE.read_text().strip()
    s = requests.Session()
    s.headers["Authorization"] = f"Bearer {key}"
    c, e, m = push(s, uniq)
    print(f"{time.strftime('%F %T')} created {c}, existing {e}, marked read {m}")


main()
