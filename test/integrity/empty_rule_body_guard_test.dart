import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart' show parseString;
import 'package:analyzer/dart/ast/ast.dart';
import 'package:test/test.dart';

/// Guards against registering a rule whose `runWithReporter` does nothing.
///
/// Why: 65 Professional-tier rules were registered as roadmap placeholders
/// with an empty `runWithReporter`. They were listed in tiers, packs and the
/// extension, so users enabled them, yet none could ever report (see
/// `plans/history/2026.12/2026.12.04/infra_professional_tier_empty_rules_never_report.md`).
/// Nine were implemented and 56 removed. This test fails the build if a
/// registered rule's body is empty again, so a stub cannot ship as a rule.
///
/// "Empty" means a block body with no statements; a body holding only
/// comments counts as empty, because comments register no callbacks.
void main() {
  test('no registered rule has an empty runWithReporter body', () {
    final registered = _registeredRuleClasses();
    // Positive control: if the factory-list parse ever breaks, the guard
    // would silently check nothing.
    expect(registered.length, greaterThan(1000));

    final offenders = <String>[];
    for (final entity in Directory('lib/src/rules').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final unit = parseString(
        content: entity.readAsStringSync(),
        throwIfDiagnostics: false,
      ).unit;
      for (final decl in unit.declarations.whereType<ClassDeclaration>()) {
        final name = decl.namePart.typeName.lexeme;
        // Unregistered helpers and abstract bases are out of scope: only a
        // registered rule is something a user can enable.
        if (!registered.contains(name)) continue;
        if (_hasEmptyRunWithReporter(decl)) {
          offenders.add('${entity.path.replaceAll('\\', '/')}: $name');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'Registered rule(s) with an empty runWithReporter never report. '
          'Implement detection or do not register the rule.\n'
          '${offenders.join('\n')}',
    );
  });
}

/// Class names registered as `<Class>.new` in `_allRuleFactories`.
Set<String> _registeredRuleClasses() {
  final source = File('lib/saropa_lints.dart').readAsStringSync();
  return {
    for (final m in RegExp(
      r'^\s*(\w+Rule)\.new,',
      multiLine: true,
    ).allMatches(source))
      m.group(1)!,
  };
}

/// True when [decl] declares `runWithReporter` with a statement-free block.
bool _hasEmptyRunWithReporter(ClassDeclaration decl) {
  for (final member in decl.body.members.whereType<MethodDeclaration>()) {
    if (member.name.lexeme != 'runWithReporter') continue;
    final body = member.body;
    // An expression body (`=> ...`) always does something; only a block can
    // be empty.
    return body is BlockFunctionBody && body.block.statements.isEmpty;
  }
  return false;
}
