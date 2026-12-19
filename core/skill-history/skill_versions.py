"""Host-only Pi Lite skill history. Run with WSL python3 -I, outside bwrap."""
import argparse
import datetime
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import signal
import sqlite3
import stat
import sys
import tempfile
import time

ROOT = Path(os.environ["STACK_WORKSPACE"])
LIVE = ROOT / ".pi-lite/skills"
VAULT = Path(os.environ["STACK_STATE"]) / "skill-versions"
INTERVAL = 5

def physical(path):
    if not path.is_dir() or path.resolve(strict=True) != path:
        raise ValueError(f'Expected a physical folder: {path}')


def signature(s):
    return s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns, s.st_mode


def safe_name(name):
    if not name or name in ('.','..') or any(c in name for c in '/\\:\0'):
        raise ValueError('Invalid file name')
    return name


def snapshot(db, reason, cache=None):
    physical(LIVE)
    entries, updated = {}, {}
    # Hold the write lock for the scan so two Pi sessions cannot reorder history.
    with db:
        db.execute('BEGIN IMMEDIATE')
        def scan(fd, prefix):
            for name in sorted(os.listdir(fd)):
                rel = prefix + safe_name(name)
                s = os.stat(name, dir_fd=fd, follow_symlinks=False)
                if stat.S_ISDIR(s.st_mode):
                    entries[rel] = None
                    child = os.open(name, os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd)
                    try:
                        scan(child, rel + '/')
                    finally:
                        os.close(child)
                elif stat.S_ISREG(s.st_mode) and s.st_nlink == 1:
                    sig = signature(s)
                    old = cache.get(rel) if cache is not None else None
                    if old and old[0] == sig:
                        digest = old[1]
                    else:
                        flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
                        with os.fdopen(os.open(name, flags, dir_fd=fd), 'rb') as f:
                            if signature(os.fstat(f.fileno())) != sig:
                                raise OSError('Skill changed during open')
                            data = f.read()
                            if signature(os.fstat(f.fileno())) != sig or len(data) != s.st_size:
                                raise OSError('Skill changed during read')
                        digest = hashlib.sha256(data).hexdigest()
                        if not db.execute('SELECT 1 FROM blobs WHERE hash=?', (digest,)).fetchone():
                            db.execute('INSERT INTO blobs VALUES (?,?)', (digest, data))
                    updated[rel] = (sig, digest)
                    entries[rel] = digest
                else:
                    raise ValueError('Links and special files not supported: ' + repr(rel))
        fd = os.open(LIVE, os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            scan(fd, '')
        finally:
            os.close(fd)
        manifest = json.dumps(entries, sort_keys=True, separators=(',', ':'))
        last = db.execute('SELECT id,files FROM history ORDER BY id DESC LIMIT 1').fetchone()
        if last and last[1] == manifest:
            version = last[0]
        else:
            now = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds')
            version = db.execute('INSERT INTO history(stamp,reason,files) VALUES (?,?,?)',
                                 (now, reason, manifest)).lastrowid
    if cache is not None:
        cache.clear()
        cache.update(updated)
    return version


def restore(db, version, skill):
    row = db.execute('SELECT files FROM history WHERE id=?', (version,)).fetchone()
    if not row:
        raise ValueError('Unknown version')
    tree = json.loads(row[0])
    physical(LIVE)
    if skill:
        safe_name(skill)
        if skill not in tree or tree[skill] is not None:
            raise ValueError('That skill was not present in this version')
        tree = {k[len(skill)+1:]: v for k,v in tree.items() if k.startswith(skill+'/')}
    target = LIVE / skill if skill else LIVE
    if target.is_symlink() or (target.exists() and not target.is_dir()):
        raise ValueError('Invalid restore target')
    with tempfile.TemporaryDirectory(dir=LIVE.parent, prefix='.skill-restore-') as tmp:
        stage = Path(tmp) / 'stage'
        stage.mkdir()
        for rel, digest in sorted(tree.items()):
            dest = stage.joinpath(*(safe_name(part) for part in rel.split('/')))
            if digest is None:
                dest.mkdir()
                continue
            blob = db.execute('SELECT data FROM blobs WHERE hash=?', (digest,)).fetchone()
            if not blob or hashlib.sha256(blob[0]).hexdigest() != digest:
                raise ValueError('Backup integrity check failed')
            with dest.open('xb') as f:
                f.write(blob[0])
        before = snapshot(db, 'before-restore')
        print(f'Pre-restore version: {before}', flush=True)
        # Park the previous tree outside the staging directory until verified.
        parked = LIVE.parent / (Path(tmp).name + '-previous')
        existed = target.exists()
        if existed:
            target.rename(parked)
        try:
            stage.rename(target)
            after = snapshot(db, 'restore-' + str(version))
        except BaseException:
            if target.exists():
                target.rename(stage)
            if existed:
                parked.rename(target)
            raise
        if existed:
            shutil.rmtree(parked)
        print(f'Restored version {version}, current version {after}')


def watch(db):
    running = True
    def stop(*_):
        nonlocal running
        running = False
    signal.signal(signal.SIGTERM, stop)
    parent = os.getppid()
    cache = {}
    while running and parent == os.getppid() and parent != 1:
        try:
            snapshot(db, 'auto', cache)
        except (OSError, ValueError, sqlite3.Error) as exc:
            print(f'Pi skill snapshot failed, retrying: {exc!r}', file=sys.stderr, flush=True)
        for _ in range(20):
            if not running:
                break
            time.sleep(INTERVAL / 20)
    snapshot(db, 'exit')


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument('mode', choices=('start','watch','list','save','restore'))
    parser.add_argument('--version', type=int)
    parser.add_argument('--skill')
    args = parser.parse_args()
    VAULT.mkdir(mode=0o700, parents=True, exist_ok=True)
    physical(VAULT)
    with (VAULT / 'sessions.lock').open('a') as lock:
        if args.mode in ('restore',):
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise SystemExit('Close all Pi Lite sessions before restoring.')
        else:
            fcntl.flock(lock, fcntl.LOCK_SH)
        db = sqlite3.connect(VAULT / 'history.sqlite3', timeout=45)
        db.executescript("""
          CREATE TABLE IF NOT EXISTS blobs(hash TEXT PRIMARY KEY, data BLOB NOT NULL);
          CREATE TABLE IF NOT EXISTS history(id INTEGER PRIMARY KEY, stamp TEXT, reason TEXT, files TEXT);
        """)
        if args.mode == 'list':
            print('Version  UTC                        Reason                Skills')
            for n,t,r,m in db.execute('SELECT * FROM history ORDER BY id DESC'):
                count = sum('/' not in k and v is None for k,v in json.loads(m).items())
                print(f'{n:7}  {t}  {r:20}  {count}')
        elif args.mode == 'restore':
            restore(db, args.version, args.skill)
        elif args.mode == 'watch':
            watch(db)
        else:
            n = snapshot(db, args.mode)
            if args.mode != 'start':
                print('Skill version:', n)
        db.close()


if __name__ == '__main__':
    main()
