/// Detects stale `// ignore:` comments that suppress diagnostics which no
/// longer fire on the target line.
///
/// The reporter honors `// ignore:` during a normal scan and drops the
/// finding, so a normal scan's diagnostics cannot judge staleness: a live
/// comment looks exactly like a dead one. The stale modes scan through
/// `runStaleIgnoreScan`, which arms `StaleIgnoreProbe` so every finding is
/// reported and the scan's coverage is recorded. [filterIgnoredDiagnostics]
/// also applies suppression after scanning, for findings the reporter's own
/// checks do not cover (e.g. `atOffset` reports).
///
/// Three Dart conventions are handled:
/// - Standalone `// ignore:` on its own line: suppresses the NEXT line.
/// - Inline `// ignore:` at the end of a code line: suppresses THAT line.
/// - `// ignore_for_file:` anywhere: suppresses the rule in the whole file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/src/ignore_alias_registry.dart';
import 'package:saropa_lints/src/rule_name_utils.dart' show allSaropaRuleNames;

import 'ignore_directive_parser.dart';
import 'scan_diagnostic.dart';
import 'stale_ignore_probe.dart' show StaleIgnoreCoverage;

/// A single stale ignore finding: an ignore directive whose suppressed rule
/// did not produce a diagnostic on the target line.
class StaleIgnore {
  const StaleIgnore({
    required this.filePath,
    required this.commentLine,
    required this.targetLine,
    required this.ruleName,
    required this.commentText,
    this.fileWide = false,
  });

  /// Path to the file containing the stale ignore.
  final String filePath;

  /// 1-based line number where the `// ignore:` comment appears.
  final int commentLine;

  /// 1-based line number the ignore was intended to suppress (same line for
  /// inline ignores, next line for standalone ignores). 0 for a [fileWide]
  /// entry, which covers the whole file rather than one line.
  final int targetLine;

  /// The saropa rule name referenced in the ignore directive (canonical
  /// form: no `saropa_lints/` prefix, underscores).
  final String ruleName;

  /// The full text of the ignore comment (trimmed).
  final String commentText;

  /// True for an entry of a `// ignore_for_file:` directive: its rule ran
  /// over the whole file and reported nothing anywhere in it. A bool rather
  /// than an enum so this exported class gains no new public type.
  final bool fileWide;

  @override
  String toString() => fileWide
      ? '$filePath:$commentLine  $ruleName  (file-wide)  $commentText'
      : '$filePath:$commentLine  $ruleName  (target line '
            '$targetLine)  $commentText';
}

