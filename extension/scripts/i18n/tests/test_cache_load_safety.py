"""Cache/provenance loads fail loudly and saves cannot destroy what is on disk.

Regression for the silent-empty load: load_mt_cache() returned {} and
load_provenance() left the dict empty on a read or JSON error, and the next save
replaced the file with that empty dict. Every test runs against a throwaway
directory; the real .cache files are never read or written.
"""
from __future__ import annotations

import json
import os
import re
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
            ("_known_keys", {}),
            ("_backed_up", set()),
            # Disk stamps are guard state too; a stale one from another test
            # would make a save look like a foreign write.
            ("_disk_stamp", {}),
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


class TestDeliberateRemovalSaves(_TempCache):
    """Prune and unset paths pass the shrink guard; other loss still fails."""

    def _load(self, cache: dict[str, str], prov: dict[str, str]) -> dict[str, str]:
        self.write(self.cache_path, json.dumps(cache).encode())
        self.write(self.prov_path, json.dumps(prov).encode())
        loaded = m.load_mt_cache()
        m.load_provenance()
        return loaded

    def _on_disk(self, path: Path) -> dict[str, str]:
        return json.loads(path.read_text(encoding="utf-8"))

    def test_unset_with_one_provenance_entry_saves_both_files(self) -> None:
        with mock.patch.object(m, "_primary_engine", return_value="google"):
            key = m._cache_key("de", "Hello")
            cache = self._load({key: "Hallo", "other": "x"}, {key: "manual"})
            self.assertTrue(m.cache_unset(cache, "de", "Hello"))
        m.save_mt_cache(cache)
        m.save_provenance()
        self.assertEqual(self._on_disk(self.cache_path), {"other": "x"})
        self.assertEqual(self._on_disk(self.prov_path), {})

    def test_large_prune_saves_without_allow_shrink(self) -> None:
        texts = [f"t{i}" for i in range(10)]
        keys = [m._cache_key("de", t) for t in texts]
        cache = self._load({k: "v" for k in keys}, {k: "google" for k in keys})
        with mock.patch.object(m, "_primary_engine", return_value="google"):
            self.assertEqual(m.prune_all(cache, "de", texts, {}), 10)
        m.save_mt_cache(cache)
        m.save_provenance()
        self.assertEqual(self._on_disk(self.cache_path), {})
        self.assertEqual(self._on_disk(self.prov_path), {})

    def test_unexplained_loss_after_a_prune_is_still_refused(self) -> None:
        cache = self._load(self.entries(10), {})
        m.drop_entry(cache, "k0")
        # Removing a key that is absent must not lower the baseline.
        for _ in range(9):
            m.drop_entry(cache, "k0")
        with self.assertRaises(m.CacheSaveRefused):
            m.save_mt_cache({"k1": "v1"})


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

    def test_lost_keys_are_refused_unless_allowed(self) -> None:
        raw = json.dumps(self.entries(10)).encode()
        self.write(self.cache_path, raw)
        cache = m.load_mt_cache()
        with self.assertRaises(m.CacheSaveRefused):
            m.save_mt_cache({})
        self.assertEqual(self.cache_path.read_bytes(), raw)
        # A deliberate single removal passes; wholesale replacement needs the flag.
        m.drop_entry(cache, "k0")
        m.save_mt_cache(cache)
        m.save_mt_cache({"k1": "v1"}, allow_shrink=True)
        self.assertEqual(json.loads(self.cache_path.read_text(encoding="utf-8")), {"k1": "v1"})

    def test_direct_pop_is_refused(self) -> None:
        # A prune that bypasses drop_entry must fail, however small it is.
        raw = json.dumps(self.entries(10)).encode()
        self.write(self.cache_path, raw)
        cache = m.load_mt_cache()
        cache.pop("k0")
        with self.assertRaisesRegex(m.CacheSaveRefused, "k0"):
            m.save_mt_cache(cache)
        self.assertEqual(self.cache_path.read_bytes(), raw)

    def test_same_count_with_other_keys_is_refused(self) -> None:
        # A count comparison passed this: ten entries in, ten different ones out.
        self.write(self.cache_path, json.dumps(self.entries(10)).encode())
        m.load_mt_cache()
        with self.assertRaises(m.CacheSaveRefused):
            m.save_mt_cache({f"other{i}": "v" for i in range(10)})

    def test_keys_added_by_an_earlier_save_are_protected(self) -> None:
        cache = m.load_mt_cache()
        cache["new"] = "v"
        m.save_mt_cache(cache)
        del cache["new"]
        with self.assertRaises(m.CacheSaveRefused):
            m.save_mt_cache(cache)

    def test_no_module_removes_cache_entries_directly(self) -> None:
        # Catches the bypass at test time, before a run hits the save refusal.
        removal = re.compile(
            r"\b(?:\w*cache|_?provenance)\.(?:pop|popitem|clear)\("
            r"|\bdel\s+(?:\w*cache|_?provenance)\[")
        allowed = {
            ("mt_fallback.py", "del cache[key]"),
            ("mt_fallback.py", "del _provenance[key]"),
            # load_provenance refills the dict on the next line.
            ("mt_fallback.py", "_provenance.clear()"),
        }
        root = Path(__file__).resolve().parents[1]
        found = [
            (path.name, line.strip())
            for path in sorted(root.glob("*.py"))
            for line in path.read_text(encoding="utf-8").splitlines()
            if removal.search(line) and (path.name, line.strip()) not in allowed
        ]
        # _invented_cache and similar are not the translation cache.
        self.assertEqual(found, [], "remove cache entries with drop_entry")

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

    def test_largest_backup_survives_rotation(self) -> None:
        # Once a shrunken file lands, every later run backs up the damage. The
        # full copy must outlive _BACKUP_KEEP such runs, or nothing is left to
        # restore from (the provenance loss had no surviving full copy).
        full = json.dumps(self.entries(50)).encode()
        self.write(self.cache_path, full)
        m.load_mt_cache()
        # Deliberate wholesale shrink: its pre-save backup is the full file.
        m.save_mt_cache({"k1": "v1"}, allow_shrink=True)
        for _ in range(m._BACKUP_KEEP + 2):
            # Each pass simulates a new process backing up the small file.
            m._backed_up.clear()
            m.save_mt_cache({"k1": "v1"})
        contents = [p.read_bytes() for p in (self.dir / "backups").glob("mt_strings.*.json")]
        self.assertIn(full, contents)
        # Only the full copy holds unique keys: one extra file, not a pile.
        self.assertEqual(len(contents), m._BACKUP_KEEP + 1)

    def _rotate(self, key_sets: list[set[str]]) -> list[int]:
        """Rotate fixture backups (oldest first); return the surviving indexes."""
        paths = []
        for i, keys in enumerate(key_sets):
            path = self.dir / f"mt_strings.{i:03}.json"
            path.write_text(json.dumps(dict.fromkeys(keys, "v")), encoding="utf-8")
            paths.append(path)
        m._rotate_backups(paths)
        return [i for i, p in enumerate(paths) if p.exists()]

    def test_unique_keys_survive_a_newer_larger_backup(self) -> None:
        # A size comparison dropped the old copy once a newer one was as large.
        newer = [{f"new{i}" for i in range(9)}] * m._BACKUP_KEEP
        self.assertEqual(
            self._rotate([{"only_old"}] + newer), list(range(m._BACKUP_KEEP + 1)))

    def test_extra_backups_are_bounded_and_keep_the_most_unique(self) -> None:
        full = {f"full{i}" for i in range(20)}
        singles = [{f"s{i}"} for i in range(m._BACKUP_EXTRA + 2)]
        left = self._rotate([full] + singles + [{"live"}] * m._BACKUP_KEEP)
        # The oldest (full) copy beats newer ones that differ by a single key.
        self.assertIn(0, left)
        self.assertEqual(len(left), m._BACKUP_KEEP + m._BACKUP_EXTRA)

    def test_covered_old_backup_is_dropped(self) -> None:
        left = self._rotate([{"a"}] + [{"a", "b"}] * m._BACKUP_KEEP)
        self.assertNotIn(0, left)

    def test_save_refused_after_another_process_wrote(self) -> None:
        # Lost update: process B adds entries after process A loaded; A's save
        # must not replace B's file with A's older view.
        self.write(self.prov_path, json.dumps(self.entries(3)).encode())
        m.load_provenance()
        theirs = json.dumps(self.entries(5)).encode()
        self.write(self.prov_path, theirs)
        # Force a distinct mtime so the check does not hinge on clock resolution.
        st = self.prov_path.stat()
        os.utime(self.prov_path, ns=(st.st_atime_ns, st.st_mtime_ns + 10_000_000))
        m._provenance["mine"] = "qwen"
        with self.assertRaisesRegex(m.CacheSaveRefused, "another process"):
            m.save_provenance()
        self.assertEqual(self.prov_path.read_bytes(), theirs)

    def test_save_refused_when_file_created_after_missing_load(self) -> None:
        # Missing at load used to mean "known empty, free to write": a file a
        # second process created meanwhile was replaced wholesale.
        m.load_provenance()
        theirs = json.dumps(self.entries(4)).encode()
        self.write(self.prov_path, theirs)
        m._provenance["mine"] = "qwen"
        with self.assertRaises(m.CacheSaveRefused):
            m.save_provenance()
        self.assertEqual(self.prov_path.read_bytes(), theirs)

    def test_own_repeated_saves_are_not_refused(self) -> None:
        # Checkpoints write the same file many times in one run; this process's
        # own writes must re-stamp, not trip the foreign-write check.
        self.write(self.prov_path, json.dumps(self.entries(2)).encode())
        m.load_provenance()
        for i in range(3):
            m._provenance[f"n{i}"] = "qwen"
            m.save_provenance()
        on_disk = json.loads(self.prov_path.read_text(encoding="utf-8"))
        self.assertEqual(len(on_disk), 5)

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


