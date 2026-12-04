// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../fixes/record_pattern/prefer_wildcard_pattern_fix.dart';
import '../../fixes/record_pattern/remove_redundant_positional_field_name_fix.dart';
import '../../fixes/record_pattern/use_shorthand_pattern_field_fix.dart';
import '../../saropa_lint_rule.dart';

/// Warns when pattern contains bottom types (void, Never, Null).
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Bottom types in patterns are usually mistakes since they match nothing
/// or have unexpected behavior.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// switch (value) {
///   case void _: // Never matches
///   case Never _: // Never matches
///   case Null _: // Only matches null
/// }
/// ```
class AvoidBottomTypeInPatternsRule extends SaropaLintRule {
  AvoidBottomTypeInPatternsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_bottom_type_in_patterns',
    '[avoid_bottom_type_in_patterns] Pattern uses a bottom type (void, Never, or Null) that either never matches any value or only matches null. This creates dead code in switch cases and if-case expressions, silently hiding logic errors. {v4}',
    correctionMessage:
        'Replace the bottom type with the actual expected type, or use Object? if matching any value including null.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _bottomTypes = <String>{'void', 'Never', 'Null'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addDeclaredVariablePattern((DeclaredVariablePattern node) {
      final TypeAnnotation? type = node.type;
      if (type is NamedType) {
        final String typeName = type.name.lexeme;
        if (_bottomTypes.contains(typeName)) {
          reporter.atNode(type);
        }
      }
    });

    context.addObjectPattern((ObjectPattern node) {
      final String typeName = node.type.name.lexeme;
      if (_bottomTypes.contains(typeName)) {
        reporter.atNode(node.type, code);
      }
    });
  }
}

/// Warns when record contains bottom types (void, Never, Null).
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Record fields with bottom types are usually mistakes.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// typedef MyRecord = (void, String); // void field
/// (Never, int) badRecord; // Never field
/// ```
class AvoidBottomTypeInRecordsRule extends SaropaLintRule {
  AvoidBottomTypeInRecordsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_bottom_type_in_records',
    '[avoid_bottom_type_in_records] Record field uses void/Never/Null which cannot hold useful values. Record fields with bottom types are usually mistakes. Record contains bottom types (void, Never, Null). {v4}',
    correctionMessage:
        'Replace with a meaningful type. Use dynamic or Object? if any type is needed. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _bottomTypes = <String>{'void', 'Never', 'Null'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      // Check positional fields
      for (final RecordTypeAnnotationPositionalField field
          in node.positionalFields) {
        final TypeAnnotation type = field.type;
        if (type is NamedType) {
          final String typeName = type.name.lexeme;
          if (_bottomTypes.contains(typeName)) {
            reporter.atNode(type);
          }
        }
      }

      // Check named fields
      final RecordTypeAnnotationNamedFields? namedFields = node.namedFields;
      if (namedFields != null) {
        for (final RecordTypeAnnotationNamedField field in namedFields.fields) {
          final TypeAnnotation type = field.type;
          if (type is NamedType) {
            final String typeName = type.name.lexeme;
            if (_bottomTypes.contains(typeName)) {
              reporter.atNode(type);
            }
          }
        }
      }
    });
  }
}

/// Warns when explicit field names are used in pattern matching
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v3
///
/// when they match the variable name.
///
/// Example of **bad** code:
/// ```dart
/// final Point(:x, :y) = point;  // OK
/// final Point(x: x, y: y) = point;  // Redundant
/// ```
///
/// Example of **good** code:
/// ```dart
/// final Point(:x, :y) = point;
/// // or when renaming:
/// final Point(x: horizontal, y: vertical) = point;
/// ```
class AvoidExplicitPatternFieldNameRule extends SaropaLintRule {
  AvoidExplicitPatternFieldNameRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_explicit_pattern_field_name',
    '[avoid_explicit_pattern_field_name] Explicit pattern field name matches variable name. Explicit field names are used in pattern matching when they match the variable name. This pattern matching usage can cause unexpected behavior or miss important type information. {v3}',
    correctionMessage:
        'Use shorthand syntax: `:fieldName` instead of '
        '`fieldName: fieldName`. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPatternField((PatternField node) {
      final String? fieldName = node.name?.name?.lexeme;
      final DartPattern pattern = node.pattern;

      if (fieldName == null) return;

