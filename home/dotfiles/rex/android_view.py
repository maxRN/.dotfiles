import fcntl
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import time
from urllib.parse import parse_qsl, urlencode, urlsplit

from slim_iphone import APP_ID, resolve_bundle, restore_rex_width


SDK = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or
           Path.home() / "Library/Android/sdk")
ADB = shutil.which("adb") or str(SDK / "platform-tools/adb")
EMULATOR = SDK / "emulator/emulator"
VIEWER = Path.home() / ".agents/skills/rex-serve-sim/scripts/viewer.py"
CACHE = Path.home() / "Library/Caches/rex/android-view"


def query(*args, timeout=5):
    return subprocess.check_output(args, text=True, timeout=timeout).strip()


def devices():
    for line in query(ADB, "devices", "-l").splitlines()[1:]:
        fields = line.split()
        if len(fields) < 2 or fields[1] != "device":
            continue
        serial = fields[0]
        if serial.startswith("emulator-"):
            name = query(ADB, "-s", serial, "emu", "avd", "name").splitlines()[0]
            yield {"id": f"device:{serial}", "title": name, "label": name, "subtitle": serial}
        else:
            model = next((word[6:] for word in fields[2:] if word.startswith("model:")), "Android")
            yield {"id": f"device:{serial}", "title": model, "label": serial, "subtitle": serial}


def targets():
    running = list(devices())
    if running:
        return running
    return [{"id": f"avd:{name}", "title": name, "label": name, "subtitle": "Start emulator"}
            for name in query(str(EMULATOR), "-list-avds", timeout=10).splitlines() if name]


def emulator_serial(name):
    return next((device["subtitle"] for device in devices() if device["label"] == name
                 and device["subtitle"].startswith("emulator-")), None)


def boot_emulator(name):
    CACHE.mkdir(parents=True, exist_ok=True)
    with (CACHE / f"{name}.lock").open("a") as lock:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        serial = emulator_serial(name)
        if serial:
            return serial
        log = CACHE / f"{name}.log"
        print(f"Starting {name} in the background.", flush=True)
        with log.open("ab") as output:
            process = subprocess.Popen([str(EMULATOR), "-avd", name, "-no-window", "-no-audio"],
                env={**os.environ, "ANDROID_HOME": str(SDK), "ANDROID_SDK_ROOT": str(SDK)},
                stdin=subprocess.DEVNULL, stdout=output, stderr=subprocess.STDOUT, start_new_session=True)
        deadline = time.monotonic() + 180
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError(f"{name} failed to start. See {log}")
            serial = emulator_serial(name)
            if serial and query(ADB, "-s", serial, "shell", "getprop", "sys.boot_completed") == "1":
                return serial
            time.sleep(1)
    raise RuntimeError(f"{name} did not boot within three minutes. See {log}")


def open_bundle(serial, bundle):
    adb = [ADB, "-s", serial]
    app_id = bundle["app_id"]
    if not app_id or not APP_ID.fullmatch(app_id):
        raise RuntimeError("Metro did not provide an Android application ID.")
    installed = subprocess.run([*adb, "shell", "pm", "path", app_id],
                               capture_output=True, text=True, timeout=4)
    if installed.returncode or not installed.stdout.startswith("package:"):
        raise RuntimeError(f"Install the {app_id} development build on {serial} before opening Metro.")

    origin = urlsplit(bundle["origin"])
    link = urlsplit(bundle["url"])
    if origin.hostname in ("127.0.0.1", "::1", "localhost"):
        port = f"tcp:{origin.port}"
        forwards = query(*adb, "reverse", "--list", timeout=3).splitlines()
        if not any(line.split()[-2:] == [port, port] for line in forwards):
            query(*adb, "reverse", "--no-rebind", port, port, timeout=3)
        params = [(key, urlsplit(value)._replace(scheme="http", netloc=f"127.0.0.1:{origin.port}").geturl()
                   if key == "url" else value) for key, value in parse_qsl(link.query)]
        link = link._replace(query=urlencode(params))

    started = query(*adb, "shell", shlex.join((
        "am", "start", "-a", "android.intent.action.VIEW", "-d", link.geturl(), "-p", app_id,
    )), timeout=5)
    if any(line.startswith(("Error", "Exception")) for line in started.splitlines()):
        raise RuntimeError(started)
    return {"status": f"Opened Metro on port {origin.port}."}


def target_serial(target):
    kind, name = target.split(":", 1)
    return boot_emulator(name) if kind == "avd" else name


def main():
    if sys.argv[1] == "targets":
        print(json.dumps(targets()))
        return
    if sys.argv[1] == "bundle":
        print(json.dumps(resolve_bundle(sys.argv[2], platform="android")))
        return
    if sys.argv[1] == "open":
        print(json.dumps(open_bundle(target_serial(sys.argv[2]), json.loads(sys.argv[3]))))
        return

    target, session, left, *bundles = sys.argv[1:]
    serial = target_serial(target)
    restore_rex_width(session, left, "0.70")
    if bundles:
        try:
            print(open_bundle(serial, json.loads(bundles[0]))["status"], flush=True)
        except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
            print(f"Could not open Metro: {error}", file=sys.stderr, flush=True)
    os.execv(sys.executable, [sys.executable, str(VIEWER), serial, "--adb", ADB])


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
