// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

// FileStat / FileSystemEntityType are needed by the mtime-validated
// re-export cache in AvoidImportingEntrypointExportsRule.
import 'dart:io' show File, FileStat, FileSystemEntityType, IOException;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:path/path.dart' as p;

import '../../fixes/structure/add_abstract_final_fix.dart';
import '../../fixes/structure/delete_duplicate_export_fix.dart';
import '../../fixes/structure/delete_duplicate_import_fix.dart';
import '../../fixes/structure/delete_duplicate_mixin_fix.dart';
import '../../fixes/async/avoid_redundant_async_fix.dart';
import '../../fixes/structure/delete_throw_in_finally_fix.dart';
import '../../fixes/structure/prefer_trailing_underscore_for_unused_fix.dart';
import '../../fixes/structure/remove_double_slash_imports_fix.dart';
import '../../fixes/structure/remove_library_name_fix.dart';
import '../../fixes/structure/remove_unnecessary_nullable_return_type_fix.dart';
import '../../fixes/structure/remove_unnecessary_reassignment_fix.dart';
import '../../fixes/structure/sort_named_parameters_fix.dart';
import '../../fixes/return/inline_immediate_return_fix.dart';
import '../../saropa_lint_rule.dart';

/// True when [path] is the package entry point (`lib/<package_name>.dart`),
/// which the Dart package layout convention requires and which may re-export.
bool _isPackageEntryPoint(String path) {
  if (path.isEmpty) return false;
  final String? projectRoot = ProjectContext.findProjectRoot(path);
  if (projectRoot == null) return false;
  final String packageName = ProjectContext.getPackageName(projectRoot);
  if (packageName.isEmpty) return false;
  return path.replaceAll('\\', '/').endsWith('lib/$packageName.dart');
}

/// Warns when a file only contains export statements (barrel file).
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Barrel files can cause unnecessary code to be pulled into the build
/// and make dependency tracking harder.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// // lib/src/models.dart
/// export 'user.dart';
/// export 'product.dart';
/// export 'order.dart';
/// ```
///
/// #### GOOD:
/// ```dart
/// // Import specific files where needed
/// import 'package:app/src/user.dart';
/// ```
///
/// **Exempt:** Files with a `library` directive or the package entry point
/// (`lib/<package_name>.dart`) are not flagged; the latter is required by the
/// Dart package layout convention.
class AvoidBarrelFilesRule extends SaropaLintRule {
  AvoidBarrelFilesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_barrel_files',
    '[avoid_barrel_files] File contains only export statements (barrel file). '
        'Barrel files increase build times by pulling in unused code and obscure dependency tracking, '
        'making it harder to identify which modules depend on which implementations. {v6}',
    correctionMessage:
        'Import specific files where needed instead of using barrel files. '
        'Direct imports make dependency graphs explicit and enable tree-shaking.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit unit) {
      // Check if file has any declarations
      if (unit.declarations.isNotEmpty) return;

      // Count exports and imports; check for library directive
      int exportCount = 0;
      int importCount = 0;
      bool hasLibraryDirective = false;

      for (final Directive directive in unit.directives) {
        if (directive is ExportDirective) {
          exportCount++;
        } else if (directive is ImportDirective) {
          importCount++;
        } else if (directive is LibraryDirective) {
          hasLibraryDirective = true;
        }
      }

      // Skip files with an explicit library directive — these are
      // intentional library entry points, not accidental barrels.
      if (hasLibraryDirective) return;

      if (_isPackageEntryPoint(context.filePath)) return;

      // If only exports (no declarations, possibly some imports for types)
      if (exportCount > 0 && unit.declarations.isEmpty) {
        // Allow if there's significant import usage (not just re-exports)
        if (importCount == 0 || exportCount >= 2) {
          reporter.atToken(unit.beginToken, code);
        }
      }
    });
  }
}

/// Warns on every `export` directive; re-exports hide where a symbol is
/// defined.
///
/// Since: v17.0.1-beta.8 | Rule version: v1
///
/// Unlike [AvoidBarrelFilesRule], this flags any file with an `export`, even
/// one that also declares code. Not configurable: re-exports are never wanted.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// export 'package:app/src/user.dart';
/// ```
///
/// #### GOOD:
/// ```dart
/// import 'package:app/src/user.dart';
/// ```
///
/// **Exempt:** the package entry point (`lib/<package_name>.dart`).
class AvoidReexportsRule extends SaropaLintRule {
  AvoidReexportsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_reexports',
    '[avoid_reexports] Do not re-export. Import the defining library '
        'directly. Re-exports hide where a symbol is defined and widen the '
        'public API of this library. {v1}',
    correctionMessage:
        'Remove the export and import the defining library where needed.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    if (_isPackageEntryPoint(context.filePath)) return;
    context.addExportDirective((ExportDirective node) {
      reporter.atNode(node);
    });
  }
}

/// Warns when double slashes are used in import paths.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// import 'package:foo//bar.dart';
/// import '//src/violation_parser.dart';
/// ```
///
/// Example of **good** code:
/// ```dart
/// import 'package:foo/bar.dart';
/// import 'src/violation_parser.dart';
/// ```
class AvoidDoubleSlashImportsRule extends SaropaLintRule {
  AvoidDoubleSlashImportsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_double_slash_imports',
    '[avoid_double_slash_imports] Import path contains double slashes. '
        'Double slashes in import paths cause resolution failures on some platforms and may silently '
        'import the wrong file, leading to runtime errors or missing symbols. {v5}',
    correctionMessage:
        'Remove the extra slash from the import path to ensure consistent '
        'resolution across all platforms and build systems.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addImportDirective((ImportDirective node) {
      final StringLiteral uri = node.uri;
      if (uri is SimpleStringLiteral) {
        final String path = uri.value;
        if (path.contains('//')) {
          reporter.atNode(uri);
        }
      }
    });

    context.addExportDirective((ExportDirective node) {
      final StringLiteral uri = node.uri;
      if (uri is SimpleStringLiteral) {
        final String path = uri.value;
        if (path.contains('//')) {
          reporter.atNode(uri);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveDoubleSlashImportsFix(context: context),
  ];
}

/// Warns when the same file is exported multiple times.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// export 'violation_parser.dart';
/// export 'violation_parser.dart';  // Duplicate export
/// ```
///
/// Example of **good** code:
/// ```dart
/// export 'violation_parser.dart';
/// ```
class AvoidDuplicateExportsRule extends SaropaLintRule {
  AvoidDuplicateExportsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_duplicate_exports',
    '[avoid_duplicate_exports] File is exported multiple times. '
        'Duplicate exports increase compilation time, confuse IDE auto-imports, and '
        'may cause unexpected symbol visibility when show/hide combinators differ between duplicates. {v5}',
    correctionMessage:
        'Remove the duplicate export directive. Keep a single export with '
        'the correct show/hide combinators for the intended API surface.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit node) {
      final Set<String> seenExports = <String>{};

      for (final Directive directive in node.directives) {
        if (directive is ExportDirective) {
          final String uri = directive.uri.stringValue ?? '';
          if (seenExports.contains(uri)) {
            reporter.atNode(directive);
          } else {
            seenExports.add(uri);
          }
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        DeleteDuplicateExportFix(context: context),
  ];
}

/// Warns when the same mixin is applied multiple times in a class hierarchy.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// class MyClass extends BaseClass with MixinA, MixinA { }  // Duplicate mixin
/// ```
///
/// Example of **good** code:
/// ```dart
/// class MyClass extends BaseClass with MixinA, MixinB { }
/// ```
class AvoidDuplicateMixinsRule extends SaropaLintRule {
  AvoidDuplicateMixinsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_duplicate_mixins',
    '[avoid_duplicate_mixins] Mixin is applied multiple times in the same class declaration. '
        'Duplicate mixin applications have no additional effect and indicate a copy-paste error '
        'or misunderstanding of the class hierarchy. {v5}',
    correctionMessage:
        'Remove the duplicate mixin application. Each mixin only needs '
        'to appear once in the with clause to apply its members.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final WithClause? withClause = node.withClause;
      if (withClause == null) return;

      final Set<String> seenMixins = <String>{};
      for (final NamedType mixin in withClause.mixinTypes) {
        final String mixinName = mixin.name.lexeme;
        if (seenMixins.contains(mixinName)) {
          reporter.atNode(mixin);
        } else {
          seenMixins.add(mixinName);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        DeleteDuplicateMixinFix(context: context),
  ];
}

/// Warns when the same import is declared with different prefixes.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Example of **bad** code:
/// ```dart
/// import 'package:foo/foo.dart' as foo;
/// import 'package:foo/foo.dart' as bar;  // Same import with different prefix
/// ```
///
/// Example of **good** code:
/// ```dart
/// import 'package:foo/foo.dart' as foo;
/// ```
class AvoidDuplicateNamedImportsRule extends SaropaLintRule {
  AvoidDuplicateNamedImportsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_duplicate_named_imports',
    '[avoid_duplicate_named_imports] Import is declared multiple times with different prefixes. '
        'Multiple imports of the same URI with different prefixes create ambiguity about which prefix to use, '
        'increase cognitive load, and may cause IDE auto-import confusion. {v6}',
    correctionMessage:
        'Use a single import with one prefix. Consolidate all usages to '
        'reference the same prefix for consistent and readable code.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit node) {
      final Set<String> seenImports = <String>{};

      for (final Directive directive in node.directives) {
        if (directive is ImportDirective) {
          final String uri = directive.uri.stringValue ?? '';
          if (seenImports.contains(uri)) {
            reporter.atNode(directive);
          } else {
            seenImports.add(uri);
          }
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        DeleteDuplicateImportFix(context: context),
  ];
}

/// Warns when mutable global state is declared.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Mutable global state can lead to hard-to-track bugs and makes testing difficult.
///
/// **Exemptions** (added to fix false positives on legitimate single-isolate
/// plugin/cache patterns — see
/// `plans/history/2026.09/2026.09.05/avoid_global_state_false_positive_plugin_cache_pattern.md`):
/// - `late final` — already covered by the const/final skip below, since
///   `late` is a separate modifier from `final`.
/// - Private (`_`-prefixed) variables assigned only via `??=` — the
///   lazy-init-once idiom, effectively final after first access.
/// - Private variables referenced from a same-file `clear*`/`reset*`/
///   `dispose*` function — deliberate, documented lifecycle management
///   rather than an accidental shared mutable.
///
/// Example of **bad** code:
/// ```dart
/// int globalCounter = 0;  // Mutable global
/// List<String> globalItems = [];  // Mutable global collection
/// ```
///
/// Example of **good** code:
/// ```dart
/// const int maxItems = 100;  // Immutable
/// final List<String> defaultItems = const ['a', 'b'];  // Immutable
/// late final Config _config = _loadConfig();  // Deferred but never reassigned
/// Map<String, int>? _cache;
/// Map<String, int> get cache => _cache ??= _buildCache();  // Lazy-init-once
/// ```
class AvoidGlobalStateRule extends SaropaLintRule {
  AvoidGlobalStateRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_global_state',
    '[avoid_global_state] Mutable global state detected. '
        'Top-level mutable variables create hidden dependencies between functions, make unit testing unreliable '
        'because tests share state, and cause race conditions in concurrent or isolate-based code. {v5}',
    correctionMessage:
        'Use const or final for immutable values, or encapsulate mutable state '
        'in a class with controlled access to enable proper testing and prevent unintended side effects.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit node) {
      for (final CompilationUnitMember declaration in node.declarations) {
        if (declaration is! TopLevelVariableDeclaration) continue;
        final VariableDeclarationList variables = declaration.variables;

        // Skip const and final declarations. `isFinal` is true for both
        // `final` AND `late final` (the `late` keyword is tracked
        // separately on `variables.lateKeyword`), so `late final` globals
        // — effectively immutable after their single deferred assignment —
        // are already exempt here without any extra check.
        if (variables.isConst || variables.isFinal) continue;

        for (final VariableDeclaration variable in variables.variables) {
          final String name = variable.name.lexeme;

          // Lazy-init-once pattern: private variable assigned only via
          // `??=` is effectively final after first access. This is the
          // standard Dart lazy cache idiom for single-threaded plugins.
          // Scoped to top-level function bodies only — a class instance
          // field with the same private name and a `??=` in a method body
          // must NOT suppress the top-level global finding.
          if (name.startsWith('_') && _hasTopLevelLazyInit(node, name)) {
            continue;
          }

          // Managed lifecycle: a corresponding clear/reset function
          // indicates the global has deliberate invalidation hooks
          // (e.g. `clearCrossFileSnapshotCache()`, `resetForTests()`).
          if (name.startsWith('_') && _hasClearOrResetFunction(node, name)) {
            continue;
          }

          // Report at the TopLevelVariableDeclaration level (not the
          // child VariableDeclaration) so the AnnotatedNode offset
          // adjustment in SaropaDiagnosticReporter correctly skips
          // any preceding doc comments.
          reporter.atNode(declaration);
        }
      }
    });
  }

  /// Returns true when the compilation unit contains a top-level function
  /// whose name starts with `clear`, `reset`, or `dispose` and whose body
  /// references [varName] — indicating deliberate lifecycle management
  /// rather than an accidental mutable global. `dispose` is included
  /// alongside `clear`/`reset` because the same "someone explicitly owns
  /// tearing this down" signal applies to resource-holding globals
  /// (e.g. a plugin-lifetime stream controller or file handle).
  bool _hasClearOrResetFunction(CompilationUnit unit, String varName) {
    for (final CompilationUnitMember decl in unit.declarations) {
      if (decl is! FunctionDeclaration) continue;
      final String fnName = decl.name.lexeme.toLowerCase();
      if (!fnName.startsWith('clear') &&
          !fnName.startsWith('reset') &&
          !fnName.startsWith('dispose')) {
        continue;
      }
      // Check whether the function body references the variable as a whole
      // identifier — a plain substring `contains` would let a body that only
      // mentions a longer identifier sharing `varName` as a prefix (e.g.
      // `_x` inside `_xyz`) falsely count as a reference and suppress a
      // real global-state finding.
      final String bodySource = decl.functionExpression.body.toSource();
      if (RegExp(r'\b' + RegExp.escape(varName) + r'\b').hasMatch(bodySource)) {
        return true;
      }
    }
    return false;
  }

  /// Returns true when a top-level function body contains a `??=` assignment
  /// to [varName]. Scoped to top-level functions only — class methods and
  /// constructors are excluded so that a same-named instance field's lazy
  /// init cannot falsely suppress a top-level global finding.
  bool _hasTopLevelLazyInit(CompilationUnit unit, String varName) {
    final pattern = RegExp(r'\b' + RegExp.escape(varName) + r'\s*\?\?=');
    for (final CompilationUnitMember decl in unit.declarations) {
      if (decl is! FunctionDeclaration) continue;
      // Only search the function body source — top-level functions only.
      final String bodySource = decl.functionExpression.body.toSource();
      if (pattern.hasMatch(bodySource)) return true;
    }
    return false;
  }
}

// =============================================================================
// FILE LENGTH RULES (Tiered) - OPINIONATED STYLE PREFERENCES
// =============================================================================
//
// These are OPINIONATED style preferences, NOT quality indicators.
//
// Large files are often necessary and completely valid for:
// - Data files, enums, constants, lookup tables
// - Generated code
// - Test files (which have separate rules with higher thresholds)
// - Configuration/theme files
// - Localization/translation files
//
// All rules use INFO severity. Enable only if your team prefers smaller files.
// Disable for files where large size is intentional (use ignore comments).
//
// Production rules (non-test files):
// | Threshold  | Rule                    | Tier          |
// |------------|-------------------------|---------------|
// | 200 lines  | prefer_small_length_files      | pedantic      |
// | 300 lines  | avoid_medium_length_files      | professional  |
// | 500 lines  | avoid_long_length_files        | comprehensive |
// | 1000 lines | avoid_very_long_length_files   | recommended   |
//
// Test file rules (files in test/, test_driver/, integration_test/):
// | Threshold  | Rule                         | Tier          |
// |------------|------------------------------|---------------|
// | 400 lines  | prefer_small_length_test_files      | pedantic      |
// | 600 lines  | avoid_medium_length_test_files      | professional  |
// | 1000 lines | avoid_long_length_test_files        | comprehensive |
// | 2000 lines | avoid_very_long_length_test_files   | recommended   |
// =============================================================================

/// Checks if a file is a test file based on its path.
///
/// A file is considered a test file if it is located in a recognized test
/// directory: `/test/`, `/test_driver/`, or `/integration_test/`.
bool _isTestFile(String filePath) {
  final String normalizedPath = filePath.replaceAll('\\', '/');
  return normalizedPath.contains('/test/') ||
      normalizedPath.contains('/test_driver/') ||
      normalizedPath.contains('/integration_test/');
}

/// Shared implementation for file length rules.
///
/// Checks if the file exceeds [maxLines] and reports a diagnostic if so.
/// The [forTestFiles] parameter determines whether the rule applies to
/// test files (true) or production files (false).
///
/// Only **code lines** are counted — blank lines and lines containing only
/// comments (`//`, `///`, `/* */`) are excluded.  This prevents
/// well-documented files from being penalized for thorough dartdoc.
void _checkFileLength({
  required SaropaDiagnosticReporter reporter,
  required SaropaContext context,
  required LintCode code,
  required int maxLines,
  required bool forTestFiles,
  bool exemptUtilityNamespaces = false,
}) {
  final bool isTest = _isTestFile(context.filePath);
  if (forTestFiles != isTest) return;

  context.addCompilationUnit((CompilationUnit unit) {
    final int codeLineCount = _countCodeLines(unit);

    if (codeLineCount > maxLines) {
      if (exemptUtilityNamespaces && _isUtilityNamespaceFile(unit)) return;
      reporter.atToken(unit.beginToken, code);
    }
  });
}

/// Counts the number of lines that contain at least one code token.
///
/// Walks all non-comment tokens in [unit] and records which lines they
/// occupy.  Lines that contain only comments or are blank are excluded.
int _countCodeLines(CompilationUnit unit) {
  return _countCodeLinesInTokenRange(unit.lineInfo, unit.beginToken);
}

/// Counts lines containing at least one code token in a token range.
///
/// Walks from [beginToken] until EOF (or [endToken] if provided) and records
/// which lines contain non-comment tokens. Comment-only and blank lines are
/// excluded.
int _countCodeLinesInTokenRange(
  LineInfo lineInfo,
  Token beginToken, {
  Token? endToken,
}) {
  final Set<int> codeLines = <int>{};
  Token? token = beginToken;

  while (token != null && !token.isEof) {
    final int startLine = lineInfo.getLocation(token.offset).lineNumber;
    codeLines.add(startLine);

    // For multi-line tokens (e.g. multi-line strings), count all lines.
    if (token.length > 1) {
      final int endLine = lineInfo.getLocation(token.end - 1).lineNumber;
      for (int line = startLine + 1; line <= endLine; line++) {
        codeLines.add(line);
      }
    }

    if (endToken != null && token == endToken) break;
    token = token.next;
  }

  return codeLines.length;
}

/// Returns true when every top-level class in [unit] is an `abstract final`
/// class containing only `static` members (a pure utility / constant
/// namespace).  Files with no class declarations return false.
///
/// See also: [PreferSingleDeclarationPerFileRule._allClassesAreStaticNamespaces]
/// which performs the same check (kept separate to avoid cross-file imports).
bool _isUtilityNamespaceFile(CompilationUnit unit) {
  final Iterable<ClassDeclaration> classes = unit.declarations
      .whereType<ClassDeclaration>();
  if (classes.isEmpty) return false;

  for (final ClassDeclaration cls in classes) {
    if (cls.abstractKeyword == null || cls.finalKeyword == null) return false;
    for (final ClassMember member in cls.bodyMembers) {
      if (member is FieldDeclaration && !member.isStatic) return false;
      if (member is MethodDeclaration && !member.isStatic) return false;
    }
  }

  return true;
}

/// **OPINIONATED**: Suggests keeping files under 200 lines for maximum
///
/// Since: v3.1.2 | Updated: v4.13.0 | Rule version: v5
///
/// maintainability.
///
/// Small files are easier to understand at a glance, have clearer
/// responsibilities, and are simpler to test in isolation. The 200-line
/// threshold encourages the Single Responsibility Principle - if a file
/// exceeds this, it likely has multiple concerns that could be separated.
///
/// **Best practice**: Each file should do one thing well. When you can't
/// describe what a file does in a single sentence, it's probably too big.
///
/// Disable for data files, enums, or generated code:
/// ```dart
/// // ignore_for_file: prefer_small_length_files
/// ```
class PreferSmallFilesRule extends SaropaLintRule {
  PreferSmallFilesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => false;

  static const int _maxLines = 200;

  static const LintCode _code = LintCode(
    'prefer_small_length_files',
    '[prefer_small_length_files] File has more than $_maxLines code lines '
        '(comments and blank lines excluded). '
        'Smaller files are easier to understand and maintain. {v5}',
    correctionMessage:
        'Split this file into focused modules with single responsibilities. '
        'For data/enum files, disable with: // ignore_for_file: prefer_small_length_files',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    _checkFileLength(
      reporter: reporter,
      context: context,
      code: code,
      maxLines: _maxLines,
      forTestFiles: false,
    );
  }
}

/// **OPINIONATED**: Flags files exceeding 300 lines.
///
/// Since: v3.1.2 | Updated: v4.13.0 | Rule version: v4
///
/// This is ESLint's default threshold. Many valid files exceed this.
///
/// Only code lines are counted; comments and blank lines are excluded.
/// Files with only `abstract final` utility namespaces may be exempt.
///
/// Disable for files where size is intentional:
/// ```dart
/// // ignore_for_file: avoid_medium_length_files
/// ```
class AvoidMediumFilesRule extends SaropaLintRule {
  AvoidMediumFilesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => false;

  static const int _maxLines = 300;

  static const LintCode _code = LintCode(
    'avoid_medium_length_files',
    '[avoid_medium_length_files] File exceeds $_maxLines code lines '
        '(comments and blank lines excluded). '
        'Files beyond this threshold often contain multiple responsibilities, '
        'which makes navigation harder and increases merge conflict risk in team development. {v4}',
    correctionMessage:
        'Split into smaller modules with single responsibilities, or disable '
        'this rule for data/enum files where large size is intentional.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    _checkFileLength(
      reporter: reporter,
      context: context,
      code: code,
      maxLines: _maxLines,
      forTestFiles: false,
      exemptUtilityNamespaces: true,
    );
  }
}

/// **OPINIONATED**: Flags files exceeding 500 lines.
///
/// Since: v3.1.2 | Updated: v4.13.0 | Rule version: v4
///
/// A common threshold in style guides. Many valid files exceed this.
///
/// Disable for files where size is intentional:
/// ```dart
/// // ignore_for_file: avoid_long_length_files
/// ```
class AvoidLongFilesRule extends SaropaLintRule {
  AvoidLongFilesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => false;

  static const int _maxLines = 500;

  static const LintCode _code = LintCode(
    'avoid_long_length_files',
    '[avoid_long_length_files] File exceeds $_maxLines code lines '
        '(comments and blank lines excluded). '
        'Files this long are difficult to navigate, increase code review time, '
        'and frequently indicate that the file handles multiple unrelated concerns. {v4}',
    correctionMessage:
        'Split into smaller modules with single responsibilities, or disable '
        'this rule for data/enum files where large size is intentional.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    _checkFileLength(
      reporter: reporter,
      context: context,
      code: code,
      maxLines: _maxLines,
      forTestFiles: false,
    );
  }
}

