/**
 * Localized labels shared by the reading view and the Markdown report.
 *
 * Why shared: the HTML view and "Write report" describe the same items; one
 * set of label functions keeps their wording identical in every locale.
 */

import { getCurrentLocale, l10n } from '../../i18n/runtime';
import type { AdviceItem, SinceInfo } from './contract-types';

// Static key list (not a template string) so the unused-key check and
// translators can see every key this module uses.
const CHANGE_KEYS: Readonly<Record<string, string>> = {
    added: 'packageApi.change.added',
    removed: 'packageApi.change.removed',
    deprecated: 'packageApi.change.deprecated',
    signatureChanged: 'packageApi.change.signatureChanged',
    defaultChanged: 'packageApi.change.defaultChanged',
    parameterAdded: 'packageApi.change.parameterAdded',
    parameterRemoved: 'packageApi.change.parameterRemoved',
};

/** Label for a change kind; unknown kinds read as "Changed" (plan 4.4: unknown enum = other). */
export function changeKindLabel(kind: string | undefined): string {
    return l10n(CHANGE_KEYS[kind ?? ''] ?? 'packageApi.change.other');
}

/** Heading for a release range. */
export function rangeLabel(range: string, from: string, to: string): string {
    if (range === 'justInstalled') { return l10n('packageApi.range.justInstalled', { from, to }); }
    if (range === 'available') { return l10n('packageApi.range.available', { from, to }); }
    return l10n('packageApi.range.other', { from, to });
}

/** "since 1.12.0", or the bounded form when the walk could not pin it down. */
export function sinceLabel(since: SinceInfo | undefined): string | undefined {
    if (!since) { return undefined; }
    if (since.exact || !since.after) { return l10n('packageApi.item.since', { version: since.version }); }
    return l10n('packageApi.item.sinceBounded', { after: since.after, version: since.version });
}

/**
 * The API part of an id: `package:m/m.dart#Tooltip.new(showOnFocus:)` reads
 * as `Tooltip.new(showOnFocus:)`. The library prefix is noise in a list
 * already grouped by package.
 */
export function apiDisplayName(apiId: string | undefined): string {
    if (!apiId) { return ''; }
    const hash = apiId.indexOf('#');
    return hash < 0 ? apiId : apiId.slice(hash + 1);
}

/** Main line of an item: the CLI's own text, else the API name. */
export function itemTitle(item: AdviceItem): string {
    return item.text && item.text.length > 0 ? item.text : apiDisplayName(item.apiId);
}

/**
 * The package's version line ("Reviewed … · installed … · latest …") as ONE
 * catalog string. Bug fixed: it was two localized fragments joined with
 * ' · ', which a translator could not reorder, and it capitalized "Latest"
 * but not "installed". Shared by the view and the Markdown report.
 */
export function versionsLabel(reviewed: string, installed: string, latest: string | null | undefined): string {
    return latest
        ? l10n('packageApi.package.versionsWithLatest', { reviewed, installed, latest })
        : l10n('packageApi.package.versions', { reviewed, installed });
}

/**
 * Formats a contract timestamp (ISO 8601, UTC) for the active display
 * locale. Bug fixed: the raw ISO string was shown inside the localized
 * "Results from {time}" sentence. An unparseable value is shown as-is
 * rather than "Invalid Date", and an unknown locale falls back to the
 * runtime default.
 */
export function formatTimestamp(iso: string): string {
    const date = new Date(iso);
    if (Number.isNaN(date.getTime())) { return iso; }
    const options: Intl.DateTimeFormatOptions = { dateStyle: 'medium', timeStyle: 'short' };
    try {
        return date.toLocaleString(getCurrentLocale(), options);
    } catch {
        return date.toLocaleString(undefined, options);
    }
}
