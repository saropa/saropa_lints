/// Component (d): `review`, `dismiss`, `done`, `whats-new` and `status`.
/// All arguments are pre-validated by the dispatcher.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../cli/exit_codes.dart';
import '../cli/invocation.dart';
import '../contract/api_id.dart';
import '../contract/review_file.dart';
import '../contract/whats_new_file.dart';
import '../contract/wire_enums.dart';
import '../io/installed_packages.dart';
import '../io/json_file_io.dart';
import 'review_store.dart';
import 'status_checker.dart';
import 'whats_new_builder.dart';

/// `review <package>`: sets `reviewedVersion` to the installed version.
/// Runs under the project lock.
Future<int> runReviewCommand(PackageApiInvocation inv) async {
  final name = inv.positional(0);
  final installed = await readInstalledPackages(inv.paths.projectRoot);
  final package = installed[name];
  if (package == null) {
    return _fail(inv, '"$name" is not in pubspec.lock (run dart pub get)');
  }
  final store = ReviewStore(inv.paths, generator: inv.generator);
  final file = await store.load();
  final state = await store.stateFor(
    name,
    installedVersion: package.version,
    file: file,
  );
  final next = file.withPackage(
    name,
    state.copyWith(
      reviewedVersion: package.version,
      baselineSource: BaselineSource.user,
      reviewedAt: DateTime.now().toUtc(),
    ),
  );
  await store.save(next);
  return _report(inv, next, 'Reviewed $name ${package.version}.');
}

/// `dismiss <item-id>`: adds the id to its package's `dismissed`. The
/// package is derived from the item id. Runs under the project lock.
Future<int> runDismissCommand(PackageApiInvocation inv) =>
    _markItem(inv, dismiss: true);

/// `done <item-id>`: adds the id to its package's `done`. Runs under the
/// project lock.
Future<int> runDoneCommand(PackageApiInvocation inv) =>
    _markItem(inv, dismiss: false);

/// Shared body of `dismiss` and `done`; they differ only in the list.
Future<int> _markItem(PackageApiInvocation inv, {required bool dismiss}) async {
  final itemId = inv.positional(0);
  final name = packageOfItemId(itemId);
  if (name == null) {
    return _fail(inv, '"$itemId" is not an advice item id (see whats-new)');
  }
  final installed = await readInstalledPackages(inv.paths.projectRoot);
  final store = ReviewStore(inv.paths, generator: inv.generator);
  final file = await store.load();
  final version = installed[name]?.version;
  // Without stored state a baseline is needed, which needs the installed
  // version; a typo in the package name stops here.
  final state =
      file.packages[name] ??
      (version == null
          ? null
          : await store.stateFor(name, installedVersion: version, file: file));
  if (state == null) {
    return _fail(inv, '"$name" is not in pubspec.lock (run dart pub get)');
  }
  // A set so repeating the command does not duplicate the id.
  final ids = {...(dismiss ? state.dismissed : state.done), itemId}.toList();
  final next = file.withPackage(
    name,
    dismiss ? state.copyWith(dismissed: ids) : state.copyWith(done: ids),
  );
  await store.save(next);
  final result = next.packages[name]!.stateOf(itemId).wire;
  return _report(inv, next, '$itemId is $result.');
}

/// `whats-new [--json]`: prints the tiered list; JSON is a
/// `WhatsNewReport` with `stale: true` when any input is stale. Read-only:
/// does not take the lock and never writes `review.json`.
Future<int> runWhatsNewCommand(PackageApiInvocation inv) async {
  if (!await _isDartProject(inv)) return packageApiExitError;
  final report = await WhatsNewBuilder(
    inv.paths,
    generator: inv.generator,
  ).build();
  if (inv.format == OutputFormat.json) {
    inv.out.writeln(encodeContractJson(report.toJson()));
  } else {
    _printWhatsNew(inv, report);
  }
  return packageApiExitOk;
}

/// `status`: prints a `StatusReport`. Read-only and lock-free, so it can
/// report `running` while another run holds the lock.
Future<int> runStatusCommand(PackageApiInvocation inv) async {
  if (!await _isDartProject(inv)) return packageApiExitError;
  final report = await const StatusChecker().check(
    inv.paths,
    generator: inv.generator,
  );
  if (inv.format == OutputFormat.json) {
    inv.out.writeln(encodeContractJson(report.toJson()));
    return packageApiExitOk;
  }
  inv.out.writeln('State: ${report.state.wire}');
  if (report.reason != null) inv.out.writeln(report.reason);
  for (final file in report.files) {
    if (file.state == FileState.ready) continue;
    inv.out.writeln('  ${file.state.wire}  ${file.path}: ${file.reason}');
    if (file.command != null) inv.out.writeln('    run: ${file.command}');
  }
  return packageApiExitOk;
}

/// A mistyped `--root` must fail rather than report an empty project.
Future<bool> _isDartProject(PackageApiInvocation inv) async {
  final root = inv.paths.projectRoot;
  if (await File(p.join(root, 'pubspec.yaml')).exists()) return true;
  _fail(inv, 'no pubspec.yaml in $root');
  return false;
}

/// Prints [message] with the command prefix and returns exit 2.
int _fail(PackageApiInvocation inv, String message) {
  inv.err.writeln('package-api ${inv.command}: $message');
  return packageApiExitError;
}

/// Result of a writing command: the stored document for machines, one
/// sentence for people.
int _report(PackageApiInvocation inv, ReviewFile file, String sentence) {
  inv.out.writeln(
    inv.format == OutputFormat.json
        ? encodeContractJson(file.toJson())
        : sentence,
  );
  return packageApiExitOk;
}

/// Human-readable advice. Tier 4 and fixes stay as counts (plan 3.6).
void _printWhatsNew(PackageApiInvocation inv, WhatsNewReport report) {
  final out = inv.out;
  if (report.stale) {
    out.writeln('Inputs are stale or missing; this list can be incomplete:');
    for (final reason in report.staleReasons) {
      out.writeln('  $reason');
    }
  }
  if (report.packages.isEmpty) out.writeln('Nothing new to report.');
  for (final package in report.packages) {
    for (final range in package.ranges) {
      final title = range.range == ReleaseRange.justInstalled
          ? 'Just installed'
          : 'Available';
      out.writeln('${package.package} ${range.from} -> ${range.to} ($title)');
      for (final item in range.items) {
        // Handled items stay in the JSON but are noise in a terminal.
        if (item.state != ItemState.open) continue;
        final what = item.text ?? '${item.changeKind?.wire} ${item.apiId}';
        out.writeln('  [${item.tier.wire}] $what');
        out.writeln('      id: ${item.itemId}');
      }
      if (range.moreCount > 0) out.writeln('  ${range.moreCount} more');
      if (range.alsoNew.isNotEmpty) {
        out.writeln('  Also new: ${range.alsoNew.length}');
      }
      if (range.fixes.isNotEmpty) out.writeln('  Fixes: ${range.fixes.length}');
    }
  }
}
