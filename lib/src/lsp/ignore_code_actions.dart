/// Text edits behind the language server's "Ignore `<rule>` for this line" and
/// "Ignore `<rule>` for this file" code actions.
///
/// Why the server builds these itself: when the standalone LSP server is on,
/// the extension turns the analyzer plugin off, and with it the analysis
/// server's built-in ignore fixes (see `lib/src/ignore_fixes.dart`). Without
/// these, a saropa_lints finding in LSP mode could only be suppressed by
/// typing the comment by hand.
///
/// Pure functions over file text (no server state, no I/O) so placement,
/// merging, CRLF and string-literal handling are unit-testable.
library;

import 'package:analyzer/dart/analysis/utilities.dart' show parseString;
import 'package:analyzer/dart/ast/token.dart' show Token, TokenType;

import '../scan/ignore_directive_parser.dart'
    show
        canonicalIgnoreId,
        ignoreFileDirective,
        ignoreLineDirective,
        parseIgnoreIdList;

/// Title of the line-level ignore action. English only: the Dart server has
/// no localization layer, and every other LSP fix title (FixKind messages)
/// is English too, so these follow the same convention. Kept here as the
/// single source of the wording.
String ignoreLineActionTitle(String rule) => 'Ignore $rule for this line';

/// Title of the file-level ignore action. See [ignoreLineActionTitle].
String ignoreFileActionTitle(String rule) => 'Ignore $rule for this file';

/// One LSP TextEdit: a 0-based (line, character) insertion point and the
/// text to insert. Every ignore edit is a pure insertion, so no end position
/// is carried.
typedef IgnoreInsertion = ({int line, int character, String text});

/// Plans ignore-comment insertions for one file's content.
///
/// Built once per code-action request and reused for every diagnostic in
/// it, so the file is split and tokenized only once.
class IgnoreEditPlanner {
  /// Splits [content] into lines and records which lines begin inside a
  /// multi-line string literal.
  IgnoreEditPlanner(String content)
    : _lines = content.split('\n'),
      _eol = content.contains('\r\n') ? '\r\n' : '\n',
      _stringInteriorLines = _linesStartingInsideString(content);

  /// Lines without their `\n`; a CRLF file keeps a trailing `\r` on each.
  final List<String> _lines;

  /// The file's own line ending, so an inserted line never mixes endings.
  final String _eol;

  /// 0-based lines whose first character is inside a string literal. An
  /// edit that starts such a line, or treats its text as a comment, would
  /// change the string instead of adding a directive.
  final Set<int> _stringInteriorLines;

  /// Insertion that makes `// ignore:` cover 0-based [line] for [rule], or
  /// null when no safe insertion exists (the line begins inside a
  /// multi-line string, or is out of range).
  IgnoreInsertion? lineIgnore(String rule, int line) {
    if (line < 0 || line >= _lines.length) return null;
    // A standalone comment above [line] would land inside the string.
    if (_stringInteriorLines.contains(line)) return null;
    final merged = _mergeIntoLineAbove(rule, line);
    if (merged != null) return merged;
    final indent = _indentOf(_lines[line]);
    return (line: line, character: 0, text: '$indent// ignore: $rule$_eol');
  }

  /// Insertion that makes `// ignore_for_file:` cover [rule]: merged into
  /// the first existing directive, else a new line after the file header.
  IgnoreInsertion? fileIgnore(String rule) {
    for (var i = 0; i < _lines.length; i++) {
      final merge = _mergeAt(i, ignoreFileDirective, rule);
      // A directive that already names the rule needs no edit; the finding
      // would not have been published, so this is only a race guard.
      if (merge == _alreadyListed) return null;
      if (merge != null) return merge;
    }
    return _newFileDirective(rule);
  }

  /// Appends [rule] to a standalone `// ignore:` on the line above [line].
  /// A trailing inline `// ignore:` is not merged into: a `//` after code
  /// may sit inside a one-line string, which only a full parse could tell.
  IgnoreInsertion? _mergeIntoLineAbove(String rule, int line) {
    if (line == 0) return null;
    final merge = _mergeAt(line - 1, ignoreLineDirective, rule);
    // Already listed but the finding still shows: fall through to a fresh
    // comment rather than offer a no-op edit.
    return merge == _alreadyListed ? null : merge;
  }

