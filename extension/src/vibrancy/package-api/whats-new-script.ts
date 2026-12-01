/**
 * Client script for the What's New reading view.
 *
 * Why so small: all content is rendered host-side (escaped, localized), so
 * the script only forwards clicks and shows progress. It lives in a template
 * literal, so it uses no regex literals (backslash escapes collapse; see
 * codeHealthScanProgress.ts) and no string building of user-facing text: the
 * busy label is read from a data attribute the host already localized.
 *
 * Every click gives a visible outcome at once (the button disables and
 * shows the busy label) and the host follows with a re-render or a toast,
 * so no action is silent.
 */

/** Script body; injected with the page nonce. */
export function getWhatsNewScript(): string {
    return `
(function () {
  const vscode = acquireVsCodeApi();
  const busyLabel = document.body.getAttribute('data-busy-label') || '';

  document.addEventListener('click', function (event) {
    const target = event.target;
    if (!(target instanceof Element)) { return; }
    const button = target.closest('button[data-action]');
    if (!button || button.disabled) { return; }
    const message = {
      type: button.getAttribute('data-action'),
      package: button.getAttribute('data-package') || undefined,
      itemId: button.getAttribute('data-item') || undefined,
      apiId: button.getAttribute('data-api') || undefined,
      findingId: button.getAttribute('data-finding') || undefined,
    };
    // Visible at once: disable and relabel until the host answers.
    button.setAttribute('data-label', button.textContent || '');
    button.disabled = true;
    button.setAttribute('aria-busy', 'true');
    if (busyLabel) { button.textContent = busyLabel; }
    vscode.postMessage(message);
  });

  window.addEventListener('message', function (event) {
    const msg = event.data || {};
    if (msg.type === 'progress') {
      const fill = document.getElementById('wn-progress-fill');
      const text = document.getElementById('wn-progress-text');
      const box = document.getElementById('wn-progress');
      if (box) { box.hidden = false; }
      if (fill && typeof msg.percent === 'number') { fill.style.width = Math.max(0, Math.min(100, msg.percent)) + '%'; }
      if (fill && fill.parentElement && typeof msg.percent === 'number') { fill.parentElement.setAttribute('aria-valuenow', String(msg.percent)); }
      if (text && typeof msg.text === 'string') { text.textContent = msg.text; }
      return;
    }
    // The action finished without a re-render (for example a toast-only
    // outcome): restore every busy button so it can be clicked again.
    if (msg.type === 'actionFinished') {
      document.querySelectorAll('button[aria-busy="true"]').forEach(function (b) {
        b.disabled = false;
        b.removeAttribute('aria-busy');
        const label = b.getAttribute('data-label');
        if (label !== null) { b.textContent = label; }
      });
    }
  });
})();
`;
}
