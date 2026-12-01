# cross-spawn lockfile bump (PR 426)

The extension lockfile pinned `cross-spawn` 7.0.6, which is affected by three Windows command-injection advisories (GHSA-ghv9-86vm-4v8m, GHSA-m6qr-m48x-3xhh, GHSA-w3gc-668g-rf8f). The lockfile now pins 7.1.2.

## Finish Report (2026-12-01)

- Source: Dependabot PR 426 (lockfile-only). Its base was stale (lockfile version 17.0.16 against 17.14.9 on main), so the same change was reproduced on main with `npm update cross-spawn --package-lock-only` rather than merging the PR.
- Reach: `cross-spawn` is a transitive dev dependency (mocha via glob/foreground-child, and npm-run-all2). No code under `extension/src` or `extension/scripts` imports it. It is not packaged in the VSIX.
- Changelog: entry under 17.14.1 (Unreleased) -> Internal. 17.14.0 is published and was not touched.
- Verification: lockfile diff inspected (version, resolved URL, integrity only). No test or build was run; local `node_modules` still holds 7.0.6.
- Commit: 853cd7d3b.
