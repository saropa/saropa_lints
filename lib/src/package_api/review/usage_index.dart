/// Matching diff changes against `usage.json` entries (plan 3.6).
///
/// Diff ids come from the `to` surface and usage ids from the installed
/// one; adding a declaration to the main library changes its id, so lookup
/// is by qualified name plus a shared exporting library, never by id alone.
library;

import '../contract/api_id.dart';
import '../contract/diff_file.dart';
import '../contract/usage_file.dart';

/// The parts of a change id that tiering reasons about.
class ChangeTarget {
  ChangeTarget._(this.libraries, this.name, this.parameter, this.named);

  /// Splits [change]'s id; null for a corrupt or foreign id.
  static ChangeTarget? of(ApiChange change) {
    final parsed = parseApiId(change.id);
    if (parsed == null) return null;
    final libraries = {parsed.library, ...change.libraries};
    final qualified = parsed.qualifiedName;
    final open = qualified.indexOf('(');
    // No parenthesis: the change is about a declaration, not a parameter.
    if (open < 0 || !qualified.endsWith(')')) {
      return ChangeTarget._(libraries, qualified, null, false);
    }
    var parameter = qualified.substring(open + 1, qualified.length - 1);
    // A trailing colon marks a named parameter (see parameterId).
    final named = parameter.endsWith(':');
    if (named) parameter = parameter.substring(0, parameter.length - 1);
    return ChangeTarget._(
      libraries,
      qualified.substring(0, open),
      parameter,
      named,
    );
  }

  /// Id library plus every exporting library of the change.
  final Set<String> libraries;

  /// Qualified name of the declaration (the callable for parameters).
  final String name;

  /// Parameter name, or null for declaration changes.
  final String? parameter;

  /// Whether [parameter] is named.
  final bool named;

  /// Owning type of a member, or null for a top-level declaration.
  String? get owner {
    final dot = name.indexOf('.');
    return dot < 0 ? null : name.substring(0, dot);
  }

  /// Last segment of the declaration name.
  String get simpleName => name.substring(name.indexOf('.') + 1);
}

/// Lookup over one package's usage; a null usage answers "not used".
class UsageIndex {
  /// Indexes [usage] by qualified name.
  UsageIndex(PackageUsage? usage) {
    for (final api in usage?.apis ?? const <ApiUsage>[]) {
      final parsed = parseApiId(api.id);
      if (parsed == null) continue;
      (_byName[parsed.qualifiedName] ??= []).add(api);
    }
  }

  final Map<String, List<ApiUsage>> _byName = {};

  /// Entries for exactly [name] exported by one of [libraries].
  Iterable<ApiUsage> _exact(Set<String> libraries, String name) =>
      (_byName[name] ?? const <ApiUsage>[]).where(
        (api) => libraries.contains(parseApiId(api.id)?.library),
      );

  /// References (generated code excluded) to exactly [name].
  int references(Set<String> libraries, String name) =>
      _exact(libraries, name).fold(0, (sum, api) => sum + api.totalReferences);

  /// References to [type] and all of its members, which is how much the
  /// project "uses the class" (the tier 2 ordering key).
  int typeReferences(Set<String> libraries, String type) {
    var total = references(libraries, type);
    final prefix = '$type.';
    for (final name in _byName.keys) {
      if (name.startsWith(prefix)) total += references(libraries, name);
    }
    return total;
  }

  /// Whether any call passes named argument [argument] to [callable].
  bool passes(Set<String> libraries, String callable, String argument) =>
      _exact(
        libraries,
        callable,
      ).any((api) => (api.namedArguments[argument] ?? 0) > 0);
}