/// **OPINIONATED**: Flags files exceeding 1000 lines.
///
/// Since: v3.1.2 | Updated: v4.13.0 | Rule version: v4
///
/// Large files are often necessary for data, enums, constants, configs,
/// generated code, and lookup tables. This rule is a style preference,
/// not a quality indicator.
///
/// Disable for files where size is intentional:
/// ```dart
/// // ignore_for_file: avoid_very_long_length_files
/// ```
class AvoidVeryLongFilesRule extends SaropaLintRule {
  AvoidVeryLongFilesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => false;

  static const int _maxLines = 1000;

  static const LintCode _code = LintCode(
    'avoid_very_long_length_files',
    '[avoid_very_long_length_files] File exceeds $_maxLines code lines '
        '(comments and blank lines excluded). '
        'Files this large significantly slow down IDE indexing, increase build times, '
        'and make it nearly impossible to understand the full scope of changes during code review. {v4}',
    correctionMessage:
        'Split into smaller modules with single responsibilities, or disable '
        'this rule for data/enum files where large size is intentional.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    _checkFileLength(
      reporter: reporter,
      context: context,
      code: code,
      maxLines: _maxLines,
      forTestFiles: false,
    );
  }
}

// =============================================================================
// TEST FILE LENGTH RULES (Tiered) - Higher thresholds for test files
// =============================================================================
//
// Test files often legitimately have more lines because:
// - Many test cases are needed for thorough coverage
// - Test fixtures and setup can be verbose
// - Tests are often self-contained with repeated boilerplate
// - Good testing requires covering edge cases, which adds lines
//
// These rules apply only to files in test/, test_driver/, or integration_test/
// directories. They use double the threshold of their production counterparts.
// =============================================================================

/// **OPINIONATED**: Suggests keeping test files under 400 lines.
///
/// Since: v4.5.1 | Updated: v4.13.0 | Rule version: v3
///
/// While test files typically need more room than production code, very large
/// test files can still indicate poor organization. Consider splitting by
/// feature, scenario, or test category.
///
/// This rule only applies to files in `test/`, `test_driver/`, or
/// `integration_test/` directories. Production files use `prefer_small_length_files`
/// with a 200-line threshold instead.
///
/// **BAD:** A single test file testing multiple unrelated features:
/// ```
/// test/
///   everything_test.dart  (500+ lines - tests user, cart, checkout)
/// ```
///
/// **GOOD:** Focused test files organized by feature:
/// ```
/// test/
///   user_test.dart        (150 lines)
///   cart_test.dart        (200 lines)
///   checkout_test.dart    (180 lines)
/// ```
///
/// Disable for comprehensive test suites:
/// ```dart
/// // ignore_for_file: prefer_small_length_test_files
/// ```
class PreferSmallTestFilesRule extends SaropaLintRule {
  PreferSmallTestFilesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => false;

  static const int _maxLines = 400;

  static const LintCode _code = LintCode(
    'prefer_small_length_test_files',
    '[prefer_small_length_test_files] Test file has more than $_maxLines code lines (comments and blank lines excluded). While test files typically need more room than production code, very large test files can still indicate poor organization. Split by feature, scenario, or test category. {v3}',
    correctionMessage:
        'Split tests by feature or scenario to improve organization. Verify the change works correctly with existing tests and add coverage for the new behavior. '
        'To disable, use: // ignore_for_file: prefer_small_length_test_files',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    _checkFileLength(
      reporter: reporter,
      context: context,
      code: code,
      maxLines: _maxLines,
      forTestFiles: true,
    );
  }
}

/// **OPINIONATED**: Flags test files exceeding 600 lines.
///
/// Since: v4.5.1 | Updated: v4.13.0 | Rule version: v2
///
/// At 600+ lines, a test file may be covering too many scenarios or features.
/// Consider splitting tests by domain, widget, or use case for better
/// maintainability and faster test runs.
///
/// This rule only applies to files in `test/`, `test_driver/`, or
/// `integration_test/` directories. Production files use `avoid_medium_length_files`
/// with a 300-line threshold instead.
///
/// Disable for comprehensive test suites:
/// ```dart
/// // ignore_for_file: avoid_medium_length_test_files
/// ```
class AvoidMediumTestFilesRule extends SaropaLintRule {
  AvoidMediumTestFilesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => false;

  static const int _maxLines = 600;

  static const LintCode _code = LintCode(
    'avoid_medium_length_test_files',
    '[avoid_medium_length_test_files] Test file exceeds $_maxLines code lines (comments and blank lines excluded). At 600+ lines, a test file may be covering too many scenarios or features. Split tests by domain, widget, or use case to improve maintainability and faster test runs. {v2}',
    correctionMessage:
        'Split tests by feature or scenario. Verify the change works correctly with existing tests and add coverage for the new behavior. '
        'To disable, use: // ignore_for_file: avoid_medium_length_test_files',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    _checkFileLength(
      reporter: reporter,
      context: context,
      code: code,
      maxLines: _maxLines,
      forTestFiles: true,
    );
  }
}

/// **OPINIONATED**: Flags test files exceeding 1000 lines.
///
/// Since: v4.5.1 | Updated: v4.13.0 | Rule version: v2
///
/// A 1000+ line test file is difficult to navigate and likely tests multiple
/// distinct features. Consider extracting test groups into separate files
/// organized by feature area.
///
/// This rule only applies to files in `test/`, `test_driver/`, or
/// `integration_test/` directories. Production files use `avoid_long_length_files`
/// with a 500-line threshold instead.
///
/// Disable for comprehensive test suites:
/// ```dart
/// // ignore_for_file: avoid_long_length_test_files
/// ```
class AvoidLongTestFilesRule extends SaropaLintRule {
  AvoidLongTestFilesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => false;

  static const int _maxLines = 1000;

  static const LintCode _code = LintCode(
    'avoid_long_length_test_files',
    '[avoid_long_length_test_files] Test file exceeds $_maxLines code lines (comments and blank lines excluded). A 1000+ line test file is difficult to navigate and likely tests multiple distinct features. Extract test groups into separate files organized by feature area. {v2}',
    correctionMessage:
        'Split tests by feature or scenario. Verify the change works correctly with existing tests and add coverage for the new behavior. '
        'To disable, use: // ignore_for_file: avoid_long_length_test_files',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    _checkFileLength(
      reporter: reporter,
      context: context,
      code: code,
      maxLines: _maxLines,
      forTestFiles: true,
    );
  }
}

/// **OPINIONATED**: Flags test files exceeding 2000 lines.
///
/// Since: v4.5.1 | Updated: v4.13.0 | Rule version: v2
///
/// Even with test files' higher tolerance for length, 2000+ lines indicates
/// the file is testing too much. Consider splitting into separate test files
/// organized by feature, screen, or use case.
///
/// This rule only applies to files in `test/`, `test_driver/`, or
/// `integration_test/` directories. Production files use `avoid_very_long_length_files`
/// with a 1000-line threshold instead.
///
/// Disable for comprehensive test suites:
/// ```dart
/// // ignore_for_file: avoid_very_long_length_test_files
/// ```
class AvoidVeryLongTestFilesRule extends SaropaLintRule {
  AvoidVeryLongTestFilesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => false;

  static const int _maxLines = 2000;

  static const LintCode _code = LintCode(
    'avoid_very_long_length_test_files',
    '[avoid_very_long_length_test_files] Test file exceeds $_maxLines code lines (comments and blank lines excluded). Even with test files\' higher tolerance for length, 2000+ lines indicates the file is testing too much. Split into separate test files organized by feature, screen, or use case. {v2}',
    correctionMessage:
        'Split tests by feature or scenario. Verify the change works correctly with existing tests and add coverage for the new behavior. '
        'To disable, use: // ignore_for_file: avoid_very_long_length_test_files',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    _checkFileLength(
      reporter: reporter,
      context: context,
      code: code,
      maxLines: _maxLines,
      forTestFiles: true,
    );
  }
}

/// Warns when a function or method body exceeds the maximum line count.
///
/// Since: v0.1.4 | Updated: v5.0.3 | Rule version: v5
///
/// Long functions are harder to understand and test. Consider
/// extracting parts into smaller functions.
///
/// Comments and blank lines are excluded from the count so that
/// well-documented code is never penalized for thorough documentation.
///
/// ### Configuration
/// Default maximum: 100 lines
class AvoidLongFunctionsRule extends SaropaLintRule {
  AvoidLongFunctionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const int _maxLines = 100;

  static const LintCode _code = LintCode(
    'avoid_long_functions',
    '[avoid_long_functions] Function body exceeds $_maxLines code lines '
        '(comments and blank lines excluded). '
        'Long functions are harder to understand, test in isolation, and debug '
        'because they typically handle multiple concerns and have complex control flow paths. {v5}',
    correctionMessage:
        'Extract logical sections into smaller, well-named private functions. '
        'Each function should do one thing and be testable independently.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      _checkFunctionBody(node.functionExpression.body, node.name, reporter);
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      _checkFunctionBody(node.body, node.name, reporter);
    });
  }

  void _checkFunctionBody(
    FunctionBody? body,
    Token nameToken,
    SaropaDiagnosticReporter reporter,
  ) {
    if (body == null) return;
    if (body is EmptyFunctionBody) return;

    // Count only code lines (comments and blank lines excluded)
    final root = body.root;
    if (root is! CompilationUnit) return;
    final unit = root;
    final int lineCount = _countCodeLinesInTokenRange(
      unit.lineInfo,
      body.beginToken,
      endToken: body.endToken,
    );

    if (lineCount > _maxLines) {
      reporter.atToken(nameToken);
    }
  }
}