/// Normalizes a file path for use as a lookup key so that backslash vs
/// forward slash differences and drive-letter casing on Windows do not
/// cause silent match failures between diagnostic paths and parsed-file
/// paths.
String _normalizePath(String path) {
  // Normalize separators to forward slashes (Windows backslashes).
  var normalized = path.replaceAll(r'\', '/');

  // Lowercase the drive letter on Windows (e.g., 'D:/foo' -> 'd:/foo')
  // so that 'd:/src/file.dart' and 'D:/src/file.dart' produce the same key.
  if (normalized.length >= 2 &&
      normalized[1] == ':' &&
      normalized.codeUnitAt(0) >= 0x41 && // 'A'
      normalized.codeUnitAt(0) <= 0x5A) {
    // 'Z'
    normalized =
        String.fromCharCode(normalized.codeUnitAt(0) + 32) +
        normalized.substring(1);
  }

  return normalized;
}

/// Matches `// ignore:` directives (not `// ignore_for_file:`). Captures
/// everything after the colon so individual rule names can be extracted.
/// Anchored to `//` so it won't match inside strings or block comments.
final RegExp _ignoreLinePattern = RegExp(r'//\s*ignore\s*:\s*(.+)');

/// Splits a comma-separated rule list into individual names, stripping the
/// `saropa_lints/` plugin prefix when present so the name matches the
/// diagnostic's `ruleName` field.
List<String> _extractRuleNames(String ruleList) {
  return ruleList
      .split(',')
      .map((s) => s.trim())
      // Strip trailing rationale comments after ` -- ` (double dash only).
      // Single-dash ` - ` was removed because it could falsely truncate
      // multi-rule ignore lists or rationale text that starts with a dash.
      // Saropa rule names use underscores, so hyphens in a comment always
      // belong to the rationale, never to a rule name.
      .map((s) {
        final dashIdx = s.indexOf(' --');
        if (dashIdx >= 0) return s.substring(0, dashIdx).trim();
        return s;
      })
      // Remove plugin prefix so we match against bare rule names, and resolve
      // a `saropa_lints/<alias>` to its current rule: the reporter honors that
      // exact form (never an unprefixed alias), so this filtering must too or
      // the two disagree about which findings a comment hides.
      .map((s) {
        if (!s.startsWith(saropaIgnorePrefix)) return s;
        final bare = s.substring(saropaIgnorePrefix.length);
        return IgnoreAliasRegistry.ruleForAlias(bare) ?? bare;
      })
      .where((s) => s.isNotEmpty)
      .toList();
}

/// Returns true when [line] contains only a comment (no code before `//`).
bool _isStandaloneComment(String line) {
  final trimmed = line.trimLeft();
  return trimmed.startsWith('//');
}

/// Parsed ignore directive from a source file, before staleness is checked.
class _IgnoreEntry {
  _IgnoreEntry({
    required this.filePath,
    required this.commentLine,
    required this.targetLine,
    required this.ruleName,
    required this.commentText,
  });

  final String filePath;
  final int commentLine;
  final int targetLine;
  final String ruleName;
  final String commentText;
}

/// Parses all `// ignore:` directives referencing saropa_lints rules from
/// [content]. Returns one entry per rule name per ignore comment.
///
/// Only includes rules that exist in the saropa_lints registry — ignore
/// directives for core Dart lints or unknown names are skipped, since we
/// can only verify staleness for rules the scan actually runs.
List<_IgnoreEntry> _parseIgnoreComments(String content, String filePath) {
  final lines = content.split('\n');
  final entries = <_IgnoreEntry>[];

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final match = _ignoreLinePattern.firstMatch(line);
    if (match == null) continue;

    // Skip doc comments (`///`). A dartdoc example showing
    // `// ignore: rule_name` would otherwise be detected as a real
    // ignore directive. String-literal detection is not handled here
    // because it is low risk and would require full parsing.
    if (line.trimLeft().startsWith('///')) continue;

    // Skip `// ignore_for_file:` — this parser serves line-level filtering
    // only. File-wide entries are filtered in [filterIgnoredDiagnostics] and
    // judged through `parseIgnoreDirectives`.
    if (line.contains('ignore_for_file')) continue;

    final commentLine = i + 1; // 1-based
    final ruleNames = _extractRuleNames(match.group(1)!);
    final commentText = line.trim();

    // Standalone comment (only `//` on the line): suppresses the next line.
    // Inline comment (code before `//`): suppresses the same line.
    final standalone = _isStandaloneComment(line);
    final targetLine = standalone ? commentLine + 1 : commentLine;

    for (final name in ruleNames) {
      // Only track saropa rules — we can't verify staleness for rules
      // outside the saropa_lints registry.
      if (!allSaropaRuleNames.contains(name)) continue;

      entries.add(
        _IgnoreEntry(
          filePath: filePath,
          commentLine: commentLine,
          targetLine: targetLine,
          ruleName: name,
          commentText: commentText,
        ),
      );
    }
  }
  return entries;
}

/// 1-based lines of [content] on which a `// ignore:` comment silences
/// [rule]. Shared with the accepted-findings `max` count, which must skip
/// ignored findings the same way [filterIgnoredDiagnostics] does.
Set<int> commentIgnoredLines(String content, String rule) => {
  for (final e in _parseIgnoreComments(content, ''))
    if (e.ruleName == rule) e.targetLine,
};

