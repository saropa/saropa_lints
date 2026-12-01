/// Gathering the on-disk inputs of `whats-new` and building its report.
/// Read-only: nothing here writes a file or starts an analysis.
library;

import '../contract/diff_file.dart';
import '../contract/schema.dart';
import '../contract/usage_file.dart';
import '../contract/whats_new_file.dart';
import '../contract/wire_enums.dart';
import '../io/installed_packages.dart';
import '../io/json_file_io.dart';
import '../io/package_api_paths.dart';
import 'advice_tiers.dart';
import 'diff_catalog.dart';
import 'review_store.dart';
import 'status_checker.dart';
import 'version_order.dart';

/// Builds a `WhatsNewReport` for one project.
class WhatsNewBuilder {
  /// Creates a builder; [checker] judges staleness so `status` and
  /// `whats-new` can never disagree.
  WhatsNewBuilder(
    this.paths, {
    required this.generator,
    this.checker = const StatusChecker(),
  });

  /// Contract file locations.
  final PackageApiPaths paths;

  /// Producer record.
  final Generator generator;

  /// Staleness source.
  final StatusChecker checker;

  /// Advice for every direct dependency that has any.
  Future<WhatsNewReport> build() async {
    final staleReasons = await _staleReasons();
    final installed = await readInstalledPackages(paths.projectRoot);
    final usage = await _readUsage();
    final diffs = await listDiffFiles(paths);
    final store = ReviewStore(paths, generator: generator);
    final review = await store.load();
    final packages = <PackageAdvice>[];
    for (final name in installed.keys.toList()..sort()) {
      final package = installed[name]!;
      final own = diffs.where((d) => d.package == name).toList();
      // No diff means no advice; skipping also avoids the git lookup.
      if (!package.isDirect || own.isEmpty) continue;
      final state = await store.stateFor(
        name,
        installedVersion: package.version,
        file: review,
      );
      final latest = _latestTarget(own, package.version);
      final advice = const AdviceTierer().build(
        PackageAdviceInput(
          package: name,
          review: state,
          installedVersion: package.version,
          latestVersion: latest,
          justInstalled: await _readDiff(
            name,
            state.reviewedVersion,
            package.version,
          ),
          available: latest == null
              ? null
              : await _readDiff(name, package.version, latest),
          usage: usage?.package(name),
        ),
      );
      if (advice.ranges.isNotEmpty) packages.add(advice);
    }
    return WhatsNewReport(
      generator: generator,
      generatedAt: DateTime.now().toUtc(),
      stale: staleReasons.isNotEmpty,
      staleReasons: staleReasons,
      packages: packages,
    );
  }

  /// One line per input that is missing or stale. Surfaces are not inputs
  /// of the advice and the index only lists files, so neither counts.
  Future<List<String>> _staleReasons() async {
    final status = await checker.check(paths, generator: generator);
    return [
      for (final file in status.files)
        if (file.state != FileState.ready &&
            file.kind != ContractFileKind.surface &&
            file.kind != ContractFileKind.indexFile)
          '${file.path}: ${file.reason}'
              '${file.command == null ? '' : '; run: ${file.command}'}',
    ];
  }

  /// Highest target of a diff that starts at [installedVersion]: the latest
  /// release this project has been compared against.
  String? _latestTarget(List<DiffName> diffs, String installedVersion) {
    String? latest;
    for (final diff in diffs) {
      if (diff.from != installedVersion) continue;
      if ((compareVersions(diff.to, installedVersion) ?? 0) <= 0) continue;
      if (latest == null || (compareVersions(diff.to, latest) ?? 0) > 0) {
        latest = diff.to;
      }
    }
    return latest;
  }

  /// Usage data, or null when absent or unreadable (reported as stale).
  Future<UsageFile?> _readUsage() async {
    try {
      final decoded = await readJsonOrNull(paths.usage);
      return decoded == null ? null : UsageFile.fromJson(decoded);
    } on Exception {
      return null;
    }
  }

  /// One diff file, or null when absent or unreadable (reported as stale).
  Future<DiffFile?> _readDiff(String package, String from, String to) async {
    try {
      final decoded = await readJsonOrNull(paths.diff(package, from, to));
      return decoded == null ? null : DiffFile.fromJson(decoded);
    } on Exception {
      return null;
    }
  }
}