/// Warns when a function has too many parameters (max 5).
///
/// **Excluded (no report):** Methods or functions named `copyWith`, and any
/// declaration whose parameters are all optional (no required positional or
/// required named). These patterns are self-documenting and do not match the
/// rule's intent (avoid hard-to-call, combinatorial APIs).
///
/// **Implementation note for developers:** Reporting is gated by
/// `_shouldSkipLongParameterList`: (1) name equals `copyWith`, or (2) every
/// parameter is optional (no `isRequiredPositional` or `isRequiredNamed`).
/// Uses `addFunctionDeclaration` and `addMethodDeclaration` only; no full AST
/// traversal. No quick fix (refactor to config object is context-dependent).
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Example of **bad** code:
/// ```dart
/// void process(int a, int b, int c, int d, int e, int f, int g) { }
/// ```
///
/// Example of **good** code:
/// ```dart
/// void process(ProcessConfig config) { }
/// ```
class AvoidLongParameterListRule extends SaropaLintRule {
  AvoidLongParameterListRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_long_parameter_list',
    '[avoid_long_parameter_list] Function has too many parameters (max 5). '
        'Functions with many parameters are difficult to call correctly, hard to test with all combinations, '
        'and indicate the function may be doing too much work. {v6}',
    correctionMessage:
        'Group related parameters into a configuration object or convert '
        'positional parameters to named parameters for self-documenting call sites.',
    severity: DiagnosticSeverity.INFO,
  );

  static const int _maxParameters = 5;

  /// Skip reporting for copyWith (standard Dart pattern) or when all parameters
  /// are optional (no required positional/named), which does not match the
  /// rule's intent (hard-to-call, too much work).
  static bool _shouldSkipLongParameterList(
    String? name,
    FormalParameterList params,
  ) {
    if (name == 'copyWith') return true;
    for (final FormalParameter p in params.parameters) {
      if (p.isRequiredPositional || p.isRequiredNamed) return false;
    }
    return true;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      final FunctionExpression function = node.functionExpression;
      final FormalParameterList? params = function.parameters;
      if (params == null || params.parameters.length <= _maxParameters) return;
      if (_shouldSkipLongParameterList(node.name.lexeme, params)) return;
      reporter.atNode(params);
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      final FormalParameterList? params = node.parameters;
      if (params == null || params.parameters.length <= _maxParameters) return;
      if (_shouldSkipLongParameterList(node.name.lexeme, params)) return;
      reporter.atNode(params);
    });
  }
}

/// Warns when local functions are declared inside other functions.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// void outer() {
///   void inner() { }  // Local function
///   inner();
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// void _inner() { }
///
/// void outer() {
///   _inner();
/// }
/// ```
class AvoidLocalFunctionsRule extends SaropaLintRule {
  AvoidLocalFunctionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_local_functions',
    '[avoid_local_functions] Local function declared inside another function. '
        'Local functions increase nesting depth, cannot be tested independently, '
        'and make the enclosing function harder to read and reason about. {v5}',
    correctionMessage:
        'Extract to a private top-level function or a class method so it can be '
        'tested in isolation and reused across the codebase.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclarationStatement((
      FunctionDeclarationStatement node,
    ) {
      reporter.atNode(node.functionDeclaration, code);
    });
  }
}

/// Warns when a file has too many import statements.
///
/// Since: v4.1.3 | Updated: v4.13.0 | Rule version: v3
///
/// Too many imports may indicate the file has too many responsibilities.
///
/// ### Configuration
/// Default maximum: 20 imports
class MaxImportsRule extends SaropaLintRule {
  MaxImportsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const int _maxImports = 20;

  static const LintCode _code = LintCode(
    'limit_max_imports',
    '[limit_max_imports] File has more than $_maxImports imports. '
        'A high import count signals the file depends on too many modules, '
        'which increases coupling, makes refactoring risky, and slows incremental compilation. {v3}',
    correctionMessage:
        'Split the file into focused modules with fewer dependencies, or '
        'consolidate related imports behind a facade to reduce direct coupling.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit unit) {
      int importCount = 0;

      for (final Directive directive in unit.directives) {
        if (directive is ImportDirective) {
          importCount++;
        }
      }

      if (importCount > _maxImports) {
        reporter.atToken(unit.beginToken, code);
      }
    });
  }
}

/// Warns when named parameters are not in alphabetical order within their
/// required/optional group.
///
/// Since: v0.1.2 | Updated: v4.13.0 | Rule version: v7
///
/// Respects `dart format`'s `always_put_required_named_parameters_first`
/// convention: required named parameters come first, then optional named
/// parameters, each group sorted alphabetically. This avoids conflicts
/// between the formatter and this lint rule.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// void foo({required String zebra, required String apple}) { }
/// void bar({String? apple, required String zebra}) { }
/// ```
///
/// #### GOOD:
/// ```dart
/// void foo({required String apple, required String zebra}) { }
/// void baz({required String zebra, String? apple}) { }
/// ```
class PreferSortedParametersRule extends SaropaLintRule {
  PreferSortedParametersRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  /// Quick fix: reorder named params to required-first-alphabetical grouping.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        SortNamedParametersFix(context: context),
  ];

  @override
  bool get usesTypeResolution => false;

  @override
  String get exampleBad => 'void f({String? apple, required String zebra}) {}';

  @override
  String get exampleGood => 'void f({required String zebra, String? apple}) {}';

  /// Alias: prefer_sorted_parameter
  static const LintCode _code = LintCode(
    'prefer_sorted_parameters',
    '[prefer_sorted_parameters] Named parameters are not in alphabetical order '
        'within their required/optional group. '
        'Required named parameters should come first (matching dart format), '
        'then optional named parameters, each group sorted alphabetically. {v7}',
    correctionMessage:
        'Reorder named parameters: required named first (alphabetical), '
        'then optional named (alphabetical).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    void checkParameters(FormalParameterList? params, Token reportAt) {
      if (params == null) return;

      // Separate required and optional named params to respect
      // dart format's always_put_required_named_parameters_first.
      final List<String> requiredNames = <String>[];
      final List<String> optionalNames = <String>[];
      bool seenOptionalBeforeRequired = false;

      for (final FormalParameter param in params.parameters) {
        if (!param.isNamed) continue;
        final String name = param.name?.lexeme ?? '';
        if (param.isRequired) {
          // Required param after an optional param violates grouping.
          if (optionalNames.isNotEmpty) seenOptionalBeforeRequired = true;
          requiredNames.add(name);
        } else {
          optionalNames.add(name);
        }
      }

      // Flag if optional named params appear before required named params
      // (violates dart format's required-first convention).
      if (seenOptionalBeforeRequired) {
        reporter.atToken(reportAt);
        return;
      }

      // Check alphabetical order within each group independently.
      if (_isUnsorted(requiredNames) || _isUnsorted(optionalNames)) {
        reporter.atToken(reportAt);
      }
    }

    context.addFunctionDeclaration((FunctionDeclaration node) {
      checkParameters(node.functionExpression.parameters, node.name);
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      checkParameters(node.parameters, node.name);
    });
  }

  /// Returns true if the list has any adjacent pair out of alphabetical order.
  static bool _isUnsorted(List<String> names) {
    for (int i = 1; i < names.length; i++) {
      if (names[i].compareTo(names[i - 1]) < 0) return true;
    }
    return false;
  }
}

/// Warns when imports should use named imports for clarity.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
class PreferNamedImportsRule extends SaropaLintRule {
  PreferNamedImportsRule() : super(code: _code);

  @override
  bool get usesTypeResolution => false;

  @override
  String get exampleBad => "import 'package:foo/foo.dart'; // no show/hide";

  @override
  String get exampleGood => "import 'package:foo/foo.dart' show Bar;";

  static const LintCode _code = LintCode(
    'prefer_named_imports',
    '[prefer_named_imports] Package import without show/hide combinators detected. '
        'Unfiltered imports pull the entire package namespace into scope, increasing the risk of name '
        'collisions and making it unclear which symbols the file actually depends on. {v5}',
    correctionMessage:
        'Use show to explicitly list imported symbols, e.g. import "package:foo/foo.dart" show Bar, Baz. '
        'This documents dependencies and prevents accidental usage of unintended symbols.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addImportDirective((ImportDirective node) {
      // Skip if already has show/hide or prefix
      if (node.combinators.isNotEmpty) return;
      if (node.prefix != null) return;

      // Skip dart: imports
      final String uri = node.uri.stringValue ?? '';
      if (uri.startsWith('dart:')) return;

      // Skip relative imports (usually internal)
      if (!uri.startsWith('package:')) return;

      // Warn on package imports without show/hide
      reporter.atNode(node);
    });
  }
}

/// Warns when a function has many positional parameters.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Functions with many positional parameters are hard to call correctly.
/// Consider using named parameters for clarity.
///
/// Example of **bad** code:
/// ```dart
/// void createUser(String name, int age, String email, String phone, bool active) {}
/// createUser('John', 30, 'john@example.com', '555-1234', true);  // What's what?
/// ```
///
/// Example of **good** code:
/// ```dart
/// void createUser({
///   required String name,
///   required int age,
///   required String email,
///   String? phone,
///   bool active = true,
/// }) {}
/// ```
class PreferNamedParametersRule extends SaropaLintRule {
  PreferNamedParametersRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_named_parameters',
    '[prefer_named_parameters] Function has too many positional parameters. '
        'Call sites with multiple positional arguments like create("a", 1, true, null) are error-prone '
        'because argument order is easy to confuse and provides no self-documentation. {v6}',
    correctionMessage:
        'Convert positional parameters to named parameters so call sites read '
        'as create(name: "a", count: 1) and argument purpose is clear without checking the signature.',
    severity: DiagnosticSeverity.INFO,
  );

  static const int _maxPositionalParams = 3;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFormalParameterList((FormalParameterList node) {
      int positionalCount = 0;

      for (final FormalParameter param in node.parameters) {
        if (!param.isNamed) {
          positionalCount++;
        }
      }

      if (positionalCount > _maxPositionalParams) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when a class only has static members and could be a namespace.
///
/// Since: v0.1.4 | Updated: v5.0.0-beta.16 | Rule version: v6
///
/// Classes with only static members are essentially namespaces. Consider
/// using top-level functions and constants instead.
///
/// Classes with a private constructor are skipped — those are handled by
/// [PreferAbstractFinalStaticClassRule] instead, since the developer has
/// already signalled intent to prevent instantiation.
class PreferStaticClassRule extends SaropaLintRule {
  PreferStaticClassRule() : super(code: _code);

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_static_class',
    '[prefer_static_class] Class contains only static members and acts as a namespace. '
        'Static-only classes cannot be instantiated meaningfully, add unnecessary boilerplate, '
        'and prevent tree-shaking of unused members in the class. {v6}',
    correctionMessage:
        'Replace with top-level functions and constants, which are simpler, '
        'support tree-shaking, and follow idiomatic Dart conventions.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Skip abstract classes — abstract final class is the correct pattern
      // for non-instantiable namespaces (handled by
      // prefer_abstract_final_static_class instead)
      if (node.abstractKeyword != null) return;

      // Skip if class extends something other than Object
      if (node.extendsClause != null) return;

      // Skip if class has mixins or implements interfaces
      if (node.withClause != null || node.implementsClause != null) return;

      // Check if all members are static
      bool hasNonStaticMember = false;
      bool hasStaticMember = false;
      bool hasPrivateConstructor = false;

      for (final ClassMember member in node.bodyMembers) {
        if (member is ConstructorDeclaration) {
          final String? name = member.name?.lexeme;
          if (name != null && name.startsWith('_')) {
            // Private constructor — prefer_abstract_final_static_class
            // handles this case instead.
            hasPrivateConstructor = true;
          } else if (member.factoryKeyword == null) {
            hasNonStaticMember = true;
          }
        } else if (member is FieldDeclaration) {
          if (member.isStatic) {
            hasStaticMember = true;
          } else {
            hasNonStaticMember = true;
          }
        } else if (member is MethodDeclaration) {
          if (member.isStatic) {
            hasStaticMember = true;
          } else {
            hasNonStaticMember = true;
          }
        }
      }

      if (hasStaticMember && !hasNonStaticMember && !hasPrivateConstructor) {
        reporter.atToken(node.nameToken, code);
      }
    });
  }
}

/// Warns when a variable is declared, used once, and returned immediately.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// int calculate() {
///   final result = 2 + 2;
///   return result;
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// int calculate() {
///   return 2 + 2;
/// }
/// ```
class AvoidUnnecessaryLocalVariableRule extends SaropaLintRule {
  AvoidUnnecessaryLocalVariableRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_local_variable',
    '[avoid_unnecessary_local_variable] Variable is declared, used once, and returned on the next line. '
        'This intermediate variable adds a line of code without improving readability '
        'and forces readers to track an extra name through the function. {v4}',
    correctionMessage:
        'Return the expression directly to reduce cognitive load. If the expression is complex, '
        'use a descriptive comment instead of an intermediate variable.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block node) {
      final List<Statement> statements = node.statements;
      if (statements.length < 2) return;

      // Check for pattern: variable declaration followed by return of that variable
      for (int i = 0; i < statements.length - 1; i++) {
        final Statement current = statements[i];
        final Statement next = statements[i + 1];

        if (current is! VariableDeclarationStatement) continue;
        if (next is! ReturnStatement) continue;

        final VariableDeclarationList varList = current.variables;
        if (varList.variables.length != 1) continue;

        final VariableDeclaration varDecl = varList.variables.first;
        if (varDecl.initializer == null) continue;

        final Expression? returnExpr = next.expression;
        if (returnExpr is! SimpleIdentifier) continue;

        // Check if return uses the same variable
        if (returnExpr.name == varDecl.name.lexeme) {
          reporter.atNode(current);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        InlineImmediateReturnFix(context: context),
  ];
}

/// Warns when a variable is assigned the same value it already has.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// String value = 'default';
/// value = value;  // Pointless reassignment
/// ```
///
/// Example of **good** code:
/// ```dart
/// String value = 'default';
/// // Don't reassign if the value is the same
/// ```
class AvoidUnnecessaryReassignmentRule extends SaropaLintRule {
  AvoidUnnecessaryReassignmentRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_reassignment',
    '[avoid_unnecessary_reassignment] Variable is assigned the same value it already holds (x = x). '
        'Self-assignment has no effect and typically indicates a copy-paste error '
        'or a missing right-hand-side expression that was intended. {v5}',
    correctionMessage:
        'Remove the self-assignment statement, or fix the right-hand side '
        'if a different value was intended.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAssignmentExpression((AssignmentExpression node) {
      // Only check simple assignments (not +=, etc.)
      if (node.operator.type != TokenType.EQ) return;

      final Expression left = node.leftHandSide;
      final Expression right = node.rightHandSide;

      // Both sides must be simple identifiers
      if (left is! SimpleIdentifier) return;
      if (right is! SimpleIdentifier) return;

      // Check if both sides refer to the same variable
      if (left.name == right.name) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveUnnecessaryReassignmentFix(context: context),
  ];
}

/// Warns when an instance method doesn't use `this` and could be static.
///
/// Since: v0.1.4 | Updated: v17.16.0 | Rule version: v6
///
/// A bare use of an extension instance member (including `Enum.name`) counts
/// as using `this`.
///
/// Example of **bad** code:
/// ```dart
/// class Utils {
///   int add(int a, int b) => a + b;  // Doesn't use this
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// class Utils {
///   static int add(int a, int b) => a + b;
/// }
/// ```
class PreferStaticMethodRule extends SaropaLintRule {
  PreferStaticMethodRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  /// Alias: prefer_static_method_type

