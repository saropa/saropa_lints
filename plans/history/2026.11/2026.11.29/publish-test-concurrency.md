# Publish test concurrency, timeouts, and delta detection

The publish script's concurrency probe counted a timed-out run (exit 124 from `safe_run`, which raises no exception) as stable, and it chose `-j` by timing a single test file, which does not exercise parallel execution of test files. A failed or timed-out `git diff` was also read as "no changes", so testing was skipped when the delta was unknown.

## Finish Report (2026-11-29)

### Changes

Concurrency (`scripts/modules/_publish_steps.py`):

- `_auto_tune_concurrency` and its cache are removed. `_test_concurrency` replaces them.
- `-j` is the CPU count capped at 8, lowered further when free RAM is short. Unknown RAM adds no cap.
- Windows RAM caps: below 4 GB gives at most 2, below 8 GB gives at most 4. macOS allows about one worker per GB, with a RAM cap of at least 2.
- `SAROPA_TEST_MAX_J` overrides the derived value, with a floor of 1. A non-integer value produces a warning and is ignored.

Timeouts:

- `TEST_RUN_TIMEOUT_S` (2 hours) is the shared ceiling for the sequential run, the parallel delta lane, and the chain-stack-traces diagnostic run.
- A command stopped at its ceiling is a failure. The parallel runner does not apply a command's `accept` rule to it (`allow_failure` commands still let their lane continue), and the sequential runner converts an exit 0 after a watchdog kill to 124.
- The sequential runner prints the result line in red for any non-zero exit.

Crash retries:

- A retry after a compiler crash halves `-j`, with a floor of 1.
- `Lane` in `scripts/modules/_parallel.py` has a new `before_retry` hook, run by `run_group` before both automatic and prompted re-runs. The delta lane in `scripts/modules/_parallel_steps.py` uses it to halve `-j` only when the log shows a VM crash.
- The rewrite handles the split form the code builds and the joined `-jN` and `--concurrency=N` forms. A command with no numeric level is left unchanged.
- A non-crash retry keeps its concurrency level.

Retry scope:

- A prompted retry on the sequential path is narrowed to the failed files only when the previous run completed: exit code 1, the reporter's `Some tests failed.` line, and no watchdog kill or VM crash in the log. Otherwise it reruns the full target list, including after an incomplete narrowed retry.
- A suite that failed to load, or an aggregate failure that does not name its original file, also keeps the full list.
- A narrowed retry replaces the original targets and keeps options such as `-x slow`. The prompt states which of the two scopes will run.
- Automatic retries and the parallel lane's retries already reran their whole command.

Delta detection:

- `_git_changed_paths` collects modified, staged, and untracked files (`git ls-files --others --exclude-standard`), with `core.quotepath` off.
- `_find_delta_test_files` returns `None` when `git` cannot be launched or any of the three calls exits non-zero, including timeout exit 124. An empty list still means nothing to test.
- `run_tests` runs the full fast suite on `None`, and accepts a `full` argument that forces it.
- The parallel path handles `None` by running analysis and then the full suite sequentially.

Tests and changelog:

- `scripts/modules/tests/test_publish_ram_and_delta.py` covers git failure, untracked files (real `git`), the parallel fallback, concurrency derivation, retry halving, and timeouts.
- A throwaway fake `dart` executable drives the real parallel runner through crash retries, and both test paths through a timeout.
- `CHANGELOG.md` records the changes under `[17.11.1] — Unreleased`, in the Internal section.

### Verification

84 Python `unittest` tests in 8 modules passed on Windows.

### Not verified

- No real publish was run.
- No real `dart test` crash or timeout was exercised; the process tests use a fake `dart`.
- The 2-hour value was not waited out; the process tests use shortened ceilings.
- RAM-based caps and macOS or Linux behavior are covered only by mocks or not at all.

### Known gaps

- Test files are passed on one command line, which `cmd.exe` limits to 8191 characters; a very large delta fails the run.
- A renamed source file selects tests by its new name only.
- `_find_delta_test_files` and `run_tests` exceed the 50-line function limit.
