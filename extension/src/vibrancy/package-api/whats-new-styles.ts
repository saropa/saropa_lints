/**
 * CSS for the What's New reading view.
 *
 * Why only `var(--…)` colors: the view must read correctly in light, dark
 * and high-contrast themes and under the explicit theme toggle, so every
 * color comes from the shared dashboard tokens (`getDashboardTokens`) or a
 * VS Code theme variable. No raw hex. Layout is a single column that wraps
 * at narrow widths (about 380px) with no horizontal page scroll.
 */

/** Static stylesheet; no interpolation. */
export function getWhatsNewStyles(): string {
    return `
body { margin: 0; padding: var(--space-4); background: var(--surface-1); color: var(--vscode-foreground);
  font-family: var(--vscode-font-family); font-size: var(--text-body); line-height: 1.45; overflow-x: hidden; }
.wn { max-width: 920px; margin: 0 auto; }
.wn-hero { display: flex; flex-wrap: wrap; gap: var(--space-3); align-items: flex-start; justify-content: space-between;
  padding: var(--space-4); border-radius: var(--radius-lg); background: var(--hero-tint); margin-bottom: var(--space-4); }
.wn-hero h1 { margin: 0 0 var(--space-1); font-size: 18px; }
.wn-hero p { margin: 0; color: var(--muted); }
.wn-toolbar { display: flex; flex-wrap: wrap; gap: var(--space-2); }
button { font: inherit; color: var(--vscode-button-secondaryForeground); background: var(--vscode-button-secondaryBackground);
  border: 1px solid var(--border); border-radius: var(--radius-sm); padding: 3px 10px; cursor: pointer; }
button:hover { background: var(--vscode-button-secondaryHoverBackground); }
button.primary { color: var(--vscode-button-foreground); background: var(--vscode-button-background); }
button.primary:hover { background: var(--vscode-button-hoverBackground); }
button:focus-visible, summary:focus-visible { outline: 1px solid var(--vscode-focusBorder); outline-offset: 2px; }
button[disabled] { opacity: .6; cursor: progress; }
.banner { border-left: 3px solid var(--accent-info); background: var(--surface-2); padding: var(--space-2) var(--space-3);
  border-radius: var(--radius-sm); margin-bottom: var(--space-3); overflow-wrap: anywhere; }
.banner.warn { border-left-color: var(--accent-warning); }
.banner.error { border-left-color: var(--accent-error); }
.empty { padding: var(--space-5) var(--space-4); text-align: center; color: var(--muted); border: 1px dashed var(--border); border-radius: var(--radius); }
.empty button { margin-top: var(--space-3); }
.progress { margin-bottom: var(--space-3); }
.progress-bar { height: 4px; background: var(--surface-3); border-radius: var(--radius-pill); overflow: hidden; }
.progress-fill { height: 100%; background: var(--link); width: 0; transition: width var(--dur) var(--ease); }
.progress-text { color: var(--muted); font-size: var(--text-caption); margin-top: var(--space-1); overflow-wrap: anywhere; }
.pkg { border: 1px solid var(--border); border-radius: var(--radius); background: var(--surface-2); padding: var(--space-3) var(--space-4); margin-bottom: var(--space-4); }
.pkg-head { display: flex; flex-wrap: wrap; gap: var(--space-2); align-items: baseline; justify-content: space-between; }
.pkg-head h2 { margin: 0; font-size: 15px; overflow-wrap: anywhere; }
.pkg-meta { color: var(--muted); font-size: var(--text-caption); }
.range h3 { font-size: 13px; margin: var(--space-4) 0 var(--space-2); }
.tier h4 { font-size: var(--text-eyebrow); text-transform: uppercase; letter-spacing: .04em; color: var(--muted); margin: var(--space-3) 0 var(--space-1); }
.tier .hint { color: var(--muted); font-size: var(--text-caption); margin: 0 0 var(--space-2); }
.group-label { font-weight: 600; margin: var(--space-2) 0 var(--space-1); overflow-wrap: anywhere; }
.item { border-top: 1px solid var(--border); padding: var(--space-2) 0; }
.item-title { overflow-wrap: anywhere; }
.item-api { font-family: var(--vscode-editor-font-family); font-size: var(--text-caption); color: var(--muted); overflow-wrap: anywhere; }
.pills { display: flex; flex-wrap: wrap; gap: var(--space-1); margin: var(--space-1) 0; }
.pill { font-size: var(--text-caption); border: 1px solid var(--border); border-radius: var(--radius-pill); padding: 0 8px; color: var(--muted); }
.pill.breaking { color: var(--accent-error); border-color: var(--accent-error); }
blockquote { margin: var(--space-1) 0; padding-left: var(--space-2); border-left: 2px solid var(--border); color: var(--muted); overflow-wrap: anywhere; }
.actions { display: flex; flex-wrap: wrap; gap: var(--space-1); margin-top: var(--space-1); }
.more { color: var(--muted); font-size: var(--text-caption); margin: var(--space-1) 0; }
details { margin: var(--space-2) 0; }
summary { cursor: pointer; color: var(--link); }
details ul { margin: var(--space-1) 0; padding-left: var(--space-4); }
.utils .finding { border-top: 1px solid var(--border); padding: var(--space-2) 0; overflow-wrap: anywhere; }
.utils .loc { font-family: var(--vscode-editor-font-family); font-size: var(--text-caption); color: var(--muted); }
@media (max-width: 420px) {
  body { padding: var(--space-2); }
  .pkg { padding: var(--space-2) var(--space-3); }
  .wn-hero { padding: var(--space-3); }
}
`;
}