  static const LintCode _code = LintCode(
    'prefer_static_method',
    '[prefer_static_method] Method does not reference any instance members and could be static. '
        'Non-static methods that ignore instance state mislead readers into thinking the method '
        'depends on object state, and they prevent calling the method without an instance. {v6}',
    correctionMessage:
        'Mark the method as static to communicate that it operates independently '
        'of instance state and can be called without constructing the class.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Extension and extension type methods cannot be made static —
      // they always operate on `this` (the extended type's instance).
      if (node.thisOrAncestorOfType<ExtensionDeclaration>() != null ||
          node.thisOrAncestorOfType<ExtensionTypeDeclaration>() != null) {
        return;
      }

      // Skip already static methods
      if (node.isStatic) return;

      // Skip getters, setters, operators
      if (node.isGetter || node.isSetter || node.isOperator) return;

      // Skip overridden methods
      if (_hasOverrideAnnotation(node)) return;

      // Skip abstract methods
      if (node.isAbstract) return;

      // Singleton instance methods are the public API (`Class.instance.m()`);
      // making them static would break every caller.
      final ClassDeclaration? owner = node
          .thisOrAncestorOfType<ClassDeclaration>();
      if (owner != null && _isSingletonClass(owner)) return;

      // Check if method body uses 'this' or instance members
      final bool usesThis = _usesThisOrInstanceMembers(node);

      // FP fix: a method with no instance-state access is still an instance
      // API when other code calls it through an instance receiver
      // (`widget.button.buildTile()`); making it static would break those
      // call sites, so it must not be reported.
      if (!usesThis && !_isCalledThroughInstance(node)) {
        reporter.atToken(node.name, code);
      }
    });
  }

  /// Per-compilation-unit cache of every element reached through an instance
  /// receiver. Why: the old per-candidate walk re-visited the whole unit for
  /// every method (O(methods x unit)); one pass per unit makes each lookup O(1).
  /// Keyed by the unit root node so a re-parsed unit gets a fresh entry.
  static final Expando<Set<Element>> _instanceCallTargets =
      Expando<Set<Element>>('preferStaticMethodInstanceCallTargets');

  /// True when any invocation in the same compilation unit resolves to [node]
  /// and has an explicit receiver that is an instance expression (not a type
  /// name). Why: `Type.method()` is a static-style call and would survive the
  /// change; `instance.method()` would not.
  ///
  /// Limitation: only the current compilation unit is scanned, so callers in
  /// other files or libraries (e.g. a public method used elsewhere in the app)
  /// are unseen and the method may still be reported.
  static bool _isCalledThroughInstance(MethodDeclaration node) {
    final Element? declared = node.declaredFragment?.element.baseElement;
    final AstNode root = node.root;
    if (declared == null) return false;
    // Collect lazily on first candidate of this unit, then reuse.
    Set<Element>? targets = _instanceCallTargets[root];
    if (targets == null) {
      targets = <Element>{};
      root.accept(_InstanceCallFinder(targets));
      _instanceCallTargets[root] = targets;
    }
    return targets.contains(declared);
  }

  bool _hasOverrideAnnotation(MethodDeclaration node) {
    for (final Annotation annotation in node.metadata) {
      if (annotation.name.name == 'override') return true;
    }
    return false;
  }

  /// A singleton has constructors, none of them a public generative one, and
  /// a `static` field or getter typed as the class itself.
  static bool _isSingletonClass(ClassDeclaration cls) {
    final String className = cls.namePart.typeName.lexeme;
    bool hasConstructor = false;
    bool hasStaticSelf = false;
    for (final ClassMember m
        in cls.body is BlockClassBody
            ? (cls.body as BlockClassBody).members
            : const <ClassMember>[]) {
      if (m is ConstructorDeclaration) {
        hasConstructor = true;
        final String? ctorName = m.name?.lexeme;
        final bool isPrivate = ctorName != null && ctorName.startsWith('_');
        if (m.factoryKeyword == null && !isPrivate) return false;
      } else if (m is FieldDeclaration && m.isStatic) {
        final TypeAnnotation? type = m.fields.type;
        if (type is NamedType && type.name.lexeme == className) {
          hasStaticSelf = true;
        } else if (type == null &&
            m.fields.variables.any(
              (VariableDeclaration v) =>
                  (v.initializer?.toSource() ?? '').startsWith(className),
            )) {
          hasStaticSelf = true;
        }
      } else if (m is MethodDeclaration && m.isStatic && m.isGetter) {
        final TypeAnnotation? type = m.returnType;
        if (type is NamedType && type.name.lexeme == className) {
          hasStaticSelf = true;
        }
      }
    }
    return hasConstructor && hasStaticSelf;
  }

  bool _usesThisOrInstanceMembers(MethodDeclaration node) {
    bool usesThis = false;
    // Locals declared inside the body hide same-named members within their
    // own scope only, so they are tracked by range rather than removed from
    // the name set.
    final _LocalShadows shadows = _LocalShadows();
    node.body.accept(shadows);
    node.body.visitChildren(
      _ThisUsageFinder(
        () {
          usesThis = true;
        },
        instanceMemberNames: _fallbackMemberNames(node),
        shadows: shadows,
      ),
    );
    return usesThis;
  }

  /// Instance member names visible to [node] by bare identifier, used only
  /// when an identifier is unresolved (the default scan CLI resolves nothing).
  static Set<String> _fallbackMemberNames(MethodDeclaration node) {
    final Set<String> names = <String>{};
    // A mixin or enum is not a ClassDeclaration; looking only for the latter
    // reported mixin methods that use the mixin's own fields.
    final AstNode? owner = node.thisOrAncestorMatching(
      (AstNode n) =>
          n is ClassDeclaration ||
          n is MixinDeclaration ||
          n is EnumDeclaration,
    );
    final AstNode root = node.root;
    if (owner is CompilationUnitMember && root is CompilationUnit) {
      _addMemberNames(owner, root, names);
    }
    // A method's own name is not evidence: pure recursion needs no instance.
    names.remove(node.name.lexeme);
    // A parameter shadows a same-named member for the whole body, so a bare
    // `context` parameter must not pass for the inherited `State.context`.
    for (final FormalParameter parameter
        in node.parameters?.parameters ?? const <FormalParameter>[]) {
      names.remove(parameter.name?.lexeme);
    }
    return names;
  }

  /// Adds the instance members of [start] and of its supertypes to [names].
  /// Only supertypes declared in the same compilation unit can be inspected
  /// syntactically. Members inherited from other files are unknown here,
  /// except the well-known ones of Flutter's `State` and Riverpod's
  /// `ConsumerState`, which are added by name.
  static void _addMemberNames(
    CompilationUnitMember start,
    CompilationUnit unit,
    Set<String> names,
  ) {
    final List<CompilationUnitMember> pending = <CompilationUnitMember>[start];
    // Guards against cyclic hierarchies in code that does not compile.
    final Set<CompilationUnitMember> visited = <CompilationUnitMember>{};
    while (pending.isNotEmpty) {
      final CompilationUnitMember declaration = pending.removeLast();
      if (!visited.add(declaration)) continue;
      _addDeclaredNames(declaration, names);
      _addExtensionNames(declaration, unit, names);
      // `name` and `index` come from the SDK's `Enum`, outside this unit.
      if (declaration is EnumDeclaration) names.addAll(const {'name', 'index'});
      for (final NamedType type in _supertypesOf(declaration)) {
        final String typeName = type.name.lexeme;
        // Suffix match covers `State`, `ConsumerState` and project base
        // classes such as `BaseState`. Over-matching only silences an INFO
        // hint, and only for a body that names one of these members.
        if (typeName.endsWith('State')) names.addAll(_stateMemberNames);
        // `ref` exists on Riverpod's state classes, not on a plain `State`.
        if (typeName.endsWith('ConsumerState')) names.add('ref');
        pending.addAll(
          unit.declarations.where((d) => _declaredTypeName(d) == typeName),
        );
      }
    }
  }

  /// Adds the non-static fields and methods written in [declaration]'s body.
  static void _addDeclaredNames(
    CompilationUnitMember declaration,
    Set<String> names,
  ) {
    for (final ClassMember m in _instanceCapableMembers(declaration)) {
      if (m is FieldDeclaration && !m.isStatic) {
        for (final VariableDeclaration v in m.fields.variables) {
          names.add(v.name.lexeme);
        }
      } else if (m is MethodDeclaration && !m.isStatic) {
        names.add(m.name.lexeme);
      }
    }
  }

  /// Adds instance members of same-file extensions on [declaration]'s type:
  /// a bare call to one of them runs on the implicit `this`.
  static void _addExtensionNames(
    CompilationUnitMember declaration,
    CompilationUnit unit,
    Set<String> names,
  ) {
    final String? typeName = _declaredTypeName(declaration);
    if (typeName == null) return;
    for (final CompilationUnitMember other in unit.declarations) {
      if (other is! ExtensionDeclaration) continue;
      final TypeAnnotation? on = other.onClause?.extendedType;
      if (on is! NamedType || on.name.lexeme != typeName) continue;
      for (final ClassMember m in other.body.members) {
        if (m is MethodDeclaration && !m.isStatic) names.add(m.name.lexeme);
      }
    }
  }

  /// Members of `State` that subclasses and `on State` mixins use bare.
  static const Set<String> _stateMemberNames = <String>{
    'widget',
    'context',
    'mounted',
    'setState',
    'initState',
    'didUpdateWidget',
    'didChangeDependencies',
    'reassemble',
    'deactivate',
    'activate',
    'dispose',
  };

  /// Body members of the declaration kinds that can own instance members.
  static List<ClassMember> _instanceCapableMembers(CompilationUnitMember d) =>
      switch (d) {
        ClassDeclaration() => d.bodyMembers,
        MixinDeclaration() => d.bodyMembers,
        EnumDeclaration() => d.bodyMembers,
        _ => const <ClassMember>[],
      };

  /// Name used to match a supertype reference to a same-file declaration.
  static String? _declaredTypeName(CompilationUnitMember d) => switch (d) {
    ClassDeclaration() => d.nameToken.lexeme,
    MixinDeclaration() => d.name.lexeme,
    EnumDeclaration() => d.nameToken.lexeme,
    _ => null,
  };

  /// Every type whose members are reachable by bare name inside [d]:
  /// superclass, mixins, `on` constraints and interfaces (an abstract class or
  /// mixin may call an interface member it does not declare itself).
  static List<NamedType> _supertypesOf(CompilationUnitMember d) => switch (d) {
    ClassDeclaration() => <NamedType>[
      ?d.extendsClause?.superclass,
      ...?d.withClause?.mixinTypes,
      ...?d.implementsClause?.interfaces,
    ],
    MixinDeclaration() => <NamedType>[
      ...?d.onClause?.superclassConstraints,
      ...?d.implementsClause?.interfaces,
    ],
    EnumDeclaration() => <NamedType>[
      ...?d.withClause?.mixinTypes,
      ...?d.implementsClause?.interfaces,
    ],
    _ => const <NamedType>[],
  };
}

/// Collects every element invoked/torn-off through an instance receiver in a
/// single pass. Used by [PreferStaticMethodRule] to avoid flagging methods
/// whose callers would break if the method became static.
class _InstanceCallFinder extends RecursiveAstVisitor<void> {
  _InstanceCallFinder(this.targets);

  /// Output set; filled during the walk.
  final Set<Element> targets;

  /// Records [element] (base element, so generic instantiations match).
  void _record(Element? element) {
    final Element? base = element?.baseElement;
    if (base != null) targets.add(base);
  }

  /// A receiver that names a type (`Foo.m`) is a static-style access and
  /// would survive the method becoming static; anything else is an instance.
  static bool _isTypeReceiver(Expression receiver) =>
      receiver is SimpleIdentifier && receiver.element is InterfaceElement;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // realTarget (not target) so cascades (`obj..m()`) are seen: their
    // `target` is null but the receiver is the cascade target. An explicit
    // `this.m()` counts too: it needs an instance, and the rule's body scan
    // only covers calls made from inside the candidate method itself.
    final Expression? receiver = node.realTarget;
    if (receiver != null && !_isTypeReceiver(receiver)) {
      _record(node.methodName.element);
    }
    super.visitMethodInvocation(node);
  }

  // Tear-offs (`list.map(obj.m)`) are not invocations but break the same way
  // when `m` becomes static, so they are instance uses too.
  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (!_isTypeReceiver(node.prefix)) _record(node.identifier.element);
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (!_isTypeReceiver(node.realTarget)) _record(node.propertyName.element);
    super.visitPropertyAccess(node);
  }
}

/// Records where names declared inside a method body (locals, local functions,
/// loop variables, catch parameters, pattern variables, closure parameters)
/// hide a same-named member. Needed only for unresolved identifiers: with
/// resolution a local has its own element.
class _LocalShadows extends RecursiveAstVisitor<void> {
  /// Name to the `(start, end)` source offsets of each scope declaring it.
  final Map<String, List<(int, int)>> _ranges = <String, List<(int, int)>>{};

  /// True when [node] lies in the scope of a same-named local declaration.
  bool hides(SimpleIdentifier node) =>
      _ranges[node.name]?.any(
        (range) => node.offset >= range.$1 && node.offset < range.$2,
      ) ??
      false;

  /// Hides [name] from the start of [from] to the end of [to] (or of [from]).
  void _add(String? name, AstNode? from, [AstNode? to]) {
    if (name == null || from == null) return;
    (_ranges[name] ??= <(int, int)>[]).add((from.offset, (to ?? from).end));
  }

  /// Hides [name] over the scope that encloses [declaration].
  void _addInScope(String name, AstNode declaration) {
    final AstNode? scope = declaration.parent?.thisOrAncestorMatching(
      (AstNode n) =>
          n is Block ||
          n is SwitchMember ||
          n is SwitchExpressionCase ||
          n is IfStatement ||
          n is IfElement ||
          n is ForStatement ||
          n is ForElement ||
          n is FunctionExpression,
    );
    // An `if-case` binding is visible in the guard and the matched branch,
    // not in the scrutinee or the `else` branch.
    if (scope is IfStatement && scope.caseClause != null) {
      _add(name, scope.caseClause, scope.thenStatement);
    } else if (scope is IfElement && scope.caseClause != null) {
      _add(name, scope.caseClause, scope.thenElement);
    } else {
      _add(name, scope);
    }
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    _addInScope(node.name.lexeme, node);
    super.visitVariableDeclaration(node);
  }

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    _addInScope(node.name.lexeme, node);
    super.visitDeclaredVariablePattern(node);
  }

  @override
  void visitFunctionDeclarationStatement(FunctionDeclarationStatement node) {
    _addInScope(node.functionDeclaration.name.lexeme, node);
    super.visitFunctionDeclarationStatement(node);
  }

  // A for-each variable covers the loop body only: in
  // `for (final items in items)` the iterable still reads the member.
  void _addLoopVariable(ForLoopParts parts, AstNode body) {
    if (parts is ForEachPartsWithDeclaration) {
      _add(parts.loopVariable.name.lexeme, body);
    }
  }

  @override
  void visitForStatement(ForStatement node) {
    _addLoopVariable(node.forLoopParts, node.body);
    super.visitForStatement(node);
  }

  @override
  void visitForElement(ForElement node) {
    _addLoopVariable(node.forLoopParts, node.body);
    super.visitForElement(node);
  }

  @override
  void visitCatchClause(CatchClause node) {
    _add(node.exceptionParameter?.name.lexeme, node.body);
    _add(node.stackTraceParameter?.name.lexeme, node.body);
    super.visitCatchClause(node);
  }

  // Closures and local functions: parameters hide members inside them only.
  @override
  void visitFunctionExpression(FunctionExpression node) {
    for (final FormalParameter parameter
        in node.parameters?.parameters ?? const <FormalParameter>[]) {
      _add(parameter.name?.lexeme, node);
    }
    super.visitFunctionExpression(node);
  }
}

class _ThisUsageFinder extends RecursiveAstVisitor<void> {
  _ThisUsageFinder(
    this.onFound, {
    this.instanceMemberNames = const <String>{},
    this.shadows,
  });
  final void Function() onFound;

  /// Names of instance members known syntactically (own body, same-file
  /// supertypes, well-known `State` members); used only as a fallback when an
  /// identifier is unresolved.
  final Set<String> instanceMemberNames;

  /// Local declarations that hide those names in parts of the body.
  final _LocalShadows? shadows;

  @override
  void visitThisExpression(ThisExpression node) {
    onFound();
    super.visitThisExpression(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    // Bare (unprefixed) instance member access — e.g. `_field` or `_helper()`
    // instead of `this._field` — is idiomatic Dart and does not produce a
    // ThisExpression, so it must be detected via the resolved element instead:
    // an instance-level (non-static) member whose enclosing element is the
    // class/mixin/extension-type itself signals the method depends on
    // instance state. Locals/parameters resolve to non-Executable elements
    // and are naturally excluded.
    //
    // But the element's enclosing class alone is not enough: `values.fold(...)`
    // resolves `fold`'s element to List (an InterfaceElement) even though the
    // call target is a local variable, not `this`. Skip identifiers that are
    // the member name of an EXPLICIT qualified access (`x.member`,
    // `x.method()`) — the ThisExpression visitor above already covers the
    // `this.member` case, so nothing is lost by excluding all explicit
    // targets here, only bare/implicit-this member references remain.
    final AstNode? parent = node.parent;
    if (parent is PropertyAccess && identical(parent.propertyName, node)) {
      super.visitSimpleIdentifier(node);
      return;
    }
    if (parent is PrefixedIdentifier && identical(parent.identifier, node)) {
      super.visitSimpleIdentifier(node);
      return;
    }
    if (parent is MethodInvocation && identical(parent.methodName, node)) {
      // A cascade section (`foo..bar()`) also parses with `target == null`
      // on the inner MethodInvocation — the real target lives on the
      // enclosing CascadeExpression, not on this node. Without this check,
      // `values..add(x)..add(y)` on a local `values` would be misread as an
      // instance-member call the same way `values.fold(...)` was above.
      final bool isCascadeSection =
          parent.target == null &&
          parent.thisOrAncestorOfType<CascadeExpression>() != null;
      if (parent.target != null || isCascadeSection) {
        super.visitSimpleIdentifier(node);
        return;
      }
    }

    // `node.element` only resolves a READ. A bare identifier used purely as
    // a write target (`_field = x`) has no read component, so `.element` is
    // null there even though it plainly touches instance state — fall back
    // to the assignment/increment's own writeElement (a SetterElement, which
    // is an ExecutableElement) for that case. Compound assignments
    // (`_field += x`) and increments (`_field++`/`++_field`) both read AND
    // write, but checking writeElement alone still finds the instance member.
    Element? element = node.element;
    if (element == null) {
      if (parent is AssignmentExpression &&
          identical(parent.leftHandSide, node)) {
        element = parent.writeElement;
      } else if (parent is PostfixExpression &&
          identical(parent.operand, node)) {
        element = parent.writeElement;
      } else if (parent is PrefixExpression &&
          identical(parent.operand, node)) {
        element = parent.writeElement;
      }
    }
    // An extension instance member reached without a target (explicit targets
    // returned above) can only apply to the implicit `this`. This also covers
    // `Enum.name`, which the SDK declares in an extension on `Enum`.
    if (element is ExecutableElement &&
        !element.isStatic &&
        (element.enclosingElement is InterfaceElement ||
            element.enclosingElement is ExtensionElement)) {
      onFound();
    }
    // FP fix: a bare read of a `final` field can resolve to the FieldElement
    // itself (not its implicit getter), which is not an ExecutableElement, so
    // the branch above missed it and the method was reported as static-able.
    // A non-static field is instance state.
    if (element is FieldElement && !element.isStatic) {
      onFound();
    }
    // FP fix: when the scan CLI leaves the identifier unresolved (element is
    // still null after the write-target fallback), match by name against the
    // syntactically known instance members. With resolution, a shadowing
    // local resolves to a non-null element and never reaches this check;
    // without it, method parameters are removed from the set up front and
    // locals and closure parameters are excluded by [shadows].
    // Review fix: an unresolved name in member-name position (`other.name`,
    // `x.name()`, a `name:` argument label) is not a bare read of this
    // class's member, so it must not count as instance-state access.
    if (element == null &&
        instanceMemberNames.contains(node.name) &&
        !_isMemberNamePosition(node) &&
        !(shadows?.hides(node) ?? false)) {
      onFound();
    }
    super.visitSimpleIdentifier(node);
  }
}

/// True when [node] names a member of another object or a label rather than
/// reading this class's own member: `x.node`, `x.node()`, or `node:` argument.
bool _isMemberNamePosition(SimpleIdentifier node) {
  final AstNode? parent = node.parent;
  return (parent is PrefixedIdentifier && parent.identifier == node) ||
      (parent is PropertyAccess && parent.propertyName == node) ||
      (parent is MethodInvocation &&
          parent.methodName == node &&
          parent.target != null) ||
      parent is Label;
}

/// Warns when a class with only static members could be abstract final.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// class Constants {
///   Constants._();  // Private constructor to prevent instantiation
///   static const pi = 3.14;
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// abstract final class Constants {
///   static const pi = 3.14;
/// }
/// ```
class PreferAbstractFinalStaticClassRule extends SaropaLintRule {
  PreferAbstractFinalStaticClassRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_abstract_final_static_class',
    '[prefer_abstract_final_static_class] Class with only static members must be declared abstract final to prevent instantiation. Creating instances of a static-only class is meaningless and misleads readers about its intended usage. {v4}',
    correctionMessage:
        'Use "abstract final class" to prevent instantiation. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddAbstractFinalFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Skip if already abstract or final
      if (node.abstractKeyword != null) return;
      if (node.finalKeyword != null) return;