      // Check if pattern is a variable pattern with the same name
      if (pattern is DeclaredVariablePattern) {
        final String varName = pattern.name.lexeme;
        if (fieldName == varName) {
          reporter.atNode(node);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseShorthandPatternFieldFix(context: context),
  ];
}

/// Warns when extension is defined on a Record type.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Extensions on records can be confusing and are often a sign
/// that a proper class should be used instead.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// extension PointExt on (int, int) {
///   int get sum => $1 + $2;
/// }
/// ```
///
/// #### GOOD:
/// ```dart
/// class Point {
///   final int x, y;
///   Point(this.x, this.y);
///   int get sum => x + y;
/// }
/// ```
class AvoidExtensionsOnRecordsRule extends SaropaLintRule {
  AvoidExtensionsOnRecordsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_extensions_on_records',
    '[avoid_extensions_on_records] Extension on record type. Records lack identity for extension discovery. This pattern matching usage can cause unexpected behavior or miss important type information. {v4}',
    correctionMessage:
        'Create a class with named fields and methods, or use a typedef with extension. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addExtensionDeclaration((ExtensionDeclaration node) {
      final ExtensionOnClause? onClause = node.onClause;
      if (onClause == null) return;

      final TypeAnnotation extendedType = onClause.extendedType;
      if (extendedType is RecordTypeAnnotation) {
        reporter.atNode(extendedType);
      }
    });
  }
}

/// Warns when Function type is used in record definitions.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Function types in records are hard to read and maintain.
/// Use a typedef instead.
///
/// Example of **bad** code:
/// ```dart
/// (int, void Function(String)) record = (1, print);
/// ```
///
/// Example of **good** code:
/// ```dart
/// typedef StringCallback = void Function(String);
/// (int, StringCallback) record = (1, print);
/// ```
class AvoidFunctionTypeInRecordsRule extends SaropaLintRule {
  AvoidFunctionTypeInRecordsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_function_type_in_records',
    '[avoid_function_type_in_records] Inline function type in record reduces readability. Function types in records are hard to read and maintain. Use a typedef instead. This pattern matching usage can cause unexpected behavior or miss important type information. {v5}',
    correctionMessage:
        'Create typedef: typedef MyCallback = void Function(String); then use (int, MyCallback).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      // Check positional fields
      for (final RecordTypeAnnotationPositionalField field
          in node.positionalFields) {
        if (field.type is GenericFunctionType) {
          reporter.atNode(field.type, code);
        }
      }

      // Check named fields
      final RecordTypeAnnotationNamedFields? namedFields = node.namedFields;
      if (namedFields != null) {
        for (final RecordTypeAnnotationNamedField field in namedFields.fields) {
          if (field.type is GenericFunctionType) {
            reporter.atNode(field.type, code);
          }
        }
      }
    });
  }
}

/// Warns when wildcard patterns use Dart keywords.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Using keywords in wildcard patterns can be confusing.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// switch (value) {
///   case (var class, _): // 'class' is a keyword
/// }
/// ```
class AvoidKeywordsInWildcardPatternRule extends SaropaLintRule {
  AvoidKeywordsInWildcardPatternRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_keywords_in_wildcard_pattern',
    '[avoid_keywords_in_wildcard_pattern] Pattern variable uses a Dart keyword. Using keywords in wildcard patterns can be confusing. This pattern matching usage can cause unexpected behavior or miss important type information. {v4}',
    correctionMessage:
        'Use a different variable name. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _keywords = <String>{
    'abstract',
    'as',
    'assert',
    'async',
    'await',
    'base',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'covariant',
    'default',
    'deferred',
    'do',
    'dynamic',
    'else',
    'enum',
    'export',
    'extends',
    'extension',
    'external',
    'factory',
    'false',
    'final',
    'finally',
    'for',
    'Function',
    'get',
    'hide',
    'if',
    'implements',
    'import',
    'in',
    'interface',
    'is',
    'late',
    'library',
    'mixin',
    'new',
    'null',
    'of',
    'on',
    'operator',
    'part',
    'required',
    'rethrow',
    'return',
    'sealed',
    'set',
    'show',
    'static',
    'super',
    'switch',
    'sync',
    'this',
    'throw',
    'true',
    'try',
    'typedef',
    'var',
    'void',
    'when',
    'while',
    'with',
    'yield',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addDeclaredVariablePattern((DeclaredVariablePattern node) {
      final String name = node.name.lexeme;
      if (_keywords.contains(name)) {
        reporter.atToken(node.name, code);
      }
    });
  }
}

