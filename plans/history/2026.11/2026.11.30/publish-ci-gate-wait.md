# Publish CI gate waits for CI

The publish script's CI gate refused a CI run that was only queued or in progress and offered no choice but a manual retry or an abort. A review of the waiting version found that a green verdict could go stale, a rejected push could rebase unchecked commits under the release tag, and an ignored gate was reported as passed.

## Behavior before

- An unfinished or not yet created run was a failure with Retry / Abort.
- A rejected release push ran `git pull --rebase` and pushed again.
- Retrying the commit step after a failed push found a clean tree and reported success without pushing.

## Behavior after

- The gate polls every 20 seconds, with a 5 minute limit for the run to appear and 60 minutes overall.
- Progress lines and the Ctrl+C hint print at every output level.
- A git or gh query is refused only after 3 consecutive failures, each earlier one printed.
- After a green verdict, `origin/main` and the unpushed count are read again. A moved `origin/main` is waited for; unpushed commits refuse.
- A gate failure or Ctrl+C offers Retry / Ignore / Abort. Ctrl+C skips the auto-retry budget.
- An ignored gate shows as IGNORED in the timing table, and the warning repeats at the end of a successful publish.
- The release push never rebases. A clean tree is still pushed, and an unattended push failure returns instead of retrying forever.

## Hardening

- The gate before the commit refuses a local `main` that is behind `origin/main`, before and after the wait. Every gate call refuses unresolved merge conflicts.
- HEAD is recorded at that gate. Push and tag refuse if anything other than release commits was added since, checked before every push attempt.
- Recovery advice depends on the commits left: an unpushed release commit on top (reset, then pull), none (pull only), or one buried under other commits (remove by hand). The commands were tried in throwaway repositories. `git pull --rebase --autostash` exits 0 when restoring the stash conflicts, so the advice says to check `git status`.
- The ignored-gate warning also prints when the publish fails or returns early.
- With `--output-level silent`, the failure menu, gate errors and push refusals stay visible.

## Files

- `scripts/modules/_ci_gate.py`: commit selection and verdict.
- `scripts/modules/_ci_wait.py` (new): polling, progress, query retries.
- `scripts/modules/_release_guard.py` (new): push and tag check, recovery advice.
- `scripts/modules/_publish_workflow.py`: gate menu, ignored warning.
- `scripts/modules/_git_ops.py`: release push and tag.
- `scripts/modules/_timing.py`: ignored step status.
- `scripts/modules/_utils.py`: `prompt_step_failure(auto_retry=...)`, silent-level visibility.
- `scripts/publish.py`, `scripts/README.md`, `CHANGELOG.md`, `scripts/modules/tests/test_ci_gate.py`.

## Verification

- 144 Python tests passed across the 11 test modules under `scripts/modules/tests/` that reference the changed modules or the publish script. The push check and advice tests run real git in temporary repositories.
- A read-only run of the gate against an in-progress CI run printed the hint and progress lines until it was stopped by a time limit.

## Not verified

- A real Ctrl+C in a Windows console.
- A full publish run, including the timing table with an ignored gate.
- Publishing again after following the recovery advice, which leaves the version changes uncommitted.

## Known follow-ups

- Ignore applies to one gate call; the second gate call of a publish checks again.
- `test_ci_gate.py` is longer than the 200-line file guideline.
