/**
 * Wire contract of `dart run saropa_lints:config_audit --output json`
 * (schema 1.1.0, documented in lib/src/cli/config_audit/audit_finding.dart;
 * any 1.x is read, missing newer fields default to empty).
 *
 * Pure module (no `vscode` import) so the parsing, argv and target-matching
 * rules are unit-testable under plain mocha. Every other config-audit module
 * consumes the typed shapes declared here instead of poking at raw JSON, so a
 * schema change is absorbed in one file.
 */

/** Severity vocabulary of the CLI; anything else is dropped during parsing. */
export type ConfigAuditSeverity = 'error' | 'warning' | 'info';

/** One text replacement of a fix, in the finding's own file. */
export interface ConfigAuditEdit {
  /** UTF-16 offset into the file text with any BOM removed. */
  readonly offset: number;
  readonly length: number;
  readonly newText: string;
}

/** A fix the CLI marked safe to apply without review. */
export interface ConfigAuditFix {
  readonly descriptionKey: string;
  readonly description: string;
  readonly edits: readonly ConfigAuditEdit[];
  /**
   * Root-relative paths of other files the fix's safety was judged against
   * (a launch.json removal is lossless only while settings.json agrees).
   * They must be unchanged since the run, like the finding's own file.
   */
  readonly dependsOn: readonly string[];
}

/** One finding, positions as the CLI reported them (1-based lines/columns). */
export interface ConfigAuditFinding {
  readonly checkId: string;
  readonly severity: ConfigAuditSeverity;
  /** Root-relative, `/`-separated path. */
  readonly file: string;
  readonly line: number;
  readonly column: number;
  readonly endLine: number;
  readonly endColumn: number;
  readonly offset: number;
  readonly length: number;
  readonly messageKey: string;
  readonly message: string;
  readonly args: Readonly<Record<string, string>>;
  readonly fix?: ConfigAuditFix;
}

/** The parsed top-level report. */
export interface ConfigAuditReport {
  readonly root: string;
  readonly filesScanned: readonly string[];
  /**
   * Root-relative path -> the CLI's fingerprint of the text it read
   * (`cliTextFingerprint` format), for each parsed editor config file.
   * Schema 1.1.0+; empty from an older CLI, which leaves every `dependsOn`
   * file unverifiable, so those fixes are refused rather than trusted.
   */
  readonly fileFingerprints: Readonly<Record<string, string>>;
  readonly skippedFiles: readonly { file: string; reason: string }[];
  readonly findings: readonly ConfigAuditFinding[];
}

/** Only major version 1 is understood; a future 2.x must not be misread. */
const SUPPORTED_SCHEMA_MAJOR = '1';

/**
 * Builds the CLI argv. `--no-rate-prompt` keeps the rating line out of the
 * output even if a future CLI prints it somewhere other than stderr.
 */
export function buildConfigAuditArgs(projectRoot: string): string[] {
  return ['run', 'saropa_lints:config_audit', '--path', projectRoot, '--output', 'json', '--no-rate-prompt'];
}

/**
 * Extracts the JSON object from stdout. `dart run` can print "Building
 * package executable..." lines before the payload on a cold start, so the
 * object is taken from the first line that opens with `{` to the last `}`.
 */
