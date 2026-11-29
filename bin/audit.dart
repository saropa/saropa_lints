#!/usr/bin/env dart

/// Full audit CLI — runs every saropa_lints rule against a codebase.
///
/// Unlike `scan` (which respects the project's configured tier), audit
/// always enables every rule (pedantic ∪ stylistic) with the tier cap
/// bypassed. The output is enriched JSON with per-diagnostic `tier` and
/// `category` fields.
///
/// Usage:
///   dart run saropa_lints audit [path] [options]
///
/// Exit codes:
///   0 — audit completed, diagnostics written
///   1 — audit completed but encountered analysis errors
///   2 — invalid arguments, not a Dart project, or `pub get` not run
// ignore_for_file: avoid_print
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/saropa_lints.dart'
    show getAllDefinedRules, saropaLintsVersion;
import 'package:saropa_lints/scan.dart';
import 'package:saropa_lints/src/config/rule_lane.dart' show RuleLane;
import 'package:saropa_lints/src/native/saropa_context.dart' show SaropaContext;
import 'package:saropa_lints/src/report/timing_emitter.dart';
import 'package:saropa_lints/src/saropa_lint_rule.dart'
    show RuleTimingTracker, SuppressionKind, SuppressionTracker;
import 'package:saropa_lints/src/scan/audit_baseline.dart';
import 'package:saropa_lints/src/accepted/accepted_findings_report.dart';
import 'package:saropa_lints/src/accepted/accepted_findings_roots.dart';
import 'package:saropa_lints/src/cli/rate_prompt.dart';

Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    _printUsage();
    return;
  }

  final parsed = _parseArgs(args);
  if (parsed == null) exit(2);

  final path = p.absolute(parsed.path);

  // Verify the target is a Dart project with resolved dependencies.
  if (!File(p.join(path, 'pubspec.yaml')).existsSync()) {
    stderr.writeln('Error: $path is not a Dart project (no pubspec.yaml).');
    exit(2);
  }
  if (!File(p.join(path, '.dart_tool', 'package_config.json')).existsSync()) {
    stderr.writeln(
      'Error: $path has not had `pub get` run '
      '(no .dart_tool/package_config.json).\n'
      'Run `dart pub get` or `flutter pub get` first.',
    );
    exit(2);
  }

  // When --since is set, restrict the file list to changed files only.
  List<String>? dartFiles;
  if (parsed.since != null) {
    dartFiles = gitChangedDartFiles(path, parsed.since!);
    if (dartFiles.isEmpty) {
      stderr.writeln('No Dart files changed since ${parsed.since}.');
      // Still produce valid JSON output with zero diagnostics.
    }
  }

  // Enable every defined rule — pedantic ∪ stylistic = everything.
  final allRules = getAllDefinedRules();

  if (!parsed.quiet) {
    stderr.writeln(
      'Audit: scanning ${dartFiles?.length ?? 'all'} files '
      'with ${allRules.length} rules...',
    );
  }

  // Arm per-rule timing capture before any rule callback runs.
  if (parsed.profile) {
    RuleTimingTracker.reset();
    SaropaContext.runtimeProfilingEnabled = true;
  }

  // Arm full-detail suppression capture before any rule callback runs, same
  // as the --profile arm above. Off by default (SuppressionTracker only
  // keeps counts) — --include-suppressed opts in so suppressed findings can
  // be reconstructed as diagnostic-shaped JSON after the scan completes.
  if (parsed.includeSuppressed) {
    SuppressionTracker.captureDetails = true;
  }

  // Progress sink: when --quiet, emit machine-readable JSON progress lines
  // on stderr so the extension can parse them for the progress bar. When
  // not quiet, pass through to stderr for human-readable output.
  void Function(String)? progressSink;
  if (parsed.quiet) {
    // Parse the ScanRunner progress format and emit structured lines.
    progressSink = (msg) {
      final match = _progressPattern.firstMatch(msg);
      if (match != null) {
        final current = int.tryParse(match.group(1)!) ?? 0;
        final total = int.tryParse(match.group(2)!) ?? 1;
        final elapsed = match.group(3)!;
        final issues = int.tryParse(match.group(4)!) ?? 0;
        final file = match.group(5)!.trim();
        // JSON line on stderr — the extension reads these.
        stderr.writeln(
          '{"progress":$current,"total":$total,'
          '"elapsed":"$elapsed","issues":$issues,'
          '"file":"${file.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"}',
        );
      }
    };
  }

  final runner = ScanRunner(
    targetPath: path,
    dartFiles: dartFiles,
    enabledRuleNames: allRules,
    // Bypass the RuntimeTierCap so every rule runs regardless of the
    // project's configured tier — audit always means "everything".
    bypassTierCap: true,
    // Feed progress messages through our structured sink.
    messageSink: progressSink,
    // Always full lane — audit must exercise every rule.
    lane: RuleLane.full,
    // Disable the IDE 500-issue cap — audit needs every diagnostic.
    disableIssueCap: true,
    excludeGlobs: parsed.excludeGlobs,
    includeGlobs: parsed.includeGlobs,
    // When --since provides an explicit file list from git, honor those
    // paths without applying hardcoded exclusions — same rationale as
    // scan.dart and lsp_server.dart.
    applyExclusionsToFileList: dartFiles == null,
  );

  final diagnostics = await runner.runResolved();
  if (diagnostics == null) {
    stderr.writeln('Error: audit scan failed (could not resolve analysis).');
    exit(2);
  }

  // Accepted-findings lists (saropa_accepted.yaml): findings an entry covers
  // are left out of the audit output like any other suppression. Each
  // finding uses its own package's list, as the analyzer plugin does, so a
  // nested package is filtered by its list and not by the target's.
  final acceptedLists = AcceptedListSet();
  // Audit's target holds pubspec.yaml (checked above); its list is loaded up
  // front so a broken one is warned about even when no finding falls in it.
  acceptedLists.listAt(path);
  final acceptedSplit = filterAcceptedByNearestRoot(
    diagnostics,
    lists: acceptedLists,
  );
  if (!parsed.quiet) {
    for (final broken in acceptedLists.withProblems) {
      final n = broken.problems.length;
      stderr.writeln(
        'Warning: ${broken.path} has $n invalid entr${n == 1 ? 'y' : 'ies'} '
        '(they hide nothing). Run '
        '`dart run saropa_lints scan --check-accepted`.',
      );
    }
  }

  // Post-filter by severity / impact when requested.
  var filtered = acceptedSplit.kept;
  if (parsed.minSeverity != null) {
    final threshold = _severityRank(parsed.minSeverity!);
    filtered = filtered
        .where((d) => _severityRank(d.severity) >= threshold)
        .toList();
  }
  if (parsed.minImpact != null) {
    final threshold = _impactRank(parsed.minImpact!);
    filtered = filtered
        .where((d) => _impactRank(d.impact ?? '') >= threshold)
        .toList();
  }

  // Build tier + category reverse-indexes for JSON enrichment.
  final tiers = tierIndexForRules(allRules);
  final categories = categoryIndexForRules(allRules);

  // Build the enriched JSON output.
  final json = scanDiagnosticsToJson(filtered);

  // --include-suppressed: append findings that were dropped by // ignore:,
  // // ignore_for_file:, or the baseline back into the same diagnostics
  // array, each tagged with `suppressedBy`. Inserted before the tier/
  // category enrichment loop below so that loop enriches these entries too,
  // exactly like a normal finding. `filtered` (used for the exit code and
  // summary counts) is untouched, so default behavior and exit codes are
  // unaffected by this flag.
  if (parsed.includeSuppressed) {
    final suppressedDiagnostics = suppressedDiagnosticMaps(
      minSeverity: parsed.minSeverity,
      minImpact: parsed.minImpact,
    );
    (json['diagnostics'] as List<Object?>).addAll(suppressedDiagnostics);
    // Accepted-list hits carry the entry's kind and reason. The same
    // severity/impact post-filters apply so they cannot reappear below the
    // requested threshold.
    final acceptedHidden = acceptedSplit.hidden.where((h) {
      final d = h.diagnostic;
      if (parsed.minSeverity != null &&
          _severityRank(d.severity) < _severityRank(parsed.minSeverity!)) {
        return false;
      }
      if (parsed.minImpact != null &&
          _impactRank(d.impact ?? '') < _impactRank(parsed.minImpact!)) {
        return false;
      }
      return true;
    }).toList();
    (json['diagnostics'] as List<Object?>).addAll(
      acceptedHiddenToJsonMaps(acceptedHidden),
    );
  }

  // Enrich each diagnostic with its tier and category.
  final diagList = json['diagnostics'];
  if (diagList is List) {
    for (final entry in diagList) {
      if (entry is Map<String, dynamic>) {
        // Key is 'ruleName' in the scan JSON schema.
        final rule = entry['ruleName'] as String?;
        if (rule != null) {
          final tier = tiers[rule];
          if (tier != null) entry['tier'] = tier;
          final cat = categories[rule];
          if (cat != null) entry['category'] = cat;
        }
      }
    }
  }

  // Add audit-specific top-level fields.
  json['tierCapBypassed'] = true;
  // Only present when the flag was passed — its absence must match today's
  // output exactly for the default (no-flag) path.
  if (parsed.includeSuppressed) json['includeSuppressed'] = true;
  json['timestamp'] = DateTime.now().toUtc().toIso8601String();

  // Baseline diffing: compare current diagnostics against the saved baseline
  // and tag each diagnostic with `baselineStatus` (new / unchanged).
  //
  // When a baseline is loaded, only NEW findings decide the exit code — the
  // point of a baseline in CI is to accept the known backlog and fail on
  // regressions. Same contract as `cross_file --baseline` and
  // `project_health --baseline`. With no baseline file this stays null and
  // every finding counts, so a mistyped path cannot quietly pass a gate.
  int? newSinceBaseline;
  if (parsed.useBaseline) {
    final baseline = loadBaseline(path, overridePath: parsed.baselinePath);
    if (baseline == null) {
      stderr.writeln(
        'Warning: no baseline found at '
        '${baselinePath(path, overridePath: parsed.baselinePath)}. '
        'Skipping baseline comparison.',
      );
    } else {
      // Mutates the diagnostic maps in `filtered` to add `baselineStatus`.
      final diagMaps = (json['diagnostics'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final diff = diffAgainstBaseline(diagMaps, baseline);
      newSinceBaseline = diff.newCount;

      // Add baseline summary to the JSON output.
      json['baseline'] = {
        'comparedTo': diff.baselineTimestamp,
        'new': diff.newCount,
        'resolved': diff.resolvedCount,
        'unchanged': diff.unchangedCount,
      };

      if (!parsed.quiet) {
        stderr.writeln(
          'Baseline: ${diff.newCount} new, '
          '${diff.resolvedCount} resolved, '
          '${diff.unchangedCount} unchanged '
          '(vs ${diff.baselineTimestamp}).',
        );
      }
    }
  }

  // Save baseline when requested — after diffing so the new baseline
  // includes `baselineStatus` tags for traceability.
  if (parsed.saveBaseline) {
    saveBaseline(path, json, overridePath: parsed.baselinePath);
    if (!parsed.quiet) {
      stderr.writeln(
        'Baseline saved to '
        '${baselinePath(path, overridePath: parsed.baselinePath)}.',
      );
    }
  }

  // Native schema is the default; SARIF is derived from the same enriched
  // diagnostic list at the very end so --since/--baseline/progress/exit-code
  // behavior above is identical between the two formats — only the final
  // serialization differs.
  final String output;
  if (parsed.format == 'sarif') {
    final diagMaps = (json['diagnostics'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    output = sarifReportToJsonString(
      diagMaps,
      rootPath: path,
      toolVersion: saropaLintsVersion,
    );
  } else {
    output = const JsonEncoder.withIndent('  ').convert(json);
  }

  // Write to --output path or stdout.
  if (parsed.outputPath != null) {
    File(parsed.outputPath!).writeAsStringSync(output);
    if (!parsed.quiet) {
      stderr.writeln('Audit report written to ${parsed.outputPath}');
    }
  } else {
    stdout.writeln(output);
  }

  // Write timing report when --profile is active.
  if (parsed.profile) {
    final timingPath = writeRuleTimingReport(
      projectRoot: path,
      resolved: true,
      fileCount: dartFiles?.length,
    );
    if (timingPath != null) {
      if (!parsed.quiet) stderr.writeln('Timing profile: $timingPath');
    } else {
      if (!parsed.quiet) {
        stderr.writeln('Timing profile: no data collected (no rules ran).');
      }
    }
  }

  // The report was delivered (findings or not); every failure path above has
  // already exited with 2.
  maybeShowRatePrompt(args: args, projectDir: path, quiet: parsed.quiet);

  // Exit 0 for clean audit, 1 when diagnostics were found — or, with a loaded
  // baseline, 1 only when some of them are new.
  exit(
    auditExitCode(
      findings: filtered.length,
      newSinceBaseline: newSinceBaseline,
    ),
  );
}

/// Exit code for an audit: 1 when there is something to act on, else 0.
///
/// [newSinceBaseline] is non-null only when a baseline was loaded; then only
/// findings absent from it count.
int auditExitCode({required int findings, int? newSinceBaseline}) {
  return (newSinceBaseline ?? findings) == 0 ? 0 : 1;
}

// ── Arg parsing ──────────────────────────────────────────────────────

/// Parsed audit CLI arguments.
class _AuditArgs {
  const _AuditArgs({
    required this.path,
    this.outputPath,
    this.since,
    this.minSeverity,
    this.minImpact,
    this.profile = false,
    this.quiet = false,
    this.excludeGlobs = const [],
    this.includeGlobs = const [],
    this.saveBaseline = false,
    this.useBaseline = false,
    this.baselinePath,
    this.format = 'native',
    this.includeSuppressed = false,
  });

  final String path;
  final String? outputPath;
  final String? since;
  final String? minSeverity;
  final String? minImpact;
  final bool profile;
  final bool quiet;
  final List<String> excludeGlobs;
  final List<String> includeGlobs;

  /// Output schema: `native` (default, the audit-enriched scan JSON schema)
  /// or `sarif` (SARIF 2.1.0, for GitHub code-scanning annotations —
  /// especially useful with `--since` to annotate only a PR's changed
  /// lines). Validated against this fixed set in `_parseArgs`.
  final String format;

  /// When true, save the audit output as the project baseline.
  final bool saveBaseline;

  /// When true, compare against the saved baseline and tag diagnostics.
  final bool useBaseline;

  /// Override path for the baseline file (default: .saropa/audit_baseline.json).
  final String? baselinePath;

  /// When true, findings that would normally be dropped by `// ignore:`,
  /// `// ignore_for_file:`, or a baseline entry are ALSO included in the
  /// `diagnostics` output, each tagged with a `suppressedBy` field. Purely
  /// additive and opt-in — default (false) output is unchanged.
  final bool includeSuppressed;
}

/// Parses CLI args into [_AuditArgs], or prints an error and returns null.
_AuditArgs? _parseArgs(List<String> args) {
  String? path;
  String? outputPath;
  String? since;
  String? minSeverity;
  String? minImpact;
  var profile = false;
  var quiet = false;
  var saveBaseline = false;
  var useBaseline = false;
  String? baselinePathOverride;
  var format = 'native';
  var includeSuppressed = false;
  final excludeGlobs = <String>[];
  final includeGlobs = <String>[];

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    switch (arg) {
      case '--output':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --output requires a path argument.');
          return null;
        }
        outputPath = args[++i];
      case '--format':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --format requires a value (native, sarif).');
          return null;
        }
        format = args[++i];
        // Fail fast on an unknown format rather than silently falling back
        // to native — a typo here should not produce a confusing wrong-shape
        // file for a CI step expecting SARIF.
        if (format != 'native' && format != 'sarif') {
          stderr.writeln(
            'Error: --format must be "native" or "sarif" (got "$format").',
          );
          return null;
        }
      case '--since':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --since requires a git ref argument.');
          return null;
        }
        since = args[++i];
      case '--min-severity':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --min-severity requires a value.');
          return null;
        }
        minSeverity = args[++i];
      case '--min-impact':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --min-impact requires a value.');
          return null;
        }
        minImpact = args[++i];
      case '--exclude-globs':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --exclude-globs requires a value.');
          return null;
        }
        excludeGlobs.addAll(args[++i].split(','));
      case '--include-globs':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --include-globs requires a value.');
          return null;
        }
        includeGlobs.addAll(args[++i].split(','));
      case '--save-baseline':
        saveBaseline = true;
      case '--baseline':
        useBaseline = true;
      case '--baseline-path':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --baseline-path requires a path argument.');
          return null;
        }
        baselinePathOverride = args[++i];
      case '--profile':
        profile = true;
      case '--include-suppressed':
        includeSuppressed = true;
      case '--quiet' || '-q':
        quiet = true;
      case kNoRatePromptFlag:
        // Read from the raw args by maybeShowRatePrompt; listed so the
        // unknown-flag check below does not reject it.
        break;
      default:
        if (arg.startsWith('-')) {
          stderr.writeln('Error: unknown flag: $arg');
          return null;
        }
        // Positional arg = target path.
        if (path != null) {
          stderr.writeln('Error: multiple paths given ($path and $arg).');
          return null;
        }
        path = arg;
    }
  }

  // Default to current directory when no path given.
  path ??= '.';

  return _AuditArgs(
    path: path,
    outputPath: outputPath,
    since: since,
    minSeverity: minSeverity,
    minImpact: minImpact,
    profile: profile,
    quiet: quiet,
    excludeGlobs: excludeGlobs,
    includeGlobs: includeGlobs,
    saveBaseline: saveBaseline,
    useBaseline: useBaseline,
    baselinePath: baselinePathOverride,
    format: format,
    includeSuppressed: includeSuppressed,
  );
}

