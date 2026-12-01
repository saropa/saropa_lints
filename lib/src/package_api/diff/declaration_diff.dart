/// Changes between two versions of one matched declaration (plan 3.2):
/// deprecation, declaration signature, parameters and defaults.
library;

import '../contract/api_id.dart';
import '../contract/diff_file.dart';
import '../contract/surface_file.dart';
import '../contract/type_model.dart';
import '../contract/wire_enums.dart';
import 'surface_lookup.dart';
import 'type_text.dart';

/// One side of a comparison: a declaration and the surface it came from
/// (needed to find the owner's type parameters).
typedef DiffSide = ({SurfaceDeclaration old, SurfaceIndex index});

/// Changes from [before] to [after], which hold the same declaration.
List<ApiChange> diffDeclaration(DiffSide before, DiffSide after) {
  final a = before.old;
  final b = after.old;
  final namesA = before.index.typeParameterNames(a);
  final namesB = after.index.typeParameterNames(b);
  return [
    // Only becoming deprecated is a change; an edited message is not.
    if (a.deprecation == null && b.deprecation != null)
      ApiChange(
        id: b.id,
        kind: ApiChangeKind.deprecated,
        declarationKind: b.kind,
        libraries: b.libraries,
        breaking: false,
        deprecation: b.deprecation,
      ),
    ..._signatureChange((d: a, names: namesA), (d: b, names: namesB)),
    ..._parameterChanges((d: a, names: namesA), (d: b, names: namesB)),
  ];
}

/// A declaration with the type parameter names in scope for it.
typedef _Scoped = ({SurfaceDeclaration d, List<String> names});

/// One `signatureChanged` entry covering everything except parameters.
List<ApiChange> _signatureChange(_Scoped a, _Scoped b) {
  final typeChanged = _canon(a.d.type, a) != _canon(b.d.type, b);
  final genericsChanged = _generics(a) != _generics(b);
  final staticChanged = a.d.isStatic != b.d.isStatic;
  final onChanged =
      _canon(a.d.extensionOn?.type.display, a) !=
      _canon(b.d.extensionOn?.type.display, b);
  final oldSupers = {for (final s in a.d.supertypes) _canon(s, a)!};
  final newSupers = {for (final s in b.d.supertypes) _canon(s, b)!};
  final supersChanged =
      oldSupers.length != newSupers.length || !oldSupers.containsAll(newSupers);
  if (!typeChanged &&
      !genericsChanged &&
      !staticChanged &&
      !onChanged &&
      !supersChanged) {
    return const [];
  }
  final breaking =
      genericsChanged ||
      staticChanged ||
      // Losing a supertype narrows what the type can be used as.
      !newSupers.containsAll(oldSupers) ||
      (typeChanged && _typeBreaks(a, b)) ||
      (onChanged &&
          isBreakingTypeChange(
            _canon(a.d.extensionOn?.type.display, a) ?? 'dynamic',
            _canon(b.d.extensionOn?.type.display, b) ?? 'dynamic',
            TypePosition.input,
          ));
  return [
    ApiChange(
      id: b.d.id,
      kind: ApiChangeKind.signatureChanged,
      declarationKind: b.d.kind,
      libraries: b.d.libraries,
      breaking: breaking,
      before: _describe(a.d),
      after: _describe(b.d),
    ),
  ];
}

/// Whether the return or declared type change can break callers.
bool _typeBreaks(_Scoped a, _Scoped b) {
  final position = switch (b.d.kind) {
    DeclarationKind.field ||
    DeclarationKind.variable ||
    DeclarationKind.typedef => TypePosition.both,
    _ => TypePosition.output,
  };
  return isBreakingTypeChange(
    _canon(a.d.type, a) ?? 'dynamic',
    _canon(b.d.type, b) ?? 'dynamic',
    position,
  );
}

/// [type] normalized with the scope's type parameters made positional.
String? _canon(String? type, _Scoped scope) =>
    type == null ? null : canonicalType(type, scope.names);