/// Warns when a record type has too many fields.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Records with many fields become hard to understand.
/// Consider using a class instead.
///
/// ### Configuration
/// Default maximum: 5 fields
class AvoidLongRecordsRule extends SaropaLintRule {
  AvoidLongRecordsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const int _maxFields = 5;

  static const LintCode _code = LintCode(
    'avoid_long_records',
    '[avoid_long_records] Record has more than $_maxFields fields, reducing readability. Records with excessive fields lose their clarity advantage over classes and become harder to destructure, understand, and maintain. {v3}',
    correctionMessage:
        'Use a class to improve readability. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      int fieldCount = node.positionalFields.length;

      final RecordTypeAnnotationNamedFields? namedFields = node.namedFields;
      if (namedFields != null) {
        fieldCount += namedFields.fields.length;
      }

      if (fieldCount > _maxFields) {
        reporter.atNode(node);
      }
    });

    context.addRecordLiteral((RecordLiteral node) {
      if (node.fields.length > _maxFields) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when record type mixes named and positional fields.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Mixing named and positional fields in records reduces readability.
///
/// Example of **bad** code:
/// ```dart
/// (int, {String name}) person;  // Mixed positional and named
/// ```
///
/// Example of **good** code:
/// ```dart
/// ({int age, String name}) person;  // All named
/// // or
/// (int, String) pair;  // All positional
/// ```
class AvoidMixingNamedAndPositionalFieldsRule extends SaropaLintRule {
  AvoidMixingNamedAndPositionalFieldsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_mixing_named_and_positional_fields',
    '[avoid_mixing_named_and_positional_fields] Record mixes named and positional fields. Mixing named and positional fields in records reduces readability. This pattern matching usage can cause unexpected behavior or miss important type information. {v4}',
    correctionMessage:
        'Use either all named or all positional fields. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      final bool hasPositional = node.positionalFields.isNotEmpty;
      final bool hasNamed =
          node.namedFields != null && node.namedFields!.fields.isNotEmpty;

      if (hasPositional && hasNamed) {
        reporter.atNode(node);
      }
    });

    context.addRecordLiteral((RecordLiteral node) {
      bool hasPositional = false;
      bool hasNamed = false;

      for (final RecordLiteralField field in node.fields) {
        if (field is RecordLiteralNamedField) {
          hasNamed = true;
        } else {
          hasPositional = true;
        }
      }

      if (hasPositional && hasNamed) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when record types are nested.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// (int, (String, bool)) nested;
/// ({int a, ({String b, bool c}) inner}) deeplyNested;
/// ```
///
/// Example of **good** code:
/// ```dart
/// (int, String, bool) flat;
/// class MyRecord { int a; String b; bool c; }
/// ```
class AvoidNestedRecordsRule extends SaropaLintRule {
  AvoidNestedRecordsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_nested_records',
    '[avoid_nested_records] Nested record type creates deeply coupled structure that is difficult to read, maintain, and refactor. '
        'Inner record positions become ambiguous (e.g., value.\$1.\$2), and changes to the inner record layout silently break all access sites without a compile-time error in many cases. {v5}',
    correctionMessage:
        'Flatten the nested record into a single record with more fields, or extract the inner record into a named typedef or class. '
        'Named types provide better documentation, enable IDE navigation, and make the structure easier to evolve without breaking callers.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      // Check if any positional field is a record
      for (final RecordTypeAnnotationPositionalField field
          in node.positionalFields) {
        if (field.type is RecordTypeAnnotation) {
          reporter.atNode(node);
          return;
        }
      }

      // Check if any named field is a record
      final RecordTypeAnnotationNamedFields? namedFields = node.namedFields;
      if (namedFields != null) {
        for (final RecordTypeAnnotationNamedField field in namedFields.fields) {
          if (field.type is RecordTypeAnnotation) {
            reporter.atNode(node);
            return;
          }
        }
      }
    });
  }
}