// ── Progress parsing ────────────────────────────────────────────────

/// Matches the ScanRunner progress format:
///   `\r  Files: 10/200 | 1.5s | 7/s | Issues: 3 | main.dart`
/// Groups: 1=current, 2=total, 3=elapsed, 4=issues, 5=filename
final _progressPattern = RegExp(
  r'Files:\s*(\d+)/(\d+)\s*\|\s*([\d.]+s)\s*\|\s*\d+/s\s*\|\s*Issues:\s*(\d+)\s*\|\s*(.+)',
);

// ── Severity / impact ranking for post-filters ───────────────────────

/// Numeric rank for severity strings (higher = more severe).
int _severityRank(String severity) => switch (severity.toLowerCase()) {
  'error' => 3,
  'warning' => 2,
  'info' => 1,
  _ => 0,
};

/// Numeric rank for impact strings (higher = more impactful).
int _impactRank(String impact) => switch (impact.toLowerCase()) {
  'critical' => 5,
  'high' => 4,
  'medium' => 3,
  'low' => 2,
  'minimal' => 1,
  _ => 0,
};

// ── --include-suppressed ─────────────────────────────────────────────

/// Maps a [SuppressionKind] to the string used in the `suppressedBy` field.
///
/// `ignoreForFile` -> `'ignore_for_file'` matches the `// ignore_for_file:`
/// comment syntax it represents, rather than the Dart-identifier-style enum
/// name — the JSON is a public output contract, not an internal enum dump.
// Not underscore-prefixed (unlike this file's other private helpers) so
// `test/cli/audit_include_suppressed_test.dart` can import and exercise it
// directly — the same pattern `bin/doctor.dart` uses for `diagnose`.
String suppressedByLabel(SuppressionKind kind) => switch (kind) {
  SuppressionKind.ignore => 'ignore',
  SuppressionKind.ignoreForFile => 'ignore_for_file',
  SuppressionKind.baseline => 'baseline',
  SuppressionKind.accepted => 'accepted',
};