      // Skip if class extends or implements
      if (node.extendsClause != null) return;
      if (node.implementsClause != null) return;
      if (node.withClause != null) return;

      bool hasOnlyStaticMembers = true;
      bool hasPrivateConstructor = false;
      bool hasStaticMembers = false;

      for (final ClassMember member in node.bodyMembers) {
        if (member is ConstructorDeclaration) {
          // Check for private constructor
          final String? name = member.name?.lexeme;
          if (name != null && name.startsWith('_')) {
            hasPrivateConstructor = true;
          } else if (member.factoryKeyword == null) {
            hasOnlyStaticMembers = false;
          }
        } else if (member is FieldDeclaration) {
          if (!member.isStatic) {
            hasOnlyStaticMembers = false;
          } else {
            hasStaticMembers = true;
          }
        } else if (member is MethodDeclaration) {
          if (!member.isStatic) {
            hasOnlyStaticMembers = false;
          } else {
            hasStaticMembers = true;
          }
        }
      }

      // Warn if class has only static members and a private constructor
      if (hasOnlyStaticMembers && hasPrivateConstructor && hasStaticMembers) {
        reporter.atToken(node.nameToken, code);
      }
    });
  }
}

/// Warns when Color values are hardcoded instead of using theme colors.
///
/// Since: v0.1.4 | Updated: v17.0.1 | Rule version: v7
///
/// Example of **bad** code:
/// ```dart
/// Container(color: Color(0xFF000000));
/// Text('Hi', style: TextStyle(color: Colors.red));
/// ```
///
/// Example of **good** code:
/// ```dart
/// Container(color: Theme.of(context).colorScheme.surface);
/// Text('Hi', style: Theme.of(context).textTheme.bodyMedium);
/// ```
///
/// **Exempt** (these define the theme rather than bypass it):
/// - Colors written inside a `ColorScheme`, `TextTheme` or any `*ThemeData`
///   constructor, e.g. `ColorScheme.fromSeed(seedColor: Colors.indigo)`.
/// - Colors written inside a class that extends `ThemeExtension`.
/// - A private or local `const`/`final` color whose every use in the file is
///   inside one of the above, e.g. a seed constant passed to
///   `ColorScheme.fromSeed`.
/// - Fully transparent colors (`Colors.transparent`, `Color(0x00000000)`,
///   alpha 0), which look the same in every theme.
class AvoidHardcodedColorsRule extends SaropaLintRule {
  AvoidHardcodedColorsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_hardcoded_colors',
    '[avoid_hardcoded_colors] Hardcoded color value bypasses the theme system, breaking dark mode and dynamic theming. '
        'When users switch themes, hardcoded colors remain unchanged, creating contrast issues, illegible text, and an inconsistent visual experience that can fail accessibility requirements. {v7}',
    correctionMessage:
        'Use theme colors from Theme.of(context).colorScheme (e.g., colorScheme.primary, colorScheme.surface) or define semantic color tokens in your ThemeData. '
        'This ensures colors adapt automatically when the theme changes and maintains WCAG contrast ratios across all theme variants.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Color(...), Color.fromARGB(...), Color.fromRGBO(...), Color.from(...)
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (node.constructorName.type.name.lexeme != 'Color') return;
      if (_isTransparentColorCreation(node)) return;
      if (_isThemeDefinition(node)) return;
      reporter.atNode(node);
    });

    // Colors.xxx
    context.addPrefixedIdentifier((PrefixedIdentifier node) {
      if (node.prefix.name != 'Colors') return;
      if (node.identifier.name == 'transparent') return;
      if (_isThemeDefinition(node)) return;
      reporter.atNode(node);
    });
  }

  /// True when [node] is written where the theme itself is defined: inside
  /// a theme constructor, a `ThemeExtension` class, or a private/local
  /// constant that is only used in theme constructors.
  static bool _isThemeDefinition(Expression node) =>
      _isInsideThemeConstructor(node) || _isThemeOnlyConstant(node);

  /// Class names whose constructors build theme data. Widgets such as
  /// `Theme`, `IconTheme` or `SliderTheme` are deliberately not matched:
  /// their `child:` subtree is ordinary UI.
  static bool _isThemeTypeName(String name) =>
      name == 'ColorScheme' ||
      name == 'TextTheme' ||
      name.endsWith('ThemeData');

  static bool _isInsideThemeConstructor(AstNode node) {
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (n is InstanceCreationExpression &&
          _isThemeTypeName(n.constructorName.type.name.lexeme)) {
        return true;
      }
      // Unresolved code parses `ColorScheme.fromSeed(...)` and
      // `ThemeData(...)` as method invocations.
      if (n is MethodInvocation) {
        final Expression? target = n.target;
        if (target == null && _isThemeTypeName(n.methodName.name)) {
          return true;
        }
        if (target is SimpleIdentifier && _isThemeTypeName(target.name)) {
          return true;
        }
      }
      if (n is ClassDeclaration) {
        final NamedType? superclass = n.extendsClause?.superclass;
        return superclass != null && superclass.name.lexeme == 'ThemeExtension';
      }
    }
    return false;
  }

  /// True when [node] is the whole initializer of a private or local
  /// `const`/`final` variable, and every use of that variable in the file is
  /// inside a theme constructor. Public names are not exempt: they can be
  /// used in widgets in other files.
  static bool _isThemeOnlyConstant(Expression node) {
    final AstNode? parent = node.parent;
    if (parent is! VariableDeclaration || parent.initializer != node) {
      return false;
    }
    final AstNode? list = parent.parent;
    if (list is! VariableDeclarationList || (!list.isConst && !list.isFinal)) {
      return false;
    }
    final String name = parent.name.lexeme;
    final bool isLocal = list.parent is VariableDeclarationStatement;
    if (!isLocal && !name.startsWith('_')) return false;

    final _IdentifierUseCollector collector = _IdentifierUseCollector(name);
    node.root.accept(collector);
    if (collector.uses.isEmpty) return false;
    return collector.uses.every(_isInsideThemeConstructor);
  }

  /// True for a `Color` constructor call whose alpha is a literal zero.
  static bool _isTransparentColorCreation(InstanceCreationExpression node) {
    final String? ctor = node.constructorName.name?.name;
    final List<Argument> args = node.argumentList.arguments;
    switch (ctor) {
      case null:
        // Color(0x00RRGGBB): alpha is the top byte.
        if (args.isEmpty) return false;
        final Expression first = args.first.argumentExpression;
        if (first is! IntegerLiteral) return false;
        final int? value = first.value;
        return value != null && (value >> 24) & 0xFF == 0;
      case 'fromARGB':
        return args.isNotEmpty && _isLiteralZero(args.first.argumentExpression);
      case 'fromRGBO':
        return args.length >= 4 && _isLiteralZero(args[3].argumentExpression);
      case 'from':
        for (final Argument arg in args) {
          if (arg is NamedArgument && arg.name.lexeme == 'alpha') {
            return _isLiteralZero(arg.argumentExpression);
          }
        }
        return false;
    }
    return false;
  }

  static bool _isLiteralZero(Expression e) =>
      (e is IntegerLiteral && e.value == 0) ||
      (e is DoubleLiteral && e.value == 0);
}

/// Collects every read of a variable named [name], skipping the declaration
/// name itself.
class _IdentifierUseCollector extends RecursiveAstVisitor<void> {
  _IdentifierUseCollector(this.name);
  final String name;
  final List<SimpleIdentifier> uses = <SimpleIdentifier>[];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == name) uses.add(node);
    super.visitSimpleIdentifier(node);
  }
}

/// Warns when type parameters are declared but never used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// class Container<T> {
///   final Object value;  // T is not used
///   Container(this.value);
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// class Container<T> {
///   final T value;
///   Container(this.value);
/// }
/// ```
class AvoidUnusedGenericsRule extends SaropaLintRule {
  AvoidUnusedGenericsRule() : super(code: _code);

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_unused_generics',
    '[avoid_unused_generics] Type parameter is declared but never used in the class or method body. Unused generics add false complexity and mislead callers into thinking the type affects behavior. {v4}',
    correctionMessage:
        'Remove unused type parameter or use it in the declaration. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final TypeParameterList? typeParams = node.nameTypeParameters;
      if (typeParams == null) return;

      for (final TypeParameter param in typeParams.typeParameters) {
        final String paramName = param.name.lexeme;
        if (!_isTypeUsedInClass(node, paramName)) {
          reporter.atToken(param.name, code);
        }
      }
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      final TypeParameterList? typeParams = node.typeParameters;
      if (typeParams == null) return;

      for (final TypeParameter param in typeParams.typeParameters) {
        final String paramName = param.name.lexeme;
        if (!_isTypeUsedInMethod(node, paramName)) {
          reporter.atToken(param.name, code);
        }
      }
    });

    context.addFunctionDeclaration((FunctionDeclaration node) {
      final TypeParameterList? typeParams =
          node.functionExpression.typeParameters;
      if (typeParams == null) return;

      for (final TypeParameter param in typeParams.typeParameters) {
        final String paramName = param.name.lexeme;
        if (!_isTypeUsedInFunction(node, paramName)) {
          reporter.atToken(param.name, code);
        }
      }
    });
  }

  bool _isTypeUsedInClass(ClassDeclaration node, String typeName) {
    bool found = false;
    node.visitChildren(_TypeNameFinder(typeName, () => found = true));
    return found;
  }

  bool _isTypeUsedInMethod(MethodDeclaration node, String typeName) {
    bool found = false;
    // Check return type
    final TypeAnnotation? returnType = node.returnType;
    if (returnType != null) {
      returnType.visitChildren(_TypeNameFinder(typeName, () => found = true));
      if (found) return true;
    }
    // Check parameters and body
    node.parameters?.visitChildren(
      _TypeNameFinder(typeName, () => found = true),
    );
    if (found) return true;
    node.body.visitChildren(_TypeNameFinder(typeName, () => found = true));
    return found;
  }

  bool _isTypeUsedInFunction(FunctionDeclaration node, String typeName) {
    bool found = false;
    final TypeAnnotation? returnType = node.returnType;
    if (returnType != null) {
      returnType.visitChildren(_TypeNameFinder(typeName, () => found = true));
      if (found) return true;
    }
    node.functionExpression.parameters?.visitChildren(
      _TypeNameFinder(typeName, () => found = true),
    );
    if (found) return true;
    node.functionExpression.body.visitChildren(
      _TypeNameFinder(typeName, () => found = true),
    );
    return found;
  }
}

class _TypeNameFinder extends RecursiveAstVisitor<void> {
  _TypeNameFinder(this.typeName, this.onFound);
  final String typeName;
  final void Function() onFound;

  @override
  void visitNamedType(NamedType node) {
    if (node.name.lexeme == typeName) {
      onFound();
    }
    super.visitNamedType(node);
  }
}

/// Warns when unused parameters don't have underscore prefix.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// **Stylistic rule (opt-in only).** No performance or correctness benefit.
///
/// Example of **bad** code:
/// ```dart
/// list.map((item) => 'fixed');
/// ```
///
/// Example of **good** code:
/// ```dart
/// list.map((_) => 'fixed');
/// ```
class PreferTrailingUnderscoreForUnusedRule extends SaropaLintRule {
  PreferTrailingUnderscoreForUnusedRule() : super(code: _code);

  /// Stylistic preference only. No performance or correctness benefit.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  @override
  String get exampleBad => "list.map((item) => 'fixed');";

  @override
  String get exampleGood => "list.map((_) => 'fixed');";

  static const LintCode _code = LintCode(
    'prefer_trailing_underscore_for_unused',
    '[prefer_trailing_underscore_for_unused] Naming unused variables with a trailing underscore is a convention. The Dart compiler handles unused variables the same either way. Enable via the stylistic tier. {v4}',
    correctionMessage:
        'Rename to _ or _paramName to indicate it is unused. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionExpression((FunctionExpression node) {
      final FormalParameterList? params = node.parameters;
      if (params == null) return;

      final Set<String> usedIdentifiers = <String>{};
      node.body.visitChildren(_IdentifierCollectorStructure(usedIdentifiers));

      for (final FormalParameter param in params.parameters) {
        final nameToken = param.name;
        if (nameToken == null) continue;
        final name = nameToken.lexeme;
        if (name.startsWith('_')) continue;

        if (!usedIdentifiers.contains(name)) {
          reporter.atToken(nameToken, code);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferTrailingUnderscoreForUnusedFix(context: context),
  ];
}

class _IdentifierCollectorStructure extends RecursiveAstVisitor<void> {
  _IdentifierCollectorStructure(this.identifiers);
  final Set<String> identifiers;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    identifiers.add(node.name);
    super.visitSimpleIdentifier(node);
  }
}

/// Warns when async/await is used unnecessarily.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// Future<int> getValue() async {
///   return 42;  // No await needed
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// Future<int> getValue() {
///   return Future.value(42);
/// }
/// // Or just:
/// int getValue() => 42;
/// ```
class AvoidUnnecessaryFuturesRule extends SaropaLintRule {
  AvoidUnnecessaryFuturesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_futures',
    '[avoid_unnecessary_futures] Async function has no await expressions and gains nothing from being async. The unnecessary Future wrapper adds overhead and misleads callers about asynchronous behavior. {v4}',
    correctionMessage:
        'Remove async keyword or add await expressions. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      final FunctionBody body = node.functionExpression.body;
      if (!body.isAsynchronous) return;
      if (body.isGenerator) return; // async* is valid

      if (!_containsAwaitExpression(body)) {
        reporter.atToken(node.name, code);
      }
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      final FunctionBody body = node.body;
      if (!body.isAsynchronous) return;
      if (body.isGenerator) return;

      if (!_containsAwaitExpression(body)) {
        reporter.atToken(node.name, code);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AvoidRedundantAsyncFix(context: context),
  ];

  bool _containsAwaitExpression(FunctionBody body) {
    bool found = false;
    body.visitChildren(_AwaitExpressionFinder(() => found = true));
    return found;
  }
}

class _AwaitExpressionFinder extends RecursiveAstVisitor<void> {
  _AwaitExpressionFinder(this.onFound);
  final void Function() onFound;

  @override
  void visitAwaitExpression(AwaitExpression node) {
    onFound();
    super.visitAwaitExpression(node);
  }
}

/// Warns when throw is used in finally blocks.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// try {
///   doSomething();
/// } finally {
///   throw Exception('cleanup failed');  // Hides original exception
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// try {
///   doSomething();
/// } finally {
///   try {
///     cleanup();
///   } catch (e) {
///     log(e);
///   }
/// }
/// ```
class AvoidThrowInFinallyRule extends SaropaLintRule {
  AvoidThrowInFinallyRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_throw_in_finally',
    '[avoid_throw_in_finally] Throw statement inside a finally block silently replaces the original exception. If the try block throws an error, the finally throw overwrites it, making the root cause invisible in crash logs and error handlers. {v5}',
    correctionMessage:
        'Move the throw out of the finally block, or catch and log the finally-block error separately to preserve the original exception.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addTryStatement((TryStatement node) {
      final Block? finallyBlock = node.finallyBlock;
      if (finallyBlock == null) return;

