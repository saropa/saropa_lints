"""Optional machine translation fallback for locale generation.

Used when an English string has no curated dictionary entry. Results are cached
under ``.cache/mt_strings.json`` so repeat runs are offline.

Primary engine: Qwen 3 via local Ollama (``qwen_engine.py``). Google Translate
(``deep-translator``) is the per-string fallback when Qwen returns None.

Enable: ``pip install deep-translator`` and ``SAROPA_I18N_MACHINE_TRANSLATE=1``.
"""

from __future__ import annotations

import contextlib  # rescue_on_refusal, _data_file_lock
import hashlib
import json
import os
import re
import shutil
import tempfile
import threading
import time
from collections.abc import Callable, Iterator  # Iterator: rescue_on_refusal
from pathlib import Path

from dnt_terms import TERM_PATTERNS as _DNT_PATTERNS
from dnt_terms import TERMS as _DNT_TERMS

# OS file-locking primitive for _data_file_lock. Both are stdlib and both locks
# belong to an open file handle, so the OS drops them when the process dies --
# a crashed run can never leave the data files locked.
if os.name == "nt":
    import msvcrt
else:
    import fcntl

# Match `{token}` segments so machine translation cannot rename interpolation keys.
_PLACEHOLDER_FULL = re.compile(r"\{[A-Za-z0-9_]+\}")
_CACHE_DIR = Path(__file__).resolve().parent / ".cache"
_CACHE_PATH = _CACHE_DIR / "mt_strings.json"

# ASCII sentinel wrappers for shielded tokens (placeholders + brand terms).
# History: the shield first used Unicode noncharacters (U+FDD0/U+FDD1), then PUA
# code points (U+E000/U+E001). Google Translate mangles BOTH in non-Latin
# scripts -- it strips the wrappers and leaves residue ("0", "q0q") that shipped
# as visible garbage (e.g. Arabic "...q0q {target}"). A plain ASCII token
# round-trips cleanly in every script we ship (measured 48/48 vs 35/48 for PUA
# across ar/he/hi/ja/ru/th/tl/zh). "ZZ" is absent from the catalog, so there is
# no collision risk; the strict integrity check in _fetch_translation rejects
# any result where the exact sentinel failed to survive anyway.
_SHIELD_OPEN = "ZZ"
_SHIELD_CLOSE = "ZZ"

# Brand / proper-noun terms MT must NEVER translate or transliterate. Each has one
# spelling worldwide (like "Google" or "Apple"). Shielded exactly like placeholders
# so the engine cannot touch it. MT had translated the *non-Saropa* half of the
# product name ("Saropa Lints" -> "Saropa Fusseln/Pelusas/糸くず/…") and the tool
# names ("VS Code" -> "VS Kodu/код VS", "pub.dev" -> "पब.डेव", "OWASP" -> "オワスプ")
# across 300+ locale strings because only "Saropa" itself was on this list.
# ORDER MATTERS: longest / most specific first, so a shorter term cannot shield
# inside a longer one — "Saropa Lints" must be masked as a unit before bare
# "Saropa" can grab the "Saropa" inside it.
# Code identifiers (file names, config keys, package names, CLI invocations) are
# ALSO included: MT had transliterated/translated them too — "violations.json" ->
# "الانتهاكات.json", "saropa_lints" -> "सरोपा_लिंट्स", "dart analyze" -> "تحليل الأسهم"
# ("dart" read as the projectile). A code identifier is literal in every language.
# The list itself lives in do_not_translate.json (one copy for the shield, the
# cached-value check and every output check); dnt_terms already sorts it longest
# first. The Qwen prompt never sees these terms: they reach it as sentinels.
_DO_NOT_TRANSLATE = _DNT_TERMS
# Detects leftover sentinel residue from this or any past shield scheme so cached
# values poisoned by the old noncharacter/PUA shields get re-fetched: ASCII core
# "ZZ<n>ZZ", PUA "q<n>q", and the raw marker code points.
# Bare "ZZ" is also residue: engines drop the digits/closing half, leaving "ZZ",
# which the old "ZZ\d+ZZ" pattern missed so the value was cached. Mirrors
# bad_translations._LEAK_RE so write-time rejection and post-hoc detection agree.
# Also catches "_PH0_" / Cyrillic "ПХ0" leaks from engines rewriting a sentinel.
_SHIELD_RESIDUE_RE = re.compile(r"ZZ|q\d+q|[﷐﷑]|_PH\d+_|ПХ\d")

# LLM control tokens that must never appear in a cached translation. Rejects the
# value so it heals on the next run. Covers Qwen, Llama, ChatML, and Mistral
# chat-template tokens.
_LLM_CONTROL_TOKENS = [
    "/no_think", "/think",
    "<|endoftext|>", "<|im_start|>", "<|im_end|>",
    "<|im_sep|>", "<|endofprompt|>",
    "<|assistant|>", "<|user|>", "<|system|>",
    "[INST]", "[/INST]", "<<SYS>>", "<</SYS>>",
]
_LLM_CONTROL_RE = re.compile(
    "|".join(re.escape(t) for t in _LLM_CONTROL_TOKENS),
)

# Google Translate target codes (deep-translator / Google).
LOCALE_TO_GOOGLE: dict[str, str] = {
    "ar": "ar",
    "bn": "bn",
    "de": "de",
    "es": "es",
    "fa": "fa",
    "fil": "tl",
    "fr": "fr",
    # ISO 639-1 ``he``; Google / deep-translator expect legacy ``iw``.
    "he": "iw",
    "hi": "hi",
    "id": "id",
    "it": "it",
    "ja": "ja",
    "ko": "ko",
    "nl": "nl",
    "pl": "pl",
    "pt": "pt",
    "ru": "ru",
    "sw": "sw",
    "th": "th",
    "tr": "tr",
    "uk": "uk",
    "ur": "ur",
    "vi": "vi",
    "zh": "zh-CN",
}

def _mt_env_enabled() -> bool:
    # Opt-in: avoids surprise network use from ``generate_locales.py`` in CI.
    return os.environ.get("SAROPA_I18N_MACHINE_TRANSLATE", "0").strip().lower() in {
        "1",
        "true",
        "yes",
        "on",
    }


class CacheLoadError(RuntimeError):
    """An existing cache or provenance file could not be read as a JSON object.

    Raised instead of returning an empty dict. The old loads treated "file not
    read" the same as "no file yet", returned empty, and the next save replaced
    the file on disk with that empty dict -- destroying cached translations or
    the provenance records that protect ``manual`` values.
    """


class CacheSaveRefused(RuntimeError):
    """A save would overwrite a cache or provenance file it must not replace.

    Raised when the file on disk was never loaded by this process (a save without
    a load, which is how an unisolated test replaced the real provenance file with
    dummy keys), when it changed, appeared or vanished since this process read it,
    or when the save would lose a key that drop_entry did not remove.
    """


# Rotated pre-save backups kept per data file. More than one, so a second save
# (or a second purge) can never overwrite the only good copy.
_BACKUP_KEEP = 5
# Most older backups retained on top of those because they hold keys the newer
# copies lost. Bounds disk use: a data file is ~17 MB.
_BACKUP_EXTRA = 3
# Keys of each data file as last read from or written to disk by this process,
# minus the ones drop_entry removed since. A save that lacks any of them is
# refused unless the caller passes allow_shrink=True: a count comparison let a
# direct cache.pop prune, or a swap of old keys for new ones, through unnoticed.
# Absent means this process never loaded the file, so it has no business
# overwriting it.
_known_keys: dict[Path, set[str]] = {}
# Data files this process has already backed up, so a run backs a file up once
# (before its first save) instead of copying 17 MB on every checkpoint.
_backed_up: set[Path] = set()
# (mtime_ns, size) of each data file as this process last loaded or wrote it;
# None when the file did not exist at load time. The lost-key guard only knows
# what THIS process saw, so without this a second process (a concurrent run, a
# --set, a purge) that wrote the file after our load had its additions silently
# replaced by our next save -- or, when the file was missing at our load, the
# other process's whole file was replaced. A stamp mismatch refuses the save.
_disk_stamp: dict[Path, tuple[int, int] | None] = {}