/// Converts every record [SuppressionTracker] captured during the scan into
/// a diagnostic-shaped JSON map, ready to append to the `diagnostics` array.
///
/// Only called when `--include-suppressed` is set (the caller must also
/// have armed [SuppressionTracker.captureDetails] before the scan ran, or
/// every record here will carry null detail fields). [minSeverity] /
/// [minImpact] mirror the post-filters already applied to normal findings
/// (see the call site in `main`) so a suppressed finding below the
/// requested threshold does not reappear via this back door.
// Not underscore-prefixed for the same test-import reason as
// [suppressedByLabel] above.
List<Map<String, Object?>> suppressedDiagnosticMaps({
  required String? minSeverity,
  required String? minImpact,
}) {
  final severityThreshold = minSeverity != null
      ? _severityRank(minSeverity)
      : null;
  final impactThreshold = minImpact != null ? _impactRank(minImpact) : null;

  final result = <Map<String, Object?>>[];
  for (final r in SuppressionTracker.records) {
    // Records captured without captureDetails (or from a code path that
    // never resolved a location) carry no severity/message — skip them
    // rather than emit a diagnostic-shaped entry with nothing useful in it.
    if (r.severity == null) continue;

    if (severityThreshold != null &&
        _severityRank(r.severity!) < severityThreshold) {
      continue;
    }
    if (impactThreshold != null &&
        _impactRank(r.impact ?? '') < impactThreshold) {
      continue;
    }

    // SCHEMA SYNC: these fields mirror the diagnostic shape produced by
    // scanDiagnosticsToJson() in lib/src/scan/scan_json.dart. Changes to
    // the diagnostic JSON schema must be applied in both places until a
    // shared serializer is extracted.
    result.add(<String, Object?>{
      'filePath': r.file,
      'line': r.line,
      'column': r.column ?? 1,
      'endLine': r.endLine ?? r.line,
      'endColumn': r.endColumn ?? (r.column ?? 1),
      'ruleName': r.rule,
      'severity': r.severity,
      'impact': r.impact,
      'problemMessage': r.problemMessage,
      'correctionMessage': r.correctionMessage,
      // The one field a normal diagnostic never has — how this finding
      // was suppressed. Its absence on every other entry is the contract
      // consumers branch on (see bin/audit.dart --help).
      'suppressedBy': suppressedByLabel(r.kind),
    });
  }
  return result;
}

