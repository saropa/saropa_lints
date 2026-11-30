"""
Step timing tracker for publish workflow.

Records duration and pass/fail status for each workflow step,
then renders a timing summary table with proportional bar charts.

Uses monotonic clocks for elapsed time and respects [OutputLevel.SILENT] so CI logs
stay quiet when the publish driver requests it.

Version:   1.0
Author:    Saropa
Copyright: (c) 2025-2026 Saropa
"""

from __future__ import annotations

import time
from contextlib import contextmanager
from dataclasses import dataclass

from scripts.modules._utils import (
    Color,
    OutputLevel,
    log_write,
    get_output_level,
    print_colored,
)


def format_duration(seconds: float) -> str:
    """Format seconds as a human-readable duration string.

    Returns:
        <1s  -> "XXXms"
        1-60s -> "X.Xs"
        >=60s -> "Xm XXs"
    """
    if seconds < 1.0:
        return f"{int(seconds * 1000)}ms"
    if seconds < 60.0:
        return f"{seconds:.1f}s"
    minutes = int(seconds // 60)
    secs = int(seconds % 60)
    return f"{minutes}m {secs:02d}s"


def _print_timing_row(
    name: str,
    duration: float,
    max_duration: float,
    status: str,
) -> None:
    """Print one row of the timing summary table.

    Uses raw print() with inline ANSI codes for mixed-color output
    (same pattern as _utils.print_stat_bar).
    """
    g = Color.GREEN.value
    r = Color.RED.value
    y = Color.YELLOW.value
    d = Color.DIM.value
    x = Color.RESET.value

    # status -> (color, screen icon, plain-text icon for the log file)
    icon_color, icon, plain_icon = {
        "passed": (g, "\u2713", "+"),
        "failed": (r, "\u2717", "x"),
        "ignored": (y, "!", "!"),
    }[status]
    # Spelled out: an icon alone is easy to read as one more passed step.
    if status == "ignored":
        name = f"{name} (IGNORED)"
    duration_str = format_duration(duration)

    bar = ""
    if duration >= 0.5 and max_duration > 0:
        bar_len = max(1, int(duration / max_duration * 15))
        block = "\u2588" * bar_len
        bar = f"  {d}{block}{x}"

    log_write(f"  {plain_icon}  {name:<28}{duration_str:>8}")
    print(f"  {icon_color}{icon}{x}  {name:<28}{duration_str:>8}{bar}")


@dataclass
class _StepRecord:
    """One [StepTimer.step] span: display name, elapsed seconds, outcome flags."""

    name: str
    duration: float = 0.0
    success: bool = True
    # Set by the step body when a failure was skipped on the user's say-so.
    ignored: bool = False

    @property
    def status(self) -> str:
        """'failed', 'ignored' or 'passed'."""
        if not self.success:
            return "failed"
        return "ignored" if self.ignored else "passed"


class StepTimer:
    """Tracks timing for sequential workflow steps.

    Usage::

        timer = StepTimer()
        with timer.step("Tests"):
            run_tests()
        timer.print_summary()
    """

    def __init__(self) -> None:
        # _start anchors "Total" wall-ish span; steps use per-context manager deltas.
        self._steps: list[_StepRecord] = []
        self._start: float = time.monotonic()

    @contextmanager
    def step(self, name: str):
        """Time a named step.

        Records success on normal exit, failure on any exception.
        Always re-raises exceptions. Yields the record so that the body can
        mark it ignored.
        """
        start = time.monotonic()
        record = _StepRecord(name)
        try:
            yield record
        except BaseException:
            # Any exception counts as a failed step for the summary icon/color.
            record.success = False
            raise
        finally:
            record.duration = time.monotonic() - start
            self._steps.append(record)

    def ignored_steps(self) -> list[str]:
        """Names of the steps whose failure was ignored."""
        return [s.name for s in self._steps if s.ignored]

    def print_summary(self) -> None:
        """Render the timing summary table."""
        if not self._steps:
            return
        if get_output_level() == OutputLevel.SILENT:
            return

        total = time.monotonic() - self._start
        max_dur = max(s.duration for s in self._steps)

        print()
        print_colored("=" * 60, Color.CYAN)
        print_colored("  Timing", Color.CYAN)
        print_colored("=" * 60, Color.CYAN)

        # One row per recorded step; bar length scales to longest step (cap visual noise).
        for s in self._steps:
            _print_timing_row(s.name, s.duration, max_dur, s.status)

        x = Color.RESET.value
        d = Color.DIM.value
        rule = "\u2500" * 49
        print(f"  {d}{rule}{x}")
        print(f"    {'Total':<28}{format_duration(total):>8}")
        log_write(f"  {'-' * 49}")
        log_write(f"    {'Total':<28}{format_duration(total):>8}")
        print()