class TestRescueOnRefusal(_TempCache):
    """A refused save keeps in-memory work in side files and exits cleanly."""

    def _read(self, pattern: str) -> list[dict]:
        return [json.loads(p.read_text(encoding="utf-8"))
                for p in sorted(self.dir.glob(pattern))]

    def _exit_message(self, cache: dict[str, str], save) -> str:
        with self.assertRaises(SystemExit) as ctx:
            with m.rescue_on_refusal(cache):
                save()
        return str(ctx.exception)

    def _foreign_write(self) -> tuple[dict[str, str], bytes]:
        """Load, then let "another process" replace the cache file."""
        self.write(self.cache_path, json.dumps(self.entries(2)).encode())
        cache = m.load_mt_cache()
        theirs = json.dumps(self.entries(7)).encode()
        self.write(self.cache_path, theirs)
        cache["mine"] = "work"
        m._provenance["mine"] = "qwen"
        return cache, theirs

    def test_side_files_written_and_real_files_untouched(self) -> None:
        cache, theirs = self._foreign_write()
        message = self._exit_message(cache, lambda: m.save_mt_cache(cache))
        self.assertEqual(self.cache_path.read_bytes(), theirs)
        self.assertFalse(self.prov_path.exists())
        self.assertEqual(self._read("mt_strings.rescue.*.json"), [cache])
        self.assertEqual(self._read("mt_provenance.rescue.*.json"), [{"mine": "qwen"}])
        for path in self.dir.glob("*.rescue.*.json"):
            self.assertIn(str(path), message)

    def test_second_rescue_does_not_overwrite_the_first(self) -> None:
        cache, _ = self._foreign_write()
        with mock.patch.object(m.time, "strftime", return_value="S"):
            self._exit_message(cache, lambda: m.save_mt_cache(cache))
            self._exit_message(cache, lambda: m.save_mt_cache(cache))
        self.assertEqual(len(self._read("mt_strings.rescue.*.json")), 2)

    def test_deleted_file_is_reported_as_deleted(self) -> None:
        self.write(self.cache_path, json.dumps(self.entries(2)).encode())
        cache = m.load_mt_cache()
        self.cache_path.unlink()
        message = self._exit_message(cache, lambda: m.save_mt_cache(cache))
        self.assertIn("deleted or moved", message)
        self.assertNotIn("another process changed", message)
        self.assertFalse(self.cache_path.exists())

    def test_refused_parallel_checkpoint_keeps_translations(self) -> None:
        self.write(self.prov_path, json.dumps(self.entries(3)).encode())
        cache: dict[str, str] = {}
        words = [f"w{i}" for i in range(4)]
        with mock.patch.object(m, "_mt_env_enabled", return_value=True), \
             mock.patch.object(m, "_primary_engine", return_value="qwen"), \
             mock.patch.object(m, "_qwen_fetch", side_effect=lambda loc, t: f"T[{t}]"), \
             mock.patch.object(m, "_cache_value_is_clean", return_value=True), \
             mock.patch.object(m, "cache_lookup_any", return_value=(None, None)), \
             mock.patch.object(m, "_CHECKPOINT_EVERY", 2), \
             mock.patch.object(m, "save_mt_cache"), \
             mock.patch.object(m, "_prefetch_workers", return_value=2):
            self._exit_message(cache, lambda: m.prefetch_machine_translations(
                "bn", words, cache=cache, dict_table={}))
        [rescued] = self._read("mt_strings.rescue.*.json")
        self.assertEqual(rescued, cache)
        self.assertGreaterEqual(len(rescued), 2)


if __name__ == "__main__":
    unittest.main()