// ── Usage ────────────────────────────────────────────────────────────

void _printUsage() {
  print('saropa_lints audit — run every rule against a codebase');
  print('');
  print('Usage: dart run saropa_lints audit [path] [options]');
  print('');
  print('Runs all saropa_lints rules (pedantic + stylistic = everything)');
  print('regardless of the project\'s configured tier. Produces enriched');
  print('JSON with per-diagnostic tier and category fields.');
  print('');
  print('Options:');
  print('  --output <path>       Write JSON to a file instead of stdout');
  print('  --no-rate-prompt      Do not print the rating request after a run');
  print('  --format <fmt>        native (default) or sarif (SARIF 2.1.0,');
  print('                        for GitHub code-scanning annotations)');
  print('  --since <ref>         Only audit files changed since this git ref');
  print('  --min-severity <s>    Post-filter: hide below this severity');
  print('                        (error, warning, info)');
  print('  --min-impact <i>      Post-filter: hide below this impact');
  print('                        (critical, high, medium, low, minimal)');
  print('  --exclude-globs <g>   Comma-separated glob patterns to skip');
  print(
    '  --include-globs <g>   Comma-separated glob patterns to force-include',
  );
  print('  --save-baseline       Save this audit as the project baseline');
  print('  --baseline            Compare against the saved baseline; only new');
  print('                        findings then make the exit code 1');
  print('  --baseline-path <p>   Override baseline file path');
  print('  --include-suppressed  Also include findings normally dropped by');
  print('                        // ignore:, // ignore_for_file:, the');
  print('                        baseline, or saropa_accepted.yaml (with its');
  print('                        kind and reason) — each tagged with a');
  print('                        "suppressedBy" field. Additive/opt-in;');
  print('                        default output is unchanged.');
  print('  --profile             Emit per-rule timing report');
  print('  --quiet, -q           Suppress non-fatal stderr messages');
  print('  -h, --help            Show this help');
  print('');
  print('Exit codes:');
  print('  0  Audit completed, no diagnostics found');
  print('  1  Audit completed, diagnostics found');
  print('  2  Invalid arguments, not a Dart project, or pub get not run');
  print('');
  print('Examples:');
  print('  dart run saropa_lints audit .');
  print('  dart run saropa_lints audit /path/to/project --output report.json');
  print('  dart run saropa_lints audit . --since main');
  print('  dart run saropa_lints audit . --min-severity warning --quiet');
  print(
    '  dart run saropa_lints audit . --since main --format sarif '
    '--output results.sarif',
  );
  print('  dart run saropa_lints audit . --include-suppressed');
}