      finallyBlock.visitChildren(
        _ThrowFinder((ThrowExpression throwExpr) {
          reporter.atNode(throwExpr);
        }),
      );
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        DeleteThrowInFinallyFix(context: context),
  ];
}

class _ThrowFinder extends RecursiveAstVisitor<void> {
  _ThrowFinder(this.onFound);
  final void Function(ThrowExpression) onFound;

  @override
  void visitThrowExpression(ThrowExpression node) {
    onFound(node);
    super.visitThrowExpression(node);
  }
}

/// Warns when a function's return type is nullable but never returns null.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Example of **bad** code:
/// ```dart
/// String? getValue() {
///   return 'always a value';
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// String getValue() {
///   return 'always a value';
/// }
/// ```
class AvoidUnnecessaryNullableReturnTypeRule extends SaropaLintRule {
  AvoidUnnecessaryNullableReturnTypeRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_nullable_return_type',
    '[avoid_unnecessary_nullable_return_type] Return type is nullable but function never returns null. Unnecessary nullability forces callers to add redundant null checks, reducing code clarity and type safety. {v3}',
    correctionMessage:
        'Remove the ? from the return type. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      final TypeAnnotation? returnType = node.returnType;
      if (returnType == null) return;
      if (returnType is! NamedType) return;
      if (returnType.question == null) return; // Not nullable

      // Check if any return statement returns null
      final FunctionBody body = node.body;
      if (_canReturnNull(body)) return;

      reporter.atNode(returnType);
    });

    context.addFunctionDeclaration((FunctionDeclaration node) {
      final TypeAnnotation? returnType = node.returnType;
      if (returnType == null) return;
      if (returnType is! NamedType) return;
      if (returnType.question == null) return;

      final FunctionBody body = node.functionExpression.body;
      if (_canReturnNull(body)) return;

      reporter.atNode(returnType);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveUnnecessaryNullableReturnTypeFix(context: context),
  ];

  bool _canReturnNull(FunctionBody body) {
    if (body is ExpressionFunctionBody) {
      return _expressionCanBeNull(body.expression);
    }

    bool returnsNull = false;
    bool hasImplicitReturn = false;

    if (body is BlockFunctionBody) {
      body.block.visitChildren(
        _NullReturnFinder(
          onNullReturn: () => returnsNull = true,
          onImplicitReturn: () => hasImplicitReturn = true,
        ),
      );
    }

    return returnsNull || hasImplicitReturn;
  }

  /// Checks if an expression can evaluate to null.
  ///
  /// Handles null literals, conditional expressions with null branches,
  /// parenthesized expressions, and expressions whose static type is
  /// nullable (e.g. Map[] operator, method calls returning nullable types).
  static bool _expressionCanBeNull(Expression expr) {
    if (expr is NullLiteral) return true;

    if (expr is ConditionalExpression) {
      return _expressionCanBeNull(expr.thenExpression) ||
          _expressionCanBeNull(expr.elseExpression);
    }

    if (expr is ParenthesizedExpression) {
      return _expressionCanBeNull(expr.expression);
    }

    final DartType? staticType = expr.staticType;
    if (staticType != null &&
        staticType.nullabilitySuffix == NullabilitySuffix.question) {
      return true;
    }

    return false;
  }
}

class _NullReturnFinder extends RecursiveAstVisitor<void> {
  _NullReturnFinder({
    required this.onNullReturn,
    required this.onImplicitReturn,
  });
  final void Function() onNullReturn;
  final void Function() onImplicitReturn;

  @override
  void visitReturnStatement(ReturnStatement node) {
    final Expression? expr = node.expression;
    if (expr == null ||
        AvoidUnnecessaryNullableReturnTypeRule._expressionCanBeNull(expr)) {
      onNullReturn();
    }
    super.visitReturnStatement(node);
  }
}

/// Warns when a class has only static members (and optionally a private constructor).
///
/// Prefer top-level functions and constants instead of a static-only class.
///
/// **Bad:**
/// ```dart
/// class MathUtils {
///   static double circleArea(double r) => 3.14 * r * r;
/// }
/// ```
///
/// **Good:**
/// ```dart
/// double circleArea(double r) => 3.14 * r * r;
/// ```
class AvoidClassesWithOnlyStaticMembersRule extends SaropaLintRule {
  AvoidClassesWithOnlyStaticMembersRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_classes_with_only_static_members_with_fix',
    '[avoid_classes_with_only_static_members_with_fix] Class has only static members. In Dart, prefer top-level functions and constants for better tree-shaking and discoverability.',
    correctionMessage:
        'Refactor static members to top-level declarations or use extension methods where appropriate.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      if (node.abstractKeyword != null) return;
      if (node.extendsClause != null ||
          node.implementsClause != null ||
          node.withClause != null) {
        return;
      }
      final List<ClassMember> members = node.bodyMembers;
      if (members.isEmpty) return;
      for (final ClassMember m in members) {
        if (m is ConstructorDeclaration) {
          if (m.name == null || !m.name!.lexeme.startsWith('_')) return;
          continue;
        }
        if (m is FieldDeclaration) {
          if (!m.isStatic) return;
          continue;
        }
        if (m is MethodDeclaration) {
          if (!m.isStatic) return;
          continue;
        }
        return;
      }
      reporter.atToken(node.nameToken);
    });
  }

  // A class holding only static members should be made non-instantiable;
  // `abstract final` is the canonical Dart idiom (same fix as
  // prefer_abstract_final_static_class).
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddAbstractFinalFix(context: context),
  ];
}

/// Warns when a setter has no corresponding getter in the class hierarchy.
///
/// Write-only setters create an asymmetric API; prefer a method (e.g. setPassword) or add a getter.
///
/// **Bad:**
/// ```dart
/// set timeout(Duration d) { _timeout = d; }
/// ```
///
/// **Good:**
/// ```dart
/// Duration get timeout => _timeout;
/// set timeout(Duration d) { _timeout = d; }
/// ```
class AvoidSettersWithoutGettersRule extends SaropaLintRule {
  AvoidSettersWithoutGettersRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_setters_without_getters_local',
    '[avoid_setters_without_getters_local] Setter has no corresponding getter. Prefer adding a getter or using a named method for write-only semantics.',
    correctionMessage:
        'Add a getter for this property or replace the setter with a method (e.g. setTimeout).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (!node.isSetter) return;
      final ClassDeclaration? classDecl = node
          .thisOrAncestorOfType<ClassDeclaration>();
      if (classDecl == null) return;
      if (classDecl.abstractKeyword != null) return;
      final String setterName = node.name.lexeme;
      for (final ClassMember m in classDecl.bodyMembers) {
        if (m is FieldDeclaration) {
          for (final VariableDeclaration v in m.fields.variables) {
            if (v.name.lexeme == setterName) return;
          }
        }
        if (m is MethodDeclaration &&
            m.isGetter &&
            m.name.lexeme == setterName) {
          return;
        }
      }
      reporter.atToken(node.name);
    });
  }
}

/// Prefer getter declared before setter when both exist for the same name.
///
/// Within a class, mixin, or extension, when a getter and a setter share the same
/// name, the getter should be declared first. Readers see the type and return
/// value before the write API. Aligns with Dart/Flutter convention.
///
/// **Bad:**
/// ```dart
/// set value(int v) => _v = v;
/// int get value => _v;
/// ```
///
/// **Good:**
/// ```dart
/// int get value => _v;
/// set value(int v) => _v = v;
/// ```
///
/// Only reports when a setter appears before its paired getter; getter-only or
/// setter-only members are not flagged.
class PreferGettersBeforeSettersRule extends SaropaLintRule {
  PreferGettersBeforeSettersRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_getters_before_setters',
    '[prefer_getters_before_setters] Setter should be declared after its getter. Place the getter first for consistent member ordering.',
    correctionMessage:
        'Move the setter to immediately after its paired getter.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    void checkMembers(List<ClassMember> members) {
      final getterIndexes = <String, int>{};
      final setterNodes = <String, MethodDeclaration>{};
      final setterIndexes = <String, int>{};

      for (int i = 0; i < members.length; i++) {
        final member = members[i];
        if (member is! MethodDeclaration) continue;
        if (member.isGetter) {
          getterIndexes[member.name.lexeme] = i;
        } else if (member.isSetter) {
          setterIndexes[member.name.lexeme] = i;
          setterNodes[member.name.lexeme] = member;
        }
      }

      for (final name in setterIndexes.keys) {
        final getterIdx = getterIndexes[name];
        final setterIdx = setterIndexes[name];
        final setterNode = setterNodes[name];
        if (setterIdx == null || setterNode == null) continue;
        if (getterIdx != null && setterIdx < getterIdx) {
          reporter.atNode(setterNode);
        }
      }
    }

    context.addClassDeclaration((ClassDeclaration node) {
      checkMembers(node.bodyMembers);
    });
    context.addMixinDeclaration((MixinDeclaration node) {
      checkMembers(node.bodyMembers);
    });
    context.addExtensionDeclaration((ExtensionDeclaration node) {
      checkMembers(node.bodyMembers);
    });
  }
}

/// Prefer static members declared before instance members of the same category.
///
/// Static members (type-level API) should appear before instance members of the
/// same category (fields vs methods). Constructors and operators are excluded.
/// Aligns with Effective Dart and Flutter framework ordering.
class PreferStaticBeforeInstanceRule extends SaropaLintRule {
  PreferStaticBeforeInstanceRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_static_before_instance',
    '[prefer_static_before_instance] Static member should be declared before instance members of the same category.',
    correctionMessage:
        'Move the static member before the first instance member of the same category.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final members = node.bodyMembers;
      int firstInstanceField = -1;
      int firstInstanceMethod = -1;
      final outOfOrderStaticFields = <FieldDeclaration>[];
      final outOfOrderStaticMethods = <MethodDeclaration>[];

      for (int i = 0; i < members.length; i++) {
        final m = members[i];
        if (m is FieldDeclaration) {
          if (m.isStatic) {
            if (firstInstanceField != -1) outOfOrderStaticFields.add(m);
          } else {
            if (firstInstanceField == -1) firstInstanceField = i;
          }
        }
        if (m is MethodDeclaration &&
            !m.isGetter &&
            !m.isSetter &&
            !m.isOperator) {
          if (m.isStatic) {
            if (firstInstanceMethod != -1) outOfOrderStaticMethods.add(m);
          } else {
            if (firstInstanceMethod == -1) firstInstanceMethod = i;
          }
        }
      }

      for (final member in outOfOrderStaticFields) {
        reporter.atNode(member);
      }
      for (final member in outOfOrderStaticMethods) {
        reporter.atNode(member);
      }
    });
  }
}

/// Prefer mixin over abstract class when used purely for code sharing.
///
/// An abstract class with no abstract members and no generative constructor is
/// a candidate for a mixin. Mixins communicate composability and avoid misleading
/// extends semantics.
class PreferMixinOverAbstractRule extends SaropaLintRule {
  PreferMixinOverAbstractRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_mixin_over_abstract',
    '[prefer_mixin_over_abstract] Abstract class with no abstract members and no generative constructor should be a mixin.',
    correctionMessage:
        'Convert to mixin. Replace "abstract class" with "mixin" and update "extends" to "with" at use sites.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      if (node.abstractKeyword == null) return;
      if (node.sealedKeyword != null) return;
      if (node.extendsClause != null) return;
      if (node.bodyMembers.isEmpty) return;

      for (final member in node.bodyMembers) {
        if (member is MethodDeclaration && member.isAbstract) return;
        if (member is FieldDeclaration && member.abstractKeyword != null) {
          return;
        }
      }

      final constructors = node.bodyMembers
          .whereType<ConstructorDeclaration>()
          .toList();
      final hasGenerative = constructors.any((c) => c.factoryKeyword == null);
      if (hasGenerative) return;

      final abstractKw = node.abstractKeyword;
      if (abstractKw == null) return;
      reporter.atToken(abstractKw);
    });
  }
}

/// Prefer record type over simple tuple-like class (Dart 3+).
///
/// A class with only final fields, a single generative constructor, and no
/// behavior beyond toString/==/hashCode/copyWith is a candidate for a record
/// type or typedef record. Records provide structural equality by default.
/// Applies to classes with 2–5 fields only.
class PreferRecordOverTupleClassRule extends SaropaLintRule {
  PreferRecordOverTupleClassRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_record_over_tuple_class',
    '[prefer_record_over_tuple_class] Simple data class with only final fields and a single constructor is a candidate for a record type.',
    correctionMessage:
        'Consider replacing with a record type or typedef record. Records provide structural equality by default.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _allowedMethodNames = {
    'toString',
    '==',
    'hashCode',
    'copyWith',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      if (node.abstractKeyword != null) return;
      if (node.sealedKeyword != null) return;
      if (node.extendsClause != null) return;
      if (node.implementsClause != null) return;
      if (node.withClause != null) return;

      final fields = node.bodyMembers.whereType<FieldDeclaration>().toList();
      if (fields.any((f) => !f.fields.isFinal || f.isStatic)) return;

      final totalFields = fields.fold<int>(
        0,
        (n, f) => n + f.fields.variables.length,
      );
      if (totalFields < 2 || totalFields > 5) return;

      final methods = node.bodyMembers.whereType<MethodDeclaration>();
      if (methods.any((m) => !_allowedMethodNames.contains(m.name.lexeme))) {
        return;
      }

      final constructors = node.bodyMembers
          .whereType<ConstructorDeclaration>()
          .toList();
      if (constructors.length != 1) return;
      if (constructors[0].factoryKeyword != null) return;

      reporter.atToken(node.nameToken);
    });
  }
}

/// Prefer sealed class when abstract class has multiple concrete subclasses in the same file.
///
/// Enables exhaustiveness checking in switch expressions. Requires Dart 3.0+.
/// Only flags when two or more concrete subclasses extend the abstract class
/// in the same compilation unit.
class PreferSealedClassesRule extends SaropaLintRule {
  PreferSealedClassesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_sealed_classes',
    '[prefer_sealed_classes] Abstract class with multiple concrete subclasses in the same file should be sealed for exhaustiveness checking.',
    correctionMessage:
        'Add the sealed modifier to enable exhaustive switch checking.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit unit) {
      final classes = unit.declarations.whereType<ClassDeclaration>().toList();
      for (final cls in classes) {
        if (cls.abstractKeyword == null) continue;
        if (cls.sealedKeyword != null) continue;
        if (cls.extendsClause != null) continue;

        final className = cls.nameToken.lexeme;
        int subclassCount = 0;
        for (final other in classes) {
          if (other == cls) continue;
          final superName = other.extendsClause?.superclass.name.lexeme;
          if (superName == className && other.abstractKeyword == null) {
            subclassCount++;
          }
        }
        if (subclassCount >= 2) {
          final abstractKw = cls.abstractKeyword;
          if (abstractKw != null) reporter.atToken(abstractKw);
        }
      }
    });
  }
}

/// Prefer sealed for state/event/result hierarchies (BLoC, Cubit, etc.).
///
/// Abstract classes whose names end in State, Event, Result, Status, Action,
/// Intent, Effect, Failure, Success, or Response and have at least one concrete
/// subclass in the same file should be sealed for exhaustive switch in UI.
class PreferSealedForStateRule extends SaropaLintRule {
  PreferSealedForStateRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_sealed_for_state',
    '[prefer_sealed_for_state] Abstract state/event/result class with local subclasses should be sealed.',
    correctionMessage:
        'Add the sealed modifier to enable exhaustive switch on state.',
    severity: DiagnosticSeverity.INFO,
  );

  static const List<String> _suffixes = <String>[
    'State',
    'Event',
    'Result',
    'Status',
    'Action',
    'Intent',
    'Effect',
    'Failure',
    'Success',
    'Response',
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit unit) {
      final classes = unit.declarations.whereType<ClassDeclaration>().toList();
      final subclassedNames = <String>{};
      for (final cls in classes) {
        final superName = cls.extendsClause?.superclass.name.lexeme;
        if (superName != null) subclassedNames.add(superName);
      }

      for (final cls in classes) {
        final abstractKw = cls.abstractKeyword;
        if (abstractKw == null) continue;
        if (cls.sealedKeyword != null) continue;
        final name = cls.nameToken.lexeme;
        if (!_suffixes.any(name.endsWith)) continue;
        if (!subclassedNames.contains(name)) continue;
        reporter.atToken(abstractKw);
      }
    });
  }
}

/// Warns when a constructor appears after a method in a class.
///
/// Dart style places constructors before other members for discoverability.
///
/// Since: v6.0.8 | Rule version: v1
///
/// **Bad:**
/// ```dart
/// class User {
///   void login() {}
///   User(this.name);
///   final String name;
/// }
/// ```
///
/// **Good:**
/// ```dart
/// class User {
///   final String name;
///   User(this.name);
///   void login() {}
/// }
/// ```
class PreferConstructorsFirstRule extends SaropaLintRule {
  PreferConstructorsFirstRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_constructors_first',
    '[prefer_constructors_first] Constructors should appear before non-constructor members (methods, getters, setters) in a class.',
    correctionMessage: 'Move the constructor before methods and getters.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      int lastConstructorIndex = -1;
      int firstMethodIndex = -1;