  /// Insertion appending `, rule` to the id list of a standalone directive
  /// matching [pattern] on [line]; [_alreadyListed] when the list already
  /// names the rule; null when [line] holds no such directive.
  IgnoreInsertion? _mergeAt(int line, RegExp pattern, String rule) {
    final text = _lines[line];
    final trimmed = text.trimLeft();
    // Only a real, standalone line comment: not a doc comment, not text
    // inside a multi-line string that merely looks like a directive.
    if (!trimmed.startsWith('//') || trimmed.startsWith('///')) return null;
    if (_stringInteriorLines.contains(line)) return null;
    // ignoreLineDirective cannot match `ignore_for_file` (colon must follow
    // `ignore` directly), so the two patterns never cross-merge.
    final match = pattern.firstMatch(text);
    if (match == null) return null;
    final list = parseIgnoreIdList(match.group(1)!);
    if (list.ids.isEmpty) return null;
    if (list.ids.map(canonicalIgnoreId).contains(rule)) return _alreadyListed;
    // Group 1 is the pattern's tail `(.*)`, so it ends where the match
    // ends; Dart's RegExpMatch exposes no per-group start offset.
    final listStart = match.end - match.group(1)!.length;
    // Insert right after the last id so a ` -- reason` and a CRLF `\r`
    // that follow the list stay untouched.
    return (line: line, character: listStart + list.listEnd, text: ', $rule');
  }

  /// New `// ignore_for_file:` placed after any leading header comment
  /// (copyright, license, shebang), separated by blank lines so it neither
  /// glues onto the header nor onto the first declaration.
  IgnoreInsertion _newFileDirective(String rule) {
    final at = _headerEnd();
    final directive = '// ignore_for_file: $rule$_eol';
    final nextIsBlank = at < _lines.length && _lines[at].trim().isEmpty;
    final before = at > 0 ? _eol : '';
    final after = nextIsBlank || at >= _lines.length ? '' : _eol;
    return (line: at, character: 0, text: '$before$directive$after');
  }

  /// 0-based line just past the leading header: a shebang plus `//` and
  /// `/* */` comment lines at the very top. Doc comments (`///`, `/**`)
  /// end the header: they belong to the `library` directive or first
  /// declaration and must stay attached to it.
  int _headerEnd() {
    var i = 0;
    if (_lines.isNotEmpty && _lines.first.startsWith('#!')) i++;
    while (i < _lines.length) {
      final t = _lines[i].trim();
      if (t.startsWith('///') || t.startsWith('/**')) break;
      if (t.startsWith('//')) {
        i++;
      } else if (t.startsWith('/*')) {
        i = _blockCommentEnd(i) + 1;
      } else {
        break;
      }
    }
    return i;
  }

  /// Line holding the `*/` that closes the block comment opened on [start].
  int _blockCommentEnd(int start) {
    for (var i = start; i < _lines.length; i++) {
      // The opening `/*` itself is skipped so `/*/` is not read as closed.
      final from = i == start ? _lines[i].indexOf('/*') + 2 : 0;
      if (_lines[i].indexOf('*/', from) >= 0) return i;
    }
    return _lines.length - 1;
  }
}

/// Sentinel from [IgnoreEditPlanner._mergeAt]: the directive already lists
/// the rule. Distinct from null ("no directive here") so callers can stop
/// searching instead of adding a duplicate.
const IgnoreInsertion _alreadyListed = (line: -1, character: -1, text: '');

/// Leading spaces/tabs of [line], so an inserted comment lines up with the
/// code it covers.
String _indentOf(String line) {
  final match = RegExp(r'^[ \t]*').firstMatch(line);
  return match?.group(0) ?? '';
}

/// 0-based lines that begin inside a string literal of [content].
///
/// Uses the analyzer's scanner rather than a regex: only a real tokenizer
/// knows where `'''`, raw strings and interpolations start and end. Any
/// string token whose lexeme spans a newline makes every line after its
/// first line (up to its last) start inside the string.
Set<int> _linesStartingInsideString(String content) {
  final result = <int>{};
  final unit = parseString(content: content, throwIfDiagnostics: false).unit;
  final lineInfo = unit.lineInfo;
  Token? token = unit.beginToken;
  while (token != null && token.type != TokenType.EOF) {
    if (token.type == TokenType.STRING && token.lexeme.contains('\n')) {
      final first = lineInfo.getLocation(token.offset).lineNumber - 1;
      final last = lineInfo.getLocation(token.end).lineNumber - 1;
      for (var l = first + 1; l <= last; l++) {
        result.add(l);
      }
    }
    token = token.next;
  }
  return result;
}