/// Detects stale `// ignore:` comments across the given [files] by comparing
/// them against [diagnostics] from a scan run.
///
/// A stale ignore is one where the scan did not produce a diagnostic for the
/// referenced rule on the target line — meaning the diagnostic no longer fires
/// and the ignore comment is dead weight.
///
/// [diagnostics] must include findings a comment would hide, which a normal
/// scan does not (the reporter drops them), so callers get both arguments
/// from `runStaleIgnoreScan`. With [coverage], a comment is judged only when
/// its rule ran, its file was fully walked, and the reporter hid no finding
/// of that rule on a line the parser cannot place; anything else is kept.
/// Without [coverage] the caller vouches that [diagnostics] is complete.
///
/// Both directive forms are judged. A `// ignore:` entry is stale when its
/// rule reported nothing on the target line; a `// ignore_for_file:` entry
/// is stale when its rule reported nothing anywhere in the file (see
/// [StaleIgnoreCoverage.canJudgeFile]). Only entries that certainly name a
/// saropa_lints rule are judged (see [_isJudgedId]); unknown and alias ids
/// are reported separately by `auditIgnoreIds`, never as stale.
List<StaleIgnore> detectStaleIgnores({
  required List<ScanDiagnostic> diagnostics,
  required List<String> files,
  StaleIgnoreCoverage? coverage,
}) {
  final fired = _FiredIndex(diagnostics);
  final stale = <StaleIgnore>[];
  for (final filePath in files) {
    final file = File(filePath);
    if (!file.existsSync()) continue;
    final directives = parseIgnoreDirectives(file.readAsStringSync());
    final judge = _FileJudge(
      filePath,
      fired,
      coverage,
      _lineTargetsByRule(directives),
    );
    for (final directive in directives) {
      // Each id is judged on its own, so stale, live, alias and foreign ids
      // sharing one comment never affect each other's verdict.
      for (final id in directive.ids) {
        if (!_isJudgedId(id)) continue;
        final rule = canonicalIgnoreId(id);
        if (!judge.isStale(directive, rule)) continue;
        stale.add(
          StaleIgnore(
            filePath: filePath,
            commentLine: directive.commentLine,
            targetLine: directive.targetLine,
            ruleName: rule,
            commentText: directive.commentText,
            fileWide: directive.scope == IgnoreScope.file,
          ),
        );
      }
    }
  }
  return stale;
}

/// Judges the entries of one file. Holds the per-file context so each
/// check needs only the directive and rule.
class _FileJudge {
  _FileJudge(this.filePath, this.fired, this.coverage, this.lineTargets);

  final String filePath;
  final _FiredIndex fired;

  /// Null when the caller vouches the diagnostics are complete.
  final StaleIgnoreCoverage? coverage;

  /// See [_lineTargetsByRule].
  final Map<String, Set<int>> lineTargets;

  /// Whether [rule]'s entry in [directive] is stale.
  bool isStale(IgnoreDirective directive, String rule) =>
      directive.scope == IgnoreScope.file
      ? _fileEntryIsStale(rule)
      : _lineEntryIsStale(rule, directive.targetLine);

  /// A line-level entry is stale when coverage allows judging it and [rule]
  /// reported nothing on [targetLine].
  bool _lineEntryIsStale(String rule, int targetLine) {
    final targets = lineTargets[rule] ?? const <int>{};
    // No positive evidence the rule could have reported here: keep the
    // comment rather than risk deleting one that is still needed.
    if (coverage != null && !coverage!.canJudge(filePath, rule, targets)) {
      return false;
    }
    return !fired.onLine(filePath, targetLine, rule);
  }

  /// A file-wide entry is stale when coverage allows judging the whole file
  /// and [rule] reported nothing anywhere in it. Removing such an entry
  /// cannot expose a finding, so it cannot clash with removing a line-level
  /// entry for the same rule in the same pass: both need zero findings.
  bool _fileEntryIsStale(String rule) {
    if (coverage != null && !coverage!.canJudgeFile(filePath, rule)) {
      return false;
    }
    return !fired.inFile(filePath, rule);
  }
}

/// Whether [id] (as written in a directive) may be judged stale.
///
/// It must name a current saropa_lints rule. A hyphenated spelling is judged
/// only with the `saropa_lints/` prefix: the reporter honors `avoid-x` for
/// rule `avoid_x`, but DCM's ids are hyphenated too, so a bare `avoid-x` may
/// be another plugin's live suppression and deleting it would expose its
/// findings. An alias is never judged, even though `saropa_lints/<alias>` is
/// honored: the audit reports it for updating, and it is not a current id.
bool _isJudgedId(String id) {
  final rule = canonicalIgnoreId(id);
  if (!allSaropaRuleNames.contains(rule)) return false;
  return !bareIgnoreId(id).contains('-') || id.startsWith(saropaIgnorePrefix);
}

/// The current rule an exact `saropa_lints/<alias>` [id] suppresses, or null
/// (not prefixed, not an alias, or a spelling the reporter does not match).
String? _honoredAliasRule(String id) {
  if (!id.startsWith(saropaIgnorePrefix)) return null;
  return IgnoreAliasRegistry.ruleForAlias(bareIgnoreId(id));
}

