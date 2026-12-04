# Finish Report (2026-12-03): document placement check folder exclusions

**Status: Fixed**

The extension's document placement check reported a completed finish report in the archive as open work because its "Open items" heading matched an open signal, although every item under it only named the active plan or bug file tracking it. The check also offered no way to exclude folders.

## Changes

| Area | Change |
|---|---|
| Heuristic | An action-item section inside a finish report is ignored when it is a non-empty list and every item references an existing markdown file inside the workspace under the open-issues directory or `plans/`, outside `history/` and the archive glob, other than the report itself, resolved from the workspace root or from the document's folder. URLs do not count. A finish report is a document whose first heading is an H1 naming one, or an appended `## Finish Report` section (nested sections only). Fenced code blocks never create or end sections. |
| Location | The finding covers the line that triggered it and quotes the matched text. |
| Closing status | The default pattern is unchanged: a `Status` line whose value is Fixed, Closed or Done and nothing else. Trailing wording is not interpreted. A closing signal is honored only in the header area and directly under a `## Status` or `## Finish Report` heading. |
| Comments | Headings and signals inside terminated HTML comments are ignored. A comment opened mid-line spans lines only when its `-->` ends a line outside fences and inline code and no second opener comes first. |
| Trackers | The document's own package folder counts as a base alongside the workspace root. A tracker that states a closed status is rejected. |
| Fenced code | Open and closed signals inside terminated ``` or ~~~ blocks, quoted or not, are ignored. An unterminated fence, or one indented four or more spaces outside a list item, is ordinary text. |
| Section content | Thematic breaks and whole-line HTML comments are not section content. |
| File events | One watcher covers the workspace. A change to an open or flagged document, to a flagged file that vanished, to a tracker path a verdict consulted (found or missing), or to a folder above any of these, rechecks them. Only `file` and `untitled` documents are checked. |
| Setting scope | All `docPlacement` settings are folder-scoped and read per document. Wrong-typed values fall back to defaults. |
| Setting | `saropaLints.docPlacement.excludeFolders` (default empty). Relative and wildcard entries match folders inside the workspace; absolute entries match absolute folders; matching ignores case on Windows. Non-array and non-string values are discarded. |
| Scopes | Entries from user, workspace and folder settings are combined, so a narrower scope never drops inherited exclusions. |
| Quick fix | "Exclude folder" appends the parent folder to the project settings (folder settings in a multi-root workspace) without copying user entries. It is not offered in the workspace root or the archive root. |
| Refresh | A settings change rechecks open markdown documents and closed documents that carry a finding. |
| Glob | `**/` matches whole path segments only. |
| Structure | Settings, verdict, quick fixes, glob matching, exclusions, fence detection, tracker resolution, refresh and the report allowance live in separate modules under `extension/src/extensionChecks/`. The action-heading names are defined once; a test holds the manifest signal defaults equal to the code defaults. |

## Limitations

- Tracker directories are recognized at the workspace root and the document's package root only. Paths containing spaces or `%20` resolve in link targets and code spans, not in plain prose.
- A tracker is treated as closed only when it matches a configured closing signal.
- A status line carrying a date, version or note after Fixed, Closed or Done, or using another word, does not close a document under the default pattern. Teams that write such lines can add a pattern to `closedSignals`.
- Existence is checked on the file system of the extension host, so virtual workspaces count no trackers.
- Closed documents without a finding are checked only when opened. Closed documents with one are rechecked from disk.
- Paths excluded from file watching by editor settings raise no events.

## Verification

- `tsc --noEmit -p .` and `tsc -p tsconfig.test.json` passed; `npm run compile` succeeded.
- Mocha on the seven document placement suites and the bug archival suite: 100 passed.
- Compared with a build that also accepted wording after the status word, 3 of 2082 verdicts under `plans/history` and `bugs` differ, all newly flagged, under default signals: 148 documents flagged, 144 of them in the archive.
- The compiled check, with real tracker resolution, returns no diagnostic for the originally reported file and for this report.
- Unverified: nothing was rendered in an Extension Development Host, and the real VS Code settings scopes were exercised only through test doubles.
- Locale catalogs were not regenerated, so the new strings are missing from translated locales.
