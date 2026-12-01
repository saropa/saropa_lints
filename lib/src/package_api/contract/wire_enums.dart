/// Every enumerated string value in the package API contract.
///
/// Each enum carries its exact on-the-wire spelling and an `other` member.
/// Plan 4.4: a minor version may add enum values, and readers must map an
/// unknown value to `other` instead of failing. Centralizing the wire names
/// here keeps the producer and every reader spelling them identically.
library;

/// Implemented by every contract enum so one lookup helper serves all.
abstract interface class WireEnum {
  /// The exact string written to JSON.
  String get wire;
}

/// Finds the member of [values] whose wire name is [raw], else [fallback].
T wireValue<T extends WireEnum>(List<T> values, Object? raw, T fallback) {
  for (final v in values) {
    if (v.wire == raw) return v;
  }
  return fallback;
}

/// Kind of a public declaration (plan 4.3.1 `kind`).
enum DeclarationKind implements WireEnum {
  classKind('class'),
  mixinKind('mixin'),
  enumKind('enum'),
  extension('extension'),
  extensionType('extensionType'),
  typedef('typedef'),
  function('function'),
  getter('getter'),
  setter('setter'),
  method('method'),
  constructor('constructor'),
  field('field'),
  variable('variable'),
  // Unknown value from a newer minor version.
  other('other');

  const DeclarationKind(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static DeclarationKind parse(Object? raw) =>
      wireValue(values, raw, DeclarationKind.other);

  /// True for kinds that live inside a type and carry the `static` flag.
  bool get isMember =>
      const {getter, setter, method, constructor, field}.contains(this);
}

/// Kind of change between two versions (plan 3.2).
enum ApiChangeKind implements WireEnum {
  added('added'),
  removed('removed'),
  deprecated('deprecated'),
  signatureChanged('signatureChanged'),
  defaultChanged('defaultChanged'),
  parameterAdded('parameterAdded'),
  parameterRemoved('parameterRemoved'),
  other('other');

  const ApiChangeKind(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static ApiChangeKind parse(Object? raw) =>
      wireValue(values, raw, ApiChangeKind.other);
}

/// Category of a changelog bullet (plan 3.3, including the new `behavior`,
/// `breaking` and `docs` categories the parser fixes introduce).
enum ChangelogCategory implements WireEnum {
  added('added'),
  changed('changed'),
  fixed('fixed'),
  removed('removed'),
  deprecated('deprecated'),
  behavior('behavior'),
  breaking('breaking'),
  docs('docs'),
  other('other');

  const ChangelogCategory(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static ChangelogCategory parse(Object? raw) =>
      wireValue(values, raw, ChangelogCategory.other);
}

/// Where a reference sits (plan 3.4: counted separately; generated code is
/// excluded from totals).
enum UsageScope implements WireEnum {
  app('app'),
  test('test'),
  generated('generated'),
  other('other');

  const UsageScope(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static UsageScope parse(Object? raw) =>
      wireValue(values, raw, UsageScope.other);
}

/// How the project depends on a package, from `pubspec.lock`.
enum DependencyKind implements WireEnum {
  direct('direct'),
  dev('dev'),
  overridden('overridden'),
  transitive('transitive'),
  other('other');

  const DependencyKind(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static DependencyKind parse(Object? raw) =>
      wireValue(values, raw, DependencyKind.other);

  /// Maps `pubspec.lock`'s `dependency:` text (`direct main`, `direct dev`,
  /// `direct overridden`, `transitive`) onto the contract value.
  static DependencyKind fromLock(String? lockValue) => switch (lockValue) {
    'direct main' => direct,
    'direct dev' => dev,
    'direct overridden' => overridden,
    'transitive' => transitive,
    _ => other,
  };
}

/// State of one contract file in `status` output (plan 4.5).
enum FileState implements WireEnum {
  ready('ready'),
  stale('stale'),
  missing('missing'),
  other('other');

  const FileState(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static FileState parse(Object? raw) =>
      wireValue(values, raw, FileState.other);
}

/// Overall data state, mirroring the extension API's `PackageDataStatus`
/// (plan 4.7). `unsupported` is only produced by the extension.
enum DataState implements WireEnum {
  ready('ready'),
  stale('stale'),
  missing('missing'),
  running('running'),
  unsupported('unsupported'),
  other('other');

  const DataState(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static DataState parse(Object? raw) =>
      wireValue(values, raw, DataState.other);
}

/// Advice tier (plan 3.6).
enum AdviceTier implements WireEnum {
  check('check'),
  newOnUsed('newOnUsed'),
  replacement('replacement'),
  alsoNew('alsoNew'),
  other('other');

  const AdviceTier(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static AdviceTier parse(Object? raw) =>
      wireValue(values, raw, AdviceTier.other);
}

/// User-facing state of one advice item.
enum ItemState implements WireEnum {
  open('open'),
  dismissed('dismissed'),
  done('done'),
  other('other');

  const ItemState(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static ItemState parse(Object? raw) =>
      wireValue(values, raw, ItemState.other);
}

/// Where a package's `reviewedVersion` came from (plan 3.5).
enum BaselineSource implements WireEnum {
  /// Previous version found in the git history of `pubspec.lock`.
  gitHistory('gitHistory'),

  /// No history: the installed version, so nothing reads as just installed.
  installed('installed'),

  /// Set by `package-api review`.
  user('user'),
  other('other');

  const BaselineSource(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static BaselineSource parse(Object? raw) =>
      wireValue(values, raw, BaselineSource.other);
}

/// The two ranges shown separately (plan 3.5).
enum ReleaseRange implements WireEnum {
  /// Reviewed version to installed version.
  justInstalled('justInstalled'),

  /// Installed version to latest published version.
  available('available'),
  other('other');

  const ReleaseRange(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static ReleaseRange parse(Object? raw) =>
      wireValue(values, raw, ReleaseRange.other);
}

/// Kind of file listed in `index.json` and `status` output.
enum ContractFileKind implements WireEnum {
  // Named `indexFile` because enums already define an `index` getter.
  indexFile('index'),
  usage('usage'),
  surface('surface'),
  diff('diff'),
  review('review'),
  other('other');

  const ContractFileKind(this.wire);
  @override
  final String wire;

  /// Parses a wire value; unknown maps to [other].
  static ContractFileKind parse(Object? raw) =>
      wireValue(values, raw, ContractFileKind.other);
}
