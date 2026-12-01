/// Strict parser for `// ignore:` and `// ignore_for_file:` directives, used
/// where a directive's ids are JUDGED (stale-ignore detection, unknown-id
/// audit) and where they are REWRITTEN (the stale-ignore fixer).
///
/// Judging needs a stricter reading than suppression does. A judged id can
/// end up deleted from source, so anything that is not plainly an id (prose
/// after the list, `type=lint`, a rationale that happens to contain commas)
/// must never be read as one. The looser `_extractRuleNames` in
/// `stale_ignore_detector.dart` stays for suppression filtering, where a
/// misread name only means one extra or one fewer finding is filtered.
library;

/// Which directive form a comment uses.
enum IgnoreScope {
  /// `// ignore:`: covers one line (the next line, or its own line inline).
  line,

  /// `// ignore_for_file:`: covers the whole file.
  file,
}

/// Plugin prefix the analyzer uses for saropa_lints codes. An id written
/// with it can only belong to this package, which is what lets the judging
/// code act on hyphenated spellings and unknown names it would otherwise
/// have to leave alone.
const String saropaIgnorePrefix = 'saropa_lints/';

/// Matches `// ignore:` (group 1 = everything after the colon). `ignore`
/// followed by `_for_file` does not match, because the colon must follow
/// `ignore` directly (whitespace allowed).
final RegExp ignoreLineDirective = RegExp(r'//\s*ignore\s*:\s*(.*)');

/// Matches `// ignore_for_file:` (group 1 = everything after the colon).
final RegExp ignoreFileDirective = RegExp(r'//\s*ignore_for_file\s*:\s*(.*)');

/// One id: an optional `plugin/` prefix, then a name of word characters and
/// hyphens. Hyphens are allowed because both the reporter and other plugins
/// (DCM) accept hyphenated names; whether one is judged is decided later.
final RegExp _idPattern = RegExp(r'(?:[A-Za-z_][\w\-]*/)?[A-Za-z_][\w\-]*');

/// The leading id list of a directive's text, plus the untouched remainder.
///
/// [ids] are the ids in source order, exactly as written. [listEnd] is the
/// offset in the parsed text just after the last id; everything from there
/// on (a ` -- reason`, trailing prose, a CRLF `\r`) is not part of the list
/// and is preserved verbatim when the list is rewritten.
typedef IgnoreIdList = ({List<String> ids, int listEnd});

/// Reads the comma-separated id list at the start of [text].
///
/// Stops at the first thing that is not `id` or `, id`. An id must be
/// followed by whitespace, a comma, or the end: `type=lint` therefore yields
/// no id at all instead of a bogus `type`, and `a -- reason, b` yields only
/// `a` (the `b` is inside the rationale, so it is prose, not an entry).
IgnoreIdList parseIgnoreIdList(String text) {
  final ids = <String>[];
  var pos = _skipSpaces(text, 0);
  var listEnd = 0;
  while (pos < text.length) {
    final match = _idPattern.matchAsPrefix(text, pos);
    // Not an id here: the list (if any) ended at the previous id.
    if (match == null || !_endsId(text, match.end)) break;
    ids.add(match.group(0)!);
    listEnd = match.end;
    pos = _skipSpaces(text, match.end);
    // A comma continues the list; anything else ends it.
    if (pos >= text.length || text[pos] != ',') break;
    pos = _skipSpaces(text, pos + 1);
  }
  return (ids: ids, listEnd: listEnd);
}

/// Whether the character at [index] may follow an id (end, comma, space).
/// Rejects `type=lint`, `foo.bar` and similar non-id shapes.
bool _endsId(String text, int index) {
  if (index >= text.length) return true;
  final ch = text[index];
  return ch == ',' || ch.trim().isEmpty;
}

/// First index at or after [from] that is not a space or tab.
int _skipSpaces(String text, int from) {
  var i = from;
  // Only horizontal space: a `\r` (CRLF) is left in the remainder so the
  // rewritten line keeps its line ending.
  while (i < text.length && (text[i] == ' ' || text[i] == '\t')) {
    i++;
  }
  return i;
}

/// [id] without the `saropa_lints/` prefix.
String bareIgnoreId(String id) => id.startsWith(saropaIgnorePrefix)
    ? id.substring(saropaIgnorePrefix.length)
    : id;

/// [id] with the prefix removed and hyphens turned into underscores: the
/// form the reporter's comment matching treats as equal to the rule name.
String canonicalIgnoreId(String id) => bareIgnoreId(id).replaceAll('-', '_');

/// One parsed directive comment.
class IgnoreDirective {
  const IgnoreDirective({
    required this.scope,
    required this.commentLine,
    required this.targetLine,
    required this.ids,
    required this.commentText,
  });

  /// Line-level or file-wide.
  final IgnoreScope scope;

  /// 1-based line the comment is on.
  final int commentLine;

  /// 1-based line a line-level comment covers (next line when standalone,
  /// its own line when inline). 0 for a file-wide directive, which covers
  /// no single line.
  final int targetLine;

  /// Ids exactly as written (prefix and hyphens kept), in source order.
  final List<String> ids;

  /// The comment line, trimmed, for reports.
  final String commentText;
}

/// Every `// ignore:` and `// ignore_for_file:` comment in [content].
///
/// Doc comments (`///`) are skipped: a dartdoc example that shows a directive
/// is documentation, not a directive. String literals that contain directive
/// text are not detected (that needs a full parse); the coverage gate still
/// keeps any such line, because no finding can be pinned to it.
List<IgnoreDirective> parseIgnoreDirectives(String content) {
  final directives = <IgnoreDirective>[];
  final lines = content.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trimLeft().startsWith('///')) continue;
    final directive = _parseLine(line, i + 1);
    if (directive != null) directives.add(directive);
  }
  return directives;
}

/// The directive on [line] (1-based [lineNumber]), or null when there is
/// none or its list holds no id.
IgnoreDirective? _parseLine(String line, int lineNumber) {
  // ignore_for_file is checked first only for clarity: the two patterns
  // cannot both match one comment (see [ignoreLineDirective]).
  final fileMatch = ignoreFileDirective.firstMatch(line);
  final lineMatch = fileMatch == null
      ? ignoreLineDirective.firstMatch(line)
      : null;
  final match = fileMatch ?? lineMatch;
  if (match == null) return null;
  final ids = parseIgnoreIdList(match.group(1)!).ids;
  if (ids.isEmpty) return null;
  final isFile = fileMatch != null;
  // Standalone (`//` first on the line) covers the next line; inline covers
  // its own line. Same convention the Dart analyzer uses.
  final standalone = line.trimLeft().startsWith('//');
  return IgnoreDirective(
    scope: isFile ? IgnoreScope.file : IgnoreScope.line,
    commentLine: lineNumber,
    targetLine: isFile ? 0 : (standalone ? lineNumber + 1 : lineNumber),
    ids: ids,
    commentText: line.trim(),
  );
}