/// For each saropa rule, every line a `// ignore:` naming it (in ANY
/// spelling, judged or not) points at. The coverage check needs all lines
/// the reporter honors, so an unjudged hyphenated comment still counts as a
/// place where a hidden finding is accounted for.
Map<String, Set<int>> _lineTargetsByRule(List<IgnoreDirective> directives) {
  final targets = <String, Set<int>>{};
  for (final d in directives) {
    if (d.scope != IgnoreScope.line) continue;
    for (final id in d.ids) {
      // A `saropa_lints/<alias>` hides findings of its current rule, so its
      // line counts as a place a hidden finding is accounted for. Without this
      // the coverage gate would see an unexplained hidden finding and refuse
      // to judge that rule's other comments.
      final rule = _honoredAliasRule(id) ?? canonicalIgnoreId(id);
      if (!allSaropaRuleNames.contains(rule)) continue;
      targets.putIfAbsent(rule, () => <int>{}).add(d.targetLine);
    }
  }
  return targets;
}

/// Lookup of which rules reported where, built once per detection so each
/// entry check is O(1) instead of a pass over every diagnostic. Paths are
/// normalized so separator and drive-letter casing differences on Windows
/// do not cause silent key mismatches.
class _FiredIndex {
  _FiredIndex(List<ScanDiagnostic> diagnostics) {
    for (final d in diagnostics) {
      final path = _normalizePath(d.filePath);
      _byLine.putIfAbsent('$path:${d.line}', () => <String>{}).add(d.ruleName);
      _byFile.putIfAbsent(path, () => <String>{}).add(d.ruleName);
    }
  }

  /// `normalizedPath:line` -> rules reported on that line.
  final Map<String, Set<String>> _byLine = {};

  /// `normalizedPath` -> rules reported anywhere in that file.
  final Map<String, Set<String>> _byFile = {};

  /// Whether [rule] reported on [line] of [filePath].
  bool onLine(String filePath, int line, String rule) =>
      _byLine['${_normalizePath(filePath)}:$line']?.contains(rule) ?? false;

  /// Whether [rule] reported anywhere in [filePath].
  bool inFile(String filePath, String rule) =>
      _byFile[_normalizePath(filePath)]?.contains(rule) ?? false;
}

/// Result of fixing stale ignores in a single file: tracks the count of
/// removed ignore directives and the rewritten file content.
class StaleIgnoreFixResult {
  const StaleIgnoreFixResult({
    required this.filePath,
    required this.removedCount,
  });

  /// Path to the file that was modified.
  final String filePath;

  /// Number of stale ignore directives removed from this file.
  final int removedCount;
}

/// Removes stale ignore directives from the source files they appear in.
///
/// For each stale ignore:
/// - Standalone comment (entire line is `// ignore: ...`): removes the line.
/// - Inline comment (code before `// ignore: ...`): strips the ignore portion,
///   preserving the code.
/// - Multi-rule ignore where only SOME rules are stale: removes only the stale
///   rule names from the comma-separated list, keeping the non-stale ones and
///   any ` -- reason` that follows the list.
/// - `// ignore_for_file:` entries ([StaleIgnore.fileWide]) follow the same
///   rules: only the stale ids are pruned, and the line goes when none remain.
///
/// Passing a subset of the detector's output removes only that subset, which
/// is how the per-id quick fix removes one id from one comment.
///
/// Returns one [StaleIgnoreFixResult] per modified file. Files with no
/// modifications (e.g. all ignores already removed by a prior pass) are
/// excluded from the result.
List<StaleIgnoreFixResult> fixStaleIgnores(List<StaleIgnore> staleIgnores) {
  if (staleIgnores.isEmpty) return [];

  // Group by file so we process each file once, applying all removals in a
  // single pass from bottom to top (reverse line order prevents index shift).
  final byFile = <String, List<StaleIgnore>>{};
  for (final s in staleIgnores) {
    byFile.putIfAbsent(s.filePath, () => []).add(s);
  }

  final results = <StaleIgnoreFixResult>[];

  for (final entry in byFile.entries) {
    final result = _fixFileStaleIgnores(entry.key, entry.value);
    if (result != null) results.add(result);
  }

  return results;
}

