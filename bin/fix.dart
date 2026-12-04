#!/usr/bin/env dart

// ignore_for_file: avoid_print

/// CLI command: `dart run saropa_lints fix [path] [options]`
/// (also `dart run saropa_lints:fix`).
///
/// Applies saropa_lints quick fixes in bulk — the command-line twin of the
/// VS Code "Fix All (Saropa Lints)" commands. It uses the same shared code
/// as the language server (lib/src/bulk_fix/), so for a given finding the
/// CLI and the editor apply the same fix and skip the same findings:
///
/// - only the rules' real fixes; never "ignore" comments;
/// - one fix per finding: the rule's first fix that produces an edit (rules
///   with alternatives report how many they have);
/// - fixes whose edits overlap an earlier fix are skipped and listed, so a
///   second run (against the updated files) picks them up.
///
/// Options:
///   --dry-run          List what would change; write nothing.
///   --rule `<name>`      Only fix findings of this rule.
///   --file `<path>`      Only fix this file (repeatable).
///   --tier `<tier>`      Use this tier instead of the project config.
///
/// Exit codes:
///   0 — finished (fixes applied, listed, or none found)
///   1 — at least one file could not be written (the others were)
///   2 — usage error, or no saropa_lints configuration found
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/scan.dart';
import 'package:saropa_lints/src/accepted/accepted_findings_roots.dart'
    show filterAcceptedByNearestRoot;
import 'package:saropa_lints/src/bulk_fix/bulk_fix_collector.dart';
import 'package:saropa_lints/src/bulk_fix/bulk_fix_models.dart';
import 'package:saropa_lints/src/bulk_fix/bulk_fix_planner.dart';
import 'package:saropa_lints/src/bulk_fix/bulk_fix_writer.dart';

/// Parsed command-line options.
class _FixArgs {
  String path = '.';
  bool dryRun = false;
  String? rule;
  String? tier;
  final List<String> files = [];
}

/// Entry point; see the library doc for options and exit codes.
Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    _printUsage();
    return;
  }
  final parsed = _parseArgs(args);
  if (parsed == null) {
    _printUsage();
    exit(2);
  }
  final root = p.normalize(p.absolute(parsed.path));
  stderr.writeln('Resolving $root ...');
  // One collection for both the scan and the fix computation; resolving the
  // project twice would double the run time.
  final collection = ScanRunner.buildProjectCollection(root);
  final diagnostics = await _scan(root, parsed, collection);
  if (diagnostics == null) {
    stderr.writeln(
      'No saropa_lints configuration found in $root. '
      'Run "dart run saropa_lints init" first, or pass --tier.',
    );
    exit(2);
  }
  final plan = await _collect(collection, diagnostics, parsed.rule);
  _printPlan(root, plan, dryRun: parsed.dryRun);
  // A failed write used to still exit 0, so CI scripts treated a partial run
  // as fully applied. Exit 1 when any file could not be written.
  final failed = parsed.dryRun ? 0 : _applyPlan(plan);
  exit(failed > 0 ? 1 : 0);
}

/// Parses [args]; null on an unknown flag or a flag missing its value.
_FixArgs? _parseArgs(List<String> args) {
  final out = _FixArgs();
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    // Flags that take a value read the next argument.
    final needsValue = {'--rule', '--file', '--tier'}.contains(arg);
    if (needsValue && i + 1 >= args.length) return null;
    switch (arg) {
      case '--dry-run':
        out.dryRun = true;
      case '--rule':
        out.rule = args[++i];
      case '--file':
        out.files.add(args[++i]);
      case '--tier':
        out.tier = args[++i];
      default:
        // A bare argument is the project path; any other flag is a typo
        // that must not silently widen the run to the whole project.
        if (arg.startsWith('-')) return null;
        out.path = arg;
    }
  }
  return out;
}

/// Runs the resolved scan (fixes need resolved units anyway) and drops
/// findings hidden by accepted-findings lists, exactly as the editor does.
Future<List<ScanDiagnostic>?> _scan(
  String root,
  _FixArgs args,
  AnalysisContextCollection collection,
) async {
  final runner = ScanRunner(
    targetPath: root,
    dartFiles: args.files.isEmpty ? null : args.files,
    tier: args.tier,
    // Every finding counts: the Problems-tab cap would hide fixable ones.
    disableIssueCap: true,
    messageSink: stderr.writeln,
  );
  final diagnostics = await runner.runResolvedWithCollection(collection);
  if (diagnostics == null) return null;
  return filterAcceptedByNearestRoot(diagnostics).kept;
}