/// Warns when a record has only one field.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// (int,) singleField = (42,);
/// ```
///
/// Example of **good** code:
/// ```dart
/// int value = 42;
/// ```
class AvoidOneFieldRecordsRule extends SaropaLintRule {
  AvoidOneFieldRecordsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_one_field_records',
    '[avoid_one_field_records] Single-field record adds unnecessary wrapping overhead; the value type alone is simpler and equally expressive. '
        'The extra parentheses and trailing comma add syntactic noise, and the field can only be accessed via positional notation (\$1), which obscures intent compared to a plain variable. {v5}',
    correctionMessage:
        'Replace the single-field record with the underlying value type directly (e.g., use int instead of (int,)). '
        'If you need a distinct type for documentation or type safety, consider a typedef or an extension type, which provide naming without runtime overhead.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      final int namedCount = node.namedFields?.fields.length ?? 0;
      final int fieldCount = node.positionalFields.length + namedCount;
      if (fieldCount == 1) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when a positional record field is accessed with $1, $2, etc.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// final record = (1, 'hello');
/// print(record.$1);
/// ```
///
/// Example of **good** code:
/// ```dart
/// final (number, text) = (1, 'hello');
/// print(number);
/// ```
class AvoidPositionalRecordFieldAccessRule extends SaropaLintRule {
  AvoidPositionalRecordFieldAccessRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'avoid_positional_record_field_access',
    '[avoid_positional_record_field_access] Positional record field access (\$1, \$2) is cryptic and forces readers to count positions to understand the code. '
        'As records grow, positional access becomes increasingly error-prone and makes refactoring dangerous, since reordering fields silently changes which value each accessor returns. {v5}',
    correctionMessage:
        'Use destructuring to bind record fields to named variables (e.g., final (name, age) = record;) or switch to named record fields (e.g., ({String name, int age})). '
        'Named access is self-documenting and resilient to field reordering.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPropertyAccess((PropertyAccess node) {
      final String propertyName = node.propertyName.name;
      // Check for $1, $2, $3, etc.
      if (RegExp(r'^\$\d+$').hasMatch(propertyName)) {
        reporter.atNode(node.propertyName, code);
      }
    });
  }
}

/// Warns when positional record field has an explicit name that matches
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// the default positional field name pattern ($1, $2, etc.).
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// final (int $1, String $2) = record; // Redundant names
/// ```
///
/// #### GOOD:
/// ```dart
/// final (int first, String second) = record; // Meaningful names
/// // or
/// final (int, String) = record; // No names needed
/// ```
class AvoidRedundantPositionalFieldNameRule extends SaropaLintRule {
  AvoidRedundantPositionalFieldNameRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_redundant_positional_field_name',
    '[avoid_redundant_positional_field_name] Positional record field uses redundant default name. Positional record field has an explicit name that matches the default positional field name pattern (\$1, \$2, etc.). {v4}',
    correctionMessage:
        'Use a meaningful name or omit the name entirely. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      int position = 1;
      for (final RecordTypeAnnotationPositionalField field
          in node.positionalFields) {
        final Token? nameToken = field.name;
        if (nameToken != null) {
          final String name = nameToken.lexeme;
          // Check if using default positional name like $1, $2, etc.
          if (name == '\$$position') {
            reporter.atToken(nameToken);
          }
        }
        position++;
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveRedundantPositionalFieldNameFix(context: context),
  ];
}

/// Warns when destructuring is used for only one field.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Single-field destructuring adds syntax complexity without benefit.
/// Use direct property access instead.
///
/// Example of **bad** code:
/// ```dart
/// final (:name) = person;
/// print(name);
/// ```
///
/// Example of **good** code:
/// ```dart
/// final name = person.name;
/// print(name);
/// ```
class AvoidSingleFieldDestructuringRule extends SaropaLintRule {
  AvoidSingleFieldDestructuringRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_single_field_destructuring',
    '[avoid_single_field_destructuring] Single-field destructuring adds syntactic overhead without the readability benefit of multi-field destructuring. '
        'The pattern syntax (e.g., final (:name) = obj;) is unfamiliar to many Dart developers and introduces unnecessary complexity when accessing just one property. {v5}',
    correctionMessage:
        'Use direct property access instead (e.g., final name = obj.name;). Destructuring is most valuable when extracting multiple fields at once. '
        'For a single field, direct access is simpler, more widely understood, and produces equivalent compiled code.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPatternVariableDeclaration((PatternVariableDeclaration node) {
      final DartPattern pattern = node.pattern;

      // Check if it's an object pattern with only one field
      if (pattern is ObjectPattern) {
        if (pattern.fields.length == 1) {
          reporter.atNode(node);
        }
      }

