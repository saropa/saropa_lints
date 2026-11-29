"""
Keep advertised rule counts in step with the code at publish time.

The single sources of truth are ``count_rules()`` (total) and
``lib/src/tiers.dart`` (per tier). Everything here rewrites a figure that is
written down somewhere else.

Three display styles exist, each with its own rule:

- exact (``2373``): README badge and prose, pubspec description, walkthrough.
- rounded claim (``2350+``): marketing prose and the GitHub About text, floored
  to a multiple of 50 so it never overstates and rarely changes.
- tier (``~1900``): cumulative per-tier figures in guides and config comments.

Not covered: extension manifest / locale catalogs (changing them needs a
translation run) and historical changelog entries.

Version:   1.0
Author:    Saropa
Copyright: (c) 2026 Saropa
"""

from __future__ import annotations

import json
import re
import shutil
from pathlib import Path

from scripts.modules._utils import print_success, print_warning, safe_run

# (file, pattern) pairs holding the exact total. Group 1 is the text before the
# number, so only the number is replaced. Every pair MUST match: a miss means
# the file was reworded and the sync would otherwise silently stop covering it.
_EXACT_TARGETS: tuple[tuple[str, str], ...] = (
    ("README.md", r"(badge/saropa_lints-)\d+(?=-)"),
    ("README.md", r"(provides \*\*)[\d,]+(?=\*\* lint rules)"),
    ("pubspec.yaml", r"(?m)^(  )\d+(?= custom lint rules)"),
    ("extension/media/walkthrough-about-saropa.md", r"()\b\d+(?= custom lint rules)"),
)

# Files whose "NNNN+" claims refer to saropa_lints. Competitor totals in these
# files carry no "+", so they are never matched.
_CLAIM_GLOBS: tuple[str, ...] = (
    "README.md",
    "CONTRIBUTING.md",
    "PROFESSIONAL_SERVICES.md",
    "doc/faq.md",
    "doc/guides/**/*.md",
)
_CLAIM_RE = re.compile(
    r"\b\d,?\d{3}\+(?= (?:(?:custom |advanced )?(?:lint )?rules|more\b|additional\b))"
)

_TIERS = ("essential", "recommended", "professional", "comprehensive", "pedantic")
_NAMES = "|".join(_TIERS)

# (glob, pattern). Named groups: ``tier`` picks the figure, ``num`` is replaced.
_TIER_TARGETS: tuple[tuple[str, str], ...] = (
    (
        "doc/guides/**/*.md",
        rf"(?:\*\*|`)(?P<tier>(?i:{_NAMES}))(?:\*\*|`) \((?P<num>~?[\d,]+\+?) rules",
    ),
    ("lib/tiers/*.yaml", rf"Saropa Lints - (?P<tier>(?i:{_NAMES})) Tier \((?P<num>~\d+)"),
    ("example/analysis_options_template.yaml", rf"#   - (?P<tier>{_NAMES}) +: (?P<num>~\d+)"),
    # The self-check config runs every tiered rule, i.e. the pedantic total.
    ("self_check/README.md", r"runs all (?P<num>~\d+) rules"),
)

# Only the number inside the GitHub About text is touched.
_ABOUT_RE = re.compile(r"\b\d,?\d{3}\+(?=[^.]*\brules)")


def claim_figure(count: int) -> int:
    """Floor *count* to a multiple of 50 for ``NNNN+`` claims (2373 -> 2350)."""
    return count // 50 * 50


def round_tier_count(count: int) -> int:
    """Round a tier total for ``~`` display: nearest 100 from 1000, else 50."""
    step = 100 if count >= 1000 else 50
    return round(count / step) * step


def _like(old: str, value: int) -> str:
    """Format *value* with a thousands separator only if *old* had one."""
    return f"{value:,}" if "," in old else str(value)


def _cumulative_tier_counts(project_dir: Path) -> dict[str, int]:
    """Rounded cumulative counts per tier, or empty if tiers.dart is unusable."""
    from scripts.modules._audit_checks import get_tier_stats

    tiers_path = project_dir / "lib" / "src" / "tiers.dart"
    if not tiers_path.exists():
        return {}
    counts = get_tier_stats(tiers_path).counts
    totals: dict[str, int] = {}
    running = 0
    # tiers.dart stores exclusive sets; each tier includes all earlier ones.
    for tier in _TIERS:
        if tier not in counts:
            return {}
        running += counts[tier]
        totals[tier] = round_tier_count(running)
    return totals


class _Files:
    """In-memory edits, so several patterns can rewrite one file safely."""

    def __init__(self, root: Path) -> None:
        self.root = root
        self.original: dict[Path, str] = {}
        self.current: dict[Path, str] = {}

    def paths(self, glob: str) -> list[Path]:
        """Existing files matching *glob* under the project root."""
        return sorted(p for p in self.root.glob(glob) if p.is_file())

    def sub(self, path: Path, pattern: str | re.Pattern[str], repl) -> int:
        """Apply a replacement and return how many places matched."""
        if path not in self.current:
            # newline="" preserves CRLF/LF so a sync never rewrites line endings.
            with path.open(encoding="utf-8", newline="") as handle:
                self.original[path] = self.current[path] = handle.read()
        self.current[path], hits = re.subn(pattern, repl, self.current[path])
        return hits

    def save(self) -> list[str]:
        """Write changed files and return their project-relative names."""
        changed = [p for p, text in self.current.items() if text != self.original[p]]
        for path in changed:
            with path.open("w", encoding="utf-8", newline="") as handle:
                handle.write(self.current[path])
        return [p.relative_to(self.root).as_posix() for p in changed]


