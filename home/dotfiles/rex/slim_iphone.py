from concurrent.futures import ThreadPoolExecutor
import fcntl
import http.client
import ipaddress
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
from urllib.parse import urlencode, urlsplit
from uuid import UUID


SERVE_SIM = ["bunx", "--bun", "serve-sim@0.1.49"]
SIMCTL = ["/usr/bin/xcrun", "simctl"]
DEVICE_FILE = Path(__file__).with_name("slim_iphone.device")


CACHE = Path.home() / "Library/Caches/rex/slim-iphone"
SCHEME = re.compile(r"[A-Za-z][A-Za-z0-9+.-]*")
APP_ID = re.compile(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+")


def get(url, path, timeout):
    endpoint = urlsplit(url)
    connection = http.client.HTTPConnection(endpoint.hostname, endpoint.port, timeout=timeout)
    try:
        connection.request("GET", path)
        response = connection.getresponse()
        return response.status, response.read(65536)
    finally:
        connection.close()


def probe(listener):
    address = ipaddress.ip_address(listener["address"])
    if address.is_unspecified:
        address = ipaddress.ip_address("127.0.0.1" if address.version == 4 else "::1")
    host = f"[{address}]" if address.version == 6 else str(address)
    origin = f"http://{host}:{listener['port']}"
    try:
        status, body = get(origin, "/status", 0.6)
    except (OSError, http.client.HTTPException):
        return None
    if status == 200 and body.strip() == b"packager-status:running":
        return {**listener, "origin": origin, "loopback": address.is_loopback}
    return None


def find_metro(listeners):
    with ThreadPoolExecutor(max_workers=16) as pool:
        servers = [server for server in pool.map(probe, listeners) if server]
    by_port = {}
    for server in sorted(servers, key=lambda item: (item["port"], not item["loopback"])):
        by_port.setdefault(server["port"], server)
    return list(by_port.values())


def resolve_bundle(origin, platform="ios"):
    status, body = get(origin, f"/_expo/open?platform={platform}&runtime=custom", 5)
    if status != 200:
        raise RuntimeError(f"Metro at {origin} did not provide an Expo dev-client link.")
    info = json.loads(body)
    scheme = info.get("scheme") or ""
    url = info.get("url") or ""
    link = urlsplit(url)
    if (not SCHEME.fullmatch(scheme) or link.scheme != scheme.lower()
            or link.netloc != "expo-development-client"):
        raise RuntimeError(f"Metro at {origin} has no Expo development-client scheme.")
    app_id = info.get("appId")
    return {
        "origin": origin,
        "app_id": app_id,
        "url": url,
    }


def daily_device():
    return str(UUID(DEVICE_FILE.read_text().strip())).upper()


def open_bundle(device, bundle, install=False):
    app_id = bundle["app_id"]
    if app_id and APP_ID.fullmatch(app_id):
        installed = subprocess.run([*SIMCTL, "get_app_container", device, app_id, "app"],
                                   capture_output=True, timeout=10)
        if installed.returncode:
            cached = CACHE / "apps" / f"{app_id}.app"
            if not cached.is_dir():
                raise RuntimeError(f"{app_id} is not installed on the slim iPhone.")
            if not install:
                return {"needs_install": True, "log": str(CACHE / "install.log")}
            print(f"Installing the cached development client for {app_id}.", flush=True)
            subprocess.run([*SIMCTL, "install", device, str(cached)], check=True, timeout=180)
    subprocess.run([*SIMCTL, "openurl", device, bundle["url"]], stdout=subprocess.DEVNULL, check=True, timeout=10)
    return {"status": f"Opened Metro on port {urlsplit(bundle['origin']).port}."}


def ready_stream(device):
    with (CACHE / "startup.lock").open("a") as lock:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        booted = json.loads(subprocess.check_output([*SIMCTL, "list", "devices", "booted", "--json"], timeout=20))
        if not any(phone["udid"] == device for group in booted["devices"].values() for phone in group):
            print("Booting the dedicated slim iPhone 17.", flush=True)
            subprocess.run(["simslim", "boot", device], check=True, timeout=720)
        stream = json.loads(subprocess.check_output([
            *SERVE_SIM, "--detach", "--quiet", "--port", "3101", device,
        ], timeout=90))
        if stream["device"].upper() != device:
            raise RuntimeError(f"Serve Sim returned a stream for {stream['device']} instead of {device}.")
        return stream


def restore_rex_width(session, left, ratio):
    block = os.environ["REX_BLOCK"]
    rex = shutil.which("rex") or str(Path(os.environ["REX_BIN_DIR"]) / "rex")
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        size = json.loads(subprocess.check_output([
            rex, "block", "call", "-s", session, "-b", block, "size",
        ], timeout=3))
        if size.get("owner") and size.get("desired"):
            break
        time.sleep(0.2)
    arguments = {
        "direction": "horizontal", "before_block_id": left,
        "after_block_id": block, "ratio": float(ratio),
    }
    subprocess.run([rex, "api", "call", "-s", session, "session.resize_pane", json.dumps(arguments)],
                   stdout=subprocess.DEVNULL, check=True, timeout=3)


def main():
    mode = sys.argv[1]
    if mode == "metro":
        print(json.dumps(find_metro(json.loads(sys.argv[2]))))
        return 0
    if mode == "bundle":
        print(json.dumps(resolve_bundle(sys.argv[2])))
        return 0

    os.environ.pop("DEVELOPER_DIR", None)
    os.environ["DEVELOPER_DIR"] = subprocess.check_output(
        ["/usr/bin/xcode-select", "-p"], text=True, timeout=5).strip()
    os.environ["BROWSER"] = "none"
    device = daily_device()
    CACHE.mkdir(parents=True, exist_ok=True, mode=0o700)
    bundle_arg = 5 if mode == "browser" else 2
    bundle = json.loads(sys.argv[bundle_arg]) if len(sys.argv) > bundle_arg else None
    if mode == "open":
        print(json.dumps(open_bundle(device, bundle)))
        return 0
    if mode == "install":
        with (CACHE / "install.log").open("a") as output:
            fcntl.flock(output.fileno(), fcntl.LOCK_EX)
            os.dup2(output.fileno(), sys.stdout.fileno())
            os.dup2(output.fileno(), sys.stderr.fileno())
            print(open_bundle(device, bundle, install=True)["status"], flush=True)
        return 0
    if mode != "browser":
        raise RuntimeError(f"Unknown phone command: {mode}")
    browser = shutil.which("terminal-browser")
    if not browser:
        raise RuntimeError("Install terminal-browser and put it on PATH.")
    stream = ready_stream(device)
    try:
        restore_rex_width(*sys.argv[2:5])
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Could not restore the Rex split width: {error}", file=sys.stderr, flush=True)
    if bundle:
        try:
            print(open_bundle(device, bundle, install=True)["status"], flush=True)
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            print(f"Could not open Metro: {error}", file=sys.stderr, flush=True)
    query = urlencode({"device": device, "codec": "mjpeg"})
    os.execv(browser, [browser, "open", f"{stream['url']}/?{query}", "--no-merge"])


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
    except (OSError, ValueError, RuntimeError, http.client.HTTPException, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
