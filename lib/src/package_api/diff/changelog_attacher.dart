/// Component (b): attaching changelog bullets to diff changes (plan 3.3).
///
/// This is the Dart producer's changelog reader; the TypeScript parser
/// fixes listed in plan 3.3 are extension work and are not done here.
library;

import 'package:pub_semver/pub_semver.dart';

import '../contract/diff_file.dart';
import '../contract/wire_enums.dart';
import 'change_copy.dart';
import 'changelog_parser.dart';
import 'surface_lookup.dart';

/// Result of attaching bullets.
typedef ChangelogAttachResult = ({
  /// Changes with `changelog` filled where a bullet names them.
  List<ApiChange> changes,

  /// Bullets in range that named no change (behavior, fixes, ...).
  List<ChangelogBullet> unmatched,
});

/// Splits a changelog into bullets and matches them to changes.
class ChangelogAttacher {
  /// Creates an attacher.
  const ChangelogAttacher();

  /// Attaches bullets from versions in (`from`, `to`] of [changelogText].
  ///
  /// A null or empty [changelogText] returns [changes] unchanged and no
  /// unmatched bullets (a package with no changelog still gets a diff).
  /// Wrapped bullets keep every line; numbered lists count; categories
  /// include `behavior`, `breaking` and `docs`.
  ChangelogAttachResult attach({
    required List<ApiChange> changes,
    required String? changelogText,
    required String from,
    required String to,
  }) {
    if (changelogText == null || changelogText.trim().isEmpty) {
      return (changes: changes, unmatched: <ChangelogBullet>[]);
    }
    final bullets = parseChangelog(
      changelogText,
      from: Version.parse(from),
      to: Version.parse(to),
    );
    final used = <int>{};
    final out = [
      for (final change in changes) _attachTo(change, bullets, used),
    ];
    return (
      changes: out,
      unmatched: [
        for (var i = 0; i < bullets.length; i++)
          if (!used.contains(i)) bullets[i],
      ],
    );
  }

  ApiChange _attachTo(
    ApiChange change,
    List<ChangelogBullet> bullets,
    Set<int> used,
  ) {
    final target = parseChangeTarget(change.id);
    if (target == null) return change;
    final texts = <String>[];
    for (var i = 0; i < bullets.length; i++) {
      // A documentation-only bullet must not explain an API change.
      if (bullets[i].category == ChangelogCategory.docs) continue;
      if (!bulletNames(bullets[i].text, target)) continue;
      used.add(i);
      texts.add(bullets[i].text);
    }
    return texts.isEmpty ? change : copyChange(change, changelog: texts);
  }
}

/// Whether bullet [text] names [target]. Strict on purpose: an unattached
/// bullet is still shown, while a wrongly attached one misinforms.
bool bulletNames(String text, ChangeTarget target) {
  final parts = target.qualifiedName.split('.');
  final parameter = target.parameter;
  if (parts.length == 1) {
    final name = parts.single;
    // A top-level function's parameter needs both names.
    return parameter == null
        ? _namesAlone(text, name)
        : _hasToken(text, name) && _isCode(text, parameter);
  }
  final owner = parts.first;
  final member = parts.sublist(1).join('.');
  if (parameter == null) {
    if (_hasToken(text, '$owner.$member')) return true;
    // `Owner.new` is never named by the word "new" alone.
    if (member == 'new') {
      return _hasToken(text, owner) &&
          RegExp(r'\bconstructor', caseSensitive: false).hasMatch(text);
    }
    return _hasToken(text, owner) && _isCode(text, member);
  }
  // A constructor parameter is usually written `Owner.parameter`.
  if (member == 'new') {
    return _hasToken(text, '$owner.$parameter') ||
        (_hasToken(text, owner) && _isCode(text, parameter));
  }
  return _hasToken(text, owner) &&
      _hasToken(text, member) &&
      _isCode(text, parameter);
}

/// [token] present and not part of a longer identifier.
bool _hasToken(String text, String token) =>
    RegExp('(?<![\\w\$])${RegExp.escape(token)}(?![\\w\$])').hasMatch(text);

/// Whether [name] is unmistakably an identifier in [text]: camel case or
/// underscored, or written as code. A plain word such as `child` or `color`
/// in a sentence does not count.
bool _isCode(String text, String name) {
  if (!_hasToken(text, name)) return false;
  if (RegExp(r'[a-z0-9][A-Z]|_').hasMatch(name)) return true;
  final n = RegExp.escape(name);
  return RegExp('`[^`]*(?<![\\w\$])$n(?![\\w\$])[^`]*`').hasMatch(text) ||
      RegExp('\\.$n(?![\\w\$])|(?<![\\w\$])$n[(:]').hasMatch(text);
}

/// Whether a top-level [name] is the subject, not just the owner of a
/// member (`Name.member` belongs to the member's change).
bool _namesAlone(String text, String name) {
  final n = RegExp.escape(name);
  final alone = '(?<![\\w\$.])$n(?![\\w\$]|\\.\\w)';
  if (!RegExp(alone).hasMatch(text)) return false;
  if (RegExp(r'[a-z0-9][A-Z]|_').hasMatch(name)) return true;
  // A single word (`Table`, `Text`) needs code markup or, for a type name,
  // a kind noun: "a child widget" in prose names nothing.
  final capitalized = RegExp('^[A-Z]').hasMatch(name);
  return RegExp('`$n(<[^`]*>)?(\\(\\))?`').hasMatch(text) ||
      RegExp('$alone\\(').hasMatch(text) ||
      capitalized &&
          RegExp(
            '$alone (widget|class|enum|mixin|extension|typedef)\\b',
          ).hasMatch(text);
}
