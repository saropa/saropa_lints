/// The `package-api` subcommand table (plan 3.7): names, arguments, lock
/// policy and handlers.
///
/// The table is the single source for help text and argument validation,
/// so a component's handler never sees an argument its spec does not list.
library;

import '../diff/diff_command.dart';
import '../review/review_commands.dart';
import '../surface/surface_command.dart';
import '../usage/usage_command.dart';
import 'invocation.dart';

/// A subcommand handler; returns a `package_api` exit code.
typedef PackageApiHandler = Future<int> Function(PackageApiInvocation inv);

/// One subcommand's specification.
class CommandSpec {
  /// Creates a spec.
  const CommandSpec({
    required this.name,
    required this.summary,
    required this.handler,
    this.positionals = const [],
    this.valueOptions = const {},
    this.flags = const {},
    this.takesLock = false,
  });

  /// Subcommand name.
  final String name;

  /// One-line help text.
  final String summary;

  /// Handler invoked with validated arguments.
  final PackageApiHandler handler;

  /// Required positional names, in order (for help and validation).
  final List<String> positionals;

  /// Value options beyond the common ones.
  final Set<String> valueOptions;

  /// Flags beyond the common ones.
  final Set<String> flags;

  /// Whether the dispatcher holds the project lock around the handler.
  /// Writers take it; `status` and `whats-new` do not, so `status` can
  /// report `running` and neither blocks behind a long usage run.
  final bool takesLock;

  /// Usage line, e.g. `diff <package> [--from V] [--to V] [--no-walk]`.
  String get usage => [
    name,
    for (final p in positionals) '<$p>',
    for (final o in valueOptions) '[--$o V]',
    for (final f in flags) '[--$f]',
  ].join(' ');
}

/// Every subcommand, in help order.
final List<CommandSpec> packageApiCommands = [
  const CommandSpec(
    name: 'usage',
    summary: 'Write usage.json (resolved reference counts)',
    handler: runUsageCommand,
    valueOptions: {'package'},
    takesLock: true,
  ),
  const CommandSpec(
    name: 'surface',
    summary: 'Write one surface file',
    handler: runSurfaceCommand,
    positionals: ['package'],
    valueOptions: {'version'},
    takesLock: true,
  ),
  const CommandSpec(
    name: 'diff',
    summary: 'Write one diff file',
    handler: runDiffCommand,
    positionals: ['package'],
    valueOptions: {'from', 'to'},
    flags: {'no-walk'},
    takesLock: true,
  ),
  const CommandSpec(
    name: 'status',
    summary: 'Say which files are missing or stale and how to fix them',
    handler: runStatusCommand,
  ),
  const CommandSpec(
    name: 'whats-new',
    summary: 'Print the tiered list of changes (--json for machines)',
    handler: runWhatsNewCommand,
    flags: {'json'},
  ),
  const CommandSpec(
    name: 'review',
    summary: 'Mark the installed version of a package reviewed',
    handler: runReviewCommand,
    positionals: ['package'],
    takesLock: true,
  ),
  const CommandSpec(
    name: 'dismiss',
    summary: 'Dismiss one advice item',
    handler: runDismissCommand,
    positionals: ['item-id'],
    takesLock: true,
  ),
  const CommandSpec(
    name: 'done',
    summary: 'Mark one advice item done',
    handler: runDoneCommand,
    positionals: ['item-id'],
    takesLock: true,
  ),
];

/// Finds a spec by name, or null.
CommandSpec? findCommand(String name) {
  for (final spec in packageApiCommands) {
    if (spec.name == name) return spec;
  }
  return null;
}
