"""
VS Code extension package, publish, and store verification for saropa_lints.

Syncs extension version with package version, compiles, packages .vsix,
publishes to VS Code Marketplace and Open VSX, and verifies store
propagation by polling the Marketplace and Open VSX APIs.

Used by the unified publish.py workflow (package and extension are
intrinsically linked).

Before compiling the extension, optionally regenerates
``package.nls.<locale>.json`` and runtime locale JSON from the English
sources (dictionary-based; best-effort, non-blocking on failure).

Version:   2.2
Author:    Saropa
Copyright: (c) 2025-2026 Saropa
"""

from __future__ import annotations

import importlib.util
import json
import os
import sys
import platform
import re
import time
import urllib.request
import zipfile
from pathlib import Path
from types import ModuleType
from typing import NamedTuple


class StorePublicationResult(NamedTuple):
    """Per-store result from verify_extension_store_publication.

    Each field is True only if that store reports the expected version
    within the polling window. Separate booleans let the caller issue
    targeted warnings (e.g. Marketplace failed but Open VSX succeeded,
    which is the exact scenario that prompted this split — PAT or upload
    silently failing on Marketplace while Open VSX publishes fine).
    """

    marketplace_ok: bool
    open_vsx_ok: bool

from scripts.modules._utils import (
    extension_version_for,
    safe_input,
    is_prerelease_version,
    print_colored,
    print_error,
    print_header,
    print_info,
    print_success,
    print_warning,
    run_command,
    Color,
)

# Publisher management page — shown after every publish attempt so the
# user can verify or manually upload the .vsix when PAT auth fails.
MARKETPLACE_MANAGE_URL = (
    "https://marketplace.visualstudio.com/manage/publishers/Saropa"
)
OPENVSX_MANAGE_URL = "https://open-vsx.org/user-settings/extensions"

# Stores that were skipped or failed in this run; printed with the .vsix path
# at the end of publish_extension so the user can upload by hand.
_manual_upload_stores: list[str] = []


def _mark_manual_upload(store: str) -> None:
    if store not in _manual_upload_stores:
        _manual_upload_stores.append(store)


def _print_manual_upload_help(vsix_path: Path) -> None:
    """Print store URLs and the .vsix path for stores needing a manual upload."""
    if not _manual_upload_stores:
        return
    urls = {
        "marketplace": MARKETPLACE_MANAGE_URL,
        "openvsx": OPENVSX_MANAGE_URL,
    }
    print_warning("UPLOAD BY HAND:")
    for store in _manual_upload_stores:
        print_info(f"    {store}: {urls[store]}")
        print_info(f"      file: {vsix_path.resolve()}")
    _manual_upload_stores.clear()


def _extension_dir(project_dir: Path) -> Path:
    return project_dir / "extension"


def extension_exists(project_dir: Path) -> bool:
    """Return True if the extension directory exists with package.json."""
    ext = _extension_dir(project_dir)
    return ext.is_dir() and (ext / "package.json").is_file()


def extension_vsix_path(project_dir: Path, package_version: str) -> Path:
    """Path to the VSIX packaged for Dart package version *package_version*.

    The filename carries the EXTENSION version, the one inside the .vsix, never
    the package version: package 17.11.1 -> saropa-lints-17.11.19.vsix. This is
    the only place the name is built; pass the package version (the mapping is
    not idempotent). Nothing reads a version back out of the name -- use
    ``read_vsix_identity``.
    """
    ext_version = extension_version_for(package_version)
    return project_dir / f"saropa-lints-{ext_version}.vsix"


class VsixIdentity(NamedTuple):
    """What a packaged .vsix says about itself."""

    # Extension version (never the Dart package version); None if unreadable.
    version: str | None
    # True when the archive was packaged for the stores' pre-release channel.
    prerelease: bool


# vsce records --pre-release as this property in extension.vsixmanifest.
_VSIX_PRERELEASE_RE = re.compile(
    r'Id="Microsoft\.VisualStudio\.Code\.PreRelease"\s+Value="true"'
)


def read_vsix_identity(vsix_path: Path) -> VsixIdentity:
    """Read the extension version and pre-release channel from inside a .vsix.

    The archive, not its filename, is read: an extension version cannot be
    reliably inverted to a package version, carries no pre-release suffix, and
    older builds on disk are still named after the package version.
    """
    version: str | None = None
    prerelease = False
    try:
        with zipfile.ZipFile(vsix_path) as archive:
            names = set(archive.namelist())
            if "extension.vsixmanifest" in names:
                manifest = archive.read("extension.vsixmanifest").decode("utf-8")
                prerelease = bool(_VSIX_PRERELEASE_RE.search(manifest))
            if "extension/package.json" in names:
                data = json.loads(archive.read("extension/package.json"))
                found = data.get("version")
                version = found if isinstance(found, str) else None
    except (OSError, ValueError, zipfile.BadZipFile):
        # Unreadable metadata: the caller warns and skips store verification.
        pass
    return VsixIdentity(version, prerelease)


def copy_changelog_to_extension(project_dir: Path) -> bool:
    """Copy root CHANGELOG.md to extension/CHANGELOG.md for the .vsix (single source of truth).

    Returns True if copied, False if root CHANGELOG.md missing.
    """
    root_changelog = project_dir / "CHANGELOG.md"
    ext_changelog = _extension_dir(project_dir) / "CHANGELOG.md"
    if not root_changelog.is_file():
        return False
    ext_changelog.write_text(root_changelog.read_text(encoding="utf-8"), encoding="utf-8")
    return True


