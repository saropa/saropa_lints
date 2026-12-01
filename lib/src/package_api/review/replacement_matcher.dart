/// Tier 3 (plan 3.6): is a new API named as the replacement for something
/// the project uses, by a deprecation message or a changelog bullet?
library;

import 'usage_index.dart';

/// Words that make a changelog bullet a statement about replacement; without
/// one, a bullet merely mentioning two APIs together proves nothing.
final RegExp _replacementCue = RegExp(
  r'\b(replac\w*|instead|in favou?r of|supersed\w*|use)\b',
  caseSensitive: false,
);

/// Shorter member or parameter names (`of`, `to`) match ordinary prose.
const int _minBareNameLength = 3;

/// Whether [text] contains [name] as a whole identifier.
bool mentions(String text, String name) => RegExp(
  '(?<![A-Za-z0-9_\$])${RegExp.escape(name)}(?![A-Za-z0-9_\$])',
).hasMatch(text);

/// Collects statements about used APIs, then tests new APIs against them.
class ReplacementMatcher {
  // Text paired with the used API it is about.
  final List<({String text, ChangeTarget used})> _statements = [];

  // Used APIs, and changelog bullets that must name one of them.
  final List<ChangeTarget> _used = [];
  final List<String> _bullets = [];

  /// Registers a change to a used API with its deprecation message and the
  /// changelog bullets attached to it.
  void addUsed(ChangeTarget used, String? message, List<String> changelog) {
    _used.add(used);
    // A deprecation message naming an API is a replacement pointer already.
    if (message != null) _statements.add((text: message, used: used));
    for (final bullet in changelog) {
      if (_replacementCue.hasMatch(bullet)) {
        _statements.add((text: bullet, used: used));
      }
    }
  }

  /// Registers free changelog text (unmatched or attached to a new API).
  void addBullet(String text) {
    if (_replacementCue.hasMatch(text)) _bullets.add(text);
  }

  /// Whether the new API [added] is named as a replacement.
  bool isReplacement(ChangeTarget added) {
    for (final s in _statements) {
      if (_names(s.text, added, s.used)) return true;
    }
    // A free bullet must also name the used API it replaces.
    for (final bullet in _bullets) {
      for (final used in _used) {
        final subject = used.parameter ?? used.name;
        if (mentions(bullet, subject) && _names(bullet, added, used)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Whether [text], written about [used], names [added].
  bool _names(String text, ChangeTarget added, ChangeTarget used) {
    final parameter = added.parameter;
    if (parameter != null) {
      // A bare parameter name only counts next to the same callable or type.
      final sameScope =
          added.name == used.name ||
          (added.owner != null && added.owner == used.owner);
      return sameScope &&
          parameter != used.parameter &&
          parameter.length >= _minBareNameLength &&
          mentions(text, parameter);
    }
    if (added.name == used.name) return false;
    if (mentions(text, added.name)) return true;
    // "Use newName instead" inside one class omits the class name.
    return added.owner != null &&
        added.owner == used.owner &&
        added.simpleName != 'new' &&
        added.simpleName.length >= _minBareNameLength &&
        mentions(text, added.simpleName);
  }
}
