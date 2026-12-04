/**
 * Pure text rewriters for rule renames: Dart ignore comments, analysis
 * options YAML keys and baseline JSON. No vscode or fs import.
 *
 * The new name usually starts with the old name (`x` -> `x_extended`), so
 * every match is a whole token and a second run changes nothing.
 */
import type { Finding, RenameEntry, RenameMap, RewriteResult } from './types';

const PREFIX = 'saropa_lints/';

/** Collapses chains (a->b, b->c gives a->c; b->null gives a->null). Cycles keep the last hop. */
export function buildRenameMap(entries: readonly RenameEntry[]): RenameMap {
  const direct = new Map<string, string | null>();
  for (const e of entries) direct.set(e.old, e.new);
  const out = new Map<string, string | null>();
  for (const [old, first] of direct) {
    let cur = first;
    const seen = new Set<string>([old]);
    while (cur !== null && direct.has(cur) && !seen.has(cur)) {
      seen.add(cur);
      cur = direct.get(cur) ?? null;
    }
    if (cur !== old) out.set(old, cur);
  }
  return out;
}

// Ported from lib/src/init/migration.dart; `\s` narrowed to [ \t] so a match never spans lines.
// Group 2 is the id list only: ids separated by commas. It used to be the
// character class [\w/, \t-]+, which swallowed a trailing reason such as
// ` -- why` into the last id (so the id never matched a rename) and left
// other reasons (`(see ticket)`, `. Legacy API.`, `: why`) outside the
// match with nothing to say they were comment text. Stopping at the last id
// puts every reason in the text after the match, where the caller can see it.
const IGNORE_RE = /(\/\/[ \t]*ignore(?:_for_file)?[ \t]*:[ \t]*)([\w/-]+(?:[ \t]*,[ \t]*[\w/-]+)*)/;

/** True for `///` doc comment lines: they document ignores, they are not ignores. */
function isDocCommentLine(line: string): boolean {
  return line.trimStart().startsWith('///');
}

/**
 * Lexical context carried from line to line. A plain per-line regex also
 * matched `// ignore:` text inside string literals and block comments, and
 * deleting "the rest of the comment" then cut a string or a `/* ... *\/` in
 * half (`'x // ignore: saropa_lints/gone'` became `'x`), and silently edited
 * multi-line test sources held in `'''` strings. Tracking strings, string
 * interpolation and (nested) block comments lets the rewriter edit only text
 * that is really a `//` line comment.
 */
type Frame =
  | { kind: 'code'; braces: number }
  | { kind: 'str'; quote: string; raw: boolean }
  | { kind: 'block' };

/** Starts a string literal at `i` (quote char there), noting raw `r'...'` and triple quotes. */
function openString(line: string, i: number): Frame {
  const ch = line[i];
  const quote = line.startsWith(ch.repeat(3), i) ? ch.repeat(3) : ch;
  // `r` is a raw prefix only when it is not the tail of an identifier (`bar'`).
  const raw = i > 0 && line[i - 1] === 'r' && !(i > 1 && /[\w$]/.test(line[i - 2]));
  return { kind: 'str', quote, raw };
}

/** Advances inside a string frame; returns the next index. */
function stepString(line: string, i: number, top: Extract<Frame, { kind: 'str' }>, stack: Frame[]): number {
  // A backslash escapes the next character, including a quote, in non-raw strings.
  if (!top.raw && line[i] === '\\') return i + 2;
  if (line.startsWith(top.quote, i)) {
    stack.pop();
    return i + top.quote.length;
  }
  // `${` switches back to code until its matching `}`.
  if (!top.raw && line.startsWith('${', i)) {
    stack.push({ kind: 'code', braces: 0 });
    return i + 2;
  }
  return i + 1;
}

/** Advances inside a code frame; returns the next index. */
function stepCode(line: string, i: number, top: Extract<Frame, { kind: 'code' }>, stack: Frame[]): number {
  const ch = line[i];
  if (line.startsWith('/*', i)) {
    stack.push({ kind: 'block' });
    return i + 2;
  }
  if (ch === "'" || ch === '"') {
    const frame = openString(line, i);
    stack.push(frame);
    return i + (frame as { quote: string }).quote.length;
  }
  if (ch === '{') top.braces++;
  // A `}` with no open brace ends a `${...}` interpolation (never the outermost frame).
  else if (ch === '}' && top.braces === 0 && stack.length > 1) stack.pop();
  else if (ch === '}') top.braces = Math.max(0, top.braces - 1);
  return i + 1;
}

/**
 * Scans one line, updating `stack`, and returns the index where a real `//`
 * line comment starts, or -1 when the line has none.
 */