      for (int i = 0; i < node.bodyMembers.length; i++) {
        final ClassMember member = node.bodyMembers[i];
        if (member is ConstructorDeclaration) {
          lastConstructorIndex = i;
        } else if (member is MethodDeclaration &&
            !member.isGetter &&
            !member.isSetter) {
          if (firstMethodIndex == -1) firstMethodIndex = i;
        }
      }

      if (firstMethodIndex == -1 ||
          lastConstructorIndex == -1 ||
          firstMethodIndex >= lastConstructorIndex) {
        return;
      }

      final ConstructorDeclaration outOfOrder = node.bodyMembers
          .whereType<ConstructorDeclaration>()
          .firstWhere((c) => node.bodyMembers.indexOf(c) > firstMethodIndex);
      reporter.atNode(outOfOrder);
    });
  }
}

/// Warns when a named constructor appears before a factory constructor.
///
/// Conventional ordering places factory constructors before named constructors
/// so that the primary construction API is grouped first.
///
/// **Bad:**
/// ```dart
/// class C {
///   C.named();
///   factory C.foo() => C.named();
/// }
/// ```
///
/// **Good:**
/// ```dart
/// class C {
///   factory C.foo() => C.named();
///   C.named();
/// }
/// ```
class PreferFactoryBeforeNamedRule extends SaropaLintRule {
  PreferFactoryBeforeNamedRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_factory_before_named',
    '[prefer_factory_before_named] Place factory constructors before named constructors for conventional class member order.',
    correctionMessage: 'Move factory constructors before named constructors.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      int firstNamedIndex = -1;
      for (int i = 0; i < node.bodyMembers.length; i++) {
        final ClassMember member = node.bodyMembers[i];
        if (member is ConstructorDeclaration &&
            member.name != null &&
            member.factoryKeyword == null) {
          firstNamedIndex = i;
          break;
        }
      }
      if (firstNamedIndex < 0) return;

      for (int i = firstNamedIndex + 1; i < node.bodyMembers.length; i++) {
        final ClassMember member = node.bodyMembers[i];
        if (member is ConstructorDeclaration && member.factoryKeyword != null) {
          reporter.atNode(member);
          return;
        }
      }
    });
  }
}

/// Warns when an override method appears before a non-override method.
///
/// Conventional member ordering places override methods last.
///
/// **Bad:**
/// ```dart
/// class C extends B {
///   @override
///   void foo() {}
///   void bar() {}
/// }
/// ```
///
/// **Good:**
/// ```dart
/// class C extends B {
///   void bar() {}
///   @override
///   void foo() {}
/// }
/// ```
class PreferOverridesLastRule extends SaropaLintRule {
  PreferOverridesLastRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  @override
  String get exampleBad =>
      'class C extends B {\n'
      '  @override\n'
      '  void foo() {}  // override before own members\n'
      '  void bar() {}\n'
      '}';

  @override
  String get exampleGood =>
      'class C extends B {\n'
      '  void bar() {}\n'
      '  @override\n'
      '  void foo() {}\n'
      '}';

  static const LintCode _code = LintCode(
    'prefer_overrides_last',
    '[prefer_overrides_last] Place override methods after non-override members.',
    correctionMessage: 'Move the override method after other members.',
    severity: DiagnosticSeverity.INFO,
  );

  static bool _hasOverrideAnnotation(MethodDeclaration m) {
    for (final Annotation a in m.metadata) {
      if (a.name.name == 'override') return true;
    }
    return false;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      int lastOverrideIndex = -1;
      int firstNonOverrideAfterOverride = -1;
      for (int i = 0; i < node.bodyMembers.length; i++) {
        final ClassMember member = node.bodyMembers[i];
        if (member is MethodDeclaration && _hasOverrideAnnotation(member)) {
          lastOverrideIndex = i;
        } else if (member is MethodDeclaration &&
            !_hasOverrideAnnotation(member) &&
            lastOverrideIndex >= 0) {
          firstNonOverrideAfterOverride = i;
          break;
        }
      }
      if (lastOverrideIndex < 0 || firstNonOverrideAfterOverride < 0) return;
      final ClassMember outOfOrder = node.bodyMembers[lastOverrideIndex];
      reporter.atNode(outOfOrder);
    });
  }
}

/// Suggests named constructor over static factory method.
///
/// Stylistic: static X create() => X._(); could be factory X.create() => X._();
///
/// **Bad:**
/// ```dart
/// class C {
///   C._();
///   static C create() => C._();
/// }
/// ```
///
/// **Good:**
/// ```dart
/// class C {
///   C._();
///   factory C.create() => C._();
/// }
/// ```
class PreferConstructorsOverStaticMethodsRule extends SaropaLintRule {
  PreferConstructorsOverStaticMethodsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  @override
  String get exampleBad =>
      'class C {\n'
      '  C._();\n'
      '  static C create() => C._();  // static factory\n'
      '}';

  @override
  String get exampleGood =>
      'class C {\n'
      '  C._();\n'
      '  factory C.create() => C._();\n'
      '}';

  static const LintCode _code = LintCode(
    'prefer_constructors_over_static_methods_strict',
    '[prefer_constructors_over_static_methods_strict] Prefer factory constructor over static method that returns an instance.',
    correctionMessage: 'Convert the static method to a factory constructor.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (!node.isStatic) return;
      final body = node.body;
      if (body is! ExpressionFunctionBody) return;
      final Expression expr = body.expression;
      if (expr is! InstanceCreationExpression) return;
      final AstNode? parent = node.parent;
      if (parent is! ClassDeclaration) return;
      final String className = parent.nameToken.lexeme;
      final String createdName = expr.constructorName.type.name.lexeme;
      if (createdName != className) return;
      reporter.atNode(node);
    });
  }
}

/// Prefer top-level function over static method when the method does not use instance state.
///
/// **Bad:**
/// ```dart
/// class C {
///   static int add(int a, int b) => a + b;
/// }
/// ```
///
/// **Good:**
/// ```dart
/// int add(int a, int b) => a + b;
/// ```
class PreferFunctionOverStaticMethodRule extends SaropaLintRule {
  PreferFunctionOverStaticMethodRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  @override
  String get exampleBad =>
      'class MathUtils {\n'
      '  static int add(int a, int b) => a + b;\n'
      '}';

  @override
  String get exampleGood => 'int add(int a, int b) => a + b;';

  static const LintCode _code = LintCode(
    'prefer_function_over_static_method',
    '[prefer_function_over_static_method] Static method that does not reference "this" could be a top-level function.',
    correctionMessage:
        'Consider moving to a top-level function for clearer scope.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (!node.isStatic) return;
      bool hasThis = false;
      node.visitChildren(_ThisExpressionFinder(() => hasThis = true));
      if (hasThis) return;
      reporter.atNode(node);
    });
  }
}

class _ThisExpressionFinder extends RecursiveAstVisitor<void> {
  _ThisExpressionFinder(this._onFound);
  final void Function() _onFound;

  @override
  void visitThisExpression(ThisExpression node) {
    _onFound();
    super.visitThisExpression(node);
  }
}

/// Warns when a top-level function could be an extension method on its first parameter type.
///
/// Extension methods are more discoverable and read naturally (e.g. `date.format()` vs `formatDate(date)`).
///
/// Since: v6.0.8 | Rule version: v1
///
/// **Bad:**
/// ```dart
/// String formatDateTime(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);
/// ```
///
/// **Good:**
/// ```dart
/// extension on DateTime {
///   String format() => DateFormat('yyyy-MM-dd').format(this);
/// }
/// ```
class PreferExtensionMethodsRule extends SaropaLintRule {
  PreferExtensionMethodsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_extension_methods',
    '[prefer_extension_methods] This top-level function could be an extension method on its first parameter type for better discoverability and readability.',
    correctionMessage:
        'Consider converting to an extension on the first parameter type.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      if (node.name.lexeme == 'main') return;
      final FormalParameterList? params = node.functionExpression.parameters;
      if (params == null || params.parameters.isEmpty) return;

      final FormalParameter first = params.parameters.first;
      final FormalParameter inner = first;
      // Only plain typed parameters carry a type annotation to inspect.
      if (inner is! RegularFormalParameter ||
          inner.functionTypedSuffix != null) {
        return;
      }

      final TypeAnnotation? typeAnnotation = inner.type;
      if (typeAnnotation is! NamedType) return;
      final String typeName = typeAnnotation.name.lexeme;
      if (typeName.isEmpty) return;
      if (_primitiveTypeNames.contains(typeName)) return;

      final String funcName = node.name.lexeme;
      if (!funcName.toLowerCase().contains(typeName.toLowerCase())) return;

      reporter.atNode(node);
    });
  }

  static const Set<String> _primitiveTypeNames = <String>{
    'int',
    'double',
    'num',
    'bool',
    'String',
  };
}

/// Prefer static method or extension over top-level function when the function's first parameter is a class type.
///
/// **Bad:**
/// ```dart
/// String formatDate(DateTime dt) => DateFormat('yyyy').format(dt);
/// ```
///
/// **Good:**
/// ```dart
/// extension on DateTime {
///   String formatDate() => DateFormat('yyyy').format(this);
/// }
/// ```
class PreferStaticMethodOverFunctionRule extends SaropaLintRule {
  PreferStaticMethodOverFunctionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  @override
  String get exampleBad =>
      'String formatDate(DateTime dt) =>\n'
      '    DateFormat("yyyy").format(dt);';

  @override
  String get exampleGood =>
      'extension on DateTime {\n'
      '  String formatDate() => DateFormat("yyyy").format(this);\n'
      '}';

  static const LintCode _code = LintCode(
    'prefer_static_method_over_function',
    '[prefer_static_method_over_function] Top-level function with first parameter of class type could be a static method or extension for better discoverability.',
    correctionMessage:
        'Consider converting to a static method or an extension on the first parameter type.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      if (node.name.lexeme == 'main') return;
      final FormalParameterList? params = node.functionExpression.parameters;
      if (params == null || params.parameters.isEmpty) return;

      final FormalParameter first = params.parameters.first;
      final FormalParameter inner = first;
      // Only plain typed parameters carry a type annotation to inspect.
      if (inner is! RegularFormalParameter ||
          inner.functionTypedSuffix != null) {
        return;
      }

      final TypeAnnotation? typeAnnotation = inner.type;
      if (typeAnnotation is! NamedType) return;
      final String typeName = typeAnnotation.name.lexeme;
      if (_primitiveTypeNames.contains(typeName)) return;

      reporter.atNode(node);
    });
  }

  static const Set<String> _primitiveTypeNames = <String>{
    'int',
    'double',
    'num',
    'bool',
    'String',
  };
}

/// Prefer import over part for modularity and clearer dependencies.
///
/// **Bad:**
/// ```dart
/// part 'foo.dart';
/// ```
///
/// **Good:**
/// ```dart
/// import 'package:my_package/foo.dart';
/// ```
class PreferImportOverPartRule extends SaropaLintRule {
  PreferImportOverPartRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  @override
  String get exampleBad => "part 'src/helpers.dart';  // tight coupling";

  @override
  String get exampleGood => "import 'package:my_pkg/src/helpers.dart';";

  static const LintCode _code = LintCode(
    'prefer_import_over_part',
    '[prefer_import_over_part] Prefer import over part for clearer module boundaries and tooling support.',
    correctionMessage: 'Consider converting part to import where possible.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit node) {
      for (final Directive d in node.directives) {
        if (d is PartDirective) {
          reporter.atNode(d);
        }
      }
    });
  }
}

/// Warns when a class with only static methods (utility class) could be an extension.
///
/// Since: v6.0.8 | Rule version: v1
///
/// **Bad:**
/// ```dart
/// class StringUtils {
///   StringUtils._();
///   static String capitalize(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
///   static bool isBlank(String s) => s.trim().isEmpty;
/// }
/// ```
///
/// **Good:**
/// ```dart
/// extension on String {
///   String capitalize() => isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';
///   bool get isBlank => trim().isEmpty;
/// }
/// ```
class PreferExtensionOverUtilityClassRule extends SaropaLintRule {
  PreferExtensionOverUtilityClassRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_extension_over_utility_class',
    '[prefer_extension_over_utility_class] Class with only static methods that share the same first parameter type could be an extension on that type.',
    correctionMessage:
        'Consider converting to an extension on the common first parameter type.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      if (node.extendsClause != null ||
          node.implementsClause != null ||
          node.withClause != null) {
        return;
      }

      final List<MethodDeclaration> staticMethods = node.bodyMembers
          .whereType<MethodDeclaration>()
          .where((m) => m.isStatic && !m.isGetter && !m.isSetter)
          .toList();
      if (staticMethods.length < 2) return;

      final bool hasInstanceMember = node.bodyMembers.any((m) {
        if (m is FieldDeclaration && !m.isStatic) return true;
        if (m is MethodDeclaration &&
            !m.isStatic &&
            !m.isGetter &&
            !m.isSetter) {
          return true;
        }
        return false;
      });
      if (hasInstanceMember) return;

      final Set<String> firstParamTypeNames = <String>{};
      for (final MethodDeclaration m in staticMethods) {
        final params = m.parameters?.parameters;
        if (params == null || params.isEmpty) return;
        final p = params.first;
        final inner = p;
        final innerType =
            inner is RegularFormalParameter && inner.functionTypedSuffix == null
            ? inner.type
            : null;
        if (innerType is NamedType) {
          firstParamTypeNames.add(innerType.name.lexeme);
        }
      }
      if (firstParamTypeNames.length != 1) return;

      reporter.atNode(node);
    });
  }
}

/// Warns when a single-field wrapper class could be an extension type (Dart 3.3+).
///
/// Extension types provide the same type safety with zero runtime cost.
///
/// Since: v6.0.8 | Rule version: v1
///
/// **Bad:**
/// ```dart
/// class UserId {
///   final int value;
///   const UserId(this.value);
/// }
/// ```
///
/// **Good:**
/// ```dart
/// extension type UserId(int value) {}
/// ```
class PreferExtensionTypeForWrapperRule extends SaropaLintRule {
  PreferExtensionTypeForWrapperRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_extension_type_for_wrapper',
    '[prefer_extension_type_for_wrapper] Single-field wrapper class could be an extension type for zero runtime cost (Dart 3.3+).',
    correctionMessage: 'Consider converting to an extension type.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      if (node.abstractKeyword != null ||
          node.extendsClause != null ||
          node.implementsClause != null ||
          node.withClause != null) {
        return;
      }

      final List<FieldDeclaration> fields = node.bodyMembers
          .whereType<FieldDeclaration>()
          .where((f) => !f.isStatic)
          .toList();
      if (fields.length != 1) return;
      final FieldDeclaration single = fields[0];
      if (!single.fields.isFinal || single.fields.isLate) return;
      if (single.fields.variables.length != 1) return;

      final List<ConstructorDeclaration> constructors = node.bodyMembers
          .whereType<ConstructorDeclaration>()
          .where((c) => c.factoryKeyword == null)
          .toList();
      if (constructors.length != 1) return;

      final ConstructorDeclaration ctor = constructors[0];
      if (ctor.parameters.parameters.length != 1) return;
      final FormalParameter p = ctor.parameters.parameters.single;
      final FormalParameter inner = p;
      if (inner is! FieldFormalParameter) return;

      final int methodCount = node.bodyMembers
          .whereType<MethodDeclaration>()
          .length;
      if (methodCount > 4) return;

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// prefer_deferred_imports
// =============================================================================

