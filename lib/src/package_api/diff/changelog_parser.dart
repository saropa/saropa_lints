/// Splitting a package changelog into classified bullets for one version
/// range (plan 3.3, including its parser defect list).
library;

import 'package:pub_semver/pub_semver.dart';

import '../contract/diff_file.dart';
import '../contract/wire_enums.dart';

/// A markdown ATX heading.
final RegExp _heading = RegExp(r'^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$');

/// A version at the start of a heading: `1.2.3`, `[1.2.3]`, `v1.2.3`.
final RegExp _versionHead = RegExp(
  r'^\[?\s*(?:version\s+|v)?(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?)',
  caseSensitive: false,
);

/// A bulleted or numbered list item, with its indent.
final RegExp _item = RegExp(r'^(\s*)(?:[-*+•]|\d{1,3}[.)])\s+(.*)$');

/// Bullets of every release in (`from`, `to`], in file order.
List<ChangelogBullet> parseChangelog(
  String text, {
  required Version from,
  required Version to,
}) {
  final parser = _Parser(from, to);
  var fenced = false;
  final lines = text.split(RegExp(r'\r?\n'));
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    // Code samples are not prose: names in them must not match changes.
    if (line.trimLeft().startsWith('```')) {
      fenced = !fenced;
      continue;
    }
    if (fenced) continue;
    final next = i + 1 < lines.length ? lines[i + 1].trim() : '';
    // Setext headings (`1.2.0` underlined) are skipped past their rule.
    if (line.trim().isNotEmpty &&
        _item.firstMatch(line) == null &&
        RegExp(r'^(=+|-{3,})$').hasMatch(next)) {
      parser.heading(next.startsWith('=') ? 1 : 2, line.trim());
      i++;
      continue;
    }
    parser.line(line);
  }
  parser.flush();
  return parser.bullets;
}

/// Line-by-line state.
class _Parser {
  _Parser(this.from, this.to);

  final Version from;
  final Version to;
  final List<ChangelogBullet> bullets = [];

  /// Release being read, or null outside the range.
  String? version;

  /// Heading level of version headings, to know when a section ends.
  int versionLevel = 2;

  /// Category set by the enclosing sub-heading or label line.
  ChangelogCategory? section;

  final List<String> _open = [];
  int? _indent;
  bool _isItem = false;
  bool _blank = false;

  /// Handles a heading: a new release, a category, or the end of a release.
  void heading(int level, String title) {
    flush();
    _indent = null;
    final plain = _stripMarkup(title);
    final match = _versionHead.firstMatch(plain);
    if (match != null) {
      versionLevel = level;
      section = null;
      version = _inRange(match.group(1)!) ? match.group(1) : null;
      return;
    }
    final category = headingCategory(plain);
    // An unrecognized heading at release level (e.g. "Unreleased") starts
    // a section that belongs to no version.
    if (category == null && level <= versionLevel) version = null;
    section = category;
  }

  /// Handles one non-fenced line.
  void line(String raw) {
    final head = _heading.firstMatch(raw);
    if (head != null) {
      heading(head.group(1)!.length, head.group(2)!);
      return;
    }
    if (raw.trim().isEmpty) {
      _blank = true;
      return;
    }
    final item = _item.firstMatch(raw);
    final indent = raw.length - raw.trimLeft().length;
    if (item != null) {
      _listItem(item);
    } else if (_open.isNotEmpty && (!_blank || (_isItem && indent > 0))) {
      // Wrapped lines keep every line of the bullet.
      _open.add(raw.trim());
    } else {
      _paragraph(raw.trim());
    }
    _blank = false;
  }

  void _listItem(RegExpMatch item) {
    final indent = item.group(1)!.length;
    // A nested item stays with its parent, which carries the context.
    if (_isItem && _open.isNotEmpty && indent > (_indent ?? indent)) {
      _open.add(item.group(2)!.trim());
      return;
    }
    flush();
    _indent = indent;
    _isItem = true;
    _open.add(item.group(2)!.trim());
  }

  /// A paragraph is either a category label or its own entry.
  void _paragraph(String text) {
    flush();
    final plain = _stripMarkup(text);
    final isLabel =
        plain.length < 40 &&
        (plain.endsWith(':') || text.startsWith('**') && text.endsWith('**'));
    final category = isLabel ? headingCategory(plain) : null;
    if (category != null) {
      section = category;
      return;
    }
    _isItem = false;
    _open.add(text);
  }

