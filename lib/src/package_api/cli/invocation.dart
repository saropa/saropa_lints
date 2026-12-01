/// Parsed arguments and shared context handed to every `package-api`
/// subcommand handler.
///
/// Parsing and validation happen once in the dispatcher so each component's
/// handler receives arguments already checked against its command spec and
/// never re-implements `--format`, `--progress` or `--root`.
library;

import 'dart:io';

import '../contract/schema.dart';
import '../io/package_api_paths.dart';
import '../io/progress_reporter.dart';

/// Output format selected with `--format` (or `--json` on `whats-new`).
enum OutputFormat {
  /// Human-readable lines on stdout (default).
  text,

  /// One contract JSON document on stdout.
  json,
}

/// Raised for bad arguments; the dispatcher prints it with usage and
/// returns exit 2.
class UsageException implements Exception {
  /// Creates the exception.
  const UsageException(this.message);

  /// What was wrong with the arguments.
  final String message;

  @override
  String toString() => message;
}

/// Everything a subcommand handler needs.
class PackageApiInvocation {
  /// Creates an invocation; built by the dispatcher, and by tests directly.
  PackageApiInvocation({
    required this.command,
    required this.positionals,
    required this.options,
    required this.flags,
    required this.format,
    required this.paths,
    required this.generator,
    required this.progress,
    IOSink? out,
    IOSink? err,
  }) : out = out ?? stdout,
       err = err ?? stderr;

  /// Subcommand name, e.g. `diff`.
  final String command;

  /// Positional arguments after the subcommand (e.g. the package name).
  final List<String> positionals;

  /// Value options; repeatable options keep every value in order.
  final Map<String, List<String>> options;

  /// Boolean flags present (e.g. `no-walk`), without leading dashes.
  final Set<String> flags;

  /// Selected output format.
  final OutputFormat format;

  /// Contract file locations for the project root (`--root`, else cwd).
  final PackageApiPaths paths;

  /// Producer record to stamp on written files; components add their
  /// `extractionVersion` with `Generator.withExtraction`.
  final Generator generator;

  /// Progress sink (`--progress jsonl` writes JSON lines to stderr).
  final ProgressReporter progress;

  /// Result output (stdout in production).
  final IOSink out;

  /// Diagnostics output (stderr in production).
  final IOSink err;

  /// Last value of option [name] (without dashes), or null.
  String? option(String name) => options[name]?.last;

  /// All values of a repeatable option, e.g. `--package a --package b`.
  List<String> optionList(String name) => options[name] ?? const [];

  /// Whether flag [name] (without dashes) was given.
  bool flag(String name) => flags.contains(name);

  /// The positional at [index]; validated present by the dispatcher for
  /// commands whose spec requires it.
  String positional(int index) => positionals[index];
}