def _stamp(path: Path) -> tuple[int, int] | None:
    """Return (mtime_ns, size) of *path*, or None when it does not exist."""
    try:
        st = path.stat()
    except FileNotFoundError:
        return None
    return (st.st_mtime_ns, st.st_size)


# Longest wait for another process's lock on a data file. A save holds it for a
# backup copy plus a streamed write of a ~17 MB file, i.e. seconds; a much longer
# hold means a stuck run, and waiting forever would hang this one silently.
_LOCK_TIMEOUT_SEC = 120.0
# Retry gap while waiting. Non-blocking attempts in a loop are what make the
# wait bounded: neither msvcrt nor flock offers a blocking lock with a timeout.
_LOCK_POLL_SEC = 0.1


def _lock_path(path: Path) -> Path:
    """The sidecar file locked on behalf of data file *path*.

    A separate file, not the data file itself: os.replace swaps the data file's
    inode on every save, so a lock on the old inode would not exclude a process
    that opened the new one. The sidecar is never replaced or deleted (deleting
    a lock file lets two processes lock two different files).
    """
    return path.with_name(f"{path.name}.lock")


def _try_lock(fd: int) -> bool:
    """One non-blocking attempt to lock *fd* exclusively; False when held elsewhere."""
    try:
        if os.name == "nt":
            # Byte 0 is locked even in an empty file: Windows allows locking past
            # EOF. msvcrt locks from the current position, so pin it to 0.
            os.lseek(fd, 0, os.SEEK_SET)
            msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
        else:
            # flock, not lockf: lockf locks are per process, so two threads of one
            # run (parallel prefetch checkpoints) would not exclude each other.
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return False
    return True


def _unlock(fd: int) -> None:
    """Release the lock taken by _try_lock (closing the fd would also release it)."""
    if os.name == "nt":
        os.lseek(fd, 0, os.SEEK_SET)
        msvcrt.locking(fd, msvcrt.LK_UNLCK, 1)
    else:
        fcntl.flock(fd, fcntl.LOCK_UN)


@contextlib.contextmanager
def _data_file_lock(path: Path, on_timeout: type[Exception]) -> Iterator[None]:
    """Hold an exclusive inter-process lock on data file *path* for the block.

    Without it, the stamp check, backup copy, streamed write and re-stamp of one
    process could interleave with another's: both pass the stamp check, then the
    second write silently replaces the first one's entries -- the very loss the
    stamp guard exists to stop. Loads take it too, so a load never stamps the file
    in the middle of another process's save.

    Raises *on_timeout* (CacheSaveRefused for saves, so rescue_on_refusal still
    keeps the run's work; CacheLoadError for loads) when the lock is not free
    within ``_LOCK_TIMEOUT_SEC``. Not re-entrant: never nest it for one path.
    """
    lock = _lock_path(path)
    # The data file's directory may not exist yet on a first run.
    lock.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(lock, os.O_RDWR | os.O_CREAT, 0o666)
    try:
        deadline = time.monotonic() + _LOCK_TIMEOUT_SEC
        while not _try_lock(fd):
            if time.monotonic() >= deadline:
                raise on_timeout(
                    f"timed out after {_LOCK_TIMEOUT_SEC:g}s waiting for {lock}: another "
                    f"process (a generation run, --set or purge) is using {path}. "
                    f"{path.name} was left untouched; let that run finish, then re-run. "
                    "The lock is released automatically when its holder exits, so "
                    "deleting the .lock file is never needed."
                )
            time.sleep(_LOCK_POLL_SEC)
        try:
            yield
        finally:
            _unlock(fd)
    finally:
        os.close(fd)


def _load_json_object(path: Path) -> dict:
    """Read *path* as a JSON object. Only a missing file counts as empty.

    A read error, invalid UTF-8, invalid JSON, or a non-object value raises
    CacheLoadError naming the file, so no later save can run over it.
    """
    # No directory means no file and no other writer yet: read without locking so
    # a read-only run (audit, CI) does not create .cache just to lock it. A file
    # created after this point is still caught by the save's None-stamp check.
    if not path.parent.is_dir():
        return _read_json_object(path)
    # Under the lock, so the stamp and the content read below both describe the
    # same completed save of another process, never one in progress.
    with _data_file_lock(path, CacheLoadError):
        return _read_json_object(path)


def _read_json_object(path: Path) -> dict:
    """_load_json_object's body; the caller holds the data-file lock."""
    # Stamped BEFORE reading: if another process writes between the stat and the
    # read, the stamp is older than what was read and the next save is refused
    # (the safe direction) instead of trusting a stamp newer than the data.
    stamp = _stamp(path)
    if stamp is None:
        # First run: genuinely nothing cached yet. Recorded as known-empty so the
        # first save may create the file -- unless another process creates it
        # first, which the None stamp catches at save time.
        _known_keys[path] = set()
        _disk_stamp[path] = None
        return {}
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise CacheLoadError(
            f"{path} exists but could not be read ({exc}). It was left untouched. "
            "Fix or restore it (rotated copies live in "
            f"{path.parent / 'backups'}) before running again."
        ) from exc
    if not isinstance(raw, dict):
        # Valid JSON of the wrong shape is just as unusable as invalid JSON and
        # was previously ignored the same silent way.
        raise CacheLoadError(
            f"{path} holds JSON of type {type(raw).__name__}, not an object. "
            "It was left untouched; fix or restore it before running again."
        )
    _known_keys[path] = set(raw)
    _disk_stamp[path] = stamp
    return raw


def _backup_once(path: Path) -> None:
    """Copy *path* to a timestamped file under ``backups/`` before its first save.

    Keeps the newest ``_BACKUP_KEEP`` copies per data file. The atomic writer only
    guards against a half-written file, not against writing the wrong content, so
    this copy is what makes a bad save recoverable.
    """
    if path in _backed_up or not path.is_file():
        return
    backup_dir = path.parent / "backups"
    backup_dir.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d_%H%M%S")
    target = backup_dir / f"{path.stem}.{stamp}{path.suffix}"
    # Two runs in the same second must not overwrite each other's backup.
    n = 1
    while target.exists():
        target = backup_dir / f"{path.stem}.{stamp}_{n}{path.suffix}"
        n += 1
    shutil.copy2(path, target)
    _backed_up.add(path)
    # Names sort chronologically (zero-padded stamp), so the oldest come first.
    # The copy just made is forced last: within one second a rotated-away name
    # can be reused, which would otherwise sort the newest copy as an old one.
    _rotate_backups(sorted(
        backup_dir.glob(f"{path.stem}.*{path.suffix}"),
        key=lambda p: (p.name == target.name, p.name),
    ))


