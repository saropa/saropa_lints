/**
 * State the What's New reading view and sidebar row render from.
 *
 * Why one state object: the plan names five view states (not scanned,
 * scanning with progress, nothing new, partial resolution, feature disabled)
 * plus the failure states the CLI contract adds (unsupported, locked,
 * error, untrusted). Holding them in one value means the sidebar row, the
 * webview and the API's `running` state are all read from the same place.
 */

import type { WhatsNewReport } from './contract-types';
import type { ScannerFinding, ScannerSummary } from './scanner-api-consumer';
import { unreviewedCount } from './whats-new-model';

/** Which screen the reading view shows. */
export type WhatsNewPhase =
    | 'noProject'
    | 'disabled'
    | 'untrusted'
    | 'notScanned'
    | 'scanning'
    | 'ready'
    | 'unsupported'
    | 'locked'
    | 'error';

/** Saropa Utils findings section; absent when the extension is not there. */
export type UtilsSection =
    | { readonly kind: 'ready'; readonly summary: ScannerSummary | undefined; readonly findings: readonly ScannerFinding[] }
    | { readonly kind: 'newer'; readonly apiVersion: number };

/** Everything the view needs. */
export interface WhatsNewState {
    readonly phase: WhatsNewPhase;
    /** Last good report; kept while scanning or after a failed refresh. */
    readonly report?: WhatsNewReport;
    /** Failure reason for `error`. */
    readonly error?: string;
    /** Refused-file reasons (unknown schema major), each said once in the view. */
    readonly refused?: readonly string[];
    /** Progress line while scanning (already localized). */
    readonly progressText?: string;
    readonly progressPercent?: number;
    readonly utils?: UtilsSection;
}

/** Sidebar row description key and count for a state. */
export interface SidebarSummary {
    readonly descriptionKey: string;
    readonly count: number;
}

/**
 * The sidebar row's description. A count wins over every other state when
 * there is a report, because "3 unreviewed" stays true while a refresh runs.
 */
export function sidebarSummary(state: WhatsNewState): SidebarSummary {
    const count = unreviewedCount(state.report);
    if (state.phase === 'disabled') { return { descriptionKey: 'packageApi.sidebar.descriptionDisabled', count: 0 }; }
    if (state.phase === 'unsupported') { return { descriptionKey: 'packageApi.sidebar.descriptionUnsupported', count: 0 }; }
    if (count > 0) { return { descriptionKey: 'packageApi.sidebar.descriptionCount', count }; }
    if (state.phase === 'scanning') { return { descriptionKey: 'packageApi.sidebar.descriptionScanning', count: 0 }; }
    if (state.phase === 'error') { return { descriptionKey: 'packageApi.sidebar.descriptionError', count: 0 }; }
    if (state.report) { return { descriptionKey: 'packageApi.sidebar.descriptionNone', count: 0 }; }
    return { descriptionKey: 'packageApi.sidebar.descriptionNotScanned', count: 0 };
}