/// Computes one fix per fixable finding, file by file, then plans overlaps.
Future<BulkFixPlan> _collect(
  AnalysisContextCollection collection,
  List<ScanDiagnostic> diagnostics,
  String? rule,
) async {
  final byFile = <String, List<ScanDiagnostic>>{};
  for (final d in fixableDiagnostics(diagnostics, ruleFilter: rule)) {
    (byFile[p.normalize(d.filePath)] ??= []).add(d);
  }
  final candidates = <BulkFixCandidate>[];
  final skipped = <BulkFixSkip>[];
  var done = 0;
  for (final entry in byFile.entries) {
    final result = await collectFileFixes(
      collection: collection,
      filePath: entry.key,
      diagnostics: entry.value,
    );
    candidates.addAll(result.candidates);
    skipped.addAll(result.skipped);
    done++;
    // Progress on stderr so stdout stays a clean report for piping.
    stderr.write('\rCollecting fixes: $done/${byFile.length} files');
  }
  if (byFile.isNotEmpty) stderr.writeln();
  final plan = planBulkFixes(candidates);
  return BulkFixPlan(
    accepted: plan.accepted,
    skipped: [...skipped, ...plan.skipped],
  );
}

/// Prints per-rule counts, alternative-fix notes, and every skip with its
/// reason, so nothing is dropped without the user seeing it.
void _printPlan(String root, BulkFixPlan plan, {required bool dryRun}) {
  if (plan.accepted.isEmpty && plan.skipped.isEmpty) {
    print('No saropa_lints quick fixes apply.');
    return;
  }
  final verb = dryRun ? 'Would apply' : 'Applying';
  final files = plan.accepted.map((c) => c.filePath).toSet().length;
  print('$verb ${plan.accepted.length} fix(es) in $files file(s):');
  final byRule = <String, List<BulkFixCandidate>>{};
  for (final c in plan.accepted) {
    (byRule[c.ruleName] ??= []).add(c);
  }
  for (final entry in byRule.entries) {
    final alternatives = entry.value.first.alternativeCount;
    final note = alternatives > 1 ? ' (first of $alternatives fixes used)' : '';
    print('  ${entry.key}: ${entry.value.length}$note');
    if (dryRun) {
      for (final c in entry.value) {
        print('    ${p.relative(c.filePath, from: root)}:${c.line} ${c.title}');
      }
    }
  }
  _printSkips(root, plan.skipped);
}

/// Lists skipped findings with a plain-language reason.
void _printSkips(String root, List<BulkFixSkip> skipped) {
  if (skipped.isEmpty) return;
  print('Skipped ${skipped.length} finding(s):');
  for (final s in skipped) {
    final where = '${p.relative(s.filePath, from: root)}:${s.line}';
    print('  $where ${s.ruleName}: ${_reasonText(s.reason)}');
  }
}

/// Plain-language text for a skip reason.
String _reasonText(BulkFixSkipReason reason) => switch (reason) {
  BulkFixSkipReason.overlap => 'overlaps another fix; run again after this run',
  BulkFixSkipReason.fixFailed => 'the fix does not apply to this code',
  BulkFixSkipReason.unsavedBuffer => 'file has unsaved changes',
  BulkFixSkipReason.unresolved => 'file could not be analyzed',
};

/// Writes the accepted edits, one file at a time. Returns the number of
/// files that could not be written.
int _applyPlan(BulkFixPlan plan) {
  final byFile = <String, List<BulkFixEdit>>{};
  for (final c in plan.accepted) {
    for (final e in c.edits) {
      (byFile[e.filePath] ??= []).add(e);
    }
  }
  var written = 0;
  var failed = 0;
  for (final entry in byFile.entries) {
    // The writer keeps a UTF-8 BOM and dedupes shared edits (an import two
    // fixes both add); a plain read/write string round trip dropped the BOM.
    final error = writeBulkFixEdits(entry.key, entry.value);
    if (error == null) {
      written++;
    } else {
      // Report and continue: one read-only file must not abort the rest,
      // but it is counted so the run does not exit 0 as if all succeeded.
      failed++;
      stderr.writeln('Could not write ${entry.key}: $error');
    }
  }
  print('Wrote $written file(s).');
  if (failed > 0) print('Failed to write $failed file(s).');
  return failed;
}

/// Prints the help text.
void _printUsage() {
  print('Apply saropa_lints quick fixes in bulk.');
  print('');
  print('Usage: dart run saropa_lints fix [path] [options]');
  print('');
  print('Options:');
  print('  --dry-run        List the fixes and skips; change no file');
  print('  --rule <name>    Only fix findings of this rule');
  print('  --file <path>    Only fix this file (repeatable)');
  print('  --tier <tier>    Use this tier instead of the project config');
  print('  -h, --help       Show this help');
  print('');
  print('One fix per finding (the rule\'s first). Overlapping fixes are');
  print('skipped and listed; run again to apply them. Ignore comments are');
  print('never added.');
}
