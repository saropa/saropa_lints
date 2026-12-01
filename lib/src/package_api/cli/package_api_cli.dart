/// Entry point for `dart run saropa_lints package-api <command>` (plan 3.7).
///
/// Responsibilities kept here and out of components: argument validation
/// against the command table, `--format` / `--progress` / `--root`, the
/// project lock (exit 75), and mapping every failure to exit 2 so a
/// component bug can never surface as a misleading exit 0 or 1.
library;

import 'dart:io';

import '../contract/schema.dart';
import '../io/package_api_paths.dart';
import '../io/progress_reporter.dart';
import '../io/project_lock.dart';
import 'arg_parsing.dart';
import 'command_specs.dart';
import 'exit_codes.dart';
import 'invocation.dart';

/// Runs one `package-api` invocation and returns its exit code.
///
/// [args] excludes the leading `package-api`. [toolVersion] is the
/// `saropa_lints` version stamped into `generator.version`. [commands],
/// [out], [err] and [defaultRoot] exist for tests.
Future<int> runPackageApi(
  List<String> args, {
  required String toolVersion,
  List<CommandSpec>? commands,
  IOSink? out,
  IOSink? err,
  String? defaultRoot,
}) async {
  final o = out ?? stdout;
  final e = err ?? stderr;
  final table = commands ?? packageApiCommands;
  if (args.isEmpty || args.first == '--help' || args.first == '-h') {
    _printUsage(o, table);
    // Bare `package-api` is a usage error; asking for help is not.
    return args.isEmpty ? packageApiExitError : packageApiExitOk;
  }
  final spec = table.where((c) => c.name == args.first).firstOrNull;
  if (spec == null) {
    e.writeln('package-api: unknown command "${args.first}"');
    _printUsage(e, table);
    return packageApiExitError;
  }
  final PackageApiInvocation inv;
  try {
    final parsed = parseArgs(
      args.sublist(1),
      valueOptions: spec.valueOptions,
      flags: spec.flags,
    );
    if (parsed.flags.contains('help')) {
      o.writeln('Usage: dart run saropa_lints package-api ${spec.usage}');
      o.writeln('  ${spec.summary}');
      return packageApiExitOk;
    }
    _checkPositionals(spec, parsed);
    inv = _bind(spec, parsed, toolVersion, o, e, defaultRoot);
  } on UsageException catch (error) {
    e.writeln('package-api ${spec.name}: ${error.message}');
    e.writeln('Usage: dart run saropa_lints package-api ${spec.usage}');
    return packageApiExitError;
  }
  return spec.takesLock ? _runLocked(spec, inv) : _runGuarded(spec, inv);
}

/// Requires exactly the spec's positionals: a missing package name is an
/// error, and an extra one is almost always a typo worth reporting.
void _checkPositionals(CommandSpec spec, ParsedArgs parsed) {
  final want = spec.positionals.length;
  final got = parsed.positionals.length;
  if (got < want) {
    throw UsageException('missing <${spec.positionals[got]}>');
  }
  if (got > want) {
    throw UsageException('unexpected argument "${parsed.positionals[want]}"');
  }
}

/// Builds the invocation from validated arguments.
PackageApiInvocation _bind(
  CommandSpec spec,
  ParsedArgs parsed,
  String toolVersion,
  IOSink out,
  IOSink err,
  String? defaultRoot,
) {
  final root =
      parsed.options['root']?.last ?? defaultRoot ?? Directory.current.path;
  return PackageApiInvocation(
    command: spec.name,
    positionals: parsed.positionals,
    options: parsed.options,
    flags: parsed.flags,
    format: parseFormat(parsed),
    paths: PackageApiPaths(root),
    generator: Generator(name: 'saropa_lints', version: toolVersion),
    progress: parseProgressJsonl(parsed)
        ? JsonlProgress(spec.name, sink: err)
        : const SilentProgress(),
    out: out,
    err: err,
  );
}

/// Takes the project lock around the handler; exit 75 when it is held.
Future<int> _runLocked(CommandSpec spec, PackageApiInvocation inv) async {
  final ({ProjectLock? lock, LockHolder? holder}) acquired;
  try {
    acquired = await ProjectLock.tryAcquire(inv.paths.lock, spec.name);
  } on FileSystemException catch (error) {
    // Bug fixed: this call sat outside _runGuarded, so a read-only root or
    // a bad --root (the lock directory cannot be created) escaped as an
    // unhandled exception (Dart exit 255), breaking the exit-2 contract.
    inv.err.writeln(
      'package-api ${spec.name}: cannot create the project lock '
      '(${error.path ?? inv.paths.lock}): ${error.message}',
    );
    return packageApiExitError;
  }
  final lock = acquired.lock;
  if (lock == null) {
    inv.err.writeln('package-api ${spec.name}: ${acquired.holder?.describe()}');
    return packageApiExitBusy;
  }
  try {
    return await _runGuarded(spec, inv);
  } finally {
    await lock.release();
  }
}

/// Runs the handler, converting any escaped failure into exit 2 with a
/// message, and refusing the reserved exit code 1.
Future<int> _runGuarded(CommandSpec spec, PackageApiInvocation inv) async {
  try {
    final code = await spec.handler(inv);
    // Components must not return 1 (reserved, plan 3.7); treat it as a bug.
    return code == packageApiExitReserved ? packageApiExitError : code;
  } on SchemaVersionException catch (error) {
    inv.err.writeln('package-api ${spec.name}: ${error.message}');
    return packageApiExitError;
  } on Object catch (error, stack) {
    // Catch-all is deliberate: exit 2 is the contract for every error, and
    // the stack trace on stderr is what a bug report needs.
    inv.err.writeln('package-api ${spec.name}: $error');
    inv.err.writeln(stack);
    return packageApiExitError;
  }
}

/// Prints top-level usage listing every command from the table.
void _printUsage(IOSink sink, List<CommandSpec> table) {
  sink.writeln('Usage: dart run saropa_lints package-api <command> [options]');
  sink.writeln('');
  sink.writeln('Commands:');
  for (final spec in table) {
    sink.writeln('  ${spec.usage.padRight(44)} ${spec.summary}');
  }
  sink.writeln('');
  sink.writeln('Options for every command:');
  sink.writeln('  --format text|json    Output format (default text)');
  sink.writeln('  --progress none|jsonl Progress as JSON lines on stderr');
  sink.writeln('  --root DIR            Project root (default: current dir)');
  sink.writeln('');
  sink.writeln(
    'Exit codes: 0 done, 2 error, 75 another package-api run '
    'holds the project lock. 1 is reserved and unused.',
  );
}
