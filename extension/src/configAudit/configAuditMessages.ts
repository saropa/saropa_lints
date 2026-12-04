/**
 * Localized text for config-audit findings and fixes.
 *
 * The CLI sends a stable `messageKey` plus string `args` next to its English
 * `message`. The extension's catalog mirrors those keys under the
 * `configAudit.<group>.<leaf>` namespace, so a finding renders in the user's
 * language; the CLI's English is the fallback whenever the key is unknown
 * (newer CLI than extension) or an argument the template needs is missing.
 */
import { l10n } from '../i18n/runtime';
import type { ConfigAuditFinding } from './configAuditContract';

/**
 * Key groups the CLI may emit. Anything outside them falls back to the CLI
 * text, so a stray key can never resolve to an unrelated UI string that
 * happens to share the `configAudit.` namespace.
 */
const MESSAGE_KEY_PATTERN =
  /^configAudit\.(arbHealth|duplicateJsonKeys|misplacedDartLaunchSetting|conflictingNamespaces|redundantExcludeGlob)\.\w+$/;

/** Matches a `{token}` left behind by interpolation when an arg is absent. */
const UNFILLED_TOKEN = /\{\w+\}/;

/**
 * Resolves [key] with [args], or returns [fallback] when the key is not an
 * allowed message key, not in the catalog, or its template needs an arg the
 * CLI did not send (a half-filled sentence is worse than English).
 */
export function localizeAuditText(key: string, args: Readonly<Record<string, string>>, fallback: string): string {
  if (!MESSAGE_KEY_PATTERN.test(key)) return fallback;
  // A unique sentinel fallback tells "key missing" apart from a real value.
  const sentinel = '\u0000missing';
  const text = l10n(key, args, { fallback: sentinel });
  if (text === sentinel || text === key || UNFILLED_TOKEN.test(text)) return fallback;
  return text;
}

/** The finding's message in the active locale (CLI English as fallback). */
export function findingMessage(finding: ConfigAuditFinding): string {
  return localizeAuditText(finding.messageKey, finding.args, finding.message);
}

/**
 * Title of the finding's fix. Fix descriptions carry no args of their own in
 * schema 1.0.0; every fix template uses names from the finding's args, so
 * those are passed (an unmatched name falls back to the CLI text).
 */
export function fixTitle(finding: ConfigAuditFinding): string | undefined {
  const fix = finding.fix;
  if (!fix) return undefined;
  return localizeAuditText(fix.descriptionKey, finding.args, fix.description);
}
