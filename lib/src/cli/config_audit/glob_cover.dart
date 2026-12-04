/// Provable glob coverage for `redundant_exclude_glob`.
///
/// Answers "does every path matched by glob B also match glob A?" for a
/// deliberately small glob language: `/`-separated segments that are either
/// `**` or made of literal characters, `*` and `?`. Anything else (`{a,b}`,
/// `[abc]`, `!`, backslashes, `./`, `..`, empty segments, leading or
/// trailing `/`) is "unsupported" and never takes part in a claim.
///
/// The answers are sound but incomplete: `true` is a proof over path
/// strings, `false` only means "not proven". Two deliberate restrictions
/// keep the proof independent of how VS Code treats edge cases:
///
/// * A `**` in A must absorb at least one segment of B, so the result never
///   depends on whether `**` may match zero segments.
/// * No "an excluded folder hides its children" reasoning: `foo` is not
///   claimed to cover `foo/bar`, because whether that holds differs between
///   `files.exclude`, `search.exclude` and the file watcher.
///
/// Checked against VS Code `src/vs/base/common/glob.ts` (`parseRegExp`): `*`
/// and `?` never cross `/` or `\`, have no dotfile exception, and `**`
/// matches zero or more segments. Search walkers parse with
/// `trimForExclusions`, which reduces a trailing `/**` to the folder itself;
/// coverage of its children then holds because an excluded folder is pruned.
library;

/// Splits [glob] into segments, or null when it uses unsupported syntax.
List<String>? globSegments(String glob) {
  if (glob.isEmpty || glob.startsWith('/') || glob.endsWith('/')) return null;
  if (RegExp(r'[{}\[\]!\\]').hasMatch(glob)) return null;
  final List<String> segments = glob.split('/');
  for (final String s in segments) {
    final bool badDots = s == '.' || s == '..';
    // `**` is only meaningful as a whole segment; `a**b` is unsupported.
    final bool badStars = s != '**' && s.contains('**');
    if (s.isEmpty || badDots || badStars) return null;
  }
  return segments;
}

/// True when every path matched by [narrow] is provably matched by [broad].
bool globCovers(List<String> broad, List<String> narrow) =>
    _CoverProof(broad, narrow).covers(0, 0);

/// One coverage proof: `broad` over `narrow`, with a memo of positions
/// already shown to fail so the `**` branching stays polynomial.
class _CoverProof {
  _CoverProof(this._broad, this._narrow);

  final List<String> _broad;
  final List<String> _narrow;
  final Set<int> _failed = <int>{};

  /// True when `broad[a..]` covers `narrow[b..]`.
  bool covers(int a, int b) {
    final int key = a * 1000 + b;
    if (_failed.contains(key)) return false;
    final bool result = _step(a, b);
    if (!result) _failed.add(key);
    return result;
  }

  /// One step of [covers]; see the library doc for the `**` restriction.
  bool _step(int a, int b) {
    if (a == _broad.length) return b == _narrow.length;
    if (b == _narrow.length) return false;
    if (_broad[a] == '**') {
      // Absorb narrow[b], then either stop absorbing or keep going.
      return covers(a + 1, b + 1) || covers(a, b + 1);
    }
    // Only a broad `**` can stand in for a narrow `**` (any segment count).
    if (_narrow[b] == '**') return false;
    if (!_segmentCovers(_broad[a], _narrow[b])) return false;
    return covers(a + 1, b + 1);
  }
}

/// True when segment pattern [broad] matches every string [narrow] matches.
bool _segmentCovers(String broad, String narrow) {
  if (broad == narrow || broad == '*') return true;
  // A wildcard narrow segment is only proven covered by the cases above.
  if (narrow.contains('*') || narrow.contains('?')) return false;
  return _segmentRegExp(broad).hasMatch(narrow);
}

/// Anchored regular expression for one segment pattern: `*` is any run of
/// characters and `?` one character (a segment never contains `/`).
RegExp _segmentRegExp(String pattern) {
  final String body = pattern
      .split('')
      .map((String c) => c == '*' ? '.*' : (c == '?' ? '.' : RegExp.escape(c)))
      .join();
  return RegExp('^$body\$');
}

/// True when [a] and [b] can never match the same path: their leading
/// literal segments differ somewhere. Unsupported or absolute-looking globs
/// (a drive letter or other `:`) are never called disjoint, because an
/// absolute path and a relative one may name the same file.
bool globsProvablyDisjoint(String a, String b) {
  final List<String>? sa = globSegments(a);
  final List<String>? sb = globSegments(b);
  if (sa == null || sb == null || a.contains(':') || b.contains(':')) {
    return false;
  }
  for (int i = 0; i < sa.length && i < sb.length; i++) {
    if (_hasWildcard(sa[i]) || _hasWildcard(sb[i])) return false;
    if (sa[i] != sb[i]) return true;
  }
  return false;
}

/// True when [segment] contains `*` or `?`.
bool _hasWildcard(String segment) =>
    segment.contains('*') || segment.contains('?');