/// Applies stale-ignore removals to a single file. Returns null if the file
/// could not be read or no changes were made.
StaleIgnoreFixResult? _fixFileStaleIgnores(
  String filePath,
  List<StaleIgnore> staleIgnores,
) {
  final file = File(filePath);
  if (!file.existsSync()) return null;

  final content = file.readAsStringSync();
  final lines = content.split('\n');
  var removedCount = 0;

  // Group stale ignores by comment line so multi-rule lines get one pass.
  final byCommentLine = <int, List<StaleIgnore>>{};
  for (final s in staleIgnores) {
    byCommentLine.putIfAbsent(s.commentLine, () => []).add(s);
  }

  // Process lines bottom-to-top so removing a line doesn't shift the indices
  // of lines we haven't processed yet.
  final sortedLines = byCommentLine.keys.toList()
    ..sort((a, b) => b.compareTo(a));

  for (final commentLine in sortedLines) {
    final staleOnLine = byCommentLine[commentLine]!;
    final lineIdx = commentLine - 1; // Convert 1-based to 0-based.
    if (lineIdx < 0 || lineIdx >= lines.length) continue;

    final removed = _processLine(lines, lineIdx, staleOnLine);
    removedCount += removed;
  }

  if (removedCount == 0) return null;

  // Write back with the same line-ending style. The split('\n') + join('\n')
  // preserves LF; if the original used CRLF, the \r is kept as part of each
  // line element (split only on \n).
  file.writeAsStringSync(lines.join('\n'));

  return StaleIgnoreFixResult(filePath: filePath, removedCount: removedCount);
}

/// Processes a single source line that contains stale ignore directives.
/// Mutates [lines] in place. Returns the number of stale rules removed.
int _processLine(
  List<String> lines,
  int lineIdx,
  List<StaleIgnore> staleOnLine,
) {
  final line = lines[lineIdx];
  // One comment line holds one directive, so every entry on it shares the
  // directive form; pick the matching pattern (ignore vs ignore_for_file).
  final fileWide = staleOnLine.first.fileWide;
  final match = (fileWide ? ignoreFileDirective : ignoreLineDirective)
      .firstMatch(line);
  if (match == null) return 0;

  // Same strict list reading the detector used, so the ids removed here are
  // exactly the ids that were judged.
  final listText = match.group(1)!;
  final parsed = parseIgnoreIdList(listText);
  final staleNames = staleOnLine.map((s) => s.ruleName).toSet();
  final kept = <String>[];
  var removed = 0;
  for (final id in parsed.ids) {
    // Only a judged spelling goes: a bare hyphenated id with the same name
    // may belong to another plugin (see _isJudgedId) and stays.
    if (_isJudgedId(id) && staleNames.contains(canonicalIgnoreId(id))) {
      removed++;
    } else {
      kept.add(id);
    }
  }
  if (removed == 0) return 0;

  if (kept.isEmpty) {
    // Every id is stale: the whole comment goes, rationale included, since
    // the rationale only explains the suppression being removed.
    _removeEntireIgnore(lines, lineIdx, match.start);
  } else {
    // Some ids stay: rebuild the list and keep everything after it verbatim.
    // Bug fixed here: the old rebuild split on commas and dropped the
    // ` -- reason` whenever the stale id was the last one in the list.
    final keyword = fileWide ? 'ignore_for_file' : 'ignore';
    final rest = listText.substring(parsed.listEnd);
    lines[lineIdx] =
        '${line.substring(0, match.start)}// $keyword: ${kept.join(', ')}$rest';
  }
  // Count per id, not per comment, so the per-file tally matches the
  // number of StaleIgnore entries resolved.
  return removed;
}

/// Removes the whole directive comment starting at [commentStart] of line
/// [lineIdx]. A standalone comment line is deleted; an inline comment is
/// stripped and the code before it kept.
void _removeEntireIgnore(List<String> lines, int lineIdx, int commentStart) {
  final line = lines[lineIdx];
  if (_isStandaloneComment(line)) {
    lines.removeAt(lineIdx);
    return;
  }
  // Bug fixed here: trimRight() also removed the `\r` of a CRLF line (the
  // file is split on `\n` only), leaving one LF line in a CRLF file.
  final eol = line.endsWith('\r') ? '\r' : '';
  lines[lineIdx] = line.substring(0, commentStart).trimRight() + eol;
}

/// Matches `// ignore_for_file:` directives. Captures the rule list after
/// the colon for extraction via [_extractRuleNames].
final RegExp _ignoreForFilePattern = RegExp(r'//\s*ignore_for_file\s*:\s*(.+)');

