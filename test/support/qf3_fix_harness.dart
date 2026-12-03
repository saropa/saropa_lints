// ignore_for_file: depend_on_referenced_packages
//
// End-to-end quick-fix oracle: runs the real rule on resolved source, applies
// the rule's own registered fix to the first diagnostic, and verifies that the
// rewritten file has no compile errors.
library;

import 'dart:convert';
import 'dart:io';

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/source/file_source.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:path/path.dart' as p;
import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import 'resolved_rule_harness.dart';
import 'safe_delete.dart';

/// Fixes [source] using the first diagnostic [rule] reports. Returns the new
/// source, or null when the rule reports but offers no edit. [flutter] maps
/// file names of a stand-in `package:flutter` to their contents.
Future<String?> fixFirstDiagnostic(
  SaropaLintRule rule,
  String source, {
  Map<String, String> flutter = const <String, String>{},
}) async {
  final dir = Directory.systemTemp.createTempSync('qf3_fix_');
  final root = p.normalize(dir.resolveSymbolicLinksSync());
  final path = p.join(root, 'lib', 'a.dart');
  try {
    _writeProject(root, source, flutter);
    final diagnostics = await runRuleResolved(
      rule,
      source,
      projectRoot: Directory(root),
    );
    // A no-fix assertion is meaningless unless the rule actually fired.
    expect(diagnostics, isNotEmpty, reason: 'rule did not report');
    return await _apply(rule, root, path, source, diagnostics.first);
  } finally {
    safeDeleteDir(dir);
  }
}

void _writeProject(String root, String source, Map<String, String> flutter) {
  void write(String relative, String content) => File(p.join(root, relative))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  for (final stub in flutter.entries) {
    write(p.join('flutter', 'lib', stub.key), stub.value);
  }
  final packages = {'app': '../', 'flutter': '../flutter/'};
  write(
    p.join('.dart_tool', 'package_config.json'),
    jsonEncode(<String, Object>{
      'configVersion': 2,
      'packages': <Object>[
        for (final entry in packages.entries)
          <String, String>{
            'name': entry.key,
            'rootUri': entry.value,
            'packageUri': 'lib/',
            'languageVersion': '3.11',
          },
      ],
    }),
  );
  write(p.join('lib', 'a.dart'), source);
}

Future<String?> _apply(
  SaropaLintRule rule,
  String root,
  String path,
  String source,
  HarnessDiagnostic reported,
) async {
  final collection = AnalysisContextCollection(includedPaths: [root]);
  try {
    final context = collection.contextFor(path);
    final library = await context.currentSession.getResolvedLibrary(path);
    library as ResolvedLibraryResult;
    final producerContext = CorrectionProducerContext.createResolved(
      libraryResult: library,
      unitResult: library.units.single,
      diagnostic: Diagnostic.tmp(
        source: FileSource(
          context.currentSession.resourceProvider.getFile(path),
        ),
        offset: reported.offset,
        length: reported.length,
        diagnosticCode: rule.code,
      ),
      selectionOffset: reported.offset,
      selectionLength: reported.length,
    );
    final builder = ChangeBuilder(session: context.currentSession);
    final producer = rule.fixGenerators.single(context: producerContext);
    await producer.compute(builder);
    final fileEdits = builder.sourceChange.edits;
    if (fileEdits.isEmpty) return null;
    // Apply from the end so earlier offsets stay valid.
    final edits = fileEdits.single.edits.toList()
      ..sort((a, b) => b.offset.compareTo(a.offset));
    final result = edits.fold<String>(source, (code, e) => e.apply(code));

    File(path).writeAsStringSync(result);
    context.changeFile(path);
    await context.applyPendingFileChanges();
    final after = await context.currentSession.getResolvedUnit(path);
    expect(
      (after as ResolvedUnitResult).diagnostics.where(
        (d) => d.severity == Severity.error,
      ),
      isEmpty,
      reason: result,
    );
    return result;
  } finally {
    await collection.dispose();
  }
}

/// Asserts that fixing [source] replaces [from] with [to].
Future<void> expectFixed(
  SaropaLintRule rule,
  String source,
  String from,
  String to, {
  Map<String, String> flutter = const <String, String>{},
}) async {
  expect(
    await fixFirstDiagnostic(rule, source, flutter: flutter),
    source.replaceFirst(from, to),
  );
}

/// Asserts that [rule] reports on [source] but offers no edit.
Future<void> expectNoFix(
  SaropaLintRule rule,
  String source, {
  Map<String, String> flutter = const <String, String>{},
}) async {
  expect(await fixFirstDiagnostic(rule, source, flutter: flutter), isNull);
}