def _sync_exact(files: _Files, rule_count: int) -> list[str]:
    """Rewrite exact totals; return a description of each target that missed."""
    missed: list[str] = []
    for name, pattern in _EXACT_TARGETS:
        paths = files.paths(name)

        def repl(m: re.Match[str]) -> str:
            return m.group(1) + _like(m.group(0)[len(m.group(1)):], rule_count)

        if not paths or not files.sub(paths[0], pattern, repl):
            missed.append(f"{name}: exact count /{pattern}/")
    return missed


def _sync_tiers(files: _Files, totals: dict[str, int]) -> list[str]:
    """Rewrite per-tier figures; return a description of each target that missed."""
    if not totals:
        return ["lib/src/tiers.dart: tier counts unreadable"]

    def repl(m: re.Match[str]) -> str:
        # The self-check pattern has no tier group: it means "everything".
        tier = (m.groupdict().get("tier") or "pedantic").lower()
        start, end = (i - m.start() for i in m.span("num"))
        number = "~" + _like(m.group("num"), totals[tier])
        return m.group(0)[:start] + number + m.group(0)[end:]

    missed: list[str] = []
    for glob, pattern in _TIER_TARGETS:
        if not sum(files.sub(p, pattern, repl) for p in files.paths(glob)):
            missed.append(f"{glob}: tier counts")
    return missed


def _sync_claims(files: _Files, rule_count: int) -> list[str]:
    """Rewrite ``NNNN+`` claims; return a description of each glob that missed."""
    figure = claim_figure(rule_count)

    def repl(m: re.Match[str]) -> str:
        return _like(m.group(0), figure) + "+"

    missed: list[str] = []
    for glob in _CLAIM_GLOBS:
        if not sum(files.sub(p, _CLAIM_RE, repl) for p in files.paths(glob)):
            missed.append(f"{glob}: no NNNN+ claim")
    return missed


def sync_rule_counts(project_dir: Path, rule_count: int) -> bool:
    """Sync every advertised rule count with the code.

    Returns:
        False if any expected place was not found (each one is warned about);
        matched places are still updated.
    """
    if rule_count <= 0:
        # Writing "0 rules" everywhere would be worse than leaving stale text.
        print_warning("Rule count is 0 - rule count sync skipped")
        return False

    files = _Files(project_dir)
    missed = _sync_exact(files, rule_count)
    # Tiers run before claims: a stale "(1450+ rules)" tier cell must become a
    # tier figure, not the total.
    missed += _sync_tiers(files, _cumulative_tier_counts(project_dir))
    missed += _sync_claims(files, rule_count)

    changed = files.save()
    if changed:
        print_success(f"Rule counts updated in: {', '.join(changed)}")
    for item in missed:
        print_warning(f"Rule count sync matched nothing - {item}")
    if not missed and not changed:
        print_success(f"Rule counts already up to date ({rule_count} rules)")
    return not missed


def _gh(project_dir: Path, *args: str):
    """Run gh without a shell: the About text holds ``&``, which cmd mangles."""
    return safe_run(
        [shutil.which("gh") or "gh", *args],
        cwd=project_dir,
        capture_output=True,
        text=True,
        encoding="utf-8",
        timeout=60,
    )


def sync_github_about(project_dir: Path, rule_count: int) -> bool:
    """Update the ``NNNN+`` figure in the GitHub About description.

    Never raises: it runs after the package is already published, so a failure
    is only warned about. Callers must not invoke it in a dry run.

    Returns:
        True if the description is correct on exit.
    """
    manual = "update the GitHub About text manually"
    if rule_count <= 0:
        print_warning(f"Rule count is 0 - {manual}")
        return False
    try:
        view = _gh(project_dir, "repo", "view", "--json", "description")
        if view.returncode != 0:
            print_warning(f"gh repo view failed: {view.stderr.strip()} - {manual}")
            return False
        old = json.loads(view.stdout).get("description") or ""
        match = _ABOUT_RE.search(old)
        if not match:
            print_warning(f"No 'NNNN+ ... rules' in GitHub About - {manual}")
            return False
        figure = _like(match.group(0), claim_figure(rule_count)) + "+"
        if figure == match.group(0):
            print_success(f"GitHub About already says {figure}")
            return True
        new = old[: match.start()] + figure + old[match.end() :]
        edit = _gh(project_dir, "repo", "edit", "--description", new)
        if edit.returncode != 0:
            print_warning(f"gh repo edit failed: {edit.stderr.strip()} - {manual}")
            return False
    except Exception as exc:  # gh missing, timeout, bad JSON
        print_warning(f"GitHub About update failed: {exc} - {manual}")
        return False
    print_success(f"GitHub About updated to {figure}")
    return True
