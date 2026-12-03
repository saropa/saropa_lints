#!/usr/bin/env dart

/// Module overview (comment coverage pass).
/// comment-coverage: module overview (batch).
///
/// Dart CLI entrypoint for saropa_lints tooling.
///
/// Saropa custom lints: rules register in `lib/src/rules/all_rules.dart`
/// and tiers in `lib/src/tiers.dart` where applicable; see `plans/PLAN_comment_coverage.md`.

// ignore_for_file: avoid_print

/// Unified CLI for saropa_lints tools.
///
/// Usage:
///   dart run saropa_lints [command] [options]
///
/// Commands:
///   init            Generate analysis_options.yaml with explicit rule config
///                   (default if no command given)
///   audit           Run every rule against a codebase (all tiers)
///   baseline        Generate and manage baseline files for existing violations
///   impact-report   Run lint analysis and display results by impact level
///   scan            Run lint rules against any Dart project
///   fix             Apply saropa_lints quick fixes in bulk (--dry-run)
///   migrate-config  Move log_level/lane/memory_mode to analysis_options_custom.yaml
///   doctor          Check project configuration for common issues
///   memory-report   Summarize the analysis server's RSS trend from plugin.log
///   package-api     Package API version 1.0.0 (usage, surface, diff, ...)
///
/// Examples:
///   dart run saropa_lints init --tier comprehensive
///   dart run saropa_lints baseline --update
///   dart run saropa_lints impact-report
///   dart run saropa_lints scan . --tier recommended
///   dart run saropa_lints --help
library;

import 'dart:io';

import 'package:collection/collection.dart';
import 'package:saropa_lints/saropa_lints.dart' show saropaLintsVersion;
import 'package:saropa_lints/src/package_api/cli/package_api_cli.dart';

import 'audit.dart' as audit_cmd;
import 'baseline.dart' as baseline_cmd;
import 'doctor.dart' as doctor_cmd;
import 'fix.dart' as fix_cmd;
import 'init.dart' as init_cmd;
import 'memory_report.dart' as memory_report_cmd;
import 'migrate_config.dart' as migrate_config_cmd;
import 'scan.dart' as scan_cmd;
import 'severity_report.dart' as severity_cmd;

Future<void> main(List<String> args) async {
  if (args.firstOrNull == '--help' || args.firstOrNull == '-h') {
    _printUsage();

    return;
  }

  final command = args.isEmpty ? 'init' : args.first;
  final commandArgs = args.isEmpty ? args : args.sublist(1);

  switch (command) {
    case 'init':
      await init_cmd.main(commandArgs);
    case 'baseline':
      await baseline_cmd.main(commandArgs);
    // `impact-report` kept as a back-compat alias after the 2026-06-05 rename
    // to `severity-report` (LintImpact taxonomy collapsed into severity).
    case 'severity-report' ||
        'severity_report' ||
        'impact-report' ||
        'impact_report':
      await severity_cmd.main(commandArgs);
    case 'audit':
      await audit_cmd.main(commandArgs);
    case 'scan':
      // scan.main is synchronous — no await needed
      scan_cmd.main(commandArgs);
    case 'fix':
      // Bulk quick fixes; the CLI twin of VS Code's "Fix All" commands.
      await fix_cmd.main(commandArgs);
    case 'migrate-config' || 'migrate_config':
      // migrate_config.main is synchronous — no await needed
      migrate_config_cmd.main(commandArgs);
    case 'doctor':
      // doctor.main is synchronous — no await needed
      doctor_cmd.main(commandArgs);
    case 'memory-report' || 'memory_report':
      // memory_report.main is synchronous — no await needed
      memory_report_cmd.main(commandArgs);
    case 'package-api' || 'package_api':
      // Package API version 1.0.0: usage, surface, diff, status, whats-new,
      // review, dismiss, done. Its exit codes (0, 2, 75) are part of the
      // public contract, so they are propagated instead of dropped like the
      // other subcommands' results.
      exitCode = await runPackageApi(
        commandArgs,
        toolVersion: saropaLintsVersion,
      );
    default:
      print('Unknown command: $command');
      print('');
      _printUsage();
  }
}

void _printUsage() {
  print('saropa_lints - CLI tools for saropa_lints');
  print('');
  print('Usage: dart run saropa_lints [command] [options]');
  print('');
  print('Commands:');
  print('  init            Generate analysis_options.yaml with rule config');
  print('                  (default if no command given)');
  print('  audit           Run every rule against a codebase (all tiers)');
  print('  baseline        Generate/manage baseline for existing violations');
  print('  severity-report Run analysis and show results grouped by severity');
  print('  scan            Run configured lint rules against any Dart project');
  print('  fix             Apply quick fixes in bulk (--dry-run to preview)');
  print('  doctor          Check project configuration for common issues');
  print(
    '  memory-report   Summarize analysis server RSS trend from plugin.log',
  );
  print('  package-api     Package API diff, usage and review (see --help)');
  print('');
  print('Options:');
  print('  -h, --help      Show this help message');
  print('');
  print(
    'Run "dart run saropa_lints <command> --help" for command-specific help.\n'
    'Run without arguments to use "init" with default settings.',
  );
  print('');
  print('Examples:');
  print('  dart run saropa_lints init --tier comprehensive');
  print('  dart run saropa_lints init --target /path/to/project');
  print('  dart run saropa_lints init --tier essential --reset');
  print('  dart run saropa_lints baseline');
  print('  dart run saropa_lints baseline --update');
  print('  dart run saropa_lints severity-report');
  print(
    '  dart run saropa_lints init --target . && dart run saropa_lints scan .',
  );
}
