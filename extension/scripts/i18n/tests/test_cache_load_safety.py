"""Cache/provenance loads fail loudly and saves cannot destroy what is on disk.

Regression for the silent-empty load: load_mt_cache() returned {} and
load_provenance() left the dict empty on a read or JSON error, and the next save
replaced the file with that empty dict. Every test runs against a throwaway
directory; the real .cache files are never read or written.
"""
from __future__ import annotations

import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import mt_fallback as m  # noqa: E402


class _TempCache(unittest.TestCase):
    """Redirects every cache path and all guard state to a temp directory."""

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
            # Fresh module state so no other test's loads or backups leak in.
            ("_provenance", {}),
            ("_known_counts", {}),
            ("_backed_up", set()),
        ):
            patcher = mock.patch.object(m, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def write(self, path: Path, data: bytes) -> None:
        path.write_bytes(data)

    def entries(self, n: int) -> dict[str, str]:
        return {f"k{i}": f"v{i}" for i in range(n)}


class TestLoadFailsLoudly(_TempCache):
    def test_missing_file_is_empty(self) -> None:
        # First run: no file yet is the one case that is legitimately empty.
        self.assertEqual(m.load_mt_cache(), {})
        m.load_provenance()
        self.assertEqual(m._provenance, {})

    def test_valid_file_loads(self) -> None:
        self.write(self.cache_path, json.dumps({"a": "b"}).encode())
        self.assertEqual(m.load_mt_cache(), {"a": "b"})

    def test_bad_cache_raises_and_file_is_untouched(self) -> None:
        cases = {
            "invalid json": b'{"a": "b"',
            "not an object": b'["a", "b"]',
            "invalid utf-8": b'{"a": "\xff"}',
        }
        for label, raw in cases.items():
            with self.subTest(label):
                self.write(self.cache_path, raw)
                with self.assertRaises(m.CacheLoadError) as ctx:
                    m.load_mt_cache()
                # The message must name the file so the operator can find it.
                self.assertIn(str(self.cache_path), str(ctx.exception))
                self.assertEqual(self.cache_path.read_bytes(), raw)

    def test_os_error_raises(self) -> None:
        # A directory at the cache path makes read_text raise an OSError.
        self.cache_path.mkdir()
        with self.assertRaises(m.CacheLoadError):
            m.load_mt_cache()

    def test_bad_provenance_raises_and_keeps_dict(self) -> None:
        # The old load cleared the dict first, then swallowed the error.
        m._provenance["keep"] = "manual"
        raw = b"{not json"
        self.write(self.prov_path, raw)
        with self.assertRaises(m.CacheLoadError):
            m.load_provenance()
        self.assertEqual(m._provenance, {"keep": "manual"})
        self.assertEqual(self.prov_path.read_bytes(), raw)


class TestSaveGuard(_TempCache):
    def test_save_without_load_is_refused(self) -> None:
        # The unisolated-test mechanism: a process that never loaded the real
        # provenance file wrote its dummy keys over it.
        raw = json.dumps(self.entries(10)).encode()
        self.write(self.prov_path, raw)
        m._provenance.update({"dummy": "qwen"})
        with self.assertRaises(m.CacheSaveRefused):
            m.save_provenance()
        self.assertEqual(self.prov_path.read_bytes(), raw)

    def test_sharp_shrink_is_refused_unless_allowed(self) -> None:
        raw = json.dumps(self.entries(10)).encode()
        self.write(self.cache_path, raw)
        cache = m.load_mt_cache()
        with self.assertRaises(m.CacheSaveRefused):
            m.save_mt_cache({})
        self.assertEqual(self.cache_path.read_bytes(), raw)
        # A small prune passes; a deliberate large one passes with allow_shrink.
        cache.pop("k0")
        m.save_mt_cache(cache)
        m.save_mt_cache({"k1": "v1"}, allow_shrink=True)
        self.assertEqual(json.loads(self.cache_path.read_text(encoding="utf-8")), {"k1": "v1"})

    def test_first_save_creates_file(self) -> None:
        m.load_mt_cache()
        m.save_mt_cache({"a": "b"})
        self.assertEqual(json.loads(self.cache_path.read_text(encoding="utf-8")), {"a": "b"})

    def test_backup_once_per_process_and_rotated(self) -> None:
        original = json.dumps(self.entries(4)).encode()
        self.write(self.cache_path, original)
        cache = m.load_mt_cache()
        m.save_mt_cache(cache)
        m.save_mt_cache(cache)
        backups = sorted((self.dir / "backups").glob("mt_strings.*.json"))
        # Two saves, one backup: checkpoints must not copy the file every time.
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original)
        # Later processes (simulated by clearing the once-set) rotate, keeping
        # the newest _BACKUP_KEEP copies.
        for _ in range(m._BACKUP_KEEP + 2):
            m._backed_up.clear()
            m.save_mt_cache(cache)
        self.assertEqual(
            len(list((self.dir / "backups").glob("mt_strings.*.json"))), m._BACKUP_KEEP,
        )

    def test_parallel_checkpoint_goes_through_guard(self) -> None:
        # The checkpoint used to call the raw writer for provenance, bypassing
        # every guard. With an existing, never-loaded file it must now refuse.
        raw = json.dumps(self.entries(3)).encode()
        self.write(self.prov_path, raw)
        cache: dict[str, str] = {}
        with mock.patch.object(m, "_mt_env_enabled", return_value=True), \
             mock.patch.object(m, "_primary_engine", return_value="qwen"), \
             mock.patch.object(m, "_qwen_fetch", side_effect=lambda loc, t: f"T[{t}]"), \
             mock.patch.object(m, "_cache_value_is_clean", return_value=True), \
             mock.patch.object(m, "cache_lookup_any", return_value=(None, None)), \
             mock.patch.object(m, "_CHECKPOINT_EVERY", 2), \
             mock.patch.object(m, "save_mt_cache"), \
             mock.patch.object(m, "_prefetch_workers", return_value=2):
            with self.assertRaises(m.CacheSaveRefused):
                m.prefetch_machine_translations(
                    "bn", [f"w{i}" for i in range(4)], cache=cache, dict_table={},
                )
        self.assertEqual(self.prov_path.read_bytes(), raw)


if __name__ == "__main__":
    unittest.main()