/// The declaration's own type parameters as comparable text.
String _generics(_Scoped s) => s.d.typeParameters
    .map((t) => _canon(t.bound, s) ?? '')
    .map((bound) => '<$bound>')
    .join();

/// Source-like rendering of the non-parameter signature, for `before` and
/// `after`.
String _describe(SurfaceDeclaration d) {
  final generics = d.typeParameters
      .map((t) => t.bound == null ? t.name : '${t.name} extends ${t.bound}')
      .join(', ');
  return [
    if (d.isStatic == true) 'static',
    if (d.type != null) d.type!,
    '${d.qualifiedName}${generics.isEmpty ? '' : '<$generics>'}',
    if (d.extensionOn != null) 'on ${d.extensionOn!.type.display}',
    if (d.supertypes.isNotEmpty) ': ${d.supertypes.join(', ')}',
  ].join(' ');
}

/// Added, removed and changed parameters. Named parameters pair by name;
/// positional ones by position, because callers never write their names.
List<ApiChange> _parameterChanges(_Scoped a, _Scoped b) {
  final oldByKey = _keyed(a.d.parameters);
  final newByKey = _keyed(b.d.parameters);
  return [
    for (final entry in newByKey.entries)
      if (oldByKey[entry.key] case final old?)
        ..._changedParameter((p: old, scope: a), (p: entry.value, scope: b))
      else
        _parameterPresence(b.d, entry.value, ApiChangeKind.parameterAdded),
    for (final entry in oldByKey.entries)
      if (!newByKey.containsKey(entry.key))
        _parameterPresence(a.d, entry.value, ApiChangeKind.parameterRemoved),
  ];
}

/// Keys parameters by name (named) or index (positional).
Map<String, ApiParameter> _keyed(List<ApiParameter> parameters) {
  var position = 0;
  return {
    for (final p in parameters) p.named ? 'n:${p.name}' : 'p:${position++}': p,
  };
}

/// An added or removed parameter. [owner] is the `to` declaration for
/// additions and the `from` declaration for removals.
ApiChange _parameterPresence(
  SurfaceDeclaration owner,
  ApiParameter parameter,
  ApiChangeKind kind,
) => ApiChange(
  id: parameterId(owner.id, parameter.name, named: parameter.named),
  kind: kind,
  declarationKind: owner.kind,
  libraries: owner.libraries,
  // Existing calls fail when a parameter vanishes or a required one appears.
  breaking: kind == ApiChangeKind.parameterRemoved || parameter.required,
);

/// A parameter with its declaration's scope.
typedef _ScopedParameter = ({ApiParameter p, _Scoped scope});

/// Type, requiredness and default changes of a paired parameter.
List<ApiChange> _changedParameter(_ScopedParameter a, _ScopedParameter b) {
  final owner = b.scope.d;
  final id = parameterId(owner.id, b.p.name, named: b.p.named);
  final oldType = canonicalType(a.p.type, a.scope.names);
  final newType = canonicalType(b.p.type, b.scope.names);
  final oldDefault = a.p.defaultValue;
  final newDefault = b.p.defaultValue;
  ApiChange change(
    ApiChangeKind kind, {
    required bool breaking,
    String? before,
    String? after,
  }) => ApiChange(
    id: id,
    kind: kind,
    declarationKind: owner.kind,
    libraries: owner.libraries,
    breaking: breaking,
    before: before,
    after: after,
  );
  return [
    if (oldType != newType || a.p.required != b.p.required)
      change(
        ApiChangeKind.signatureChanged,
        breaking:
            (!a.p.required && b.p.required) ||
            isBreakingTypeChange(oldType, newType, TypePosition.input),
        before: _describeParameter(a.p),
        after: _describeParameter(b.p),
      ),
    if (normalizeSource(oldDefault ?? '') != normalizeSource(newDefault ?? ''))
      change(
        ApiChangeKind.defaultChanged,
        breaking: false,
        before: oldDefault,
        after: newDefault,
      ),
  ];
}

/// `required String name`, as a reader would write it.
String _describeParameter(ApiParameter p) =>
    '${p.required ? 'required ' : ''}${p.type} ${p.name}';
