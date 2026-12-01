/// Minimal argument parser for `package-api` subcommands.
///
/// Hand-rolled because the package has no `args` dependency and the plan
/// forbids adding one without approval; the grammar needed is small
/// (`--name value`, `--name=value`, boolean `--flag`, positionals, `--`).
library;

import 'invocation.dart';

/// Options every subcommand accepts (plan 3.7).
const Set<String> commonValueOptions = {'format', 'progress', 'root'};

/// Flags every subcommand accepts.
const Set<String> commonFlags = {'help'};

/// Raw parse result before it is bound to a project and output sinks.
class ParsedArgs {
  /// Creates a parse result.
  const ParsedArgs(this.positionals, this.options, this.flags);

  /// Positionals in order.
  final List<String> positionals;

  /// Value options, every occurrence kept in order.
  final Map<String, List<String>> options;

  /// Flags present.
  final Set<String> flags;
}

/// Parses [args] allowing [valueOptions] and [flags] beyond the common ones.
///
/// Throws [UsageException] for an unknown option, a value option without a
/// value, or a value given to a flag, so typos fail loudly instead of being
/// ignored (a silently ignored `--from` would diff the wrong range).
ParsedArgs parseArgs(
  List<String> args, {
  Set<String> valueOptions = const {},
  Set<String> flags = const {},
}) {
  final allValues = {...commonValueOptions, ...valueOptions};
  final allFlags = {...commonFlags, ...flags};
  final positionals = <String>[];
  final options = <String, List<String>>{};
  final seenFlags = <String>{};
  var onlyPositionals = false;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    // After `--`, everything is positional (e.g. an item id starting "-").
    if (onlyPositionals || !arg.startsWith('-') || arg == '-') {
      positionals.add(arg);
      continue;
    }
    if (arg == '--') {
      onlyPositionals = true;
      continue;
    }
    if (arg == '-h') {
      seenFlags.add('help');
      continue;
    }
    if (!arg.startsWith('--')) {
      throw UsageException('unknown option "$arg"');
    }
    final body = arg.substring(2);
    final eq = body.indexOf('=');
    final name = eq < 0 ? body : body.substring(0, eq);
    if (allFlags.contains(name)) {
      if (eq >= 0) throw UsageException('--$name takes no value');
      seenFlags.add(name);
    } else if (allValues.contains(name)) {
      final String value;
      if (eq >= 0) {
        value = body.substring(eq + 1);
      } else {
        // Missing value at the end of the line is a usage error, not an
        // empty string, so `--version` alone cannot mean "version ''".
        if (i + 1 >= args.length) throw UsageException('--$name needs a value');
        value = args[++i];
      }
      (options[name] ??= []).add(value);
    } else {
      throw UsageException('unknown option "--$name"');
    }
  }
  return ParsedArgs(positionals, options, seenFlags);
}

/// Resolves `--format` (default text). `--json` is accepted as an alias by
/// callers that list it as a flag (plan 3.7: `whats-new --json`).
OutputFormat parseFormat(ParsedArgs parsed) {
  if (parsed.flags.contains('json')) return OutputFormat.json;
  final raw = parsed.options['format']?.last ?? 'text';
  return switch (raw) {
    'text' => OutputFormat.text,
    'json' => OutputFormat.json,
    _ => throw UsageException('--format must be "text" or "json", not "$raw"'),
  };
}

/// Whether `--progress jsonl` was requested; `none` (default) is silent.
bool parseProgressJsonl(ParsedArgs parsed) {
  final raw = parsed.options['progress']?.last ?? 'none';
  return switch (raw) {
    'jsonl' => true,
    'none' => false,
    _ => throw UsageException(
      '--progress must be "jsonl" or "none", not "$raw"',
    ),
  };
}