class PreferDeferredImportsRule extends SaropaLintRule {
  PreferDeferredImportsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_deferred_imports',
    '[prefer_deferred_imports] Use deferred imports for large optional libraries.',
    correctionMessage:
        'Use import \'package:foo/foo.dart\' deferred as foo; and await foo.loadLibrary().',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// prefer_part_over_import
// =============================================================================

class PreferPartOverImportRule extends SaropaLintRule {
  PreferPartOverImportRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_part_over_import',
    '[prefer_part_over_import] Prefer part/part of for same-package splits over import.',
    correctionMessage:
        'Use part \'bar.dart\'; in library and part of in part file when splitting same package.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

/// Warns when importing from a file that re-exports the entry point.
///
/// Since: v0.1.4 | Rule version: v1
///
/// **For developers:** This rule flags [ImportDirective] nodes when the
/// imported URI resolves to a Dart file that contains an `export` directive
/// whose target URI ends with `main.dart`. Entry point here means the
/// conventional app bootstrap file; re-exporting it from a barrel pulls the
/// bootstrap into the dependency graph. Detection is single-file plus
/// one level of file read: we resolve the import URI to a path (using
/// [ProjectContext.findProjectRoot] and package/relative resolution), then
/// read that file and match `export '...'` / `export "..."` with a regex;
/// if any exported URI ends with `main.dart` we report. We skip `dart:` URIs
/// and the current file when it is itself `main.dart`. No heuristic name
/// matching: we use exact `endsWith('main.dart')` and the export regex.
/// Performance: one file read per same-package or relative import; cost is
/// [RuleCost.medium]. No quick fix: fixing requires choosing which specific
/// module or the entry point to import, which is not safe to automate.
///
/// Importing from a barrel or bootstrap file that re-exports `main.dart`
/// pulls the entry point into the dependency graph and can cause unintended
/// side effects, tighter coupling, and harder-to-reason-about startup.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// // lib/barrel.dart: export 'main.dart';
/// // lib/feature/foo.dart:
/// import '../barrel.dart';  // barrel re-exports main.dart
/// ```
///
/// #### GOOD:
/// ```dart
/// import '../models/user.dart';
/// import '../main.dart';  // Direct entry-point import is not flagged
/// ```
class AvoidImportingEntrypointExportsRule extends SaropaLintRule {
  AvoidImportingEntrypointExportsRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'avoid_importing_entrypoint_exports',
    '[avoid_importing_entrypoint_exports] This import resolves to a file that '
        're-exports the entry point (e.g. main.dart). Importing from such files '
        'pulls the app bootstrap into the dependency graph and can cause '
        'unintended coupling and side effects. {v1}',
    correctionMessage:
        'Import specific modules or the entry point directly instead of '
        'importing from a file that re-exports the entry point.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  /// Matches export '...' or export "..."; capture group 1 is the URI.
  static final RegExp _exportUriPattern = RegExp(
    r'''export\s+['"]([^'"]+)['"]''',
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String filePath = context.filePath;
    final String normalizedPath = filePath.replaceAll('\\', '/');

    if (_isEntryPointFile(normalizedPath)) return;

    final String? projectRoot = ProjectContext.findProjectRoot(filePath);
    final String packageName = projectRoot != null
        ? ProjectContext.getPackageName(projectRoot)
        : '';

    context.addImportDirective((ImportDirective node) {
      final String? uri = node.uri.stringValue;
      if (uri == null || uri.isEmpty) return;
      if (uri.startsWith('dart:')) return;

      final String? resolvedPath = _resolveImportUri(
        uri,
        filePath,
        projectRoot,
        packageName,
      );
      if (resolvedPath == null) return;

      if (!_fileReExportsEntryPoint(resolvedPath)) return;

      reporter.atNode(node);
    });
  }

  bool _isEntryPointFile(String normalizedPath) {
    return normalizedPath.endsWith('main.dart');
  }

  String? _resolveImportUri(
    String uri,
    String fromFilePath,
    String? projectRoot,
    String packageName,
  ) {
    if (uri.startsWith('package:')) {
      if (packageName.isEmpty || projectRoot == null) return null;
      final String prefix = 'package:$packageName/';
      if (!uri.startsWith(prefix)) return null;
      final String relative = uri.substring(prefix.length);
      final String resolved = p.normalize(p.join(projectRoot, 'lib', relative));
      return resolved.replaceAll('\\', '/');
    }
    final String fromDir = p.dirname(fromFilePath);
    final String resolved = p.normalize(p.join(fromDir, uri));
    return resolved.replaceAll('\\', '/');
  }

  /// Memoized answers for [_fileReExportsEntryPoint], keyed on the resolved
  /// import target path with the file's mtime for staleness validation.
  ///
  /// PERF: without this cache the rule read every imported file from disk and
  /// regex-scanned it on EVERY ImportDirective — 5.6k reads on a 165-file
  /// baseline scan (1.5s, #3 in the timing profile) — and a barrel file
  /// imported by N files was re-read N times. The mtime check keeps long-lived
  /// analysis-server sessions correct when the target file is edited: a
  /// changed mtime invalidates the entry, at the cost of one statSync (far
  /// cheaper than read + regex) per lookup.
  static final Map<String, ({DateTime mtime, bool reExports})> _reExportCache =
      {};

  bool _fileReExportsEntryPoint(String path) {
    try {
      // One-shot runners (scan CLI, tests) can't see files change mid-run, so
      // a plain path-keyed hit skips even the statSync — which at 5.6k imports
      // per baseline scan was still ~0.8s of pure stat syscalls. Only the
      // long-lived analysis server needs the mtime staleness check below.
      if (!SaropaLintRule.isAnalysisServer) {
        final cachedFast = _reExportCache[path];
        if (cachedFast != null) return cachedFast.reExports;
      }

      final File file = File(path);
      // statSync doubles as the existence check: a missing file reports
      // FileSystemEntityType.notFound instead of throwing.
      final FileStat stat = file.statSync();
      if (stat.type == FileSystemEntityType.notFound) return false;

      // Cache hit is only valid while the file is unmodified — an edit that
      // adds/removes the `export 'main.dart'` line must change the answer.
      final cached = _reExportCache[path];
      if (cached != null && cached.mtime == stat.modified) {
        return cached.reExports;
      }

      final String content = file.readAsStringSync();
      bool reExports = false;
      for (final Match m in _exportUriPattern.allMatches(content)) {
        final String exportedUri = m.group(1) ?? '';
        if (exportedUri.endsWith('main.dart')) {
          reExports = true;
          break;
        }
      }
      _reExportCache[path] = (mtime: stat.modified, reExports: reExports);
      return reExports;
    } on IOException {
      return false;
    }
  }
}

// =============================================================================
// illegal_enum_values
// =============================================================================

/// An enum must not declare an instance member named `values`, because enums
/// expose a static `values` getter and the instance member would shadow or
/// conflict.
///
/// **Bad:**
/// ```dart
/// enum E { a, b; int get values => 0; }
/// ```
///
/// **Good:**
/// ```dart
/// enum E { a, b; int get count => 0; }
/// ```
class IllegalEnumValuesRule extends SaropaLintRule {
  IllegalEnumValuesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'illegal_enum_values',
    '[illegal_enum_values] An enum must not declare an instance member named "values"; it would shadow the static values getter.',
    correctionMessage: 'Rename the instance member (e.g. to enumValues).',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addEnumDeclaration((EnumDeclaration node) {
      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration &&
            !member.isStatic &&
            member.name.lexeme == 'values') {
          reporter.atNode(member);
        } else if (member is FieldDeclaration && !member.isStatic) {
          for (final VariableDeclaration v in member.fields.variables) {
            final Token nameToken = v.name;
            if (nameToken.lexeme == 'values') {
              reporter.atNode(v);
            }
          }
        }
      }
    });
  }
}

// =============================================================================
// wrong_number_of_parameters_for_setter
// =============================================================================

/// A setter must declare exactly one required positional parameter (no optional
/// positional, no named parameters).
///
/// **Bad:**
/// ```dart
/// set value(int x, int y) {}
/// set value() {}
/// set value([int x]) {}
/// ```
///
/// **Good:**
/// ```dart
/// set value(int x) {}
/// ```
class WrongNumberOfParametersForSetterRule extends SaropaLintRule {
  WrongNumberOfParametersForSetterRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'wrong_number_of_parameters_for_setter',
    '[wrong_number_of_parameters_for_setter] A setter must declare exactly one required positional parameter.',
    correctionMessage:
        'Use a single required positional parameter (e.g. set value(int x) {}).',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (!node.isSetter) return;

      final FormalParameterList? params = node.parameters;
      if (params == null) return;

      final List<FormalParameter> list = params.parameters;
      if (list.isEmpty) {
        reporter.atNode(node);
        return;
      }
      if (list.length > 1) {
        reporter.atNode(node);
        return;
      }

      final FormalParameter single = list.single;
      if (!single.isRequiredPositional) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// unnecessary_library_name_with_fix
// =============================================================================

/// A library directive that only has a name (e.g. `library my_lib;`) with no
/// URI is unnecessary for the analyzer and can be removed or replaced with a
/// nameless `library;` for documentation.
///
/// **Bad:**
/// ```dart
/// library my_lib;
/// ```
///
/// **Good:**
/// ```dart
/// library;
/// ```
class UnnecessaryLibraryNameRule extends SaropaLintRule {
  UnnecessaryLibraryNameRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'unnecessary_library_name_with_fix',
    '[unnecessary_library_name_with_fix] A library directive with only a name and no URI is unnecessary; use "library;" or remove it.',
    correctionMessage: 'Replace with "library;" or remove the name.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveLibraryNameFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addLibraryDirective((LibraryDirective node) {
      // LibraryDirective.name is LibraryIdentifier? on analyzer 9-11 and
      // DottedName? on analyzer 12. Both are AstNodes exposing toSource(), so
      // inferring the type keeps this compiling across the supported 9-12
      // range without a version-specific annotation.
      final name = node.name;
      if (name == null) return;
      if (name.toSource().isEmpty) return;
      reporter.atNode(name);
    });
  }
}

// =============================================================================
// uri_does_not_exist
// =============================================================================

/// Warns when an import, export, or part URI refers to a non-existent file.
///
/// Since: v9.10.0 | Rule version: v1
///
/// Broken URIs in import, export, or part directives prevent compilation.
/// This rule catches relative URIs that resolve to missing files.
///
/// **Note:** The Dart analyzer natively reports `uri_does_not_exist` for the
/// same cases. This saropa_lints rule provides unified severity/messaging
/// within the framework and catches cases where analyzer diagnostics are
/// suppressed or configured differently. Users who see duplicate diagnostics
/// can disable one via tier configuration or analysis_options.
///
/// **BAD:**
/// ```dart
/// import 'missing_file.dart';        // file does not exist
/// part 'missing_part.g.dart';        // generated file not yet created
/// ```
///
/// **GOOD:**
/// ```dart
/// import 'existing_file.dart';       // file exists
/// part 'generated.g.dart';           // file exists after codegen
/// ```
class UriDoesNotExistRule extends SaropaLintRule {
  UriDoesNotExistRule() : super(code: _code);

  /// Medium impact: the built-in analyzer already catches most cases;
  /// this rule is supplementary for consistent saropa_lints messaging.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'architecture', 'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'uri_does_not_exist',
    '[uri_does_not_exist] Import, export, or part directive URI refers to a file that does not exist. Broken URIs prevent the Dart compiler from resolving dependencies, causing build failures. This can happen when files are renamed, moved, or deleted without updating the referencing directives. Note: the Dart analyzer also reports this natively. {v1}',
    correctionMessage:
        'Create the missing file, fix the URI path, or remove the broken directive.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check import directives
    context.addImportDirective((ImportDirective node) {
      _checkUri(node.uri, context.filePath, reporter, node);
    });

    // Check export directives
    context.addExportDirective((ExportDirective node) {
      _checkUri(node.uri, context.filePath, reporter, node);
    });

    // Check part directives (traverse CompilationUnit since no addPartDirective)
    context.addCompilationUnit((CompilationUnit unit) {
      for (final directive in unit.directives) {
        if (directive is PartDirective) {
          _checkUri(directive.uri, context.filePath, reporter, directive);
        }
      }
    });
  }

  void _checkUri(
    StringLiteral uriLiteral,
    String filePath,
    SaropaDiagnosticReporter reporter,
    AstNode node,
  ) {
    final String? uri = uriLiteral.stringValue;
    if (uri == null || uri.isEmpty) return;

    // Skip package: and dart: URIs — those are resolved by the package
    // system, not the filesystem. The analyzer handles those separately.
    if (uri.startsWith('package:') || uri.startsWith('dart:')) return;

    // Resolve relative URI against the current file's directory.
    // p.normalize handles ".." segments consistently with the rest of
    // structure_rules.dart (see _resolveImportUri in this file).
    final String dirPath = p.dirname(filePath);
    final String resolvedPath = p.normalize(p.join(dirPath, uri));

    try {
      if (!File(resolvedPath).existsSync()) {
        reporter.atNode(node);
      }
    } on IOException {
      // If we can't check the file, skip silently — the analyzer will
      // report it through its own error recovery.
    }
  }
}

/// Warns when a constructor's `this.field` parameter order doesn't match
/// the order the same fields are declared in the enclosing class body.
///
/// Since: v4.13.0 | Rule version: v1
///
/// Alias: prefer_constructor_field_order, match_constructor_field_order
///
/// A constructor parameter list is effectively a second declaration of the
/// same fields. When the two lists drift out of order — usually because a
/// field was inserted mid-list, or params were reordered during an
/// unrelated refactor — a reader checking "did this constructor forget a
/// field?" has to cross-reference two differently-ordered lists instead of
/// scanning both top-to-bottom in lockstep.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// class UserProfile {
///   final String name;
///   final int age;
///   final String email;
///
///   UserProfile({
///     required this.email, // fields are name, age, email but params
///     required this.age,   // are ordered email, age, name
///     required this.name,
///   });
/// }
/// ```
///
/// #### GOOD:
/// ```dart
/// class UserProfile {
///   final String name;
///   final int age;
///   final String email;
///
///   UserProfile({
///     required this.name, // matches field declaration order
///     required this.age,
///     required this.email,
///   });
/// }
/// ```
class ConstructorParametersAndFieldsShouldHaveTheSameOrderRule
    extends SaropaLintRule {
  ConstructorParametersAndFieldsShouldHaveTheSameOrderRule()
    : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  // Pure AST/token comparison — no resolved types needed.
  @override
  bool get usesTypeResolution => false;

  /// Back-compat / alternate spellings consumers may already reference in
  /// analysis_options.yaml.
  @override
  List<String> get configAliases => const [
    'prefer_constructor_field_order',
    'match_constructor_field_order',
  ];

  static const LintCode _code = LintCode(
    'constructor_parameters_and_fields_should_have_the_same_order',
    '[constructor_parameters_and_fields_should_have_the_same_order] Constructor parameter order does not match the order the corresponding fields are declared in the class body. Drifted ordering forces reviewers to cross-reference two differently-ordered lists instead of scanning both top-to-bottom in lockstep, making it easy to miss a field the constructor forgot to forward. {v1}',
    correctionMessage:
        'Reorder the constructor\'s this.field parameters (or the field '
        'declarations) so they appear in the same relative order, letting '
        'readers match constructor params to fields by visual position.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addConstructorDeclaration((ConstructorDeclaration node) {
      // Only applies to constructors declared directly inside a class body —
      // the enclosing class supplies the "correct" field order to compare
      // against.
      final AstNode? parent = node.parent;
      if (parent is! ClassDeclaration) return;

      // Collect the enclosing class's own (non-static) instance field names
      // in declaration order. Inherited/mixed-in fields are not visible in
      // `bodyMembers`, so they are naturally excluded from comparison —
      // matches edge case 5 in the proposal (only compare against fields
      // declared directly in this class body).
      final List<String> fieldOrder = <String>[];
      for (final ClassMember member in parent.bodyMembers) {
        if (member is FieldDeclaration && !member.isStatic) {
          for (final VariableDeclaration v in member.fields.variables) {
            fieldOrder.add(v.name.lexeme);
          }
        }
      }
      // Fewer than two fields means there's no possible ordering to violate.
      if (fieldOrder.length < 2) return;

      // Collect this.field forwarding parameters in left-to-right source
      // order, split into positional and named groups. Dart requires
      // positional-before-named at the language level regardless of field
      // order, so each group is compared against the field order
      // independently (edge case 2 in the proposal) rather than as one
      // combined sequence.
      final List<FormalParameter> positionalForwarding = <FormalParameter>[];
      final List<FormalParameter> namedForwarding = <FormalParameter>[];

      for (final FormalParameter p in node.parameters.parameters) {
        final FormalParameter inner = p;
        // Only `this.field` shorthand parameters have a corresponding field
        // position to compare against — a parameter used purely to compute
        // a derived initializer-list value has none (edge case 3).
        if (inner is! FieldFormalParameter) continue;
        // Skip forwarding params that don't reference a field declared in
        // this class (e.g. a typo, or a field only present via inheritance).
        if (!fieldOrder.contains(inner.name.lexeme)) continue;

        if (p.isNamed) {
          namedForwarding.add(p);
        } else {
          positionalForwarding.add(p);
        }
      }

      _checkGroupOrder(
        group: positionalForwarding,
        fieldOrder: fieldOrder,
        reporter: reporter,
      );
      _checkGroupOrder(
        group: namedForwarding,
        fieldOrder: fieldOrder,
        reporter: reporter,
      );
    });
  }

  /// Compares [group]'s left-to-right field-forwarding order against
  /// [fieldOrder], restricted to only the fields present in [group]
  /// (preserving their relative field-declaration order). Reports once, at
  /// the first out-of-order parameter, for a precise error location — a
  /// class with multiple drifted parameters doesn't need N separate reports.
  static void _checkGroupOrder({
    required List<FormalParameter> group,
    required List<String> fieldOrder,
    required SaropaDiagnosticReporter reporter,
  }) {
    // A single forwarding parameter has no relative order to violate.
    if (group.length < 2) return;

    final List<String> paramNames = group.map((FormalParameter p) {
      final FormalParameter inner = p;
      return (inner as FieldFormalParameter).name.lexeme;
    }).toList();

    // Filter the full field-declaration order down to only the fields this
    // constructor actually forwards, preserving their declared order —
    // this is the "expected" order for the parameter list to match
    // (edge case 1: fields absent from the constructor are simply skipped).
    final Set<String> paramNameSet = paramNames.toSet();
    final List<String> expectedOrder = fieldOrder
        .where(paramNameSet.contains)
        .toList();

    for (int i = 0; i < paramNames.length; i++) {
      if (paramNames[i] != expectedOrder[i]) {
        reporter.atNode(group[i]);
        return;
      }
    }
  }
}