def copy_readme_to_extension(project_dir: Path) -> bool:
    """Copy root README.md to extension/README.md for the .vsix (single source of truth).

    The package and the extension are one product; the Marketplace listing
    renders the same README as pub.dev. extension/README.md is gitignored and
    regenerated here so the two listings cannot drift apart.

    Returns True if copied, False if root README.md missing.
    """
    root_readme = project_dir / "README.md"
    ext_readme = _extension_dir(project_dir) / "README.md"
    if not root_readme.is_file():
        return False
    ext_readme.write_text(root_readme.read_text(encoding="utf-8"), encoding="utf-8")
    return True


def set_extension_version(
    project_dir: Path, version: str, *, dry_run: bool = False,
) -> bool | str:
    """Set extension/package.json version from a pub.dev-style version string.

    Internally converts *version* via ``extension_version_for()`` so callers
    never need to remember the conversion. *version* must be the Dart package
    version, never an already-converted one (the mapping is not idempotent):
    same major.minor, patch = 10*P + slot (see ``extension_version_for``).

    When *dry_run* is True, the file is not modified — returns the converted
    version string that **would** be written (useful for preflight checks
    that need the expected version without side effects). Returns ``""``
    on error in dry-run mode.

    When *dry_run* is False (default), returns True if updated (or already
    matched), False on error.
    """
    from scripts.modules._utils import extension_version_for

    # Convert once here so every call site is safe by construction.
    # The early-return below avoids a needless file write when the version
    # already matches — cleaner git diffs on publish retries.
    ext_version = extension_version_for(version)

    # Dry-run: return what would be written without touching the file.
    if dry_run:
        pkg_path = _extension_dir(project_dir) / "package.json"
        return ext_version if pkg_path.exists() else ""

    pkg_path = _extension_dir(project_dir) / "package.json"
    if not pkg_path.exists():
        return False
    text = pkg_path.read_text(encoding="utf-8")
    # Skip the write if the file already has the correct version.
    existing = re.search(r'"version"\s*:\s*"([^"]*)"', text)
    if existing and existing.group(1) == ext_version:
        return True
    # Write the converted version into package.json.
    new_text, n = re.subn(
        r'"version"\s*:\s*"[^"]*"',
        f'"version": "{ext_version}"',
        text,
        count=1,
    )
    if n == 0:
        return False
    pkg_path.write_text(new_text, encoding="utf-8")
    return True


def _version_tuple(v: str) -> tuple[int, ...] | None:
    """Parse 'X.Y.Z' into ints, or None if not plain numeric semver."""
    parts = v.split(".")
    if len(parts) != 3 or not all(p.isdigit() for p in parts):
        return None
    return tuple(int(p) for p in parts)


def extension_version_sync_error(
    dart_version: str,
    package_json_version: str | None,
    marketplace_version: str | None,
) -> str | None:
    """Return an error message if the extension version is unsafe, else None.

    package.json must equal ``extension_version_for(dart_version)`` (same
    major.minor as the package, patch mapped), and must be strictly higher
    than the version already on the Marketplace (a version cannot be
    reused). A missing
    *marketplace_version* (lookup failed or never published) skips only
    the floor check.
    """
    from scripts.modules._utils import extension_version_for

    expected = extension_version_for(dart_version)
    if expected.rsplit(".", 1)[0] != dart_version.split("-", 1)[0].rsplit(".", 1)[0]:
        return (
            f"Expected extension version {expected} does not share "
            f"major.minor with the Dart package version {dart_version}."
        )
    if package_json_version != expected:
        return (
            f"extension/package.json version is {package_json_version}, but "
            f"the Dart package version {dart_version} requires {expected}. "
            "Extension and Dart package versions must share major.minor; "
            "only the patch is mapped."
        )
    if marketplace_version:
        new_t = _version_tuple(expected)
        live_t = _version_tuple(marketplace_version)
        if new_t and live_t and new_t <= live_t:
            return (
                f"Extension version {expected} is not higher than the "
                f"Marketplace-published {marketplace_version}; a version "
                "cannot be reused. Publish a higher Dart version."
            )
    return None


