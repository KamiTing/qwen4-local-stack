"""WSL integration check. All test edits and restores use disposable trees."""
from pathlib import Path
import hashlib
import multiprocessing
import sqlite3
import sys
import tempfile
import time

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import os
os.environ['STACK_WORKSPACE'] = tempfile.gettempdir()
os.environ['STACK_STATE'] = tempfile.gettempdir()
import skill_versions as sv


def invoke(*args):
    sys.argv = ['skill_versions.py', *args]
    sv.main()


def test():
    with tempfile.TemporaryDirectory(prefix='.history-check-') as tmp, \
            tempfile.TemporaryDirectory() as private:
        sv.LIVE = Path(tmp) / 'skills'
        sv.VAULT = Path(private) / 'vault'
        example = sv.LIVE / 'demo'
        other = sv.LIVE / 'other'
        example.mkdir(parents=True)
        other.mkdir()
        md = example / 'SKILL.md'
        md.write_text('original')
        untouched = other / 'SKILL.md'
        untouched.write_text('other')
        invoke('save')
        dbfile = sv.VAULT / 'history.sqlite3'
        worker = multiprocessing.get_context('fork').Process(target=invoke, args=('watch',))
        worker.start()
        try:
            db = sqlite3.connect(dbfile)
            def wait_for(n):
                end = time.monotonic() + 22
                while time.monotonic() < end:
                    if db.execute('SELECT MAX(id) FROM history').fetchone()[0] == n:
                        return
                    time.sleep(0.2)
                raise AssertionError(f'No automatic version {n}')
            md.write_text('modified')
            wait_for(2)
            try:
                invoke('restore','--version','1')
            except SystemExit as exc:
                assert 'Close all' in str(exc)
            else:
                raise AssertionError('Restored during active session')
            md.unlink()
            example.rmdir()
            wait_for(3)
            db.close()
        finally:
            worker.terminate()
            worker.join(15)
            assert worker.exitcode == 0, worker.exitcode
        untouched.write_text('later')
        invoke('restore','--version','2','--skill','demo')
        assert md.read_text() == 'modified' and untouched.read_text() == 'later'
        invoke('restore','--version','1')
        assert md.read_text() == 'original' and untouched.read_text() == 'other'
        invoke('restore','--version','4')
        assert not example.exists() and untouched.read_text() == 'later'
        db = sqlite3.connect(dbfile)
        assert db.execute('SELECT COUNT(*) FROM blobs').fetchone()[0] == 4
        db.execute("UPDATE blobs SET data=? WHERE hash=?", (b'bad', hashlib.sha256(b'original').hexdigest()))
        db.commit()
        db.close()
        try:
            invoke('restore','--version','1')
        except ValueError as exc:
            assert 'integrity' in str(exc)
        else:
            raise AssertionError('Bad backup accepted')
        assert not example.exists() and untouched.read_text() == 'later'
        print('PASS automatic versions, active session lock, delete recovery, single and full restore, undo, deduplication and integrity')


if __name__ == '__main__':
    test()
