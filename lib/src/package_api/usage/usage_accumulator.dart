/// Aggregates resolved references into the per-package records of
/// `usage.json` (plan 3.4 counts: spread, breadth, weight, drill-down).
///
/// Kept separate from resolution so the counting rules (generated code out
/// of totals, `complete: false` on any unresolved file) are in one small
/// place that tests can exercise without the analyzer.
library;

import '../contract/usage_file.dart';
import '../contract/wire_enums.dart';
import '../io/installed_packages.dart';
import 'api_resolver.dart';

/// Running totals for one API.
class _ApiTotals {
  _ApiTotals(this.kind, this.declaringPackage);

  final DeclarationKind kind;
  final String? declaringPackage;
  final Map<String, int> references = {};
  final Map<String, int> namedArguments = {};
  final List<UsageLocation> locations = [];
}

/// Running totals for one package.
class _PackageTotals {
  final Map<String, _ApiTotals> apis = {};
  final Set<String> importingFiles = {};
  int unresolvedFiles = 0;
  bool incomplete = false;
}

/// Collects counts for a fixed set of packages.
class UsageAccumulator {
  /// Creates an accumulator for [packages].
  UsageAccumulator(Iterable<String> packages) {
    for (final name in packages) {
      _packages[name] = _PackageTotals();
    }
  }

  final Map<String, _PackageTotals> _packages = {};

  /// Counted package names.
  Iterable<String> get packageNames => _packages.keys;

  /// Adds one reference site to [ref]'s API.
  void addReference(ApiRef ref, UsageLocation location) {
    final package = _packages[ref.package];
    if (package == null) return;
    final api = package.apis.putIfAbsent(
      ref.id,
      () => _ApiTotals(ref.kind, ref.declaringPackage),
    );
    final scope = location.scope.wire;
    api.references.update(scope, (n) => n + 1, ifAbsent: () => 1);
    // Named arguments in generated code are recorded on the location but
    // not tallied, matching "generated code is excluded from totals".
    if (location.scope != UsageScope.generated) {
      for (final name in location.namedArguments) {
        api.namedArguments.update(name, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    api.locations.add(location);
  }

  /// Records that [path] imports [package] (spread).
  void addImportingFile(String package, String path) =>
      _packages[package]?.importingFiles.add(path);

  /// Records a project file that failed to resolve and could reference
  /// [package]: its zero is no longer trustworthy (plan 3.4).
  void addUnresolvedFile(String package) {
    final totals = _packages[package];
    if (totals == null) return;
    totals
      ..unresolvedFiles += 1
      ..incomplete = true;
  }

  /// Marks [package] incomplete without a failed file, for example when
  /// the package is not fetched so its imports cannot resolve.
  void markIncomplete(String package) => _packages[package]?.incomplete = true;

  /// Builds the sorted package records. [apisAvailable] holds each
  /// package's surface declaration count, absent when no surface was read.
  List<PackageUsage> build(
    Map<String, InstalledPackage> installed,
    Map<String, int> apisAvailable,
  ) {
    final names = _packages.keys.toList()..sort();
    return [
      for (final name in names)
        _buildPackage(name, _packages[name]!, installed[name], apisAvailable),
    ];
  }

  PackageUsage _buildPackage(
    String name,
    _PackageTotals totals,
    InstalledPackage? installed,
    Map<String, int> apisAvailable,
  ) {
    final ids = totals.apis.keys.toList()..sort();
    final apis = [for (final id in ids) _buildApi(id, totals.apis[id]!)];
    final used = apis.where((a) => a.totalReferences > 0);
    return PackageUsage(
      name: name,
      version: installed?.version ?? '',
      dependency: installed?.dependency ?? DependencyKind.other,
      complete: !totals.incomplete,
      unresolvedFiles: totals.unresolvedFiles,
      importingFiles: totals.importingFiles.length,
      apisAvailable: apisAvailable[name],
      // Breadth and weight exclude APIs touched only by generated code.
      apisUsed: used.length,
      references: used.fold(0, (sum, a) => sum + a.totalReferences),
      apis: apis,
    );
  }

  ApiUsage _buildApi(String id, _ApiTotals totals) {
    // App and test are always written (plan 4.3 example); generated only
    // when present, so hand-written-only projects keep the example shape.
    final references = <String, int>{
      UsageScope.app.wire: totals.references[UsageScope.app.wire] ?? 0,
      UsageScope.test.wire: totals.references[UsageScope.test.wire] ?? 0,
      if (totals.references.containsKey(UsageScope.generated.wire))
        UsageScope.generated.wire:
            totals.references[UsageScope.generated.wire]!,
    };
    final locations = [...totals.locations]
      ..sort((a, b) {
        final byPath = a.path.compareTo(b.path);
        if (byPath != 0) return byPath;
        final byLine = a.line.compareTo(b.line);
        return byLine != 0 ? byLine : a.column.compareTo(b.column);
      });
    final namedKeys = totals.namedArguments.keys.toList()..sort();
    return ApiUsage(
      id: id,
      kind: totals.kind,
      declaringPackage: totals.declaringPackage,
      references: references,
      namedArguments: {for (final k in namedKeys) k: totals.namedArguments[k]!},
      locations: locations,
    );
  }
}
