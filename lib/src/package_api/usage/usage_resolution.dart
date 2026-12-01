/// The resolved pass over project files, in memory-bounded batches.
///
/// Approach reused from `lib/src/cli/project_vibrancy_resolved_usage.dart`:
/// one `AnalysisContextCollection` scoped to the counted root directories
/// (not the project root, which would split nested packages into extra
/// contexts), per-file failures recorded instead of aborting the pass, and
/// a completeness flag so an untrustworthy zero is never reported as zero.
///
/// Memory (plan 3.4: "follow the existing memory guards"): the analyzer
/// keeps element models of every library it has loaded for the life of a
/// collection. The collection is therefore disposed and rebuilt every
/// [UsageResolutionRun.batchSize] files, or sooner when the process RSS
/// grows past the early-rebuild ceiling, trading some re-linking time for
/// a bounded peak on large projects.
///
/// The ceiling is relative to what ONE context costs, not a fixed number.
/// Bug fixed in version 1.0.0 acceptance: a Flutter project (contacts, with
/// material_ui) needs about 4.4 GB for a single context, above the old
/// fixed 3072 MB ceiling, so the run rebuilt the context after EVERY file
/// (about 50 s each) and never finished. Now the ceiling is the larger of
/// [UsageResolutionRun.maxRssMb] and the RSS measured after the first file
/// plus [_growthHeadroomMb], and an early rebuild needs at least
/// [_minFilesBeforeEarlyRebuild] files in the batch so a process whose RSS
/// does not fall after dispose cannot thrash.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/file_system/physical_file_system.dart';

import '../contract/usage_file.dart';
import '../contract/wire_enums.dart';
import '../io/progress_reporter.dart';
import 'api_resolver.dart';
import 'file_imports.dart';
import 'source_files.dart';
import 'usage_accumulator.dart';
import 'usage_visitor.dart';

/// Growth above the one-context baseline allowed before an early rebuild:
/// a rebuild only pays off once loaded libraries outweigh one re-link.
const int _growthHeadroomMb = 1024;

/// Fewest files a batch resolves before memory may end it early, so the
/// re-link cost is spread over enough files to be worth it.
const int _minFilesBeforeEarlyRebuild = 25;

/// Resolves files and feeds an accumulator.
class UsageResolutionRun {
  /// Creates a run.
  UsageResolutionRun({
    required this.projectRoot,
    required this.roots,
    required this.targets,
    required this.packageRoots,
    required this.accumulator,
    required this.progress,
    required this.batchSize,
    required this.maxRssMb,
  });

  /// Absolute project root.
  final String projectRoot;

  /// Counted root directories (project-relative).
  final List<String> roots;

  /// Counted packages.
  final Map<String, UsageTarget> targets;

  /// Root of every installed package (credit and `declaredIn`).
  final Map<String, String?> packageRoots;

  /// Destination of the counts.
  final UsageAccumulator accumulator;

  /// Progress sink.
  final ProgressReporter progress;

  /// Files per analysis collection before it is rebuilt.
  final int batchSize;

  /// Floor of the RSS ceiling that rebuilds the collection early; 0
  /// disables early rebuilds. The effective ceiling is raised to the
  /// one-context baseline plus headroom (see the library comment).
  final int maxRssMb;

  /// RSS (MB) after the first file of the run: the cost of one loaded
  /// context. Measured once, in a fresh process, because RSS often does
  /// not fall after a dispose and a later measurement would creep upward.
  int? _baselineRssMb;

  /// Resolves every file in [files].
  Future<void> run(List<UsageSourceFile> files) async {
    final provider = PhysicalResourceProvider.INSTANCE;
    final included = [
      for (final root in roots) provider.pathContext.join(projectRoot, root),
    ].where((d) => Directory(d).existsSync()).toList();
    var index = 0;
    while (index < files.length) {
      final AnalysisContextCollection collection;
      try {
        collection = AnalysisContextCollection(
          includedPaths: included,
          resourceProvider: provider,
        );
      } on Object catch (error) {
        // No usable analysis context: every remaining file is unresolved,
        // so every package is reported incomplete instead of zero.
        progress.warning('analysis context failed: $error');
        for (; index < files.length; index++) {
          await _markUnresolved(files[index], null);
        }
        return;
      }
      try {
        index = await _runBatch(collection, files, index);
      } finally {
        await collection.dispose();
      }
    }
  }

  /// Resolves files from [start] until the batch is full or memory is
  /// high; returns the index of the next file to process.
  Future<int> _runBatch(
    AnalysisContextCollection collection,
    List<UsageSourceFile> files,
    int start,
  ) async {
    final resolvers = <Object, ApiResolver>{};
    var index = start;
    while (index < files.length && index - start < batchSize) {
      final file = files[index];
      await _processFile(collection, resolvers, file);
      index++;
      progress.progress(
        'resolve',
        done: index,
        total: files.length,
        detail: file.relative,
      );
      if (_memoryHigh(index - start)) break;
    }
    return index;
  }

