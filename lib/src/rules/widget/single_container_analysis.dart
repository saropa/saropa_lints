/// Decides whether a parent/child widget pair is exactly reproducible by one
/// `Container`. Used by `prefer_single_container`.
///
/// `Container.build` wraps its child in this order, outermost first: transform,
/// margin (`Padding`), constraints (`ConstrainedBox`), foregroundDecoration
/// (`DecoratedBox`), decoration (`DecoratedBox`), clip, color (`ColoredBox`),
/// padding (`Padding`), alignment (`Align`), child. A pair is reported only when
/// the outer widget can take a slot that lies strictly outside the inner one.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

/// `Container` layers, declared outermost first so that [Enum.index] is the
/// nesting depth. Transform and clip are omitted: the rule never maps to them.
enum _Slot {
  margin,
  constraints,
  foregroundDecoration,
  decoration,
  color,
  padding,
  alignment,
}

/// Whether [outer] wrapping [inner] (its direct `child`) can be written as one
/// `Container` with identical layout and paint. Returns false when unsure.
bool canMergeIntoContainer(
  InstanceCreationExpression outer,
  InstanceCreationExpression inner,
) {
  // A Container has one key; an inner key would be lost, changing element
  // identity (and breaking GlobalKey lookups).
  if (_argument(inner, 'key') != null) return false;

  final List<_Slot> outerSlots = _slotsFor(outer);
  final List<_Slot> innerSlots = _slotsFor(inner);
  final bool fits = outerSlots.any(
    (_Slot o) => innerSlots.any((_Slot i) => _canNest(o, i)),
  );
  if (!fits) return false;

  // With no child and non-tight constraints, Container inserts an expanding
  // LimitedBox that the original pair does not have. Only a SizedBox fixing
  // both dimensions suppresses it.
  if (_hasDefiniteChild(inner)) return true;
  return _isTightSizedBox(outer) || _isTightSizedBox(inner);
}

/// Whether a layer in slot [outer] may directly wrap one in slot [inner].
bool _canNest(_Slot outer, _Slot inner) {
  // Container asserts that `color` and `decoration` are never both supplied.
  if (outer == _Slot.decoration && inner == _Slot.color) return false;
  return outer.index < inner.index;
}

/// Container slots that reproduce [node] exactly; empty when none does.
List<_Slot> _slotsFor(InstanceCreationExpression node) {
  final String? type = node.constructorName.type.element?.name;
  final String? named = node.constructorName.name?.name;

  // SizedBox is the only widget here whose named constructors are all plain
  // tight constraints, so each maps to `constraints`.
  if (type == 'SizedBox') {
    const Set<String?> known = {null, 'expand', 'shrink', 'square', 'fromSize'};
    return known.contains(named) ? const [_Slot.constraints] : const [];
  }
  // An unrecognized named constructor has unknown semantics.
  if (named != null) return const [];

  return switch (type) {
    // Padding is a bare inset, so it can serve on either side of the box.
    'Padding' => const [_Slot.margin, _Slot.padding],
    'DecoratedBox' => _decorationSlots(node),
    // Older and newer SDKs differ on Container.isAntiAlias, so stay silent.
    'ColoredBox' =>
      _argument(node, 'isAntiAlias') == null ? const [_Slot.color] : const [],
    // Container.alignment has no equivalent for the size factors.
    'Align' || 'Center' =>
      _argument(node, 'widthFactor') == null &&
              _argument(node, 'heightFactor') == null
          ? const [_Slot.alignment]
          : const [],
    _ => const [],
  };
}

/// Slot for a `DecoratedBox`, which depends on its `position` and decoration.
List<_Slot> _decorationSlots(InstanceCreationExpression node) {
  final Expression? position = _argument(node, 'position');
  if (position != null) {
    // A computed or shorthand position cannot be classified.
    if (position is! PrefixedIdentifier ||
        position.prefix.name != 'DecorationPosition') {
      return const [];
    }
    // Foreground decorations never add padding, so any decoration is safe.
    if (position.identifier.name == 'foreground') {
      return const [_Slot.foregroundDecoration];
    }
    if (position.identifier.name != 'background') return const [];
  }
  // Container insets its child by `decoration.padding` (e.g. border width),
  // which DecoratedBox does not do.
  return _isPaddingFree(_argument(node, 'decoration'))
      ? const [_Slot.decoration]
      : const [];
}

/// True only for an inline `BoxDecoration(...)` without a border. Variables and
/// other decoration types may carry padding that cannot be seen here.
bool _isPaddingFree(Expression? decoration) {
  if (decoration is! InstanceCreationExpression) return false;
  final ConstructorName constructor = decoration.constructorName;
  return constructor.type.element?.name == 'BoxDecoration' &&
      constructor.name == null &&
      _argument(decoration, 'border') == null;
}

/// Whether [node] has a `child` that cannot evaluate to null.
bool _hasDefiniteChild(InstanceCreationExpression node) {
  final Expression? child = _argument(node, 'child');
  return child != null && _isDefinitelyNonNull(child);
}

/// Rejects the null literal and nullable or dynamic static types.
bool _isDefinitelyNonNull(Expression expression) {
  if (expression is NullLiteral) return false;
  final DartType? type = expression.staticType;
  if (type is DynamicType) return false;
  return type?.nullabilitySuffix != NullabilitySuffix.question;
}

/// Whether [node] is a `SizedBox` that fixes both width and height, making the
/// resulting `Container.constraints` tight.
bool _isTightSizedBox(InstanceCreationExpression node) {
  if (node.constructorName.type.element?.name != 'SizedBox') return false;
  bool isSet(String name) {
    final Expression? value = _argument(node, name);
    return value != null && _isDefinitelyNonNull(value);
  }

  return switch (node.constructorName.name?.name) {
    null => isSet('width') && isSet('height'),
    // Both are constant tight constraints (infinite and zero respectively).
    'expand' || 'shrink' => true,
    'square' => isSet('dimension'),
    // `fromSize` takes a nullable Size whose value is not inspected.
    _ => false,
  };
}

/// The expression passed as the named argument [name], if present.
Expression? _argument(InstanceCreationExpression node, String name) {
  for (final Argument arg in node.argumentList.arguments) {
    if (arg is NamedArgument && arg.name.lexeme == name) {
      return arg.argumentExpression;
    }
  }
  return null;
}
