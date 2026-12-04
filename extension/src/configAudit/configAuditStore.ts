/**
 * Holds the latest config-audit result: the Problems-panel diagnostics and,
 * per file, what is needed to decide later whether a fix is still safe.
 *
 * One store per extension host, holding every audited project root at once
 * (multi-root workspaces). A run replaces only its own root's results (the
 * CLI always audits that whole project), so no stale squiggle from a
 * previous run of the root survives a file that is now clean, and another
 * root's squiggles are left alone. Which root a file shows, when nested
 * roots both report it, is decided by {@link ConfigAuditRootIndex}.
 */
import * as vscode from 'vscode';
import type { ConfigAuditFinding, ConfigAuditReport } from './configAuditContract';
import { shiftSpecsAfterEdits, type DiagnosticSpec } from './configAuditMapping';
import { ConfigAuditRootIndex } from './configAuditRootIndex';
import { absolutePath, buildEntries, ownValue, type AuditedRoot, type ConfigAuditFileEntry } from './configAuditSnapshot';

export type { AuditedRoot, ConfigAuditFileEntry } from './configAuditSnapshot';

/** Diagnostic source label: the brand name, which is never translated. */
export const CONFIG_AUDIT_SOURCE = 'Saropa Lints';

/** CLI severity to VS Code severity. */
function toSeverity(severity: DiagnosticSpec['severity']): vscode.DiagnosticSeverity {
  if (severity === 'error') return vscode.DiagnosticSeverity.Error;
  if (severity === 'warning') return vscode.DiagnosticSeverity.Warning;
  return vscode.DiagnosticSeverity.Information;
}

/** Builds the VS Code diagnostic for one spec. */
export function toDiagnostic(spec: DiagnosticSpec): vscode.Diagnostic {
  const r = spec.range;
  const range = new vscode.Range(r.startLine, r.startCharacter, r.endLine, r.endCharacter);
  const diagnostic = new vscode.Diagnostic(range, spec.message, toSeverity(spec.severity));
  diagnostic.source = CONFIG_AUDIT_SOURCE;
  diagnostic.code = spec.code;
  return diagnostic;
}

/** Latest results of every audited root plus the diagnostic collection that renders them. */
export class ConfigAuditStore implements vscode.Disposable {
  private readonly collection = vscode.languages.createDiagnosticCollection('saropaConfigAudit');
  private readonly index = new ConfigAuditRootIndex<ConfigAuditFileEntry>();

  /** True once [root] has completed a run this session (gates its run-on-save). */
  hasResultsFor(root: string): boolean {
    return this.index.get(root) !== undefined;
  }

  /** Root-relative files [root]'s last run scanned. */
  filesScannedFor(root: string): readonly string[] {
    return this.index.get(root)?.report.filesScanned ?? [];
  }

  /** Every root with results and what each scanned (save hook input). */
  auditedRoots(): AuditedRoot[] {
    return this.index.all().map((r) => ({ root: r.root, filesScanned: r.report.filesScanned }));
  }

  /** Replaces [root]'s diagnostics with [report]'s findings; other roots are untouched. */
  publish(root: string, report: ConfigAuditReport): void {
    this.render(this.index.replace(root, report, buildEntries(root, report)));
  }

  /** Absolute file URI of [root]'s root-relative, `/`-separated [relPath]. */
  uriFor(root: string, relPath: string): vscode.Uri {
    return vscode.Uri.file(absolutePath(root, relPath));
  }

  /**
   * The CLI's fingerprint (`cliTextFingerprint` format) of dependency
   * [relPath] as [root]'s run read it; undefined when the CLI sent none (or
   * [root] has no results), which makes every fix depending on it refuse.
   *
   * Bug fix: this was a fingerprint the extension took from disk after the
   * run, so a dependency edited while the CLI ran was taken as the text the
   * fix had been judged against.
   */
  dependencyFingerprint(root: string, relPath: string): string | undefined {
    const report = this.index.get(root)?.report;
    return report ? ownValue(report.fileFingerprints, relPath) : undefined;
  }

  /** The shown entry for [uri] (its owning root's), if that run reported anything there. */
  entryFor(uri: vscode.Uri): ConfigAuditFileEntry | undefined {
    return this.index.entryFor(uri.fsPath);
  }

  /** The spec behind a diagnostic VS Code hands back (matched by code, range and text). */
  specFor(uri: vscode.Uri, diagnostic: vscode.Diagnostic): DiagnosticSpec | undefined {
    return this.entryFor(uri)?.specs.find((s) => {
      const r = s.range;
      const d = diagnostic.range;
      return s.code === diagnostic.code && s.message === diagnostic.message
        && r.startLine === d.start.line && r.startCharacter === d.start.character;
    });
  }

  /**
   * Drops [finding]'s diagnostic once its fix is applied to [entry]'s file,
   * so the squiggle disappears immediately instead of lingering until the
   * next run, and moves the file's other diagnostics to where their text now
   * is in [newText] (the document after the fix). The fingerprint guard keeps
   * their fixes off until a re-run, since the edit moved their offsets.
   * Nothing changes when a newer run replaced [entry] meanwhile: its
   * diagnostics are not positioned on the text the shift assumes.
   */
  removeFinding(entry: ConfigAuditFileEntry, finding: ConfigAuditFinding, newText: string): void {
    const others = entry.specs.filter((s) => s.finding !== finding);
    const specs = shiftSpecsAfterEdits(others, finding.fix?.edits ?? [], newText);
    if (this.index.updateEntry(entry, { ...entry, specs })) this.render([entry.fsPath]);
  }

  /**
   * Drops [root]'s results and those of every root containing it (see
   * `ConfigAuditRootIndex.remove`); returns every root dropped, so the
   * caller can re-run the ones still in the workspace.
   */
  clearRoot(root: string): string[] {
    const { files, roots } = this.index.remove(root);
    this.render(files);
    return roots;
  }

  /** Roots with results. */
  roots(): string[] {
    return this.index.all().map((r) => r.root);
  }

  /** Clears every root's results (feature turned off). */
  clear(): void {
    this.index.clear();
    this.collection.clear();
  }

  dispose(): void {
    this.clear();
    this.collection.dispose();
  }

  /** Sets each of [fsPaths] to the findings its owning root reports, or clears it. */
  private render(fsPaths: readonly string[]): void {
    for (const fsPath of fsPaths) {
      const uri = vscode.Uri.file(fsPath);
      const specs = this.index.entryFor(fsPath)?.specs ?? [];
      if (specs.length > 0) this.collection.set(uri, specs.map(toDiagnostic));
      else this.collection.delete(uri);
    }
  }
}