      // Check if it's a record pattern with only one field
      if (pattern is RecordPattern) {
        if (pattern.fields.length == 1) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when inline record types should be moved to typedefs.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Complex record types are easier to read as typedefs.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// ({String name, int age, String email, bool active}) getUser() => ...;
/// ```
///
/// #### GOOD:
/// ```dart
/// typedef User = ({String name, int age, String email, bool active});
/// User getUser() => ...;
/// ```
class MoveRecordsToTypedefsRule extends SaropaLintRule {
  MoveRecordsToTypedefsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const int _maxInlineFields = 3;

  static const LintCode _code = LintCode(
    'move_records_to_typedefs',
    '[move_records_to_typedefs] Inline record with >$_maxInlineFields fields reduces readability. Complex record types are easier to read as typedefs. This pattern matching usage can cause unexpected behavior or miss important type information. {v5}',
    correctionMessage:
        'Extract to a typedef for reuse and documentation. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      // Skip if already in a typedef
      AstNode? parent = node.parent;
      while (parent != null) {
        if (parent is GenericTypeAlias) return;
        parent = parent.parent;
      }

      final int fieldCount =
          node.positionalFields.length + (node.namedFields?.fields.length ?? 0);

      if (fieldCount > _maxInlineFields) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when pattern fields are not in alphabetical order.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Consistent field ordering in patterns improves readability.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// if (obj case User(name: n, age: a)) { } // Not alphabetical
/// ```
///
/// #### GOOD:
/// ```dart
/// if (obj case User(age: a, name: n)) { } // Alphabetical
/// ```
class PatternFieldsOrderingRule extends SaropaLintRule {
  PatternFieldsOrderingRule() : super(code: _code);

  @override
  List<String> get configAliases => const <String>['pattern_fields_ordering'];

  @override
  String get exampleBad =>
      'if (obj case User(name: n, age: a)) { }  // not alphabetical';

  @override
  String get exampleGood =>
      'if (obj case User(age: a, name: n)) { }  // alphabetical';

  static const LintCode _code = LintCode(
    'prefer_sorted_pattern_fields',
    '[prefer_sorted_pattern_fields] Unsorted pattern fields slow code review and make refactoring error-prone. Alphabetical ordering provides a predictable scanning path, reduces merge conflicts when multiple developers modify the same pattern, and makes it easier to spot missing or duplicate fields at a glance. {v5}',
    correctionMessage:
        'Reorder the pattern fields in alphabetical order. The quick fix can sort them automatically while preserving comments.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addObjectPattern((ObjectPattern node) {
      final List<String> fieldNames = <String>[];

      for (final PatternField field in node.fields) {
        final PatternFieldName? fieldName = field.name;
        if (fieldName != null) {
          final Token? nameToken = fieldName.name;
          if (nameToken != null) {
            fieldNames.add(nameToken.lexeme);
          }
        }
      }

      // Check if fields are sorted
      for (int i = 1; i < fieldNames.length; i++) {
        if (fieldNames[i].compareTo(fieldNames[i - 1]) < 0) {
          reporter.atNode(node);
          return;
        }
      }
    });
  }
}

/// Warns when pattern null checks can be simplified.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Use simpler patterns when possible.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// if (value case var x?) { } // Verbose
/// ```
///
/// #### GOOD:
/// ```dart
/// if (value != null) { } // When you don't need the binding
/// // OR
/// if (value case final x?) { } // When you need the binding, use final
/// ```
class PreferSimplerPatternsNullCheckRule extends SaropaLintRule {
  PreferSimplerPatternsNullCheckRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'prefer_simpler_patterns_null_check',
    '[prefer_simpler_patterns_null_check] Verbose null check pattern reduces readability. Use simpler patterns when possible. Pattern null checks can be simplified. This pattern matching usage can cause unexpected behavior or miss important type information. {v5}',
    correctionMessage:
        'Use != null or final instead of var for null checks. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNullCheckPattern((NullCheckPattern node) {
      final DartPattern pattern = node.pattern;

      // Check for var x? pattern
      if (pattern is DeclaredVariablePattern) {
        final Token? keyword = pattern.keyword;
        if (keyword != null && keyword.lexeme == 'var') {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when a variable could use wildcard pattern (_) instead.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// If a variable is declared but never used, use _ instead.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// final (first, unused) = getRecord();
/// print(first);
/// ```
///
/// #### GOOD:
/// ```dart
/// final (first, _) = getRecord();
/// print(first);
/// ```
class PreferWildcardPatternRule extends SaropaLintRule {
  PreferWildcardPatternRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'prefer_wildcard_pattern',
    '[prefer_wildcard_pattern] Unused pattern variable should use wildcard (_). If a variable is declared but never used, use _ instead. This pattern matching usage can cause unexpected behavior or miss important type information. {v4}',
    correctionMessage:
        'Replace with _ if the value is not used. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // This rule needs to track variable usage which is complex
    // For now, just check for obviously unused pattern variables
    // that follow common unused naming patterns

    context.addDeclaredVariablePattern((DeclaredVariablePattern node) {
      final String name = node.name.lexeme;

      // Check for common "unused" naming patterns
      if (name == 'unused' ||
          name == 'ignore' ||
          name == 'ignored' ||
          name.startsWith('unused') ||
          name.startsWith('ignore')) {
        reporter.atToken(node.name, code);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferWildcardPatternFix(context: context),
  ];
}

/// Warns when record fields are not in alphabetical order.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Consistent field ordering improves readability.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// typedef Person = ({String name, int age}); // Not alphabetical
/// ```
///
/// #### GOOD:
/// ```dart
/// typedef Person = ({int age, String name}); // Alphabetical
/// ```
class RecordFieldsOrderingRule extends SaropaLintRule {
  RecordFieldsOrderingRule() : super(code: _code);

  @override
  List<String> get configAliases => const <String>['record_fields_ordering'];

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  String get exampleBad =>
      'typedef Person = ({String name, int age});  // not alphabetical';

  @override
  String get exampleGood =>
      'typedef Person = ({int age, String name});  // alphabetical';

  static const LintCode _code = LintCode(
    'prefer_sorted_record_fields',
    '[prefer_sorted_record_fields] Unsorted record fields slow code review and make refactoring error-prone. Alphabetical ordering provides a predictable scanning path, reduces merge conflicts when multiple developers modify the same record definition, and makes it easier to spot duplicate or missing fields. {v6}',
    correctionMessage:
        'Reorder the record fields in alphabetical order. The quick fix can sort them automatically while preserving type annotations.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      final List<String> namedFieldNames = <String>[];

      for (final RecordTypeAnnotationNamedField field
          in node.namedFields?.fields ?? <RecordTypeAnnotationNamedField>[]) {
        namedFieldNames.add(field.name.lexeme);
      }

      // Check if named fields are sorted
      for (int i = 1; i < namedFieldNames.length; i++) {
        if (namedFieldNames[i].compareTo(namedFieldNames[i - 1]) < 0) {
          reporter.atNode(node);
          return;
        }
      }
    });
  }
}

/// Warns when multiple positional record accesses could use destructuring.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v2
///
/// When accessing multiple positional fields from the same record variable,
/// pattern destructuring is clearer and more idiomatic (Dart 3.0+).
///
/// Example of **bad** code:
/// ```dart
/// final record = getRecord();
/// print(record.$1);
/// print(record.$2);
/// print(record.$3);
/// ```
///
/// Example of **good** code:
/// ```dart
/// final (first, second, third) = getRecord();
/// print(first);
/// print(second);
/// print(third);
/// ```
class PreferPatternDestructuringRule extends SaropaLintRule {
  PreferPatternDestructuringRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'prefer_pattern_destructuring',
    '[prefer_pattern_destructuring] Multiple positional record field accesses could use destructuring. When accessing multiple positional fields from the same record variable, pattern destructuring is clearer and more idiomatic (Dart 3.0+). {v2}',
    correctionMessage:
        'Use pattern destructuring: final (a, b) = record; (Dart 3.0+). Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Track record accesses within each block/function scope
    context.addBlock((Block node) {
      _checkBlock(node, reporter);
    });
  }

  void _checkBlock(Block block, SaropaDiagnosticReporter reporter) {
    // Map from variable name to list of positional field accesses
    final Map<String, List<PropertyAccess>> recordAccesses =
        <String, List<PropertyAccess>>{};

    // Visit all statements looking for record field accesses
    for (final Statement statement in block.statements) {
      _collectRecordAccesses(statement, recordAccesses);
    }

    // Report variables with multiple positional accesses
    for (final MapEntry<String, List<PropertyAccess>> entry
        in recordAccesses.entries) {
      if (entry.value.length >= 2) {
        // Report on the first access
        reporter.atNode(entry.value.first, code);
      }
    }
  }

  /// Matches positional record field names ($1, $2, ...). Static so the
  /// pattern compiles once — it previously compiled per PropertyAccess
  /// visited, which showed up in the per-rule timing profile.
  static final RegExp _positionalFieldPattern = RegExp(r'^\$\d+$');

  void _collectRecordAccesses(
    AstNode node,
    Map<String, List<PropertyAccess>> accesses,
  ) {
    if (node is PropertyAccess) {
      final String propertyName = node.propertyName.name;
      // Check for $1, $2, $3, etc.
      if (_positionalFieldPattern.hasMatch(propertyName)) {
        final Expression? target = node.target;
        if (target is SimpleIdentifier) {
          final String varName = target.name;
          final list = accesses.putIfAbsent(varName, () => <PropertyAccess>[]);
          list.add(node);
        }
      }
    }

    // Recursively check children — but NOT into nested Blocks: each Block
    // gets its own addBlock callback, so descending here would (a) re-walk
    // every inner node once per ancestor block (O(depth) duplication, a
    // top-10 timing offender) and (b) double-report the same accesses from
    // both the inner and outer scope maps.
    for (final AstNode child in node.childEntities.whereType<AstNode>()) {
      if (child is Block) continue;
      _collectRecordAccesses(child, accesses);
    }
  }
}

// =============================================================================
// prefer_class_destructuring
// =============================================================================

/// Suggests an object pattern when three or more fields of one object are read.
///
/// Since: v6.1.3 | Updated: v17.15.1 | Rule version: v2
///
/// Reports once per variable per block, at the first field read, when all of
/// these hold:
/// - the receiver is a `final` local, or a parameter that is never reassigned;
/// - its static type is a non-nullable class declared outside the Dart SDK;
/// - at least three different public, `final`, non-late instance fields are
///   read, each on a path that the block always evaluates.
///
/// Declared getters, mutable fields and conditional reads are ignored: an
/// object pattern reads everything eagerly and once, so moving those reads
/// into a pattern could change behavior.
///
/// **BAD:**
/// ```dart
/// String describe(final User user) {
///   final title = '${user.name} (${user.age})';
///   return '$title ${user.email}';
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// String describe(final User user) {
///   final User(:name, :age, :email) = user;
///   return '$name ($age) $email';
/// }
/// ```
class PreferClassDestructuringRule extends SaropaLintRule {
  PreferClassDestructuringRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  // The detection reads static types and elements, which need a resolved unit.
  @override
  bool get usesTypeResolution => true;

  /// Below this many distinct fields a pattern is no shorter than the reads.
  static const int _minDistinctFields = 3;

  static const LintCode _code = LintCode(
    'prefer_class_destructuring',
    '[prefer_class_destructuring] Three or more final fields of the same '
        'object are read one at a time in this block. An object pattern '
        'extracts them in one declaration, which removes the repeated '
        'receiver and shows up front which parts of the object the code '
        'depends on. {v2}',
    correctionMessage:
        'Destructure the object with an object pattern, for example '
        'final User(:name, :age, :email) = user;',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block block) {
      // One collector per block: nested blocks are skipped by the collector
      // and get their own callback, so no read is counted or reported twice.
      final _FieldReadCollector collector = _FieldReadCollector();
      for (final Statement statement in block.statements) {
        statement.accept(collector);
      }

      for (final MapEntry<Element, _FieldReads> entry
          in collector.reads.entries) {
        if (entry.value.fieldNames.length < _minDistinctFields) continue;
        // Checked last because it walks the whole enclosing body. A final
        // local cannot be reassigned, but a plain parameter can, and then the
        // reads may see different objects.
        if (_isReassigned(entry.key, block)) continue;
        reporter.atNode(entry.value.firstRead);
      }
    });
  }

  /// True when parameter [element] is written anywhere in the outermost
  /// function body around [block]. The outermost body is used so that a write
  /// from a sibling closure is seen too.
  static bool _isReassigned(Element element, Block block) {
    if (element is! FormalParameterElement) return false;

    FunctionBody? outermost;
    for (AstNode? node = block; node != null; node = node.parent) {
      if (node is FunctionBody) outermost = node;
    }
    if (outermost == null) return false;

    final _WriteFinder finder = _WriteFinder(element);
    outermost.accept(finder);
    return finder.found;
  }
}

/// The qualifying field reads made through one variable inside one block.
class _FieldReads {
  _FieldReads(this.firstRead);

  /// Where the diagnostic is placed.
  final AstNode firstRead;

  /// Distinct names, so reading one field repeatedly does not count.
  final Set<String> fieldNames = <String>{};
}

/// Collects `variable.field` reads that a block evaluates unconditionally.
///
/// Every override that does not call `super` prunes a subtree that may run
/// zero times, many times, or later than the surrounding block.
class _FieldReadCollector extends RecursiveAstVisitor<void> {
  /// Reads grouped by receiver element (not name, so shadowing is safe).
  final Map<Element, _FieldReads> reads = <Element, _FieldReads>{};

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    _record(node, node.prefix, node.identifier);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    final Expression? target = node.target;
    // `?.` and cascades have no equivalent object-pattern form.
    if (target is SimpleIdentifier && !node.isNullAware && !node.isCascaded) {
      _record(node, target, node.propertyName);
      return;
    }
    super.visitPropertyAccess(node);
  }

  /// Adds the read when both the receiver and the property qualify.
  void _record(AstNode node, SimpleIdentifier target, SimpleIdentifier name) {
    final Element? receiver = target.element;
    if (receiver == null || !_isStableVariable(receiver)) return;
    if (!_isDestructurableType(target.staticType)) return;
    if (!_isFinalFieldRead(name.element)) return;
    reads
        .putIfAbsent(receiver, () => _FieldReads(node))
        .fieldNames
        .add(name.name);
  }

  /// A parameter (reassignment is checked later) or an eager `final` local.
  static bool _isStableVariable(Element element) {
    if (element is FormalParameterElement) return true;
    return element is LocalVariableElement &&
        (element.isFinal || element.isConst) &&
        !element.isLate;
  }

  /// A non-nullable class instance. Records have their own rule, and SDK
  /// types (List.first, String.length) are not data holders to destructure.
  static bool _isDestructurableType(DartType? type) {
    if (type is! InterfaceType) return false;
    if (type.nullabilitySuffix != NullabilitySuffix.none) return false;
    final InterfaceElement element = type.element;
    return element is ClassElement && !element.library.isInSdk;
  }

  /// The implicit getter of a public, final, eager instance field. Such a
  /// read has no side effect and no write can occur between two of them.
  static bool _isFinalFieldRead(Element? element) {
    if (element is! GetterElement || !element.isOriginVariable) return false;
    if (element.isStatic || element.isPrivate || element.library.isInSdk) {
      return false;
    }
    final PropertyInducingElement field = element.variable;
    return field is FieldElement && field.isFinal && !field.isLate;
  }

  // Nested blocks report for themselves.
  @override
  void visitBlock(Block node) {}

  // A closure body runs later, if at all.
  @override
  void visitFunctionExpression(FunctionExpression node) {}

  // Only the condition of a branch is always evaluated.
  @override
  void visitIfStatement(IfStatement node) => node.expression.accept(this);

  @override
  void visitIfElement(IfElement node) => node.expression.accept(this);

  @override
  void visitConditionalExpression(ConditionalExpression node) =>
      node.condition.accept(this);

  @override
  void visitSwitchStatement(SwitchStatement node) =>
      node.expression.accept(this);

  @override
  void visitSwitchExpression(SwitchExpression node) =>
      node.expression.accept(this);

  // Loop, try and assert contents are not a single unconditional evaluation.
  @override
  void visitForStatement(ForStatement node) {}

  @override
  void visitForElement(ForElement node) {}

  @override
  void visitWhileStatement(WhileStatement node) {}

  @override
  void visitDoStatement(DoStatement node) {}

  @override
  void visitTryStatement(TryStatement node) {}

  @override
  void visitAssertStatement(AssertStatement node) {}

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final TokenType op = node.operator.type;
    // The right side of a short-circuit operator may never run.
    if (op == TokenType.AMPERSAND_AMPERSAND ||
        op == TokenType.BAR_BAR ||
        op == TokenType.QUESTION_QUESTION) {
      node.leftOperand.accept(this);
      return;
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // `a ??= b` evaluates `b` only when `a` is null.
    if (node.operator.type == TokenType.QUESTION_QUESTION_EQ) {
      node.leftHandSide.accept(this);
      return;
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Arguments of a null-aware call are skipped when the target is null.
    if (node.isNullAware) {
      node.target?.accept(this);
      return;
    }
    super.visitMethodInvocation(node);
  }
}

/// Finds any assignment to one variable, including pattern assignments.
class _WriteFinder extends RecursiveAstVisitor<void> {
  _WriteFinder(this.element);

  final Element element;

  /// Set once a write is seen.
  bool found = false;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (node.writeElement == element) found = true;
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    // `++x` / `--x` rebind the variable; `writeElement` is null otherwise.
    if (node.writeElement == element) found = true;
    super.visitPrefixExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    if (node.writeElement == element) found = true;
    super.visitPostfixExpression(node);
  }

  @override
  void visitAssignedVariablePattern(AssignedVariablePattern node) {
    if (node.element == element) found = true;
    super.visitAssignedVariablePattern(node);
  }
}
