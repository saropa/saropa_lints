"""Inter-process lock around cache/provenance loads and saves.

Regression for the unlocked save: the stamp check, backup copy, streamed write
and re-stamp of one process could interleave with another process's save, so
both passed the stamp check and the second write dropped the first one's
entries. Every test runs against a throwaway directory; a real holder process is
spawned so the lock is exercised across processes, not just threads.
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest import mock

_I18N_DIR = os.path.join(os.path.dirname(__file__), "..")
sys.path.insert(0, _I18N_DIR)
import mt_fallback as m  # noqa: E402

# Child process that takes the lock on argv[1], says "locked", then waits for a
# line on stdin: "write" rewrites the data file before releasing (a concurrent
# save), anything else releases untouched. -I keeps the child's imports to the
# path inserted here.
_HOLDER = """
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[2])
import mt_fallback as m
path = Path(sys.argv[1])
with m._data_file_lock(path, RuntimeError):
    print("locked", flush=True)
    if sys.stdin.readline().strip() == "write":
        path.write_text('{"theirs": "value written by the other process"}', encoding="utf-8")
"""


class _LockTest(unittest.TestCase):
    """Temp cache paths, fresh guard state, and a short lock timeout."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        # Registered first so it runs last, after the patches are undone.
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.cache_path = self.dir / "mt_strings.json"
        self.prov_path = self.dir / "mt_provenance.json"
        for name, value in (
            ("_CACHE_DIR", self.dir),
            ("_CACHE_PATH", self.cache_path),
            ("_PROVENANCE_PATH", self.prov_path),
            ("_provenance", {}),
            ("_known_keys", {}),
            ("_backed_up", set()),
            ("_disk_stamp", {}),
            # Short, so a timeout test fails fast instead of waiting 120 s.
            ("_LOCK_TIMEOUT_SEC", 0.5),
        ):
            patcher = mock.patch.object(m, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def hold(self, path: Path) -> subprocess.Popen:
        """Start a child holding the lock on *path*; returns once it holds it."""
        proc = subprocess.Popen(
            [sys.executable, "-I", "-c", _HOLDER, str(path), _I18N_DIR],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
        )
        # Killed on any test failure, so no child outlives the run.
        self.addCleanup(self._reap, proc)
        self.assertEqual(proc.stdout.readline().strip(), "locked")
        return proc

    @staticmethod
    def _reap(proc: subprocess.Popen) -> None:
        if proc.poll() is None:
            proc.kill()
        proc.wait()
        proc.stdin.close()
        proc.stdout.close()


class TestLockTimeout(_LockTest):
    def test_save_times_out_as_refusal_and_file_is_untouched(self) -> None:
        self.cache_path.write_text(json.dumps({"a": "b"}), encoding="utf-8")
        cache = m.load_mt_cache()
        self.hold(self.cache_path)
        before = self.cache_path.read_bytes()
        cache["new"] = "x"
        # CacheSaveRefused, not a new exception type, so rescue_on_refusal and
        # every caller that already handles a refusal keep working.
        with self.assertRaises(m.CacheSaveRefused) as ctx:
            m.save_mt_cache(cache)
        self.assertIn("timed out", str(ctx.exception))
        self.assertIn(str(self.cache_path), str(ctx.exception))
        self.assertEqual(self.cache_path.read_bytes(), before)

    def test_load_times_out_as_load_error(self) -> None:
        self.cache_path.write_text(json.dumps({"a": "b"}), encoding="utf-8")
        self.hold(self.cache_path)
        with self.assertRaises(m.CacheLoadError):
            m.load_mt_cache()

    def test_timeout_keeps_work_in_rescue_files(self) -> None:
        m.load_mt_cache()
        m.load_provenance()
        self.hold(self.cache_path)
        cache = {"mine": "translated this run"}
        with self.assertRaises(SystemExit):
            with m.rescue_on_refusal(cache):
                m.save_mt_cache(cache)
        [rescued] = self.dir.glob("mt_strings.rescue.*.json")
        self.assertEqual(json.loads(rescued.read_text(encoding="utf-8")), cache)
        self.assertFalse(self.cache_path.exists())

    def test_lock_is_per_data_file(self) -> None:
        # A run saving provenance must not wait on a lock held for the cache.
        m.load_provenance()
        self.hold(self.cache_path)
        m._provenance["k"] = "qwen"
        m.save_provenance()
        self.assertEqual(json.loads(self.prov_path.read_text(encoding="utf-8")), {"k": "qwen"})


class TestLockRelease(_LockTest):
    def test_killed_holder_releases_the_lock(self) -> None:
        # A crashed run must never leave the files locked: the OS drops the lock
        # with the process, and the leftover .lock file is harmless.
        cache = m.load_mt_cache()
        proc = self.hold(self.cache_path)
        proc.kill()
        proc.wait()
        cache["a"] = "b"
        m.save_mt_cache(cache)
        self.assertEqual(json.loads(self.cache_path.read_text(encoding="utf-8")), {"a": "b"})
        self.assertTrue(m._lock_path(self.cache_path).exists())

    def test_repeated_saves_release_the_lock(self) -> None:
        cache = m.load_mt_cache()
        for i in range(3):
            cache[f"k{i}"] = "v"
            m.save_mt_cache(cache)
        # A fresh process can take it immediately afterwards (hold() asserts it).
        self.hold(self.cache_path)

    def test_load_without_cache_dir_creates_nothing(self) -> None:
        # A read-only run (audit, CI) must not create .cache only to lock it.
        missing = self.dir / "absent" / "mt_strings.json"
        with mock.patch.object(m, "_CACHE_PATH", missing):
            self.assertEqual(m.load_mt_cache(), {})
        self.assertFalse(missing.parent.exists())

    def test_lock_released_after_refusal(self) -> None:
        # The stamp refusal raises inside the lock; the lock must still be freed.
        cache = m.load_mt_cache()
        self.cache_path.write_text("{}", encoding="utf-8")
        with self.assertRaises(m.CacheSaveRefused):
            m.save_mt_cache(cache)
        self.hold(self.cache_path)


class TestSaveWaitsForOtherProcess(_LockTest):
    def test_save_waits_then_sees_the_other_write(self) -> None:
        # The other process holds the lock across its own write. Our save must
        # wait, then find the stamp changed and refuse -- not stamp-check before
        # that write lands and then overwrite it.
        self.cache_path.write_text(json.dumps({"a": "b"}), encoding="utf-8")
        cache = m.load_mt_cache()
        cache["mine"] = "x"
        proc = self.hold(self.cache_path)
        errors: list[BaseException] = []

        def save() -> None:
            try:
                m.save_mt_cache(cache)
            except BaseException as exc:  # noqa: BLE001 -- inspected below
                errors.append(exc)

        with mock.patch.object(m, "_LOCK_TIMEOUT_SEC", 30.0):
            saver = threading.Thread(target=save)
            saver.start()
            # Let the save reach the lock wait before the other process writes.
            time.sleep(0.3)
            self.assertTrue(saver.is_alive())
            proc.stdin.write("write\n")
            proc.stdin.flush()
            saver.join(30)
        self.assertFalse(saver.is_alive())
        self.assertEqual(len(errors), 1)
        self.assertIsInstance(errors[0], m.CacheSaveRefused)
        self.assertNotIn("timed out", str(errors[0]))
        on_disk = json.loads(self.cache_path.read_text(encoding="utf-8"))
        self.assertEqual(on_disk, {"theirs": "value written by the other process"})


if __name__ == "__main__":
    unittest.main()
