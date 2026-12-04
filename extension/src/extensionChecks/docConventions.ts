/**
 * Directory names shared between `bugArchivalCheck.ts` (flags a *closed*
 * report left in the open-issues directory) and `docPlacementCheck.ts`
 * (flags *open* work left in the archive directory) — the two are mirror
 * images of the same open/closed doc-placement convention, so a rename of
 * either directory only needs to happen in one place.
 */

/** Directory holding active plans; archived ones live under `ARCHIVE_DIR`. */
export const PLANS_DIR = 'plans';

/** Folder name that marks archived work at any depth. */
export const HISTORY_SEGMENT = 'history';

/** Directory a closed report should be archived to (e.g. `plans/history/YYYY.MM/YYYY.MM.DD/`). */
export const ARCHIVE_DIR = `${PLANS_DIR}/${HISTORY_SEGMENT}`;

/** Default `docPlacement.archiveGlob`; built from `ARCHIVE_DIR` so the two cannot drift apart. */
export const DEFAULT_ARCHIVE_GLOB = `**/${ARCHIVE_DIR}/**/*.md`;

/** Directory an open report/proposal belongs in while still unresolved. */
export const OPEN_ISSUES_DIR = 'bugs';