  /// Emits the entry being collected.
  void flush() {
    final current = version;
    if (_open.isNotEmpty && current != null) {
      final text = _open.join(' ').trim();
      if (text.isNotEmpty) {
        bullets.add(
          ChangelogBullet(
            version: current,
            category: classifyBullet(text, section),
            text: text,
          ),
        );
      }
    }
    _open.clear();
    _isItem = false;
  }

  bool _inRange(String raw) {
    try {
      final v = Version.parse(raw);
      return v > from && v <= to;
    } on FormatException {
      return false;
    }
  }
}

/// Removes emphasis, link brackets and leading emoji-like symbols.
String _stripMarkup(String text) => text
    .replaceAll(RegExp(r'\*\*|__|`'), '')
    .replaceFirst(RegExp(r'^[^\w\[(]+'), '')
    .trim();

/// Category named by a heading or label, or null when it names none.
/// "Breaking" is tested first because "Breaking changes" contains "chang".
ChangelogCategory? headingCategory(String title) {
  final t = title.toLowerCase();
  if (t.contains('break')) return ChangelogCategory.breaking;
  if (t.contains('deprecat')) return ChangelogCategory.deprecated;
  if (t.contains('remov')) return ChangelogCategory.removed;
  if (t.contains('fix')) return ChangelogCategory.fixed;
  if (t.contains('behavio')) return ChangelogCategory.behavior;
  if (RegExp(r'\bdoc').hasMatch(t)) return ChangelogCategory.docs;
  if (RegExp(r'\b(add|added|new|feature)').hasMatch(t)) {
    return ChangelogCategory.added;
  }
  if (RegExp(r'chang|improve|updat').hasMatch(t)) {
    return ChangelogCategory.changed;
  }
  return null;
}

/// Words that mark a bullet as documentation-only when they appear early.
final RegExp _docWords = RegExp(
  r'\b(instructions|documentation|docs?|readme|dartdoc|doc comments?|typos?|api docs)\b',
  caseSensitive: false,
);

/// Leading verbs, in the order tested.
final List<(RegExp, ChangelogCategory)> _verbs = [
  (RegExp(r'^(add|introduc|new\b|support)'), ChangelogCategory.added),
  (RegExp(r'^(fix|correct|resolv)'), ChangelogCategory.fixed),
  (RegExp(r'^(remov|delet|drop)'), ChangelogCategory.removed),
  (RegExp(r'^deprecat'), ChangelogCategory.deprecated),
  // Verbs that describe changed behavior without saying "change".
  (RegExp(r'^(use|expose|extend|make)'), ChangelogCategory.behavior),
  (
    RegExp(r'^(chang|updat|improv|renam|migrat|replac|bump|refactor|mov)'),
    ChangelogCategory.changed,
  ),
];

/// Category of one bullet given its [section] category.
ChangelogCategory classifyBullet(String text, ChangelogCategory? section) {
  // The inline label (`**BREAKING**:`) is read before markup is stripped.
  final breaking =
      RegExp(
        r'^\W*(\[[^\]]*\]\s*)?\W*breaking\b',
        caseSensitive: false,
      ).hasMatch(text) ||
      RegExp(r'\*\*[^*]*BREAKING|\bBREAKING\b').hasMatch(text);
  if (breaking || section == ChangelogCategory.breaking) {
    return ChangelogCategory.breaking;
  }
  final plain = _stripMarkup(text);
  final opening = plain.split(RegExp(r'\s+')).take(8).join(' ');
  if (_docWords.hasMatch(opening)) return ChangelogCategory.docs;
  // A specific heading wins; "Changed" is generic enough to be refined.
  if (section != null && section != ChangelogCategory.changed) return section;
  final lower = plain.toLowerCase();
  for (final (verb, category) in _verbs) {
    if (verb.hasMatch(lower)) {
      return section != null && category != ChangelogCategory.behavior
          ? section
          : category;
    }
  }
  if (RegExp(r'\bnow\b').hasMatch(lower)) return ChangelogCategory.behavior;
  return section ?? ChangelogCategory.other;
}