function lineCommentStart(line: string, stack: Frame[]): number {
  let i = 0;
  while (i < line.length) {
    const top = stack[stack.length - 1];
    if (top.kind === 'block') {
      // Dart block comments nest, so `/*` opens another level.
      if (line.startsWith('/*', i)) stack.push({ kind: 'block' });
      else if (line.startsWith('*/', i)) stack.pop();
      i += line.startsWith('/*', i) || line.startsWith('*/', i) ? 2 : 1;
    } else if (top.kind === 'str') {
      i = stepString(line, i, top, stack);
    } else if (line.startsWith('//', i)) {
      return i;
    } else {
      i = stepCode(line, i, top, stack);
    }
  }
  // A single-quoted string cannot span lines; drop an unterminated one (a
  // syntax error in the source) so the rest of the file is still read right.
  const unterminated = stack.findIndex((f) => f.kind === 'str' && f.quote.length === 1);
  if (unterminated > 0) stack.length = unterminated;
  return -1;
}

interface Segment {
  lead: string;
  tok: string;
  trail: string;
}

function splitList(list: string): Segment[] {
  return list.split(',').map((s) => {
    const m = /^(\s*)(.*?)(\s*)$/.exec(s) ?? ['', '', s, ''];
    return { lead: m[1], tok: m[2], trail: m[3] };
  });
}

/** Rewrites rule names in `// ignore:` and `// ignore_for_file:` comments. */
export function rewriteDartIgnores(text: string, renames: RenameMap): RewriteResult {
  const findings: Finding[] = [];
  let hits = 0;
  const parts = text.split(/(\r\n|\n|\r)/); // even = line, odd = EOL
  const out: string[] = [];
  // Lexical state shared by all lines, so a `'''` string or `/*` comment
  // opened on one line is still known on the next.
  const stack: Frame[] = [{ kind: 'code', braces: 0 }];
  for (let i = 0; i < parts.length; i += 2) {
    const line = parts[i];
    const eol = parts[i + 1] ?? '';
    // Every line is scanned, edited or not, to keep the lexical state right.
    const commentAt = lineCommentStart(line, stack);
    // Doc comments that mention an ignore (`/// // ignore: saropa_lints/x`)
    // are prose, so editing them would rewrite documentation, not suppressions.
    // Only text inside the real line comment is searched, so ignore-like text
    // in a string or block comment earlier on the line is never edited.
    const found = commentAt < 0 || isDocCommentLine(line) ? null : IGNORE_RE.exec(line.slice(commentAt));
    const m = found === null ? null : { index: commentAt + found.index, 0: found[0], 1: found[1], 2: found[2] };
    if (!m) {
      out.push(line + eol);
      continue;
    }
    const lineNo = i / 2 + 1;
    const segs = splitList(m[2]);
    const overallTrail = segs[segs.length - 1].trail;
    const kept: Segment[] = [];
    const present = new Set<string>(); // normalised prefixed names already kept
    let changed = false;
    for (const s of segs) {
      const norm = s.tok.replace(/-/g, '_');
      if (norm.startsWith(PREFIX)) {
        const bare = norm.slice(PREFIX.length);
        if (renames.has(bare)) {
          const target = renames.get(bare) ?? null;
          changed = true;
          hits++;
          if (target === null) continue;
          const spelled = s.tok.includes('-') ? target.replace(/_/g, '-') : target;
          const tok = `${PREFIX}${spelled}`;
          const key = `${PREFIX}${target}`;
          if (present.has(key) || segs.some((o) => o !== s && o.tok.replace(/-/g, '_') === key)) continue;
          present.add(key);
          kept.push({ ...s, tok });
          continue;
        }
      } else if (norm && renames.has(norm)) {
        findings.push({ kind: 'bareName', name: norm, line: lineNo });
      }
      present.add(norm);
      kept.push(s);
    }
    if (!changed) {
      out.push(line + eol);
      continue;
    }
    const before = line.slice(0, m.index);
    const after = line.slice(m.index + m[0].length);
    if (kept.length === 0) {
      // Every id was removed, so the whole `// ...` tail goes, including any
      // reason after the ids. Everything after `//` is comment text; keeping
      // `after` while deleting the `//` (the old behavior) turned a reason
      // such as `(see ticket)` or `— why` into code and broke the file. The
      // reason explained an ignore that no longer exists, so it is dropped too.
      if (before.trim() === '') continue; // whole line was the comment: drop it with its EOL
      out.push(before.replace(/[ \t]+$/, '') + eol);
      continue;
    }
    const list = kept
      .map((s, idx) => (idx === 0 ? '' : s.lead) + s.tok)
      .join(',');
    // Some ids survive: keep the comment and its reason text untouched.
    out.push(before + m[1] + list + overallTrail + after + eol);
  }
  return { text: out.join(''), hits, findings };
}

