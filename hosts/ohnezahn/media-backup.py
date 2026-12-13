"""One-way incremental copy. Never propagate deletions from the external disk."""

import os
import plistlib
import shutil
import stat
import subprocess
import sys
import time
from pathlib import Path

import Foundation as F

VOLUME = Path('/Volumes/storage')
SOURCE = VOLUME / 'media'
LIBRARIES = ('music', 'shows', 'movies')
MEDIA_EXTENSIONS = {
    '.aac', '.aiff', '.alac', '.flac', '.m4a', '.mp3', '.ogg', '.opus', '.wav', '.wma',
    '.avi', '.m4v', '.mkv', '.mov', '.mp4', '.mpeg', '.mpg', '.m2ts', '.ts', '.webm', '.wmv',
}
CLOUD = Path.home() / 'Library/Mobile Documents/com~apple~CloudDocs'
DEST = CLOUD / 'Backups/storage/media'
CACHE = Path.home() / 'Library/Caches/media-backup'
RESERVE = 10 * 1024**3


def evict_if_uploaded(path):
    url = F.NSURL.fileURLWithPath_(str(path))
    keys = [F.NSURLUbiquitousItemIsUploadedKey, F.NSURLUbiquitousItemUploadingErrorKey,
            F.NSURLUbiquitousItemHasUnresolvedConflictsKey]
    values, error = url.resourceValuesForKeys_error_(keys, None)
    if error or values.get(keys[1]):
        raise OSError(str(error or values[keys[1]]))
    if values.get(keys[0]) and not values.get(keys[2]):
        ok, error = F.NSFileManager.defaultManager().evictUbiquitousItemAtURL_error_(url, None)
        if not ok:
            raise OSError(str(error))


def signature(info):
    # iCloud can round subsecond timestamps; don't read (and rehydrate) placeholders.
    return info.st_size, int(info.st_mtime)


def media_files():
    for name in LIBRARIES:
        library = SOURCE / name
        if not library.is_dir() or library.is_symlink():
            continue
        for root, dirs, files in library.walk(on_error=fail):
            dirs[:] = [d for d in dirs if not d.startswith('.')]
            for filename in files:
                path = root / filename
                if not filename.startswith('.') and path.suffix.lower() in MEDIA_EXTENSIONS:
                    yield path


def scan():
    todo = []
    for src in media_files():
        info = src.lstat()
        if not stat.S_ISREG(info.st_mode) or info.st_mtime > time.time() - 300:
            continue
        dst = DEST / src.relative_to(SOURCE)
        if dst.exists():
            old = dst.lstat()
            if not stat.S_ISREG(old.st_mode):
                raise OSError(f'Unexpected destination: {dst}')
            if signature(old) == signature(info):
                if not old.st_flags & stat.SF_DATALESS:
                    try:
                        evict_if_uploaded(dst)
                    except OSError as error:
                        print(f'{dst}: {error}')
                continue
            if int(old.st_mtime) > int(info.st_mtime):
                print(f'Skipping newer iCloud copy: {dst}')
                continue
        todo.append((info.st_size, src, dst, info.st_mtime_ns))
    return sorted(todo, reverse=True)


def fail(error):
    raise error


def main(end_hour):
    def nighttime():
        return time.localtime().tm_hour < end_hour

    volume = plistlib.loads(subprocess.check_output(['/usr/sbin/diskutil', 'info', '-plist', VOLUME]))
    if volume.get('VolumeUUID') != 'C36E2EC6-4315-3EA0-9793-E11BA45D7D55' or not SOURCE.is_dir():
        raise SystemExit('Expected storage volume not mounted')
    if not CLOUD.is_dir():
        raise SystemExit('iCloud Drive unavailable')
    print(f'{time.ctime()}: checking media and iCloud Drive access')
    try:
        for directory in (SOURCE, CLOUD):
            with os.scandir(directory) as entries:
                next(entries, None)
    except (InterruptedError, PermissionError) as error:
        raise SystemExit(f'Check macOS Files & Folders permissions for Python: {error}')
    if not nighttime():
        print(f'Access check passed. Waiting for 00:00–{end_hour:02}:00 local time.')
        return
    CACHE.mkdir(mode=0o700, exist_ok=True)
    # launchd serializes runs. Remove an interrupted copy before checking free space.
    partial = CACHE / 'partial'
    partial.unlink(missing_ok=True)
    todo = scan()
    copied = 0
    for size, src, dst, mtime in todo:
        if not nighttime():
            break
        if size > 50_000_000_000:
            print(f'Exceeds iCloud file size limit: {src}')
            continue
        if shutil.disk_usage(CACHE).free < size + RESERVE:
            continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        try:
            with src.open('rb') as source, partial.open('xb') as target:
                while chunk := source.read(4 * 1024**2):
                    if not nighttime():
                        print(f'{time.ctime()}: nightly window ended; retrying next night')
                        return
                    target.write(chunk)
            if not nighttime():
                break
            if partial.stat().st_size != size or src.stat().st_mtime_ns != mtime:
                continue  # Still changing; retry on the next run.
            os.utime(partial, ns=(mtime, mtime))
            partial.replace(dst)
            copied += 1
            print(f'{time.ctime()}: queued {src.relative_to(SOURCE)} for iCloud')
        finally:
            partial.unlink(missing_ok=True)
    print(f'{time.ctime()}: staged {copied} of {len(todo)} for iCloud upload')


if __name__ == '__main__':
    main(int(sys.argv[1]))
