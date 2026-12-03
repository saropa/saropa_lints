/// Runs saropa_lints rule fix generators outside the analysis server.
///
/// The analyzer plugin gets fixes from the analysis server, which builds
/// the fix context itself. The standalone language server and the `fix`
/// CLI have no analysis server, so they build the same
/// [CorrectionProducerContext] by hand from a resolved unit and a
/// [ScanDiagnostic]. Both the single-finding code action and the bulk path
/// use this file, so a fix behaves identically whichever way it is applied.
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart'
    show CorrectionProducerContext;
import 'package:analysis_server_plugin/edit/fix/dart_fix_context.dart'
    show DartFixContext;
// ignore: implementation_imports -- no public API for DartChangeWorkspace
import 'package:analysis_server_plugin/src/correction/dart_change_workspace.dart'
    show DartChangeWorkspace;
import 'package:analyzer/dart/analysis/results.dart'
    show ResolvedLibraryResult, ResolvedUnitResult;
import 'package:analyzer/diagnostic/diagnostic.dart' show Diagnostic;
import 'package:analyzer/error/error.dart'
    show DiagnosticCode, DiagnosticSeverity, DiagnosticType;
import 'package:analyzer/instrumentation/service.dart'
    show InstrumentationService;
import 'package:analyzer_plugin/protocol/protocol_common.dart'
    show SourceChange;
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart'
    show ChangeBuilder;
import 'package:path/path.dart' as p;

import '../../saropa_lints.dart' show getRulesFromRegistry;
import '../native/saropa_fix.dart' show SaropaFixGenerator;
import '../scan/scan_diagnostic.dart';
import 'bulk_fix_models.dart';

/// Fix generators per rule name, cached: a bulk run asks for the same rule
/// thousands of times and each registry lookup instantiates the rule.
final Map<String, List<SaropaFixGenerator>> _generatorCache = {};

/// The fix generators of [ruleName], in declaration order. Empty for an
/// unknown rule or one without fixes.
List<SaropaFixGenerator> fixGeneratorsFor(String ruleName) {
  return _generatorCache.putIfAbsent(ruleName, () {
    final rules = getRulesFromRegistry({ruleName});
    if (rules.isEmpty) return const [];
    return rules.first.fixGenerators;
  });
}

/// Whether [ruleName] has at least one quick fix. Used to count fixable
/// findings cheaply before any fix is computed.
bool ruleHasFix(String ruleName) => fixGeneratorsFor(ruleName).isNotEmpty;

/// One fix generator's result: the change and the title to show for it.
class GeneratedFix {
  /// Wraps a non-empty [change] with its display [title].
  const GeneratedFix(this.change, this.title);

  /// Analyzer change; never empty.
  final SourceChange change;

  /// Fix title (change message, else the fix kind message, else the rule).
  final String title;
}

/// Runs [generator] for [diag] and returns its change, or null when the
/// fix declined (no edits). Throws whatever the producer throws; callers
/// decide whether a failure is fatal.
Future<GeneratedFix?> runFixGenerator(
  SaropaFixGenerator generator,
  ScanDiagnostic diag,
  ResolvedUnitResult unit,
  ResolvedLibraryResult library,
) async {
  final diagnostic = _buildDiagnostic(diag, unit);
  final fixContext = DartFixContext(
    instrumentationService: InstrumentationService.NULL_SERVICE,
    workspace: DartChangeWorkspace([unit.session]),
    libraryResult: library,
    unitResult: unit,
    error: diagnostic,
  );
  final context = CorrectionProducerContext.createResolved(
    libraryResult: library,
    unitResult: unit,
    dartFixContext: fixContext,
    diagnostic: diagnostic,
    selectionOffset: diag.offset,
    selectionLength: diag.length,
  );
  final producer = generator(context: context);
  final builder = ChangeBuilder(session: unit.session);
  await producer.compute(builder);
  final change = builder.sourceChange;
  // An empty change means the fix looked at the code and declined.
  if (change.edits.isEmpty) return null;
  final title = change.message.isNotEmpty
      ? change.message
      : producer.fixKind?.message ?? diag.ruleName;
  return GeneratedFix(change, title);
}

/// The first working fix for [diag]: generators are tried in declaration
/// order and the first that produces edits wins. Rules with several
/// alternative fixes therefore always get their first (primary) one in a
/// bulk run; [BulkFixCandidate.alternativeCount] records that choice.
///
/// Returns null when the rule has no generator that produced edits.
Future<BulkFixCandidate?> firstFixCandidate(
  ScanDiagnostic diag,
  ResolvedUnitResult unit,
  ResolvedLibraryResult library, {
  void Function(String message)? onError,
}) async {
  final generators = fixGeneratorsFor(diag.ruleName);
  for (final generator in generators) {
    try {
      final fix = await runFixGenerator(generator, diag, unit, library);
      if (fix == null) continue;
      return BulkFixCandidate(
        ruleName: diag.ruleName,
        filePath: p.normalize(diag.filePath),
        line: diag.line,
        column: diag.column,
        title: fix.title,
        alternativeCount: generators.length,
        edits: _toBulkEdits(fix.change),
      );
    } on Object catch (e) {
      // One broken generator must not sink the run; try the next one.
      onError?.call('fix failed for ${diag.ruleName}: $e');
    }
  }
  return null;
}

/// Flattens an analyzer change into engine-neutral edits.
List<BulkFixEdit> _toBulkEdits(SourceChange change) => [
  for (final fileEdit in change.edits)
    for (final edit in fileEdit.edits)
      BulkFixEdit(
        filePath: p.normalize(fileEdit.file),
        offset: edit.offset,
        length: edit.length,
        replacement: edit.replacement,
      ),
];

/// Builds an analyzer [Diagnostic] from a [ScanDiagnostic] so the fix
/// producer can locate the covering AST node from offset and length.
Diagnostic _buildDiagnostic(ScanDiagnostic diag, ResolvedUnitResult unit) {
  return Diagnostic.forValues(
    source: unit.libraryFragment.source,
    offset: diag.offset,
    length: diag.length,
    diagnosticCode: _ScanDiagnosticCode(diag.ruleName, diag.severity),
    message: diag.problemMessage ?? diag.ruleName,
    correctionMessage: diag.correctionMessage,
  );
}

/// Minimal DiagnosticCode wrapping a scan rule name so a Diagnostic can be
/// built for the CorrectionProducerContext. Only severity and type matter
/// for fix dispatch; the rest is pass-through.
class _ScanDiagnosticCode extends DiagnosticCode {
  _ScanDiagnosticCode(String ruleName, String severityStr)
    : _severity = _parseSeverity(severityStr),
      super(
        name: ruleName,
        problemMessage: ruleName,
        uniqueName: 'saropa_lints.$ruleName',
      );

  /// Converts a ScanDiagnostic severity string to the analyzer enum;
  /// unknown values default to WARNING (does not affect which fix runs).
  static DiagnosticSeverity _parseSeverity(String s) {
    return switch (s.toUpperCase()) {
      'ERROR' => DiagnosticSeverity.ERROR,
      'WARNING' => DiagnosticSeverity.WARNING,
      'INFO' => DiagnosticSeverity.INFO,
      _ => DiagnosticSeverity.WARNING,
    };
  }

  /// Severity parsed from the scan diagnostic.
  final DiagnosticSeverity _severity;

  @override
  DiagnosticSeverity get severity => _severity;

  @override
  DiagnosticType get type => DiagnosticType.LINT;
}