const KEY_RE = /^(\s*)(["']?)([\w-]+)\2(\s*:)(.*)$/;

function indentOf(line: string): number {
  return line.length - line.trimStart().length;
}

function isBlankOrComment(line: string): boolean {
  const t = line.trim();
  return t === '' || t.startsWith('#');
}

/** Index one past the last line of the block belonging to the key at `start`. */
function blockEnd(lines: string[], start: number, indent: number): number {
  let end = start + 1;
  let last = end;
  while (end < lines.length) {
    if (!isBlankOrComment(lines[end]) && indentOf(lines[end]) <= indent) break;
    end++;
    if (!isBlankOrComment(lines[end - 1])) last = end;
  }
  return last;
}

/**
 * Rewrites rule keys.
 * - `options` (analysis_options.yaml): only direct children of
 *   `plugins: saropa_lints: diagnostics:`; `analyzer: errors:` is never touched.
 * - `custom` (analysis_options_custom.yaml): top-level keys.
 */
export function rewriteYamlKeys(
  text: string,
  renames: RenameMap,
  mode: 'options' | 'custom' = 'options',
): RewriteResult {
  const parts = text.split(/(\r\n|\n|\r)/);
  const lines: string[] = [];
  const eols: string[] = [];
  for (let i = 0; i < parts.length; i += 2) {
    lines.push(parts[i]);
    eols.push(parts[i + 1] ?? '');
  }
  const findings: Finding[] = [];
  let hits = 0;

  // Locate the line range [from, to) whose direct children are rule keys, and their indent.
  let from = -1;
  let to = -1;
  let childIndent = 0;
  if (mode === 'custom') {
    from = 0;
    to = lines.length;
    childIndent = 0;
  } else {
    const path = ['plugins', 'saropa_lints', 'diagnostics'];
    let depth = 0;
    let cursor = 0;
    let parentIndent = -1;
    for (let i = 0; i < lines.length && depth < path.length; i++) {
      const l = lines[i];
      if (isBlankOrComment(l)) continue;
      const ind = indentOf(l);
      if (ind <= parentIndent && depth > 0) break; // left the parent block without finding the next key
      const k = KEY_RE.exec(l);
      if (k && k[3] === path[depth] && (depth > 0 || ind === 0)) {
        depth++;
        parentIndent = ind;
        cursor = i;
      }
    }
    if (depth < path.length) return { text, hits: 0, findings };
    from = cursor + 1;
    to = blockEnd(lines, cursor, parentIndent);
    for (let i = from; i < to; i++) {
      if (!isBlankOrComment(lines[i])) {
        childIndent = indentOf(lines[i]);
        break;
      }
    }
  }

  const keyAt = (i: number): RegExpExecArray | null =>
    isBlankOrComment(lines[i]) || indentOf(lines[i]) !== childIndent ? null : KEY_RE.exec(lines[i]);

  const existing = new Set<string>();
  for (let i = from; i < to; i++) {
    const k = keyAt(i);
    if (k) existing.add(k[3]);
  }

  const drop = new Set<number>();
  for (let i = from; i < to; i++) {
    const k = keyAt(i);
    if (!k || !renames.has(k[3])) continue;
    const target = renames.get(k[3]) ?? null;
    hits++;
    if (target === null || existing.has(target)) {
      if (target !== null) findings.push({ kind: 'clash', name: k[3], line: i + 1 });
      const end = blockEnd(lines, i, childIndent);
      for (let j = i; j < end; j++) drop.add(j);
      continue;
    }
    lines[i] = `${k[1]}${k[2]}${target}${k[2]}${k[4]}${k[5]}`;
  }
  if (hits === 0) return { text, hits, findings };
  let result = '';
  for (let i = 0; i < lines.length; i++) if (!drop.has(i)) result += lines[i] + eols[i];
  return { text: result, hits, findings };
}

/** Rewrites rule keys under `violations.<file>` in a baseline JSON document. */
export function rewriteBaseline(json: string, renames: RenameMap): RewriteResult {
  let doc: unknown;
  try {
    doc = JSON.parse(json);
  } catch {
    return { text: json, hits: 0, findings: [] };
  }
  const violations = (doc as { violations?: unknown } | null)?.violations;
  if (violations === null || typeof violations !== 'object' || Array.isArray(violations)) {
    return { text: json, hits: 0, findings: [] };
  }
  let hits = 0;
  const files = violations as Record<string, unknown>;
  for (const file of Object.keys(files)) {
    const rules = files[file];
    if (rules === null || typeof rules !== 'object' || Array.isArray(rules)) continue;
    const src = rules as Record<string, unknown>;
    if (!Object.keys(src).some((k) => renames.has(k))) continue;
    const next: Record<string, unknown> = {};
    for (const key of Object.keys(src)) {
      if (!renames.has(key)) {
        if (key in next) next[key] = mergeLines(next[key], src[key]);
        else next[key] = src[key];
        continue;
      }
      hits++;
      const target = renames.get(key) ?? null;
      if (target === null) continue;
      if (target in next) next[target] = mergeLines(next[target], src[key]);
      else if (target in src) next[target] = mergeLines(src[target], src[key]);
      else next[target] = src[key];
    }
    files[file] = next;
  }
  if (hits === 0) return { text: json, hits, findings: [] };
  const indent = /^[ \t]+(?=")/m.exec(json)?.[0] ?? '  ';
  const eol = json.includes('\r\n') ? '\r\n' : '\n';
  let text = JSON.stringify(doc, null, indent).replace(/\n/g, eol);
  if (/(\r?\n)$/.test(json)) text += eol;
  return { text, hits, findings: [] };
}

function mergeLines(a: unknown, b: unknown): unknown {
  if (!Array.isArray(a) || !Array.isArray(b)) return a;
  return [...new Set([...(a as number[]), ...(b as number[])])].sort((x, y) => x - y);
}
