#!/usr/bin/env dart

// ignore_for_file: avoid_print

/// Config audit CLI: checks VS Code `.vscode/settings.json` and
/// `.vscode/launch.json` plus the project's ARB files for defects the Dart
/// analyzer never sees (misplaced Dart launch properties, duplicate keys,
/// legacy extension settings, redundant exclude globs, ARB encoding and ICU
/// problems). Read-only: it never modifies the audited project.
///
/// Run `dart run saropa_lints:config_audit --help` for options. The JSON
/// output schema is documented in `lib/src/cli/config_audit/audit_finding.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/src/cli/config_audit/audit_check_ids.dart';
import 'package:saropa_lints/src/cli/config_audit/audit_options.dart';
import 'package:saropa_lints/src/cli/config_audit/audit_runner.dart';
import 'package:saropa_lints/src/cli/config_audit/config_audit_result.dart';
import 'package:saropa_lints/src/cli/rate_prompt.dart';

/// Parsed command line.
class _Args {
  String path = Directory.current.path;
  String output = 'text';
  final Set<String> disabled = <String>{};
  bool help = false;
  bool listChecks = false;
}

/// Thrown for a bad command line; becomes exit code 2.
class _UsageError implements Exception {
  _UsageError(this.message);

  final String message;
}

Future<void> main(List<String> args) async {
  final int code = _run(args);
  // 0 (clean) and 1 (findings) are completed audits; only those earn the
  // rating line, mirroring the other saropa_lints CLIs. A partial audit (3)
  // or an error (2) does not.
  if (code == kConfigAuditExitClean || code == kConfigAuditExitFindings) {
    final int i = args.indexOf('--path');
    final String dir = i >= 0 && i + 1 < args.length
        ? args[i + 1]
        : Directory.current.path;
    maybeShowRatePrompt(args: args, projectDir: dir);
  }
  exit(code);
}

/// Runs the audit; returns 0 (no findings), 1 (findings), 2 (error) or 3
/// (no findings, but files were skipped).
int _run(List<String> argv) {
  final _Args args;
  try {
    args = _parse(argv);
  } on _UsageError catch (e) {
    stderr.writeln('Error: ${e.message}');
    _printUsage();
    return kConfigAuditExitError;
  }
  if (args.help) {
    _printUsage();
    return kConfigAuditExitClean;
  }
  if (args.listChecks) {
    kConfigAuditChecks.forEach((String id, String d) => print('$id  $d'));
    return kConfigAuditExitClean;
  }
  final String path;
  try {
    path = resolveAuditPath(args.path);
  } on ArgumentError catch (e) {
    // A path the guard rejects is a usage error, never a stack trace.
    stderr.writeln('Error: ${e.message}');
    return kConfigAuditExitError;
  }
  if (!Directory(path).existsSync()) {
    stderr.writeln('Error: path does not exist: $path');
    return kConfigAuditExitError;
  }
  return _audit(path, args);
}

/// Runs the audit on the resolved [path] and prints the result.
///
/// One unreadable file is skipped inside the runner; an I/O failure that
/// still reaches here (e.g. the project folder vanished mid-run) stopped the
/// whole audit, so it is reported as an error instead of a crash.
int _audit(String path, _Args args) {
  try {
    final ConfigAuditResult result = runConfigAudit(
      path,
      _disabledChecks(path, args.disabled),
    );
    print(
      args.output == 'json'
          ? const JsonEncoder.withIndent('  ').convert(result.toJson())
          : result.toText(),
    );
    return result.exitCode;
  } on IOException catch (e) {
    stderr.writeln('Error: config audit stopped by an I/O error: $e');
    return kConfigAuditExitError;
  }
}

/// CLI `--disable` ids plus the project's `config_audit.disabled_checks`;
/// unknown ids from the options file are warned about, not fatal, so an
/// older CLI does not fail on a newer project's configuration.
Set<String> _disabledChecks(String path, Set<String> fromCli) {
  final Set<String> fromFile = loadDisabledChecks(path);
  for (final String id in fromFile) {
    if (!kConfigAuditChecks.containsKey(id)) {
      stderr.writeln(
        'config_audit: ignoring unknown check id "$id" in '
        'analysis_options_custom.yaml',
      );
    }
  }
  return <String>{...fromCli, ...fromFile};
}

/// Parses [argv]; throws [_UsageError] on anything unrecognized.
_Args _parse(List<String> argv) {
  final _Args out = _Args();
  for (int i = 0; i < argv.length; i++) {
    final String a = argv[i];
    if (a == '-h' || a == '--help') {
      out.help = true;
    } else if (a == '--list-checks') {
      out.listChecks = true;
    } else if (a == kNoRatePromptFlag) {
      // Accepted so the shared rating opt-out works here too.
    } else if (a == '--path' || a == '--output' || a == '--disable') {
      if (i + 1 >= argv.length) throw _UsageError('$a needs a value');
      _applyValue(out, a, argv[++i]);
    } else {
      throw _UsageError('unknown argument "$a"');
    }
  }
  return out;
}

/// Stores the value of a valued option, validating it.
void _applyValue(_Args out, String option, String value) {
  if (option == '--path') {
    out.path = value;
  } else if (option == '--output') {
    if (value != 'text' && value != 'json') {
      throw _UsageError('--output must be text or json');
    }
    out.output = value;
  } else {
    // `--disable a,b` and repeated `--disable a --disable b` both work.
    for (final String id in value.split(',').map((String s) => s.trim())) {
      if (!kConfigAuditChecks.containsKey(id)) {
        throw _UsageError('unknown check id "$id" (see --list-checks)');
      }
      out.disabled.add(id);
    }
  }
}

/// Prints usage, options, check ids and exit codes.
void _printUsage() {
  print('''
Config audit: VS Code settings/launch files and ARB localization files.

Usage: dart run saropa_lints:config_audit [options]

Options:
  --path <dir>       Project directory (default: current)
  --output <fmt>     Output format: text, json (default: text)
  --disable <ids>    Skip checks; comma-separated or repeated
                     (also reads config_audit.disabled_checks from
                     analysis_options_custom.yaml)
  --list-checks      Print check ids and descriptions
  --no-rate-prompt   Do not print the rating request after a run
  -h, --help         Show this help

Checks:
${kConfigAuditChecks.entries.map((MapEntry<String, String> e) => '  ${e.key}\n      ${e.value}').join('\n')}

Exit codes: 0 = no findings, 1 = findings, 2 = usage, path or I/O error,
            3 = no findings but some files could not be read or parsed
                (listed as "Skipped" / in skippedFiles)
''');
}