  /// True when the batch should end early to release analyzer memory.
  /// [doneInBatch] is how many files this batch has resolved so far.
  bool _memoryHigh(int doneInBatch) {
    if (maxRssMb <= 0) return false;
    final rss = _rssMb();
    // Platforms without RSS report 0: only the batch size bounds memory.
    if (rss == 0) return false;
    // First measurement of the run is the one-context baseline.
    final baseline = _baselineRssMb ??= rss;
    // Too few files to amortize a re-link: keep going.
    if (doneInBatch < _minFilesBeforeEarlyRebuild) return false;
    final ceiling = baseline + _growthHeadroomMb > maxRssMb
        ? baseline + _growthHeadroomMb
        : maxRssMb;
    return rss > ceiling;
  }

  Future<void> _processFile(
    AnalysisContextCollection collection,
    Map<Object, ApiResolver> resolvers,
    UsageSourceFile file,
  ) async {
    String? content;
    try {
      content = await File(file.absolutePath).readAsString();
      final context = collection.contextFor(file.absolutePath);
      final session = context.currentSession;
      final result = await session.getResolvedUnit(file.absolutePath);
      if (result is! ResolvedUnitResult) {
        await _markUnresolved(file, content);
        return;
      }
      final scope = scopeOf(file.relative, content: content);
      // One resolver per session: element identity is only stable within
      // the session that produced the elements.
      final resolver = resolvers.putIfAbsent(
        session,
        () => ApiResolver(
          session: session,
          targets: targets,
          packageRoots: packageRoots,
        ),
      );
      await _countUnit(result, file, scope, resolver);
    } on Object catch (error) {
      // A file outside any context or a session error must not sink the
      // whole pass; it is recorded as unresolved and the run continues.
      progress.warning('${file.relative}: $error');
      await _markUnresolved(file, content);
    }
  }

  Future<void> _countUnit(
    ResolvedUnitResult result,
    UsageSourceFile file,
    UsageScope scope,
    ApiResolver resolver,
  ) async {
    final imports = FileImports.of(result.libraryElement);
    _recordImports(result.unit, file, scope, imports);
    final visitor = UsageVisitor(packageRoots.keys.toSet());
    result.unit.accept(visitor);
    final lineInfo = result.lineInfo;
    for (final raw in visitor.references) {
      final ref = await resolver.resolve(raw.element, imports);
      if (ref == null) continue;
      final location = lineInfo.getLocation(raw.offset);
      accumulator.addReference(
        ref,
        UsageLocation(
          path: file.relative,
          line: location.lineNumber,
          column: location.columnNumber,
          scope: scope,
          namedArguments: raw.namedArguments,
        ),
      );
    }
  }

  /// Spread: files of this unit whose own directives import or export a
  /// counted package. Generated files are left out, like every total. An
  /// import of a counted package that does not resolve (package not
  /// fetched, file missing) makes that package's counts incomplete.
  void _recordImports(
    CompilationUnit unit,
    UsageSourceFile file,
    UsageScope scope,
    FileImports imports,
  ) {
    for (final package in _directivePackages(unit)) {
      if (!targets.containsKey(package)) continue;
      if (scope != UsageScope.generated) {
        accumulator.addImportingFile(package, file.relative);
      }
    }
    for (final imp in imports.imports) {
      if (!imp.resolved && targets.containsKey(imp.package)) {
        accumulator.markIncomplete(imp.package);
      }
    }
  }

  /// Records a file that did not resolve against every package it could
  /// reference: those it imports when its directives can still be parsed,
  /// else every counted package. Generated files only warn: they are out
  /// of totals, so they cannot make a total untrustworthy.
  Future<void> _markUnresolved(UsageSourceFile file, String? content) async {
    if (scopeOf(file.relative, content: content) == UsageScope.generated) {
      progress.warning('${file.relative}: generated file did not resolve');
      return;
    }
    progress.warning('${file.relative}: did not resolve');
    Iterable<String> packages = targets.keys;
    if (content != null) {
      try {
        final parsed = parseString(content: content, throwIfDiagnostics: false);
        packages = _directivePackages(
          parsed.unit,
        ).where(targets.containsKey).toSet();
      } on Object {
        // Unparseable: keep "every package", the conservative answer.
      }
    }
    for (final package in packages) {
      accumulator.addUnresolvedFile(package);
    }
  }

  /// Packages named by the `package:` URIs of [unit]'s imports and exports.
  static Set<String> _directivePackages(CompilationUnit unit) => {
    for (final directive in unit.directives)
      if (directive is NamespaceDirective)
        ?packageOfUri(directive.uri.stringValue),
  };

  /// Current resident set size in MB, or 0 where the platform cannot
  /// report it (then only the batch size bounds memory).
  static int _rssMb() {
    try {
      return ProcessInfo.currentRss ~/ (1024 * 1024);
    } on Object {
      return 0;
    }
  }
}
