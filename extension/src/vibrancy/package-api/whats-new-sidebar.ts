/**
 * Sidebar hand-off for the What's New row.
 *
 * Why a module-level value: the sidebar's row builders are synchronous and
 * run on every refresh cycle (`sectionedSidebar.ts`), while What's New data
 * comes from an async CLI run. The service writes the latest summary here
 * and asks the sidebar to refresh; the row builder only reads it, so a
 * sidebar refresh never spawns `dart`.
 */

import type { SidebarSummary } from './whats-new-state';

/** Command the sidebar row opens; also in package.json and the catalog. */
export const OPEN_WHATS_NEW_COMMAND = 'saropaLints.packageApi.openWhatsNew';

/** Command that runs the package-api refresh with visible progress. */
export const REFRESH_WHATS_NEW_COMMAND = 'saropaLints.packageApi.refresh';

let current: SidebarSummary = { descriptionKey: 'packageApi.sidebar.descriptionNotScanned', count: 0 };

/** Latest summary for the row. */
export function getWhatsNewSidebarSummary(): SidebarSummary {
    return current;
}

/** Stores a new summary; returns true when the row text would change. */
export function setWhatsNewSidebarSummary(next: SidebarSummary): boolean {
    const changed = next.descriptionKey !== current.descriptionKey || next.count !== current.count;
    current = next;
    return changed;
}