export function extractJsonObject(stdout: string): string | undefined {
  const start = stdout.search(/^\{/m);
  const end = stdout.lastIndexOf('}');
  if (start < 0 || end < start) return undefined;
  return stdout.slice(start, end + 1);
}

/** Parses CLI stdout into a report; undefined when it is not a 1.x payload. */
export function parseConfigAuditOutput(stdout: string): ConfigAuditReport | undefined {
  const json = extractJsonObject(stdout);
  if (json === undefined) return undefined;
  let raw: unknown;
  try {
    raw = JSON.parse(json);
  } catch {
    // Truncated output (killed process) or interleaved text: not a report.
    return undefined;
  }
  if (!isRecord(raw) || raw['tool'] !== 'config_audit') return undefined;
  const version = String(raw['schemaVersion'] ?? '');
  if (version.split('.')[0] !== SUPPORTED_SCHEMA_MAJOR) return undefined;
  return {
    root: typeof raw['root'] === 'string' ? raw['root'] : '',
    filesScanned: stringArray(raw['filesScanned']),
    fileFingerprints: stringRecord(raw['fileFingerprints']),
    skippedFiles: asArray(raw['skippedFiles']).filter(isRecord).map((s) => ({
      file: String(s['file'] ?? ''),
      reason: String(s['reason'] ?? ''),
    })),
    // Malformed entries are dropped one by one rather than failing the run:
    // one bad finding must not hide hundreds of good ones.
    findings: asArray(raw['findings']).map(parseFinding).filter((f): f is ConfigAuditFinding => f !== undefined),
  };
}

/** Validates one finding; undefined when a required field is missing. */
function parseFinding(raw: unknown): ConfigAuditFinding | undefined {
  if (!isRecord(raw)) return undefined;
  const nums = ['line', 'column', 'endLine', 'endColumn', 'offset', 'length'].map((k) => raw[k]);
  if (!nums.every((n) => Number.isInteger(n) && (n as number) >= 0)) return undefined;
  const severity = raw['severity'];
  if (severity !== 'error' && severity !== 'warning' && severity !== 'info') return undefined;
  if (typeof raw['file'] !== 'string' || typeof raw['checkId'] !== 'string') return undefined;
  const [line, column, endLine, endColumn, offset, length] = nums as number[];
  return {
    checkId: raw['checkId'],
    severity,
    file: raw['file'],
    line, column, endLine, endColumn, offset, length,
    messageKey: typeof raw['messageKey'] === 'string' ? raw['messageKey'] : '',
    message: typeof raw['message'] === 'string' ? raw['message'] : '',
    args: stringRecord(raw['args']),
    fix: parseFix(raw['fix']),
  };
}

/** Validates a fix; a fix with any malformed edit is dropped entirely. */
function parseFix(raw: unknown): ConfigAuditFix | undefined {
  if (!isRecord(raw)) return undefined;
  const edits = asArray(raw['edits']);
  const valid = edits.filter(
    (e): e is Record<string, unknown> =>
      isRecord(e) && Number.isInteger(e['offset']) && Number.isInteger(e['length'])
      && typeof e['newText'] === 'string' && (e['offset'] as number) >= 0 && (e['length'] as number) >= 0,
  );
  // Partially applying a fix could leave invalid JSON behind, so all or none.
  if (valid.length === 0 || valid.length !== edits.length) return undefined;
  return {
    descriptionKey: typeof raw['descriptionKey'] === 'string' ? raw['descriptionKey'] : '',
    description: typeof raw['description'] === 'string' ? raw['description'] : '',
    edits: valid.map((e) => ({ offset: e['offset'] as number, length: e['length'] as number, newText: e['newText'] as string })),
    // Absent or malformed means "no dependencies", as an older CLI meant.
    dependsOn: stringArray(raw['dependsOn']),
  };
}

/**
 * True when a saved file can change the audit's result: a file the last run
 * scanned, or a file the CLI would pick up (`.vscode/settings.json`,
 * `.vscode/launch.json`, any `.arb`) even if it did not exist last time.
 * [relPath] is root-relative; separators are normalized here.
 */
export function isConfigAuditTarget(relPath: string, filesScanned: readonly string[]): boolean {
  const rel = relPath.replace(/\\/g, '/');
  // Outside the project root: never ours. Bug fix: on Windows a file on
  // another drive (or UNC share) is relative as an absolute path, which no
  // `../` test caught, so `D:/x/.vscode/settings.json` counted as ours.
  if (rel.startsWith('../') || rel === '..' || rel.startsWith('/') || /^[A-Za-z]:/.test(rel)) return false;
  if (filesScanned.includes(rel)) return true;
  return rel === '.vscode/settings.json' || rel === '.vscode/launch.json' || rel.toLowerCase().endsWith('.arb');
}

/** Type guard for plain JSON objects. */
function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}

/** The value as an array, or empty when it is not one. */
function asArray(v: unknown): unknown[] {
  return Array.isArray(v) ? v : [];
}

/** String entries of an array value. */
function stringArray(v: unknown): string[] {
  return asArray(v).filter((s): s is string => typeof s === 'string');
}

/** String-valued entries of an object value (`args`, `fileFingerprints`). */
function stringRecord(v: unknown): Record<string, string> {
  if (!isRecord(v)) return {};
  const out: Record<string, string> = {};
  for (const [k, val] of Object.entries(v)) {
    if (typeof val === 'string') out[k] = val;
  }
  return out;
}
