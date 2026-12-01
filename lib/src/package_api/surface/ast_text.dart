/// Source-text helpers that turn syntax nodes into contract values: doc
/// summaries, deprecations, type parameters, parameters and the few types
/// that can be read off an initializer without resolution.
///
/// Types are written with `toSource()`, which normalizes whitespace, so a
/// reformatted package does not produce a `signatureChanged` diff.
library;

import 'package:analyzer/dart/ast/ast.dart';

import '../contract/type_model.dart';

/// First sentence of [comment]'s first paragraph, whitespace collapsed,
/// or null when there is no doc comment or it is empty.
String? docSummary(Comment? comment) {
  if (comment == null) return null;
  final lines = <String>[];
  for (final token in comment.tokens) {
    for (var line in token.lexeme.split('\n')) {
      // Strip `///`, `/**`, `*/` and the leading `*` of block comments.
      line = line.trim();
      line = line.replaceFirst(RegExp(r'^(///|/\*\*|\*/|\*)'), '');
      line = line.replaceFirst(RegExp(r'\*/$'), '').trim();
      lines.add(line);
    }
  }
  // The first paragraph ends at the first blank line after some text.
  final paragraph = <String>[];
  for (final line in lines) {
    if (line.isEmpty) {
      if (paragraph.isNotEmpty) break;
      continue;
    }
    paragraph.add(line);
  }
  final text = paragraph.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return null;
  // A sentence ends at . ! or ? followed by whitespace or the end.
  final end = RegExp(r'[.!?](\s|$)').firstMatch(text);
  return end == null ? text : text.substring(0, end.start + 1);
}

/// Deprecation from [metadata], or null when not deprecated.
///
/// `@Deprecated('m')` gives message `m` verbatim (plan 3.2: a replacement
/// named in it is not parsed out); `@deprecated` gives a null message.
/// The narrower `@Deprecated.extend()` style annotations deprecate one use
/// of a type, not the declaration, so they are not reported here.
Deprecation? deprecationOf(NodeList<Annotation> metadata) {
  for (final a in metadata) {
    final name = a.name;
    final String last;
    if (name is PrefixedIdentifier) {
      // `@Deprecated.extend()` parses as prefix `Deprecated`; skip it.
      if (name.prefix.name == 'Deprecated') continue;
      last = name.identifier.name;
    } else {
      last = name.name;
    }
    if (a.constructorName != null) continue;
    if (last == 'deprecated' && a.arguments == null) {
      return const Deprecation();
    }
    if (last == 'Deprecated' && a.arguments != null) {
      return Deprecation(message: _messageOf(a.arguments!));
    }
  }
  return null;
}

/// The message argument's string value, or its source when it is not a
/// constant string (an interpolation of a constant, for example).
String? _messageOf(ArgumentList args) {
  if (args.arguments.isEmpty) return null;
  // argumentExpression unwraps a named argument, so `message: 'x'` (not
  // valid for Deprecated today) would still read correctly.
  final expr = args.arguments.first.argumentExpression;
  if (expr is StringLiteral) return expr.stringValue ?? expr.toSource();
  return expr.toSource();
}

/// Type parameters with bounds in source form.
List<TypeParameterInfo> typeParametersOf(TypeParameterList? list) => [
  for (final t in list?.typeParameters ?? const <TypeParameter>[])
    TypeParameterInfo(name: t.name.lexeme, bound: t.bound?.toSource()),
];

/// Supertypes in source order of clauses: `extends`, `with`, `on`,
/// `implements`.
List<String> supertypesOf({
  NamedType? superclass,
  WithClause? withClause,
  MixinOnClause? onClause,
  ImplementsClause? implementsClause,
}) => [
  if (superclass != null) superclass.toSource(),
  for (final t in withClause?.mixinTypes ?? const <NamedType>[]) t.toSource(),
  for (final t in onClause?.superclassConstraints ?? const <NamedType>[])
    t.toSource(),
  for (final t in implementsClause?.interfaces ?? const <NamedType>[])
    t.toSource(),
];

/// Looks up the declared type of a field formal or super formal parameter
/// whose type is omitted in source; returns null when unknown.
typedef OmittedTypeLookup = String? Function(FormalParameter parameter);

/// Converts a parameter list. Private-named parameters are kept: a
/// positional parameter's name is not part of the call syntax, and
/// dropping it would shift what consumers see.
List<ApiParameter> parametersOf(
  FormalParameterList? list, {
  OmittedTypeLookup? omitted,
}) => [
  for (final param in list?.parameters ?? const <FormalParameter>[])
    if (param.name != null)
      ApiParameter(
        name: param.name!.lexeme,
        type: _parameterType(param, omitted),
        required: param.isRequiredPositional || param.isRequiredNamed,
        named: param.isNamed,
        defaultValue: param.defaultClause?.value.toSource(),
      ),
];

/// Source type of one parameter. A function-typed parameter
/// (`void f(int x)`) is rewritten as `void Function(int x)` so every
/// parameter type reads the same way; an omitted type is `dynamic`, as
/// the contract specifies, unless [omitted] knows better.
String _parameterType(FormalParameter param, OmittedTypeLookup? omitted) {
  final suffix = param.functionTypedSuffix;
  if (suffix != null) {
    final ret = param.type?.toSource() ?? 'dynamic';
    final generics = suffix.typeParameters?.toSource() ?? '';
    final q = suffix.question == null ? '' : '?';
    return '$ret Function$generics${suffix.formalParameters.toSource()}$q';
  }
  final declared = param.type?.toSource();
  if (declared != null) return declared;
  return omitted?.call(param) ?? 'dynamic';
}

/// The type of a variable whose type is omitted, read off its
/// initializer when that is possible without resolution, else null.
///
/// Covers literals and `Name(...)` / `const Name(...)` constructions;
/// anything else (a call, an identifier) needs inference the extractor
/// does not run, and the caller records it as a warning.
String? literalType(Expression? init) {
  return switch (init) {
    IntegerLiteral() => 'int',
    DoubleLiteral() => 'double',
    BooleanLiteral() => 'bool',
    StringLiteral() => 'String',
    SymbolLiteral() => 'Symbol',
    ListLiteral(:final typeArguments?) => 'List${typeArguments.toSource()}',
    SetOrMapLiteral(:final typeArguments?) =>
      typeArguments.arguments.length == 2
          ? 'Map${typeArguments.toSource()}'
          : 'Set${typeArguments.toSource()}',
    InstanceCreationExpression(:final constructorName) =>
      constructorName.type.toSource(),
    // Unresolved parsing reads `Foo()` as a call; an upper-case name with
    // no target is a constructor by Dart naming convention.
    MethodInvocation(:final target, :final methodName, :final typeArguments)
        when target == null && _isTypeName(methodName.name) =>
      '${methodName.name}${typeArguments?.toSource() ?? ''}',
    _ => null,
  };
}

/// Whether [name] follows the UpperCamelCase type naming convention.
bool _isTypeName(String name) {
  final first = name.replaceFirst(RegExp(r'^_+'), '');
  return first.isNotEmpty &&
      first[0].toUpperCase() == first[0] &&
      first[0].toLowerCase() != first[0];
}