/// Removes diagnostics that are suppressed by `// ignore:` or
/// `// ignore_for_file:` directives in the source files.
///
/// The scan CLI deliberately does not honor ignore directives during rule
/// execution (so stale-ignore detection can compare ignores against actual
/// diagnostics). This function applies the suppression AFTER scanning, so
/// callers that need the full unfiltered set (stale-ignore detection) can
/// still get it, while the default output path (Problems panel, JSON) only
/// shows diagnostics the user has not explicitly suppressed.
///
/// Both directive forms are supported:
/// - `// ignore: rule_name` on its own line: suppresses the NEXT line.
/// - `// ignore: rule_name` inline at end of code: suppresses THAT line.
/// - `// ignore_for_file: rule_name` anywhere in the file: suppresses the
///   rule for the entire file.
///
/// [files] is the list of file paths that were scanned — used to read source
/// content and parse ignore directives. Files not in [files] are not
/// filtered (their diagnostics pass through unchanged).
List<ScanDiagnostic> filterIgnoredDiagnostics({
  required List<ScanDiagnostic> diagnostics,
  required List<String> files,
}) {
  if (diagnostics.isEmpty || files.isEmpty) return diagnostics;

  // Build per-file ignore maps: (line → rule names) for line-level ignores,
  // and a set of file-wide ignored rule names for ignore_for_file.
  // Keyed by normalized path so Windows path casing doesn't cause misses.
  final lineIgnores = <String, Map<int, Set<String>>>{};
  final fileIgnores = <String, Set<String>>{};

  for (final filePath in files) {
    final file = File(filePath);
    if (!file.existsSync()) continue;

    final content = file.readAsStringSync();
    final normalizedPath = _normalizePath(filePath);

    // Parse line-level // ignore: directives (reuses existing parser).
    final entries = _parseIgnoreComments(content, filePath);
    if (entries.isNotEmpty) {
      final map = <int, Set<String>>{};
      for (final e in entries) {
        map.putIfAbsent(e.targetLine, () => <String>{}).add(e.ruleName);
      }
      lineIgnores[normalizedPath] = map;
    }

    // Parse file-level // ignore_for_file: directives.
    final lines = content.split('\n');
    for (final line in lines) {
      final match = _ignoreForFilePattern.firstMatch(line);
      if (match == null) continue;
      // Skip doc comments (///), same guard as _parseIgnoreComments.
      if (line.trimLeft().startsWith('///')) continue;
      final ruleNames = _extractRuleNames(match.group(1)!);
      for (final name in ruleNames) {
        if (allSaropaRuleNames.contains(name)) {
          fileIgnores.putIfAbsent(normalizedPath, () => <String>{}).add(name);
        }
      }
    }
  }

  // No ignore directives found — return the full list unchanged.
  if (lineIgnores.isEmpty && fileIgnores.isEmpty) return diagnostics;

  // Filter: remove diagnostics whose rule is suppressed at that location.
  return diagnostics.where((d) {
    final normalizedPath = _normalizePath(d.filePath);

    // Check file-level suppression first (cheaper — one set lookup).
    final fileRules = fileIgnores[normalizedPath];
    if (fileRules != null && fileRules.contains(d.ruleName)) return false;

    // Check line-level suppression.
    final lineMap = lineIgnores[normalizedPath];
    if (lineMap != null) {
      final rulesOnLine = lineMap[d.line];
      if (rulesOnLine != null && rulesOnLine.contains(d.ruleName)) {
        return false;
      }
    }

    return true;
  }).toList();
}

/// Serializes [staleIgnores] to the JSON format compatible with the scan
/// CLI's `--format json` output convention.
///
/// Each entry carries `scope` (`line` or `file`). [extra] adds top-level
/// sections (the CLI passes `unknownIgnores`). Both are additive, so the
/// format `version` stays 1 and older readers keep working unchanged.
String staleIgnoresToJsonString(
  List<StaleIgnore> staleIgnores, {
  Map<String, Object> extra = const {},
}) {
  final list = staleIgnores
      .map(
        (s) => <String, Object>{
          'filePath': s.filePath,
          'commentLine': s.commentLine,
          'targetLine': s.targetLine,
          'ruleName': s.ruleName,
          'commentText': s.commentText,
          'scope': s.fileWide ? 'file' : 'line',
        },
      )
      .toList();

  // Group by file for the summary, same pattern as scan diagnostics.
  final byFile = <String, int>{};
  final byRule = <String, int>{};
  for (final s in staleIgnores) {
    byFile[s.filePath] = (byFile[s.filePath] ?? 0) + 1;
    byRule[s.ruleName] = (byRule[s.ruleName] ?? 0) + 1;
  }

  return const JsonEncoder.withIndent('  ').convert(<String, Object>{
    'version': 1,
    'staleIgnores': list,
    'summary': <String, Object>{
      'totalCount': staleIgnores.length,
      'byFile': byFile,
      'byRule': byRule,
    },
    ...extra,
  });
}