def _backup_keys(backup: Path) -> set[str] | None:
    """Keys held by *backup*, or None when it cannot be read as a JSON object."""
    try:
        raw = json.loads(backup.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        return None
    return set(raw) if isinstance(raw, dict) else None


def _rotate_backups(backups: list[Path]) -> None:
    """Delete surplus backups from *backups* (oldest first).

    Kept: the newest ``_BACKUP_KEEP``, plus up to ``_BACKUP_EXTRA`` older ones
    that hold keys no other retained copy has. Rotating by age alone lets later
    runs replace the last full copy with copies of a damaged file, and comparing
    sizes does not help once a damaged file regrows. The newest backup is the
    live file as it was before this save, so its keys count as covered.

    Limit: when more than ``_BACKUP_EXTRA`` old copies hold unique keys, those
    with the fewest are deleted. Only keys are compared, not values.
    """
    stale = backups[:-_BACKUP_KEEP]
    if not stale:
        # Nothing to delete, so skip parsing the (large) retained copies.
        return
    covered: set[str] = set()
    for kept in backups[-_BACKUP_KEEP:]:
        covered |= _backup_keys(kept) or set()
    candidates: dict[Path, set[str]] = {}
    for old in stale:
        keys = _backup_keys(old)
        # An unreadable copy is left alone: its contents cannot be judged.
        if keys is not None:
            candidates[old] = keys
    # Most unique keys first, not newest first: otherwise a few copies that each
    # differ by one unset entry would use up the allowance and push out the
    # full copy.
    for _ in range(_BACKUP_EXTRA):
        best = max(candidates, key=lambda p: len(candidates[p] - covered), default=None)
        if best is None or not candidates[best] - covered:
            break
        covered |= candidates.pop(best)
    for surplus in candidates:
        try:
            surplus.unlink()
        except OSError:
            # A locked old backup is harmless; keeping one extra copy is fine.
            pass


def _stamp_mismatch_message(path: Path, current: tuple[int, int] | None) -> str:
    """Say what happened to *path*: a deleted file needs a different remedy."""
    if current is None:
        # "Changed ... left untouched; re-run" was wrong here: there is no file,
        # and a plain re-run would start from an empty one.
        return (
            f"refusing to write {path}: it was deleted or moved after this process "
            "loaded it. It was not recreated. Restore it (rotated copies live in "
            f"{path.parent / 'backups'}) before running again."
        )
    return (
        f"refusing to overwrite {path}: another process changed or created it after "
        "this process loaded it, so saving would drop that process's entries. The "
        "file was left untouched; re-run to pick up the newer file."
    )


def _save_guarded(path: Path, data: dict[str, str], *, allow_shrink: bool) -> None:
    """Write *data* to *path* only when that cannot destroy what is on disk.

    Refuses (CacheSaveRefused) when the file exists but this process never loaded
    it, when another process changed (or created) it since this process last
    loaded or wrote it, or when *data* lacks a known key that drop_entry did not
    remove and the caller did not pass *allow_shrink*. Backs the file up once per
    process before the first overwrite.
    """
    # One lock spans check, backup, write and re-stamp: released any earlier,
    # another process could write between our check and our write (its entries
    # lost) or between our write and re-stamp (its write taken for ours).
    with _data_file_lock(path, CacheSaveRefused):
        _save_guarded_locked(path, data, allow_shrink=allow_shrink)


def _save_guarded_locked(path: Path, data: dict[str, str], *, allow_shrink: bool) -> None:
    """_save_guarded's body; the caller holds the data-file lock."""
    # Checked before the exists() branch so a file another process CREATED after
    # our load (stamp None -> real stamp) is refused too, not overwritten as if
    # it were our first save.
    if path in _disk_stamp:
        current = _stamp(path)
        if current != _disk_stamp[path]:
            raise CacheSaveRefused(_stamp_mismatch_message(path, current))
    if path.exists():
        known = _known_keys.get(path)
        if known is None:
            raise CacheSaveRefused(
                f"refusing to overwrite {path}: this process never loaded it, so "
                "saving would replace its contents. Load it first."
            )
        # data.keys() is a set-like view, so this does not copy a 100k+ dict.
        lost = known - data.keys()
        if lost and not allow_shrink:
            raise CacheSaveRefused(
                f"refusing to overwrite {path}: the save would lose {len(lost)} of "
                f"{len(known)} entries that were not removed through drop_entry "
                f"(e.g. {sorted(lost)[:3]}). The file was left untouched."
            )
        _backup_once(path)
    _stream_dict_to_json(path, data)
    # What is now on disk becomes the baseline, so a later loss within the same
    # run is still caught.
    _known_keys[path] = set(data)
    # Our own write is not "another process": re-stamp so the next checkpoint
    # save in this run compares against the file we just wrote.
    _disk_stamp[path] = _stamp(path)


def _expect_removal(path: Path, key: str) -> None:
    """Record the deliberate removal of *key* from the data file at *path*."""
    # A path this process never loaded stays absent, so the never-loaded refusal
    # in _save_guarded still applies to it.
    if path in _known_keys:
        _known_keys[path].discard(key)


def drop_entry(cache: dict[str, str], key: str) -> bool:
    """Deliberately remove *key* from the value cache and the provenance dict.

    The ONLY removal path: the save guard refuses a file that lost a key any
    other way (a direct ``cache.pop`` or ``del``). Returns True if either dict
    held it.
    """
    existed = False
    if key in cache:
        del cache[key]
        _expect_removal(_CACHE_PATH, key)
        existed = True
    if key in _provenance:
        del _provenance[key]
        _expect_removal(_PROVENANCE_PATH, key)
        existed = True
    return existed


def load_mt_cache() -> dict[str, str]:
    """Load the translation cache. Missing file = empty; unreadable = CacheLoadError."""
    return _load_json_object(_CACHE_PATH)


def _stream_dict_to_json(target: Path, data: dict[str, str]) -> None:
    """Atomically write a str→str dict as JSON, streaming one entry at a time.

    Avoids the MemoryError that ``json.dumps(entire_dict)`` hits on large
    caches (100k+ entries with full Unicode translations). Each
    ``json.dumps`` call serialises a single short string, so peak memory
    stays O(1) regardless of dict size.

    Uses write-to-temp + ``os.replace`` so a crash mid-write never
    corrupts the existing cache file — the old file stays intact until
    the new one is fully flushed and closed.
    """
    target.parent.mkdir(parents=True, exist_ok=True)
    # Write to a temp file in the same directory so os.replace is atomic
    # (same-filesystem rename).
    fd, tmp = tempfile.mkstemp(
        dir=str(target.parent), suffix=".tmp", prefix=target.stem,
    )
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write("{")
            first = True
            for key, value in data.items():
                # Comma-separate entries (skip comma before the first one).
                if not first:
                    fh.write(",")
                first = False
                fh.write("\n")
                # Serialise key and value independently — each is a short
                # string, so json.dumps never allocates a problematic amount.
                fh.write(json.dumps(key, ensure_ascii=False))
                fh.write(": ")
                fh.write(json.dumps(value, ensure_ascii=False))
            fh.write("\n}\n")
        # Atomic replace — old file is untouched until this succeeds.
        os.replace(tmp, str(target))
    except BaseException:
        # Clean up the temp file on any failure (including KeyboardInterrupt).
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def save_mt_cache(cache: dict[str, str], *, allow_shrink: bool = False) -> None:
    """Persist the translation cache to disk (atomic, streaming, guarded).

    *allow_shrink* lets a wholesale replacement through the lost-key guard.
    """
    _save_guarded(_CACHE_PATH, cache, allow_shrink=allow_shrink)


# ---------------------------------------------------------------------------
# Persistent per-key engine provenance (sidecar to the value cache).
#
# Records the actual producing engine per cache key so a run can upgrade
# low-quality entries and protect manual overrides from re-translation.
# Engines: 'qwen*', 'google', 'english', 'manual', legacy 'nllb'.
# ---------------------------------------------------------------------------
_PROVENANCE_PATH = _CACHE_DIR / "mt_provenance.json"
_provenance: dict[str, str] = {}

# Provenance values that rank BELOW Qwen and are therefore re-translation
# candidates in 'upgrade' mode. 'qwen*' and 'manual' are never re-translated.
# Includes legacy 'nllb' entries from before the engine swap.
_LOW_QUALITY_PROVENANCE = frozenset({"google", "english", "legacy", "nllb", ""})

# Every engine namespace a cache key can live under, in lookup order.
_ENGINE_KEYSPACES = ("qwen", "nllb", "google")

# Flush the value cache + provenance to disk every N translated strings so a long
# single-locale run survives a hard kill (or the cooperative stop) without losing
# more than this many strings of work.
_CHECKPOINT_EVERY = 25


def load_provenance() -> None:
    """Load the provenance sidecar into the module dict. Call once per run.

    Missing file = empty. An unreadable file raises CacheLoadError BEFORE the
    module dict is touched, so a failed load can neither leave the dict empty nor
    let a later save replace the file (the previous version cleared first and
    swallowed the error).
    """
    raw = _load_json_object(_PROVENANCE_PATH)
    _provenance.clear()
    _provenance.update({str(k): str(v) for k, v in raw.items()})


def save_provenance(
    data: dict[str, str] | None = None, *, allow_shrink: bool = False,
) -> None:
    """Persist the engine-provenance sidecar to disk (atomic, streaming, guarded).

    *data* defaults to the live module dict; the parallel checkpoint passes a
    snapshot because workers are still writing to the live one. Routing that
    checkpoint through here (it used to call the raw writer directly) puts every
    provenance write behind the same load/lost-key guard and backup.
    """
    _save_guarded(
        _PROVENANCE_PATH, _provenance if data is None else data, allow_shrink=allow_shrink,
    )


def provenance_of(locale: str, text: str) -> str | None:
    """Engine that produced the cached translation for (locale, text), or None."""
    primary = _primary_engine(locale) or "google"
    return _provenance.get(_cache_key(locale, text, primary))


def _write_rescue(path: Path, data: dict[str, str], stamp: str) -> Path:
    """Write *data* beside *path* under a new ``.rescue.`` name and return it."""
    target = path.with_name(f"{path.stem}.rescue.{stamp}{path.suffix}")
    n = 1
    # An earlier rescue may be the only copy of that run's work: never reuse it.
    while target.exists():
        target = path.with_name(f"{path.stem}.rescue.{stamp}_{n}{path.suffix}")
        n += 1
    _stream_dict_to_json(target, data)
    return target


@contextlib.contextmanager
def rescue_on_refusal(cache: dict[str, str]) -> Iterator[None]:
    """On CacheSaveRefused, keep this run's work in side files and exit.

    Wrap every call that can save. Without this the refusal ended the process
    with a traceback and the translations held only in memory were lost. *cache*
    is the live value cache; the provenance dict is the module's own. The real
    files are never written here.
    """
    try:
        yield
    except CacheSaveRefused as exc:
        stamp = time.strftime("%Y%m%d_%H%M%S")
        # dict() snapshots: a worker thread may still be inserting.
        saved = [
            _write_rescue(_CACHE_PATH, dict(cache), stamp),
            _write_rescue(_PROVENANCE_PATH, dict(_provenance), stamp),
        ]
        # A string argument makes Python print it to stderr and exit with 1.
        raise SystemExit(
            f"\nSave refused: {exc}\n"
            "This run's in-memory translations and provenance were written to:\n"
            + "".join(f"  {p}\n" for p in saved)
            + "Nothing reads these files automatically; merge what you need from "
            "them before deleting them."
        ) from exc


# ---------------------------------------------------------------------------
# Cooperative cancellation. The entry point installs a SIGINT handler that calls
# request_stop(); the prefetch loop checks stop_requested() between strings.
# ---------------------------------------------------------------------------
_stop_requested = False


def request_stop() -> None:
    global _stop_requested  # noqa: PLW0603
    _stop_requested = True


def clear_stop() -> None:
    global _stop_requested  # noqa: PLW0603
    _stop_requested = False


def stop_requested() -> bool:
    return _stop_requested


# ---------------------------------------------------------------------------
# Mode pruning + key management. Translation 'modes' are expressed as a pre-run
# cache prune followed by the normal gap-fill: removing an entry turns it back
# into a gap the next prefetch re-translates. This reuses ALL the gap-fill logic
# instead of threading a mode flag through every fetch.
# ---------------------------------------------------------------------------

def prune_low_quality(
    cache: dict[str, str], locale: str, texts: list[str], dict_table: dict[str, str],
) -> int:
    """'upgrade' mode: drop cached entries for *locale* whose provenance ranks
    below Qwen, so the next run re-translates them via Qwen. No-op unless Qwen is
    the locale's primary engine. Returns the number removed.
    """
    if _primary_engine(locale) != "qwen":
        return 0
    removed = 0
    for text in texts:
        if not text or text in dict_table:
            continue
        key = _cache_key(locale, text, "qwen")
        if key in cache and _provenance.get(key, "") in _LOW_QUALITY_PROVENANCE:
            drop_entry(cache, key)
            removed += 1
    return removed


def low_quality_entries(
    cache: dict[str, str], locale: str, texts: list[str], dict_table: dict[str, str],
    *, audit_only: bool = False,
) -> list[str]:
    """Audit counterpart to prune_low_quality: return source strings whose cached
    translation ranks below Qwen.

    When *audit_only* is True the check skips the engine-availability probe
    (which self-provisions Ollama) and scans all engine keyspaces instead.
    This keeps ``--mode audit`` a pure read-only operation with zero
    subprocess calls.
    """
    if not audit_only:
        # Live mode: only report low-quality when Qwen is the active engine.
        if _primary_engine(locale) != "qwen":
            return []
    found: list[str] = []
    # Audit mode checks all engine keyspaces; live mode checks Qwen only.
    engines = ("qwen", "nllb", "google") if audit_only else ("qwen",)
    for text in texts:
        if not text or text in dict_table:
            continue
        for engine in engines:
            key = _cache_key(locale, text, engine)
            if key in cache and _provenance.get(key, "") in _LOW_QUALITY_PROVENANCE:
                found.append(text)
                break
    return found


def prune_all(
    cache: dict[str, str], locale: str, texts: list[str], dict_table: dict[str, str],
) -> int:
    """'all' mode: drop every cached entry for *locale* EXCEPT manual overrides
    (the operator set those deliberately), forcing a full re-translate. Returns
    the number removed.
    """
    primary = _primary_engine(locale) or "google"
    removed = 0
    for text in texts:
        if not text or text in dict_table:
            continue
        key = _cache_key(locale, text, primary)
        if key in cache and _provenance.get(key, "") != "manual":
            drop_entry(cache, key)
            removed += 1
    return removed


def cache_set(cache: dict[str, str], locale: str, english: str, value: str) -> str:
    """Manually override the translation for (locale, english). Marks provenance
    'manual' so upgrade/force runs never overwrite it. Returns the cache key."""
    primary = _primary_engine(locale) or "google"
    key = _cache_key(locale, english, primary)
    # Manual entries win from any keyspace, so an older one left under another
    # engine could shadow this newer override. Keep exactly one.
    for engine in _ENGINE_KEYSPACES:
        other = _cache_key(locale, english, engine)
        if other != key and _provenance.get(other) == "manual":
            drop_entry(cache, other)
    cache[key] = value
    _provenance[key] = "manual"
    return key


def cache_unset(cache: dict[str, str], locale: str, english: str) -> bool:
    """Remove the cached translation + provenance for (locale, english) so it is
    re-translated next run. Returns True if an entry existed."""
    # Every keyspace: the engine available now may differ from the one in use when
    # the value was stored, and a surviving copy would simply be served again.
    # A list, not a generator, so any() cannot stop after the first removal.
    removed = [drop_entry(cache, _cache_key(locale, english, e)) for e in _ENGINE_KEYSPACES]
    return any(removed)


def manual_value(cache: dict[str, str], locale: str, english: str) -> str | None:
    """The operator's override for (locale, english) from any keyspace, or None."""
    for engine in _ENGINE_KEYSPACES:
        key = _cache_key(locale, english, engine)
        if _provenance.get(key) == "manual" and key in cache:
            return cache[key]
    return None


def cache_lookup(cache: dict[str, str], locale: str, english: str) -> tuple[str | None, str | None]:
    """Return (value, provenance) for (locale, english), or (None, None)."""
    primary = _primary_engine(locale) or "google"
    key = _cache_key(locale, english, primary)
    return cache.get(key), _provenance.get(key)


def cache_lookup_any(
    cache: dict[str, str], locale: str, english: str
) -> tuple[str | None, str | None]:
    """Engine-agnostic lookup: return a cached value from ANY engine's keyspace.

    Probes Qwen, legacy NLLB, and Google keyspaces so coverage counts are
    independent of which engine happens to be available right now.
    """
    for engine in _ENGINE_KEYSPACES:
        key = _cache_key(locale, english, engine)
        value = cache.get(key)
        if value is not None:
            return value, _provenance.get(key)
    return None, None


def _cache_key(locale: str, text: str, engine: str = "google") -> str:
    h = hashlib.sha256(f"v2|{locale}\n{text}".encode("utf-8")).hexdigest()
    # Google/legacy entries keep the bare ``locale:hash`` form; other engines
    # (qwen, nllb) namespace by name so translations coexist.
    return f"{locale}:{h}" if engine == "google" else f"{engine}:{locale}:{h}"


# Word-boundary patterns for brand terms (no letter on either side) so "Saropa"
# is shielded but a hypothetical "Saropas" would not be half-shielded. Shared
# with dnt_terms.missing_terms, so the output check counts exactly what the
# shield masked.
_BRAND_PATTERNS: dict[str, re.Pattern[str]] = _DNT_PATTERNS


def _sentinel(index: int) -> str:
    """The shield token for slot *index* (e.g. ``ZZ0ZZ``)."""
    return f"{_SHIELD_OPEN}{index}{_SHIELD_CLOSE}"


def shield_placeholders(text: str) -> tuple[str, list[str]]:
    """Shield ``{tokens}`` AND do-not-translate brand terms with ASCII sentinels.

    Returns ``(masked, originals)`` where ``originals[i]`` is the substring that
    sentinel ``i`` stands for. Placeholders are shielded first, then brand terms,
    so MT can neither rename an interpolation key nor transliterate the brand.
    """
    originals: list[str] = []

    def repl(m: re.Match[str]) -> str:
        originals.append(m.group(0))
        return _sentinel(len(originals) - 1)

    masked = _PLACEHOLDER_FULL.sub(repl, text)
    for term in _DO_NOT_TRANSLATE:
        masked = _BRAND_PATTERNS[term].sub(repl, masked)
    return masked, originals


def _shield_brand_only(text: str) -> tuple[str, list[str]]:
    """Shield only brand terms, leaving ``{braces}`` raw.

    Used by the raw-brace fallback in ``_fetch_translation``: Google preserves
    literal ``{tokens}`` better than sentinels for some placeholder-leading
    strings, but the brand must STILL be protected on that path.
    """
    originals: list[str] = []

    def repl(m: re.Match[str]) -> str:
        originals.append(m.group(0))
        return _sentinel(len(originals) - 1)

    masked = text
    for term in _DO_NOT_TRANSLATE:
        masked = _BRAND_PATTERNS[term].sub(repl, masked)
    return masked, originals


def unshield_placeholders(translated: str, originals: list[str]) -> str:
    """Restore shielded tokens from their sentinels."""
    out = translated
    for i, orig in enumerate(originals):
        out = out.replace(_sentinel(i), orig)
    return out


def _sentinels_intact(translated: str, count: int) -> bool:
    """True when every sentinel ``0..count-1`` survived MT exactly once.

    Stricter than checking the placeholder names: MT sometimes strips a sentinel
    wrapper and leaves residue while a later restore re-appends the real token,
    which passed the loose check and shipped garbage (Arabic "...q0q {target}").
    Requiring the exact sentinel to round-trip rejects those outright.
    """
    return all(translated.count(_sentinel(i)) == 1 for i in range(count))


def _placeholders_preserved(source: str, candidate: str) -> bool:
    """True when *candidate* carries exactly the same ``{tokens}`` as *source*.

    Set comparison, not ordered: languages legitimately reorder placeholders.
    A mismatch means MT dropped, renamed, or leaked a token and the candidate
    must not be trusted.
    """
    return set(_PLACEHOLDER_FULL.findall(source)) == set(_PLACEHOLDER_FULL.findall(candidate))


def _cache_value_problem(source: str, cached: str) -> str | None:
    """Why a cached translation is unsafe to serve, or None when it is clean.

    Detects four poison classes so they heal on the next run with the current
    engine: placeholder loss/rename, leaked shield residue from any past scheme
    (``q0q`` / ``ZZ0ZZ`` / PUA chars), brand corruption (a do-not-translate
    term in *source* missing from *cached* because MT transliterated it), and
    LLM control tokens leaked into the translation output.
    """
    if not _placeholders_preserved(source, cached):
        return "placeholders differ from English"
    if _SHIELD_RESIDUE_RE.search(cached):
        return "shield residue"
    if _LLM_CONTROL_RE.search(cached):
        return "model control token"
    for term in _DO_NOT_TRANSLATE:
        if _BRAND_PATTERNS[term].search(source) and term not in cached:
            return f"do-not-translate term missing: {term}"
    return None


def _cache_value_is_clean(source: str, cached: str) -> bool:
    """True when a cached machine translation can be served without re-fetching.

    Never used to replace ``manual`` values; those are only reported.
    """
    return _cache_value_problem(source, cached) is None


def manual_block_reason(source: str, value: str) -> str | None:
    """Why a manual override must NOT be written to a catalog, or None.

    Only defects that break the UI block it: a blank label, or ``{tokens}`` that
    differ from English (a dropped or renamed token renders wrong at run time).
    Everything else _cache_value_problem finds is the operator's call.
    """
    if source.strip() and not value.strip():
        return "value is blank"
    if not _placeholders_preserved(source, value):
        return "placeholders differ from English"
    return None


# Manual overrides found defective this run: (locale, source) -> reason.
# "problems" are written exactly as set; "blocked" are NOT written. Both stay in
# the cache unchanged, are never re-fetched, and are listed after the run.
_manual_problems: dict[tuple[str, str], str] = {}
_manual_blocked: dict[tuple[str, str], str] = {}


def shippable_manual(cache: dict[str, str], locale: str, english: str) -> str | None:
    """The manual override to write for (locale, english), recording any defect.

    None means either no override exists or it is blocked; use manual_value to
    tell the two apart.
    """
    value = manual_value(cache, locale, english)
    if value is None:
        return None
    blocked = manual_block_reason(english, value)
    problem = None if blocked else _cache_value_problem(english, value)
    with _state_lock:
        if blocked:
            _manual_blocked[(locale, english)] = blocked
        elif problem:
            _manual_problems[(locale, english)] = problem
    return None if blocked else value


def _sorted_rows(found: dict[tuple[str, str], str]) -> list[tuple[str, str, str]]:
    """(locale, source, reason) rows in a stable order."""
    return sorted((loc, src, why) for (loc, src), why in found.items())


def manual_problems() -> list[tuple[str, str, str]]:
    """Overrides written as set although they fail a check."""
    return _sorted_rows(_manual_problems)


def manual_blocked() -> list[tuple[str, str, str]]:
    """Overrides that were NOT written because they would break the UI."""
    return _sorted_rows(_manual_blocked)


def _translate_masked_with_timeout(
    gt: object,
    masked: str,
    *,
    timeout_sec: float = 28.0,
) -> str | None:
    """Run ``gt.translate(masked)`` in a worker thread so hung HTTP cannot stall forever."""
    out: list[str | None] = [None]
    err: list[BaseException | None] = [None]

    def worker() -> None:
        try:
            translated = gt.translate(masked)  # type: ignore[union-attr]
            out[0] = translated if isinstance(translated, str) else None
        except BaseException as exc:  # noqa: BLE001 — propagate any translator failure
            err[0] = exc

    th = threading.Thread(target=worker, daemon=True)
    th.start()
    th.join(timeout=timeout_sec)
    if th.is_alive():
        return None
    if err[0] is not None:
        raise err[0]
    return out[0]


def should_skip_machine_translate(text: str) -> bool:
    s = text.strip()
    if not s:
        return True
    # A whole-string do-not-translate term ("Daemon", "PID", "RSS") is caught by
    # the pure-brand check below; the separate _SKIP_EXACT copy of three terms it
    # once had here was one of the divergent lists.
    # Letter-grade badges (vibrancy summary); MT would turn "A" into words.
    if len(s) == 1 and s.isalpha() and s.isupper():
        return True
    # Punctuation / ellipsis-only fragments.
    if re.fullmatch(r"[\s\u00b7\u2014\u2026\u25b6\u21aa]+", s):
        return True
    # Pure placeholder lines (rare) — keep English shape.
    if re.fullmatch(r"(\{[A-Za-z0-9_]+\})+", s):
        return True
    # Emoji/symbol + placeholder only ("⚠ {size}", "🔴 {size}").
    # Require at least one non-ASCII char so ASCII-only prefixes like "* {x}"
    # are not silently skipped.
    if re.fullmatch(r"[^\w{}]+\s*(\{[A-Za-z0-9_]+\}\s*)+", s) and re.search(r"[^\x00-\x7f]", s):
        return True
    # Pure brand: the whole string is a do-not-translate term plus spacing /
    # separators. MT can only echo or transliterate it, so keep English
    # ("Saropa", "Saropa "). Counting these as missing forever is noise — the
    # brand has one spelling worldwide.
    brandless = s
    for term in _DO_NOT_TRANSLATE:
        brandless = _BRAND_PATTERNS[term].sub("", brandless)
    if brandless != s and re.fullmatch(r"[\s·—…▶↪]*", brandless):
        return True
    # Brand + placeholders + separators only ("Saropa Lints: {message}",
    # "Saropa Lints {label}: {from} → {to}"): once the shielded brand AND the
    # {tokens} are stripped, only punctuation/whitespace remains, so MT can only
    # echo the source — yet the unchanged echo is counted as Missing forever. The
    # pure-brand case above misses this because a placeholder survives brand
    # stripping; the single-letter-label case below misses it because the brand
    # leaves more than one letter once tokens are removed. Gate on "no alphanumeric
    # remains" (any script) so a real word next to the brand still translates.
    if brandless != s:
        non_brand_residue = _PLACEHOLDER_FULL.sub("", brandless)
        if not any(ch.isalnum() for ch in non_brand_residue):
            return True
    # Placeholders + punctuation/whitespace only ("{category} ({count})",
    # "{symbol} ({count})"): once {tokens} are stripped, no translatable word
    # remains — MT can only echo or corrupt the template. Copy verbatim.
    residue = re.sub(r"[\s\W_]+", "", _PLACEHOLDER_FULL.sub("", s), flags=re.UNICODE)
    if _PLACEHOLDER_FULL.search(s) and not any(ch.isalnum() for ch in residue):
        return True
    # Single-letter label wrapping placeholders: once the {tokens} are removed
    # nothing translatable remains, and MT only renames the token ("L{line}" ->
    # "L{Linie}"). Keep the English label. Residue must be exactly one ASCII
    # letter so real phrases ("of {total}") are unaffected.
    if _PLACEHOLDER_FULL.search(s) and len(residue) == 1 and residue.isascii() and residue.isalpha():
        return True
    return False


def _translate_with_retry(gt: object, payload: str) -> str | None:
    """`_translate_masked_with_timeout` wrapped in TooManyRequests backoff.

    Returns the raw translated string, or None on hard failure / repeated
    rate-limiting. Re-raises ``KeyboardInterrupt`` so callers can save the
    partial cache and exit cleanly.
    """
    try:
        from deep_translator.exceptions import TooManyRequests  # type: ignore[import-untyped]
    except ImportError:  # deep-translator absent — nothing specific to back off on
        TooManyRequests = ()  # type: ignore[assignment]
    for attempt in range(4):
        try:
            raw = _translate_masked_with_timeout(gt, payload)
            if raw is not None:
                return raw
        except TooManyRequests:  # type: ignore[misc]
            time.sleep(6.0 + float(attempt) * 3.0)
        except KeyboardInterrupt:
            raise
        except Exception:  # noqa: BLE001 — any other engine failure is non-retryable here
            return None
    return None


def _accept(text: str, candidate: str) -> bool:
    """True when *candidate* is a usable translation: placeholders intact, no
    leaked sentinel residue, and actually different from the English source."""
    return (
        candidate is not None
        and candidate.strip() != ""
        and candidate != text
        and _placeholders_preserved(text, candidate)
        and not _has_residue(text, candidate)
    )


def _has_residue(text: str, candidate: str) -> bool:
    """True when *candidate* carries shield residue the English *text* does not.
    A source that legitimately contains e.g. "ZZ" must not be rejected forever,
    which would re-fetch it on every run."""
    return any(m.group(0) not in text for m in _SHIELD_RESIDUE_RE.finditer(candidate))


def _fetch_translation(translate_fn, text: str) -> str | None:
    """Translate *text* preserving every ``{token}`` and brand term, or give up.

    Engine-agnostic: *translate_fn* takes a (possibly shielded) string and
    returns the engine's raw output or ``None``. Google and Qwen both plug in
    here so the shield / validate / echo handling stays identical across engines.

    Two stages, because engines handle shielded tokens inconsistently:
      1. Shield placeholders + brand with ASCII sentinels, translate, and accept
         only if every sentinel round-tripped EXACTLY (``_sentinels_intact``) and
         the unshielded result has no residue and changed the text.
      2. Otherwise retry with RAW ``{braces}`` (which Google preserves better for
         placeholder-leading strings) while STILL shielding the brand, so the
         brand can never be transliterated on this path either.

    Returns a clean translation, or — when MT only ever echoes the source — the
    identical-but-clean source so the coverage gate flags it for curation rather
    than shipping garbage. ``None`` when the engine returned nothing usable.
    """
    masked, holders = shield_placeholders(text)
    n = len(holders)
    shielded = translate_fn(masked)
    echoed_clean: str | None = None
    if shielded is not None and shielded.strip() and _sentinels_intact(shielded, n):
        restored = unshield_placeholders(shielded, holders)
        if _accept(text, restored):
            return restored
        # MT echoed the source unchanged (or only the brand differs); remember it
        # as a clean last resort but try the raw-brace path first.
        if restored == text and not _SHIELD_RESIDUE_RE.search(restored):
            echoed_clean = restored

    # Raw-brace fallback (brand still shielded).
    brand_masked, brand_holders = _shield_brand_only(text)
    if _PLACEHOLDER_FULL.search(text) or brand_holders:
        raw = translate_fn(brand_masked)
        if raw is not None and raw.strip() and _sentinels_intact(raw, len(brand_holders)):
            cand = unshield_placeholders(raw, brand_holders)
            if _accept(text, cand):
                return cand

    return echoed_clean


def _qwen_active_for(locale: str) -> bool:
    """True when the local Qwen/Ollama engine is available for this locale."""
    if os.environ.get("SAROPA_SKIP_QWEN", "").strip() == "1":
        return False
    try:
        import qwen_engine  # local sibling module (extension/scripts/i18n)
    except ImportError:
        return False
    if qwen_engine.qwen_lang_code(locale) is None:
        return False
    return qwen_engine.qwen_model_available()


def _primary_engine(locale: str) -> str | None:
    """Primary MT engine for *locale*: ``"qwen"`` when Ollama is available,
    else ``"google"``, else ``None`` (no engine can handle the locale)."""
    if locale == "en":
        return None
    if _qwen_active_for(locale):
        return "qwen"
    if LOCALE_TO_GOOGLE.get(locale):
        return "google"
    return None


def active_engine_name(locale: str) -> str | None:
    """Public name of the primary engine for *locale* (``"qwen"`` / ``"google"`` /
    ``None``), for callers that want to log which engine a run will use."""
    return _primary_engine(locale)


def describe_engine_availability() -> str:
    """One-line human summary of which MT engine the run will use."""
    if os.environ.get("SAROPA_SKIP_QWEN", "").strip() == "1":
        return "Qwen disabled (SAROPA_SKIP_QWEN=1) — using Google Translate."
    try:
        import qwen_engine
    except ImportError:
        return "Qwen engine module not found — using Google Translate."
    if qwen_engine.qwen_model_available():
        tag = qwen_engine._model_tag()
        return f"Qwen ({tag}) available — primary engine (Google fallback per string)."
    return (
        "Qwen/Ollama not available — using Google Translate. For higher quality "
        "install Ollama from https://ollama.com/download (model pull is automatic)."
    )


def _google_fetch(locale: str, text: str) -> str | None:
    """Translate via Google (deep-translator), preserving placeholders + brand.

    Returns a clean translation, an echoed-clean source, or ``None``. Sleeps the
    free-tier pacing gap only after an accepted result so we never throttle on a
    failed call.
    """
    google_lang = LOCALE_TO_GOOGLE.get(locale)
    if not google_lang:
        return None
    try:
        from deep_translator import GoogleTranslator  # type: ignore[import-untyped]
    except ImportError:
        return None
    gt = GoogleTranslator(source="en", target=google_lang)
    out = _fetch_translation(lambda m: _translate_with_retry(gt, m), text)
    if isinstance(out, str) and out.strip():
        time.sleep(_MT_REQUEST_GAP_SEC)
    return out


def _qwen_fetch(locale: str, text: str) -> str | None:
    """Translate via the local Qwen/Ollama model, preserving placeholders + brand.

    Uses the same ``_fetch_translation`` shield/validate path as Google so
    placeholder + brand handling stays identical. Returns ``None`` — so the
    caller falls back to Google — when Qwen returns nothing usable.
    """
    try:
        import qwen_engine  # local sibling module
    except ImportError:
        return None
    out = _fetch_translation(
        lambda masked: qwen_engine.qwen_translate(masked, locale),
        text,
    )
    return out


# Per-locale, per-run tally of which engine actually produced each served
# string. Keyed locale -> engine -> count. Engines: 'qwen', 'google',
# 'english' (no engine produced a real translation), 'cached' (served from a
# prior run's cache; original engine not re-derived).
_engine_stats: dict[str, dict[str, int]] = {}


# Guards the shared tallies/logs: parallel Qwen workers call _record_* at once
# and ``d[k] = d.get(k, 0) + 1`` is a read-modify-write that loses counts.
_state_lock = threading.Lock()


def _record_engine(locale: str, engine: str) -> None:
    with _state_lock:
        _engine_stats.setdefault(locale, {})
        _engine_stats[locale][engine] = _engine_stats[locale].get(engine, 0) + 1


def engine_stats_for(locale: str) -> dict[str, int]:
    """Engine tally for *locale* this run (see ``_engine_stats``)."""
    return dict(_engine_stats.get(locale, {}))


# Every string Qwen did not produce — served by Google or left English instead.
# Entries: (locale, engine 'google'|'english', source text).
_fallback_log: list[tuple[str, str, str]] = []


def _record_fallback(locale: str, engine: str, text: str) -> None:
    with _state_lock:
        _fallback_log.append((locale, engine, text))


def fallback_log() -> list[tuple[str, str, str]]:
    """Every (locale, engine, source) Qwen could not translate this run."""
    return list(_fallback_log)


def reset_engine_stats() -> None:
    """Clear the per-run engine tally and fallback log. Call once per run start."""
    _engine_stats.clear()
    _fallback_log.clear()
    _manual_problems.clear()
    _manual_blocked.clear()


def _translate_one(
    locale: str,
    text: str,
    *,
    cache: dict[str, str],
    primary: str,
    cache_only: bool = False,
) -> str:
    """Translate one string under *primary* (Qwen or Google) with Google fallback.

    ``cache_only`` serves cache hits and otherwise returns the English source
    WITHOUT any live engine call. The mapping pass after ``prefetch`` uses it:
    strings the engines already failed on were not cached, so a live retry there
    re-ran Qwen plus Google (28 s timeout + 6 s+ backoff) per failed string with
    no output — a multi-minute apparent stall that repeated the failure anyway.
    """
    # A manual override is served before any cleanliness check: an override that
    # deliberately drops a listed term was re-fetched, replacing both the value
    # and its manual mark. Defects are reported, never "healed".
    if manual_value(cache, locale, text) is not None:
        served = shippable_manual(cache, locale, text)
        _record_engine(locale, "cached")
        # A blocked override yields English, and is still never re-fetched.
        return text if served is None else served

    key = _cache_key(locale, text, primary)
    cached = cache.get(key)
    if cached is not None and _cache_value_is_clean(text, cached):
        _record_engine(locale, "cached")
        return cached

    # Promote a clean legacy translation (NLLB/Google) to the current engine's
    # keyspace so "gaps only" doesn't re-translate the entire catalog after an
    # engine swap. The value is served as-is; "upgrade" mode prunes these later.
    any_cached, any_prov = cache_lookup_any(cache, locale, text)
    if any_cached is not None and _cache_value_is_clean(text, any_cached):
        cache[key] = any_cached
        _provenance[key] = any_prov or "legacy"
        _record_engine(locale, "cached")
        return any_cached

    # No cache hit and live calls are forbidden: the prefetch pass already tried
    # this string and failed, so report English (stats were recorded there).
    if cache_only:
        return text

    if stop_requested():
        return text

    if not _mt_env_enabled():
        _record_engine(locale, "english")
        return text

    out: str | None = None
    used = "english"
    if primary == "qwen":
        out = _qwen_fetch(locale, text)
        if out is not None:
            used = "qwen"
        else:
            out = _google_fetch(locale, text)
            if isinstance(out, str) and out.strip():
                used = "google"
    else:
        out = _google_fetch(locale, text)
        if isinstance(out, str) and out.strip():
            used = "google"

    if isinstance(out, str) and out.strip():
        cache[key] = out
        eng = "english" if out == text else used
        _provenance[key] = eng
        _record_engine(locale, eng)
        if eng == "english" or (eng == "google" and primary == "qwen"):
            _record_fallback(locale, eng, text)
        return out
    _record_engine(locale, "english")
    _record_fallback(locale, "english", text)
    return text


def machine_translate(
    text: str, locale: str, *, cache: dict[str, str], cache_only: bool = False
) -> str:
    """Translate *text* from English to *locale*; update *cache* in memory.

    Uses the local Qwen/Ollama model as the primary engine when available,
    falling back to Google per string. With ``cache_only`` no engine is called.
    """
    if locale == "en":
        return text
    # Before the skip rules and the engine probe: neither may outrank an operator's
    # override (a skipped string or an engine-less locale ignored it).
    if manual_value(cache, locale, text) is not None:
        served = shippable_manual(cache, locale, text)
        return text if served is None else served
    if should_skip_machine_translate(text):
        return text
    primary = _primary_engine(locale)
    if primary is None:
        return text
    return _translate_one(locale, text, cache=cache, primary=primary, cache_only=cache_only)


# Pace Google free tier (~5 req/s); ``prefetch`` does one call per string with this gap.
_MT_REQUEST_GAP_SEC = 0.22


def _iter_pending_texts(
    locale: str,
    texts: list[str],
    *,
    cache: dict[str, str],
    dict_table: dict[str, str],
):
    """Yield strings that would require a fresh MT network call.

    Shared by ``count_pending_translations`` and ``prefetch_machine_translations``
    so both apply identical filter rules — keep them in lockstep here.

    ``_primary_engine()`` is deferred until a string is confirmed NOT already
    cached under any engine's keyspace. On Qwen locales that call
    self-provisions Ollama (starts the daemon, pulls a multi-GB model on first
    use) — running it eagerly for every locale on every invocation meant a
    fully-cached run (nothing left to translate) still paid that cost. Probing
    ``cache_lookup_any`` first (which checks the qwen keyspace too) answers
    "is this already cached" without ever needing to know the primary engine.
    """
    primary: str | None = None
    primary_checked = False
    for text in texts:
        if not text or text in dict_table or should_skip_machine_translate(text):
            continue
        # A manual override is never pending, whatever the checks think of it.
        if manual_value(cache, locale, text) is not None:
            shippable_manual(cache, locale, text)  # records any defect
            continue
        # Engine-agnostic cache probe first — covers the primary engine's own
        # keyspace plus legacy ones, so a fully-cached locale never needs to
        # determine (and thus never provisions) its primary engine.
        any_cached, _ = cache_lookup_any(cache, locale, text)
        if any_cached is not None and _cache_value_is_clean(text, any_cached):
            continue
        if not primary_checked:
            primary = _primary_engine(locale)
            primary_checked = True
            if primary is None:
                return
        cached = cache.get(_cache_key(locale, text, primary))
        if cached is not None and _cache_value_is_clean(text, cached):
            continue
        yield text


def count_pending_translations(
    locale: str,
    texts: list[str],
    *,
    cache: dict[str, str],
    dict_table: dict[str, str],
) -> int:
    """How many strings prefetch would translate. 0 when MT is disabled.

    Does not force primary-engine detection itself — ``_iter_pending_texts``
    only calls ``_primary_engine()`` (which self-provisions Qwen/Ollama) once
    it finds a string that isn't already cached under any engine.
    """
    if locale == "en" or not _mt_env_enabled():
        return 0
    return sum(1 for _ in _iter_pending_texts(locale, texts, cache=cache, dict_table=dict_table))


def _prefetch_workers(primary: str) -> int:
    """Concurrent request count: Qwen only (local GPU); Google stays serial so
    its free-tier pacing gap keeps meaning something."""
    if primary != "qwen":
        return 1
    try:
        import qwen_engine
    except ImportError:
        return 1
    return qwen_engine.parallel_requests()


def _prefetch_parallel(
    locale: str,
    pending: list[str],
    cache: dict[str, str],
    primary: str,
    workers: int,
    progress: Callable[[int, int, str], None] | None,
) -> None:
    """Translate *pending* with a bounded thread pool.

    Each task is keyed to its own source string and writes only
    ``cache[key(src)]``, so concurrent results cannot be mismatched. Progress,
    checkpointing and stop handling stay on the calling thread (as_completed
    loop) so the progress bar and cache file writes are never concurrent.
    Stop: queued-but-unstarted strings are skipped via ``stop_requested()``
    inside the task; in-flight ones finish, matching the serial semantics.
    """
    from concurrent.futures import ThreadPoolExecutor, as_completed

    def task(src: str) -> str:
        if stop_requested():
            return src
        _translate_one(locale, src, cache=cache, primary=primary)
        return src

    total = len(pending)
    done = 0
    pool = ThreadPoolExecutor(max_workers=workers)
    try:
        futures = [pool.submit(task, s) for s in pending]
        for fut in as_completed(futures):
            src = fut.result()
            done += 1
            if progress is not None:
                progress(done, total, src)
            if done % _CHECKPOINT_EVERY == 0:
                # Workers are still inserting into cache/_provenance, and the
                # streaming writer iterates its dict ("dictionary changed size
                # during iteration" crashed a run). dict(d) is a single atomic
                # C-level copy under the GIL, so write from a snapshot.
                save_mt_cache(dict(cache))
                save_provenance(dict(_provenance))
    except BaseException as exc:
        # Hard abort (second Ctrl-C): drop queued work instead of waiting for
        # every remaining string to run to completion. A refused checkpoint also
        # drops queued work but waits for in-flight strings, so the rescue files
        # include them.
        pool.shutdown(wait=isinstance(exc, CacheSaveRefused), cancel_futures=True)
        raise
    pool.shutdown(wait=True)


def prefetch_machine_translations(
    locale: str,
    texts: list[str],
    *,
    cache: dict[str, str],
    dict_table: dict[str, str],
    progress: Callable[[int, int, str], None] | None = None,
) -> None:
    """Translate strings missing from *dict_table* and *cache* (Qwen: bounded thread pool; Google: sequential, rate-limited).

    Raises ``KeyboardInterrupt`` so the caller can save the partial cache and
    exit cleanly. Anything fetched before interrupt is already in *cache*.

    *progress*, when supplied, is called after each string with
    ``(done, total, source)`` so the caller can render a live throughput / ETA
    bar. Presentation lives in the caller (``generate_locales``) — this loop owns
    only the per-string completion signal, not how it is displayed. The source
    string is passed so the caller can size throughput by word count (the
    operator-requested "words per minute").
    """
    if locale == "en" or not _mt_env_enabled():
        return

    # Build the pending list first — it only resolves the primary engine (and
    # thus only self-provisions Qwen/Ollama) once it hits a string that isn't
    # already cached under any engine. A fully-cached locale never reaches that.
    pending = list(_iter_pending_texts(locale, texts, cache=cache, dict_table=dict_table))
    if not pending:
        return

    primary = _primary_engine(locale)
    if primary is None:
        return

    total = len(pending)
    workers = _prefetch_workers(primary)
    if workers > 1:
        _prefetch_parallel(locale, pending, cache, primary, workers, progress)
        return
    for i, src in enumerate(pending):
        if stop_requested():
            break
        _translate_one(locale, src, cache=cache, primary=primary)
        if progress is not None:
            progress(i + 1, total, src)
        # Periodic checkpoint so a hard kill mid-locale loses at most
        # _CHECKPOINT_EVERY strings of work, not the whole locale.
        if (i + 1) % _CHECKPOINT_EVERY == 0:
            save_mt_cache(cache)
            save_provenance()

