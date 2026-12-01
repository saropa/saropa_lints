/// Component (c): `package-api usage [--package P ...]`.
///
/// Writes `usage.json` and registers it in `index.json`. Runs under the
/// project lock (taken by the dispatcher). A run with `--package` counts
/// only those packages and merges them into the existing file (decision 9).
library;

import '../cli/exit_codes.dart';
import '../cli/invocation.dart';
import '../contract/usage_file.dart';
import '../io/installed_packages.dart';
import '../io/json_file_io.dart';
import '../surface/source_freshness.dart';
import '../surface/surface_store.dart';
import 'usage_counter.dart';
import 'usage_output.dart';

/// Handles `usage`. Pre-validated: repeatable option `package`.
Future<int> runUsageCommand(PackageApiInvocation inv) async {
  final paths = inv.paths;
  final installed = await readInstalledPackages(paths.projectRoot);
  if (installed.isEmpty) {
    // Without a lockfile there is nothing to count against; zero would be
    // a lie, so this is an error that names the fix.
    inv.err.writeln(
      'package-api usage: no pubspec.lock in ${paths.projectRoot}; '
      'run "dart pub get" first.',
    );
    return packageApiExitError;
  }
  final direct = {
    for (final p in installed.values)
      if (p.isDirect) p.name,
  };
  final requested = inv.optionList('package').toSet();
  final unknown = requested.difference(direct).toList()..sort();
  if (unknown.isNotEmpty) {
    // Version 1.0.0 counts direct dependencies only (decision 6), so a
    // transitive or misspelled name is reported rather than silently empty.
    inv.err.writeln(
      'package-api usage: not a direct dependency: ${unknown.join(', ')}',
    );
    return packageApiExitError;
  }
  final store = SurfaceStore(paths, generator: inv.generator);
  final fresh = await const UsageCounter().count(
    UsageRequest(
      projectRoot: paths.projectRoot,
      packages: requested.isEmpty ? null : requested,
    ),
    generator: inv.generator,
    installed: installed,
    // The counter treats a throwing lookup as "no surface", so an
    // unavailable surface store only loses `apisAvailable`.
    surfaces: (package) async {
      final entry = installed[package];
      if (entry == null) return null;
      // A path, git or SDK package's cached surface is ignored once its
      // sources are newer, so `apisAvailable` never comes from old code.
      return store.read(
        package,
        entry.version,
        mutableRoot: isMutableSource(entry.source) ? entry.rootDir : null,
      );
    },
    progress: inv.progress,
  );
  final file = requested.isEmpty
      ? fresh
      : mergeUsage(
          existing: await readExistingUsage(paths, inv.progress),
          fresh: fresh,
          counted: requested,
          direct: direct,
          // Lets the merge notice kept records of packages whose locked
          // version moved without being recounted.
          installedVersions: {
            for (final p in installed.values) p.name: p.version,
          },
        );
  await writeUsage(paths, file, inv.generator, inv.progress);
  _printResult(inv, file, requested);
  return packageApiExitOk;
}

/// Prints the written file (`--format json`) or one line per package.
void _printResult(
  PackageApiInvocation inv,
  UsageFile file,
  Set<String> requested,
) {
  if (inv.format == OutputFormat.json) {
    inv.out.writeln(encodeContractJson(file.toJson()));
    return;
  }
  for (final package in file.packages) {
    // A partial run prints only what it counted; the file holds the rest.
    if (requested.isNotEmpty && !requested.contains(package.name)) continue;
    inv.out.writeln(_describe(package));
  }
  inv.out.writeln('Wrote ${inv.paths.relative(inv.paths.usage)}');
}

/// One summary line. Counts are shown as counts (plan 3.4: a low share is
/// not a warning); an incomplete package says its zero is not a zero.
String _describe(PackageUsage p) {
  final breadth = p.apisAvailable == null
      ? '${p.apisUsed} APIs used'
      : '${p.apisUsed} of ${p.apisAvailable} APIs used';
  final line =
      '${p.name} ${p.version}: ${p.references} references, $breadth, '
      '${p.importingFiles} importing files';
  if (p.complete) return line;
  return '$line (incomplete: ${p.unresolvedFiles} files did not resolve '
      'or the package is not fetched; counts are a lower bound)';
}