def _load_english_manifest() -> ModuleType:
    """Import extension/scripts/i18n/english_manifest.py by file path.

    That folder is not a package on sys.path. It is loaded from this checkout;
    the extension root to inspect is passed to its functions, so tests can
    point them at a fixture. Stdlib only: no MT engine or cache is imported.
    """
    path = (Path(__file__).resolve().parents[2]
            / "extension" / "scripts" / "i18n" / "english_manifest.py")
    spec = importlib.util.spec_from_file_location("english_manifest", path)
    if spec is None or spec.loader is None:
        raise ImportError(f"cannot load {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _english_copy_drift(ext_dir: Path) -> list[str]:
    """Names of out-of-sync English manifest copies; empty if undeterminable."""
    try:
        return _load_english_manifest().english_manifest_drift(ext_dir)
    # A broken manifest or locale list is a different failure: the verifier has
    # already printed it, so fall back to the plain prompt instead of crashing.
    except (ImportError, OSError, ValueError, KeyError, TypeError) as exc:
        print_warning(f"Could not check the English manifest copies: {exc}")
        return []


def _sync_english_copies(ext_dir: Path) -> None:
    """Copy package.nls.json over the drifted copies and name each file written."""
    try:
        written = _load_english_manifest().sync_english_manifests(ext_dir)
    # E.g. a locked or read-only file: report it and let the check run again.
    except (ImportError, OSError, ValueError, KeyError, TypeError) as exc:
        print_warning(f"Sync failed: {exc}")
        return
    for name in written:
        print_success(f"Wrote {name} (English copy)")


def _prompt_manifest_failure(ext_dir: Path, offer_sync: bool) -> bool:
    """Ask what to do after a failed manifest check; True means run it again.

    Sync is offered only when an English copy is out of sync and *offer_sync*
    is set. It is False for an already built .vsix: syncing would make the check
    pass on the checkout while the archive still ships the stale copy.
    Every prompt defaults to Abort, including in non-interactive mode, so
    unattended input cannot loop forever or rewrite files. No Ignore choice.
    """
    drifted = _english_copy_drift(ext_dir)
    can_sync = offer_sync and bool(drifted)
    if drifted and not offer_sync:
        print_warning(
            "English manifest copies are out of sync, and the .vsix is already "
            f"built. Run: {_load_english_manifest().SYNC_COMMAND} "
            "then repackage the .vsix (mode 6)."
        )
    prompt = ("  [S]ync English copies / [R]etry / [A]bort [s/r/A]: "
              if can_sync else "  Retry after fixing? [r/A]: ")
    try:
        raw = safe_input(prompt, "a").strip().lower()
    except (EOFError, KeyboardInterrupt):
        return False
    if can_sync and raw.startswith("s"):
        _sync_english_copies(ext_dir)
        # The verifier decides whether the sync fixed everything.
        return True
    return raw.startswith("r")


def check_manifest_nls_keys(project_dir: Path, *, offer_sync: bool = False) -> bool:
    """Blocking manifest key check; True when publishing may continue.

    Runs verify-manifest-nls-keys.mjs on its own because a broken manifest ships
    a literal %key% in the VS Code UI. It must not be folded into the locale
    catalog report below, which only warns. No "ignore" choice. *offer_sync*
    is for packaging, where rewriting the English copies still reaches the .vsix.
    """
    ext_dir = _extension_dir(project_dir)
    script = ext_dir / "scripts" / "verify-manifest-nls-keys.mjs"
    while True:
        # A missing script or node fails the check: skipping would pass silently.
        r = run_command(
            ["node", str(script)],
            ext_dir,
            "Check extension manifest NLS keys",
            allow_failure=True,
        )
        if r.returncode == 0:
            return True
        print_warning("Manifest NLS key check FAILED; the problems are listed above.")
        if not _prompt_manifest_failure(ext_dir, offer_sync):
            return False


def report_locale_catalog_findings(project_dir: Path) -> None:
    """Report problems in the committed locale catalogs; never blocks.

    Runs the same extension/scripts/i18n/catalog_gate.py as CI: committed files
    only, no MT cache, nothing translated. Report only by owner decision, so
    there is no prompt and no return value for a caller to act on. A checker
    that crashes, times out or cannot start is warned about and also passes.
    """
    ext_dir = _extension_dir(project_dir)
    gate = ext_dir / "scripts" / "i18n" / "catalog_gate.py"
    try:
        # allow_failure: a non-zero exit is a finding to print, not an error.
        r = run_command(
            [sys.executable, str(gate)],
            ext_dir,
            "Check committed locale catalogs (report only)",
            allow_failure=True,
            timeout=1800,
        )
    except Exception as exc:  # noqa: BLE001 - a broken checker must not block
        print_warning(f"Locale catalog check could not run: {exc!r}. Publishing continues.")
        return
    if r.returncode != 0:
        # The exit code also covers a crash or a missing script (output above).
        print_warning(
            f"Locale catalog check reported findings or did not finish (exit {r.returncode}); "
            "see the output above. Report only: publishing continues."
        )


def audit_extension_locales(project_dir: Path) -> bool | None:
    """Audit (never translate) extension locale coverage before packaging.

    Publish must not run any machine-translation job — that is an explicit,
    separate operation. This runs ``generate_locales.py --mode audit``, which
    reads the curated dictionaries + existing MT cache only (zero network calls),
    writes the gaps + low-quality report to file, and translates nothing. With
    ``--fail-on-missing`` it exits non-zero when any locale still has a gap, so the
    caller can prompt the operator instead of silently shipping English.

    Returns:
        True when the audit found no gaps, False when gaps remain (or the audit
        errored), None if ``generate_locales.py`` is not present (no extension i18n).
    """
    i18n_dir = _extension_dir(project_dir) / "scripts" / "i18n"
    gen = i18n_dir / "generate_locales.py"
    if not gen.is_file():
        return None
    # The audit reads dictionaries and the local MT cache; what actually ships is
    # reported separately by report_locale_catalog_findings.
    r = run_command(
        # --mode audit => no translation, no locale-file rewrite, just the report.
        # --fail-on-missing turns a residual gap into a non-zero exit so the caller
        # treats False as a gate failure and prompts rather than shipping English.
        # --fail-on-drift catches curated/cognate keys that drifted from en.json.
        # --check-cognates validates COGNATES entries (conflicts, redundancies).
        # No --fail-on-stale: stale dictionary entries are report-only, and the
        # catalog check already prints them.
        [sys.executable, str(gen), "--mode", "audit", "--fail-on-missing",
         "--fail-on-drift", "--check-cognates"],
        i18n_dir,
        "Audit extension locale coverage (no translation)",
        capture_output=True,
        allow_failure=True,
    )
    if r.returncode != 0:
        if r.stderr:
            print_warning(r.stderr.strip())
        if r.stdout:
            print_warning(r.stdout.strip())
        return False
    # Success path: --fail-on-missing returned 0, so every locale is fully
    # covered. The full per-locale table + coverage matrix is pure noise on a
    # clean audit; echoing all ~80 lines buries the result. Surface only the
    # one-line confirmation and the report path so the operator can open it if
    # they want detail. (Gaps/low-quality lines only appear on the failure
    # branch above, where they ARE shown as warnings.)
    if r.stdout:
        for line in r.stdout.splitlines():
            stripped = line.strip()
            if "fully translated" in stripped or stripped.endswith(
                "_i18n_translation_audit.md"
            ):
                print_info(f"  {stripped}")
    return True


def _prompt_locale_coverage_failure() -> str:
    """Ask user what to do after the locale coverage AUDIT found gaps.

    Returns 'ignore' | 'retry' | 'abort'. Default (empty input) is Retry — the
    typical recovery is to close gaps (edit dictionaries.py, or run the translator
    separately — publish never translates) and re-audit without aborting the whole
    publish. Ctrl+C / EOF falls through to Abort so the user can always bail hard.
    """
    print_warning("Extension locale coverage AUDIT found gaps. Choose an action:")
    print_colored("  [R]etry the audit (after closing gaps; publish does not translate)  [default]", Color.CYAN)
    print_colored("  [I]gnore and continue (ship with missing translations)", Color.CYAN)
    print_colored("  [A]bort (stop publish)", Color.CYAN)
    try:
        raw = safe_input("  Choice [R/i/a]: ").strip().lower() or "r"
        if raw.startswith("i"):
            return "ignore"
        if raw.startswith("a"):
            return "abort"
        return "retry"
    except (EOFError, KeyboardInterrupt):
        return "abort"


def regenerate_rule_catalog(project_dir: Path) -> bool:
    """Regenerate the bundled rule-metadata catalog the extension ships.

    The extension bundles ``extension/media/rules_catalog.json`` (rule name ->
    type/status/security metadata) so the live-diagnostics path can drive the
    Issues-panel metadata filters and hotspot review without a stale export. The
    catalog is byte-derived from the rule definitions, so it must be regenerated
    at package time — otherwise a rule added or retuned since the last manual run
    would ship a stale catalog and the filters would mis-bucket it. Mirrors the
    locale coverage gate's "regenerate generated assets before packaging" role.

    Non-fatal: a generation failure prints a warning and lets the (committed)
    catalog ship, rather than aborting the whole publish over a tooling hiccup.
    """
    r = run_command(
        ["dart", "run", "saropa_lints:generate_rule_catalog"],
        project_dir,
        "Regenerate rule catalog",
        capture_output=True,
        allow_failure=True,
    )
    if r.returncode != 0:
        print_warning(
            "Could not regenerate rules_catalog.json — shipping the committed "
            "catalog. Run `dart run saropa_lints:generate_rule_catalog` manually."
        )
        if r.stderr:
            print_warning(r.stderr.strip())
        return False
    return True


def run_extension_compile(project_dir: Path) -> bool:
    """Run npm run compile in extension directory. Returns True on success."""
    ext_dir = _extension_dir(project_dir)
    r = run_command(
        ["npm", "run", "compile"],
        ext_dir,
        "Compile extension",
        capture_output=True,
        allow_failure=True,
    )
    if r.returncode != 0:
        if r.stderr:
            print_error(r.stderr.strip())
        if r.stdout:
            print_error(r.stdout.strip())
        _mark_manual_upload("openvsx")
        return False
    return True


def vsce_package_cmd(project_dir: Path, version: str) -> list[str]:
    """Delete stale .vsix files and return the vsce command for *version*.

    Shared by the sequential and parallel packaging paths. Stale files go first
    so a later glob cannot return an old version. Each removal is printed: one of
    them may be a file the operator was keeping.
    """
    for old_vsix in project_dir.glob("*.vsix"):
        old_vsix.unlink()
        print_info(f"Deleted old package before packaging: {old_vsix}")
    package_cmd = ["npx", "--yes", "@vscode/vsce", "package", "--no-dependencies",
                   "--out", str(extension_vsix_path(project_dir, version))]
    if is_prerelease_version(version):
        # vsce rejects a prerelease-suffixed version unless --pre-release
        # is passed — without it, packaging a "1.2.3-beta.1" version fails.
        package_cmd.append("--pre-release")
    return package_cmd


# Everything the .vsix is allowed to contain. An allowlist, not a deny list: a
# new build or test output folder then fails the publish instead of shipping
# until someone notices (out-test/ and out-ux/ once made up most of the package).
_VSIX_ALLOWED_ENTRIES = re.compile(
    r"\[Content_Types\]\.xml"
    r"|extension\.vsixmanifest"
    # vsce lower-cases readme/changelog inside the archive.
    r"|extension/(?i:readme\.md|changelog\.md|license(\.txt|\.md)?)"
    r"|extension/package(\.nls(\.[a-z]+(-[a-z]+)?)?)?\.json"
    r"|extension/(icon[^/]*\.png|sidebar-icon\.svg)"
    r"|extension/dist/[^/]+\.js"
    r"|extension/media/.+"
)


def unexpected_vsix_entries(vsix_path: Path) -> list[str]:
    """Return the archive entries of *vsix_path* that must not ship."""
    with zipfile.ZipFile(vsix_path) as archive:
        names = archive.namelist()
    return sorted(n for n in names if not _VSIX_ALLOWED_ENTRIES.fullmatch(n))


def check_vsix_contents(vsix_path: Path) -> bool:
    """Reject a packaged .vsix that carries files outside the allowlist.

    A rejected archive is deleted: later publish steps treat the file's mere
    presence as a successful package and would upload it.
    """
    extra = unexpected_vsix_entries(vsix_path)
    if not extra:
        return True
    print_error(f"{vsix_path.name} contains {len(extra)} unexpected file(s):")
    # Cap the listing; a leaked output folder can hold a thousand entries.
    for name in extra[:20]:
        print_error(f"  {name}")
    print_error("Exclude them in extension/.vscodeignore, then package again.")
    vsix_path.unlink()
    print_error(f"Deleted the rejected package: {vsix_path}")
    return False


def existing_vsix_problem(vsix_path: Path) -> str | None:
    """Why an already-built .vsix must not be published, or None when it may.

    Same allowlist as a fresh package, but the file is never deleted: it was on
    disk before this run, so removing it is the operator's decision.
    """
    try:
        extra = unexpected_vsix_entries(vsix_path)
    except (OSError, zipfile.BadZipFile) as exc:
        # An archive that cannot be listed cannot be verified.
        return f"{vsix_path.name} could not be read as a .vsix ({exc})."
    if not extra:
        return None
    # Capped like check_vsix_contents; a leaked folder can hold a thousand files.
    listing = "".join(f"\n  {name}" for name in extra[:20])
    return f"{vsix_path.name} contains {len(extra)} unexpected file(s):{listing}"


def run_extension_package(project_dir: Path, version: str) -> Path | None:
    """Package .vsix with vsce. Returns path to .vsix or None on failure.

    vsce_package_cmd removes stale .vsix files first so the glob cannot return
    an old version (root cause of 9.1.0/9.2.0 never reaching the Marketplace).
    """
    ext_dir = _extension_dir(project_dir)
    out_path = extension_vsix_path(project_dir, version)
    r = run_command(
        vsce_package_cmd(project_dir, version),
        ext_dir,
        "Package .vsix",
        capture_output=True,
        allow_failure=True,
    )
    if r.returncode != 0:
        if r.stderr:
            print_error(r.stderr.strip())
        if r.stdout:
            print_error(r.stdout.strip())
        return None

    vsix = out_path if out_path.is_file() else next(project_dir.glob("*.vsix"), None)
    # vsce succeeding says nothing about what it packed; check the listing.
    if vsix and not check_vsix_contents(vsix):
        return None
    return vsix


def install_extension(vsix_path: Path) -> bool:
    """Install .vsix into VS Code locally. Returns True on success."""
    r = run_command(
        ["code", "--install-extension", str(vsix_path)],
        vsix_path.parent,
        "Install extension locally",
        capture_output=True,
        allow_failure=True,
    )
    if r.returncode != 0:
        if r.stderr:
            print_error(r.stderr.strip())
        if r.stdout:
            print_error(r.stdout.strip())
        return False
    print_success(f"Installed {vsix_path.name} locally")
    return True


def _prompt_for_vsce_pat() -> str:
    """Prompt user for VSCE_PAT when not set. Returns token or empty string to skip.

    Mirrors _prompt_for_ovsx_pat. Without this, a missing/expired Marketplace
    token made `vsce publish` fail with an opaque error (under capture_output it
    cannot fall back to vsce's own interactive prompt), and the caller could only
    print a generic "PAT expired or missing scope?" guess.
    """
    print_warning("VSCE_PAT environment variable not set.")
    print_info("The VS Code Marketplace requires a Personal Access Token (PAT) to publish.")
    print_info("Create one in Azure DevOps (the Marketplace uses Azure DevOps for auth):")
    print_info("  1. Sign in at https://dev.azure.com with the account that owns the Saropa publisher.")
    print_info("  2. User settings (top-right avatar) -> Personal Access Tokens -> New Token.")
    print_info("  3. Organization: All accessible organizations. Scopes: Marketplace -> Manage.")
    print_info("  4. Create, then copy the token (it is shown only once).")
    print_info(f"  Publisher page: {MARKETPLACE_MANAGE_URL}")
    print()
    # Show platform-specific instructions for setting it permanently
    is_windows = platform.system() == "Windows"
    if is_windows:
        print_colored(
            "  To set permanently (PowerShell):",
            Color.DIM,
        )
        print_colored(
            '    [Environment]::SetEnvironmentVariable("VSCE_PAT", "your-token", "User")',
            Color.WHITE,
        )
        print_colored(
            "  Or for current session only:",
            Color.DIM,
        )
        print_colored(
            '    $env:VSCE_PAT = "your-token"',
            Color.WHITE,
        )
    else:
        print_colored(
            "  To set permanently, add to ~/.bashrc or ~/.zshrc:",
            Color.DIM,
        )
        print_colored(
            '    export VSCE_PAT="your-token"',
            Color.WHITE,
        )
    print()
    token = input("  Paste your Marketplace PAT now (or press Enter to skip): ").strip()
    if token:
        # Set for this process so vsce (which reads VSCE_PAT) picks it up.
        os.environ["VSCE_PAT"] = token
    return token


def _read_extension_publisher(project_dir: Path) -> str:
    """Return the `publisher` id from extension/package.json (e.g. "saropa").

    vsce authenticates per-publisher; the stored-credential check below needs
    the exact publisher id, which is distinct from the package `name`.
    """
    pkg = _extension_dir(project_dir) / "package.json"
    try:
        data = json.loads(pkg.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return ""
    publisher = data.get("publisher", "")
    return publisher if isinstance(publisher, str) else ""


def _has_stored_vsce_credential(publisher: str) -> bool:
    """Return True if vsce already holds a valid login for *publisher*.

    vsce authenticates from EITHER the VSCE_PAT env var OR a stored
    `vsce login` credential (a PAT or a Microsoft Entra browser login — vsce 3.x
    needs no PAT). `verify-pat` is read-only — it checks the stored
    credential without publishing — so we can tell whether a publish will
    succeed before attempting it. Without this fallback the script skipped
    every Marketplace publish on a machine that authenticates via `vsce login`
    (the sibling saropa_workspace publish script, which calls `vsce publish`
    directly, succeeds that way), silently leaving the Marketplace a version
    behind while Open VSX advanced.
    """
    if not publisher:
        return False
    # verify-pat queries the gallery; it does not package, so cwd is irrelevant.
    r = run_command(
        ["npx", "--yes", "@vscode/vsce", "verify-pat", publisher],
        Path.cwd(),
        "Check stored VS Code Marketplace credential",
        capture_output=True,
        allow_failure=True,
    )
    return r.returncode == 0


def publish_extension_to_marketplace(
    project_dir: Path, vsix_path: Path, *, prerelease: bool
) -> bool:
    """Publish .vsix to VS Code Marketplace via vsce. Returns True on success or skip."""
    # vsce authenticates from the VSCE_PAT env var OR a stored `vsce login`
    # credential. Prefer the env var, but when it is absent fall through to a
    # stored credential rather than skipping — skipping on an empty env var
    # (while vsce was logged in) is exactly what left the Marketplace behind.
    vsce_pat = os.environ.get("VSCE_PAT", "").strip()
    if not vsce_pat:
        publisher = _read_extension_publisher(project_dir)
        if _has_stored_vsce_credential(publisher):
            print_info(
                f"VSCE_PAT not set; using the stored vsce login for '{publisher}'."
            )
        else:
            vsce_pat = _prompt_for_vsce_pat()
            if not vsce_pat:
                print_info("Skipping VS Code Marketplace publish.")
                _mark_manual_upload("marketplace")
                return True
    ext_dir = _extension_dir(project_dir)
    publish_cmd = [
        "npx",
        "--yes",
        "@vscode/vsce",
        "publish",
        "--packagePath",
        str(vsix_path),
    ]
    # A pre-release package must be uploaded to the pre-release channel.
    if prerelease:
        publish_cmd.append("--pre-release")
    r = run_command(
        publish_cmd,
        ext_dir,
        "Publish to VS Code Marketplace",
        capture_output=True,
        allow_failure=True,
    )
    if r.returncode != 0:
        if r.stderr:
            print_error(r.stderr.strip())
        if r.stdout:
            print_error(r.stdout.strip())
        # Guide the user to the management page and manual upload
        print_warning(
            "Marketplace publish failed (PAT expired or missing scope?)."
        )
        print_info(f"  Manage: {MARKETPLACE_MANAGE_URL}")
        print_info(
            f"  You can also upload the .vsix manually: {vsix_path.name}"
        )
        _mark_manual_upload("marketplace")
        return False
    return True


def _prompt_for_ovsx_pat() -> str:
    """Prompt user for OVSX_PAT when not set. Returns token or empty string to skip."""
    print_warning("OVSX_PAT environment variable not set.")
    print_info("Open VSX requires a Personal Access Token (PAT) to publish.")
    print_info("Get one at: https://open-vsx.org/user-settings/tokens")
    print()
    # Show platform-specific instructions for setting it permanently
    is_windows = platform.system() == "Windows"
    if is_windows:
        print_colored(
            "  To set permanently (PowerShell):",
            Color.DIM,
        )
        print_colored(
            '    [Environment]::SetEnvironmentVariable("OVSX_PAT", "your-token", "User")',
            Color.WHITE,
        )
        print_colored(
            "  Or for current session only:",
            Color.DIM,
        )
        print_colored(
            '    $env:OVSX_PAT = "your-token"',
            Color.WHITE,
        )
    else:
        print_colored(
            "  To set permanently, add to ~/.bashrc or ~/.zshrc:",
            Color.DIM,
        )
        print_colored(
            '    export OVSX_PAT="your-token"',
            Color.WHITE,
        )
    print()
    token = input("  Paste your Open VSX PAT now (or press Enter to skip): ").strip()
    if token:
        # Set for this process so subsequent calls work without re-prompting
        os.environ["OVSX_PAT"] = token
    return token


def publish_extension_to_ovsx(
    project_dir: Path, vsix_path: Path, *, prerelease: bool
) -> bool:
    """Publish .vsix to Open VSX. Prompts for PAT if not set. Returns True on success or skip."""
    ovsx_pat = os.environ.get("OVSX_PAT", "").strip()
    if not ovsx_pat:
        ovsx_pat = _prompt_for_ovsx_pat()
        if not ovsx_pat:
            print_info("Skipping Open VSX publish.")
            _mark_manual_upload("openvsx")
            return True
    ext_dir = _extension_dir(project_dir)
    ovsx_cmd = ["npx", "--yes", "ovsx", "publish", str(vsix_path), "-p", ovsx_pat]
    # Same channel routing as the Marketplace upload.
    if prerelease:
        ovsx_cmd.append("--pre-release")
    r = run_command(
        ovsx_cmd,
        ext_dir,
        "Publish to Open VSX",
        capture_output=True,
        allow_failure=True,
    )
    if r.returncode != 0:
        if r.stderr:
            print_error(r.stderr.strip())
        if r.stdout:
            print_error(r.stdout.strip())
        return False
    return True


def prepare_extension_package(project_dir: Path, version: str) -> bool:
    """Run the locale checks and write the files the .vsix needs.

    Everything here rewrites files or may prompt, so it runs on its own before
    any build step. Returns False if the developer aborts at the manifest key
    check or the coverage audit; the locale catalog report never causes False.

    *version* is the pub.dev-style version and may carry a prerelease
    suffix (e.g. "1.2.3-beta.1"). The .vsix filename and package.json's
    "version" field both use the converted extension version;
    set_extension_version() converts internally — vsce hard-rejects a hyphenated
    version string there even when --pre-release is passed, and successive
    beta iterations need distinct PATCH values or they collide at the
    Marketplace (see extension_version_for's docstring).
    """
    # First, so an abort leaves package.json, changelog and README untouched.
    # Sync may be offered here because the .vsix is built after this check.
    if not check_manifest_nls_keys(project_dir, offer_sync=True):
        return False
    # Warnings only, so there is no result to check.
    report_locale_catalog_findings(project_dir)
    if not set_extension_version(project_dir, version):
        print_warning("Could not set extension version in package.json")
    if not copy_changelog_to_extension(project_dir):
        print_warning("Root CHANGELOG.md not found; extension .vsix will have no changelog.")
    if not copy_readme_to_extension(project_dir):
        print_warning("Root README.md not found; extension .vsix will have no README.")
    # Coverage gate: publish AUDITS locale coverage but never translates — a
    # translation run is an explicit, separate operation. The audit runs with
    # --fail-on-missing, so a non-zero exit means at least one locale still has
    # untranslated strings (or the i18n scripts errored). On failure, prompt
    # Retry / Ignore / Abort instead of hard-aborting — Retry re-audits after the
    # user closes gaps (dictionaries.py edit or a separate translation run),
    # Ignore ships despite gaps when intentional, Abort stops the publish.
    while True:
        audit = audit_extension_locales(project_dir)
        if audit is True:
            print_success("Extension locale audit clean — no missing translations.")
            return True
        if audit is None:
            # No i18n scripts present; nothing to gate.
            return True
        choice = _prompt_locale_coverage_failure()
        if choice == "retry":
            print_info("Re-running extension locale audit...")
            continue
        if choice == "ignore":
            print_warning(
                "Continuing with missing extension translations — bundle will ship "
                "with some English passthroughs."
            )
            return True
        print_error("Publish aborted at extension locale coverage gate.")
        return False


def package_extension(project_dir: Path, version: str) -> Path | None:
    """Sync version, copy root changelog + readme, compile, and package .vsix. Returns path to .vsix or None."""
    if not prepare_extension_package(project_dir, version):
        return None
    # Keep the bundled rule-metadata catalog current with the rule definitions
    # before compiling it into the .vsix (non-fatal — ships the committed catalog
    # on failure).
    regenerate_rule_catalog(project_dir)
    if not run_extension_compile(project_dir):
        return None
    vsix = run_extension_package(project_dir, version)
    if vsix:
        size_kb = vsix.stat().st_size / 1024
        if size_kb >= 1024:
            size_str = f"{size_kb / 1024:.1f} MB"
        else:
            size_str = f"{size_kb:.0f} KB"
        print_success(f"Packaged: {vsix} ({size_str})")
    return vsix


def publish_extension(
    project_dir: Path, vsix_path: Path, *, prerelease: bool
) -> bool:
    """Publish to the VS Code Marketplace, then to Open VSX.

    Open VSX is always attempted after the Marketplace step. A failed
    Marketplace upload (expired vsce token, etc.) no longer blocks
    `npx ovsx publish`, so the registry at open-vsx.org can still receive
    the .vsix when OVSX_PAT is valid.

    *prerelease* routes the upload to each store's pre-release channel via
    --pre-release. It is a flag, not a version string, because an extension
    version carries no suffix to detect it from.

    Returns True when Marketplace succeeded and Open VSX either published
    or was skipped (user declined a PAT). Returns False if either required
    publish step failed.

    Every store upload goes through here, so the content allowlist runs here:
    a file can reach this point without having been packaged by this run.
    """
    problem = existing_vsix_problem(vsix_path)
    if problem:
        print_error(f"{problem}\nNothing was uploaded. The file was left in place.")
        return False
    marketplace_ok = publish_extension_to_marketplace(
        project_dir, vsix_path, prerelease=prerelease
    )
    if marketplace_ok:
        print_info(f"  Manage: {MARKETPLACE_MANAGE_URL}")
    else:
        print_warning(
            "VS Code Marketplace publish failed — still attempting Open VSX."
        )
    ovsx_ok = publish_extension_to_ovsx(
        project_dir, vsix_path, prerelease=prerelease
    )
    _print_manual_upload_help(vsix_path)
    return marketplace_ok and ovsx_ok


# =============================================================================
# EXTENSION IDENTITY AND STORE VERIFICATION
# =============================================================================


def get_extension_identity(project_dir: Path) -> tuple[str, str]:
    """Read publisher and name from extension/package.json.

    Returns:
        (publisher, name) or ('', '') if unavailable.
    """
    pkg_json = project_dir / "extension" / "package.json"
    if not pkg_json.is_file():
        return ("", "")
    try:
        data = json.loads(pkg_json.read_text(encoding="utf-8"))
        return (data.get("publisher", ""), data.get("name", ""))
    except (json.JSONDecodeError, OSError):
        return ("", "")


def _fetch_marketplace_latest_version(item_name: str) -> str | None:
    """Return latest Marketplace version for publisher.extension, or None on lookup failure."""
    url = (
        "https://marketplace.visualstudio.com/_apis/public/gallery/extensionquery"
    )
    payload = {
        "filters": [
            {
                "criteria": [{"filterType": 7, "value": item_name}],
                "pageNumber": 1,
                "pageSize": 1,
                "sortBy": 0,
                "sortOrder": 0,
            }
        ],
        "assetTypes": [],
        "flags": 103,
    }
    body = json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(
        url,
        data=body,
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json;api-version=7.2-preview.1",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            data = json.loads(response.read().decode("utf-8"))
        results = data.get("results", [])
        if not results:
            return None
        extensions = results[0].get("extensions", [])
        if not extensions:
            return None
        versions = extensions[0].get("versions", [])
        if not versions:
            return None
        return versions[0].get("version")
    except (
        OSError,
        ValueError,
        KeyError,
        TypeError,
    ):
        return None


def _fetch_open_vsx_latest_version(
    publisher: str, extension_name: str,
) -> str | None:
    """Return latest Open VSX version, or None on lookup failure."""
    url = f"https://open-vsx.org/api/{publisher}/{extension_name}"
    try:
        with urllib.request.urlopen(url, timeout=15) as response:
            data = json.loads(response.read().decode("utf-8"))
        version = data.get("version")
        return version if isinstance(version, str) else None
    except (
        OSError,
        ValueError,
        KeyError,
        TypeError,
    ):
        return None


def verify_extension_store_publication(
    publisher: str,
    extension_name: str,
    expected_version: str,
    vsix_path: Path | None = None,
    interval_seconds: int = 30,
    timeout_seconds: int = 600,
) -> StorePublicationResult:
    """Poll Marketplace and Open VSX until both report expected version or timeout.

    Polls every *interval_seconds* for up to *timeout_seconds*. Returns a
    StorePublicationResult with per-store booleans so the caller can warn
    specifically about a Marketplace failure (the common case: a silent
    vsce publish that returned 0 but never actually propagated the new
    version because the PAT was expired or lacked scope).

    On failure, prints the MARKETPLACE_MANAGE_URL and manual-upload guidance
    so the user can open the page and drop the .vsix in themselves.
    """
    print_header("FINAL STEP: STORE PUBLICATION VERIFICATION")
    print_info(
        "Checking Marketplace and Open VSX every "
        f"{interval_seconds}s for up to {timeout_seconds // 60} minutes..."
    )
    item_name = f"{publisher}.{extension_name}"
    attempts = (timeout_seconds // interval_seconds) + 1

    # Track the most recent values we observed so the final summary can
    # report which version each store reported (or "unavailable" if the
    # API call failed entirely). Also track per-store success so we can
    # stop re-checking a store once it has propagated.
    last_marketplace = "unknown"
    last_openvsx = "unknown"
    marketplace_ok = False
    open_vsx_ok = False

    for attempt in range(1, attempts + 1):
        # Only re-query a store that hasn't yet reported the expected
        # version. Once it's confirmed we leave its last-seen value alone.
        if not marketplace_ok:
            marketplace_version = _fetch_marketplace_latest_version(item_name)
            last_marketplace = marketplace_version or "unavailable"
            marketplace_ok = marketplace_version == expected_version
        if not open_vsx_ok:
            open_vsx_version = _fetch_open_vsx_latest_version(
                publisher, extension_name,
            )
            last_openvsx = open_vsx_version or "unavailable"
            open_vsx_ok = open_vsx_version == expected_version

        if marketplace_ok and open_vsx_ok:
            print_success(
                f"Store propagation complete: Marketplace={last_marketplace}, "
                f"Open VSX={last_openvsx}"
            )
            return StorePublicationResult(
                marketplace_ok=True, open_vsx_ok=True,
            )

        print_info(
            f"Attempt {attempt}/{attempts}: Marketplace={last_marketplace}, "
            f"Open VSX={last_openvsx}"
        )
        if attempt < attempts:
            time.sleep(interval_seconds)

    # Timed out — emit per-store warnings so the user knows exactly which
    # store needs manual intervention. Marketplace failure is the loud one
    # because we've seen vsce return success while the Marketplace silently
    # drops the upload (expired PAT, missing "Marketplace > Manage" scope).
    if not marketplace_ok:
        print_warning(
            f"VS Code Marketplace still shows {last_marketplace} "
            f"(expected {expected_version}). The publish did not propagate."
        )
        print_info(
            f"  Open {MARKETPLACE_MANAGE_URL} and upload the .vsix manually."
        )
        if vsix_path and vsix_path.is_file():
            print_info(f"  File to upload: {vsix_path}")
    else:
        print_success(f"Marketplace OK: {last_marketplace}")

    if not open_vsx_ok:
        print_warning(
            f"Open VSX still shows {last_openvsx} "
            f"(expected {expected_version})."
        )
        print_info(
            f"  Manage: https://open-vsx.org/user-settings/extensions"
        )
    else:
        print_success(f"Open VSX OK: {last_openvsx}")

    return StorePublicationResult(
        marketplace_ok=marketplace_ok, open_vsx_ok=open_vsx_ok,
    )
