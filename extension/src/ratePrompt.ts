/**
 * "Please rate" popup: shown once ever, after a scan, so the user has seen
 * results before being asked. It offers the two store review pages and nothing
 * else. Honors the proactive-nudge opt-out (`upgradePackNudge.enabled`).
 */

import * as vscode from 'vscode';
import { l10n } from './i18n/runtime';

// Review pages used by the permanent rating links (command palette, welcome
// panel). The popup builds the same URLs from the extension's own manifest.
export const MARKETPLACE_REVIEW_URL =
  'https://marketplace.visualstudio.com/items?itemName=saropa.saropa-lints&ssr=false#review-details';
export const OPEN_VSX_REVIEW_URL =
  'https://open-vsx.org/extension/saropa/saropa-lints/reviews';

/** Set before the popup shows, so it can never appear a second time. */
const SHOWN_KEY = 'saropaLints.rate.shown';
// Written by the earlier prompt. Any one means this user has already seen it.
/** `true` when they rated or chose "Don't ask again". */
const DISMISSED_KEY = 'saropaLints.rate.dismissed';
/** Above zero when they closed it or chose "Not now". */
const DEFERRED_KEY = 'saropaLints.rate.deferred';
/**
 * Scans counted by the earlier prompt, which showed at the second one. It wrote
 * the two keys above only once answered, so for a popup left unanswered this
 * count is the sole trace.
 */
const SCAN_COUNT_KEY = 'saropaLints.rate.scanCount';

/** The manifest fields the popup reads. VS Code has already localized them. */
interface RateManifest {
  readonly publisher: string;
  readonly name: string;
  readonly displayName: string;
}

/**
 * Call after a successful scan. Shows the popup the first time only. Failures
 * are logged and swallowed: a rating request must never disturb a scan.
 */
export async function maybePromptForRating(context: vscode.ExtensionContext): Promise<void> {
  try {
    const state = context.globalState;
    if (state.get<boolean>(SHOWN_KEY) || state.get<boolean>(DISMISSED_KEY)) return;
    if (state.get<number>(DEFERRED_KEY, 0) > 0) return;
    // A count of 2 or more means the earlier popup was already on screen.
    if (state.get<number>(SCAN_COUNT_KEY, 0) >= 2) return;

    // Opted out of proactive nudges. Returns before SHOWN_KEY is written, so
    // turning the setting back on still allows the one popup.
    if (vscode.workspace.getConfiguration('saropaLints').get<boolean>('upgradePackNudge.enabled') === false) return;

    // Saved first: the popup stays pending until answered, and a scan finishing
    // meanwhile (or a window closed without answering) must not show it again.
    // No await sits between the check above and this write.
    await state.update(SHOWN_KEY, true);
    await showRatePopup(context.extension.packageJSON as RateManifest);
  } catch (err) {
    console.error('[Saropa Lints] Rating prompt failed:', err);
  }
}

/** Asks once and opens the review page of whichever store the user picks. */
async function showRatePopup({ publisher, name, displayName }: RateManifest): Promise<void> {
  const marketplace = l10n('rate.nudge.marketplace');
  const openVsx = l10n('rate.nudge.openVsx');
  const choice = await vscode.window.showInformationMessage(
    l10n('rate.nudge.message', { name: displayName }),
    marketplace,
    openVsx,
  );

  // Closing the popup returns undefined: nothing to open, and nothing to record.
  if (choice === marketplace) {
    await openPage(`https://marketplace.visualstudio.com/items?itemName=${publisher}.${name}&ssr=false#review-details`);
  } else if (choice === openVsx) {
    await openPage(`https://open-vsx.org/extension/${publisher}/${name}/reviews`);
  }
}

/** Opens a page in the browser; awaited so a rejection reaches the caller's log. */
async function openPage(url: string): Promise<void> {
  await vscode.env.openExternal(vscode.Uri.parse(url));
}
