/// Proof that a `.length` comparison checks a size the library itself fixed,
/// for `avoid_assert_in_production`.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

import 'same_unit_declaration_utils.dart';

/// Whether [condition] compares a constant with the length of a list that is
/// built by a list literal in this file and can never change length: a const
/// list, or one that no code in this file resizes or hands out. Such an assert
/// restates a developer invariant; no runtime input can change the outcome.
/// Parameters and values from other files are never accepted.
bool comparesLibraryFixedLength(Expression condition) {
  final Expression expr = condition.unParenthesized;
  if (expr is! BinaryExpression) return false;
  const Set<TokenType> comparisons = <TokenType>{
    TokenType.EQ_EQ,
    TokenType.BANG_EQ,
    TokenType.LT,
    TokenType.LT_EQ,
    TokenType.GT,
    TokenType.GT_EQ,
  };
  if (!comparisons.contains(expr.operator.type)) return false;
  // The constant may be written on either side.
  return (_isFixedLength(expr.leftOperand) && _isConstant(expr.rightOperand)) ||
      (_isFixedLength(expr.rightOperand) && _isConstant(expr.leftOperand));
}

/// An integer literal or a read of a `const` variable.
bool _isConstant(Expression expr) {
  final Expression value = expr.unParenthesized;
  if (value is IntegerLiteral) return true;
  if (value is! SimpleIdentifier) return false;
  final Element? element = value.element;
  if (element is LocalVariableElement) return element.isConst;
  return element is GetterElement && element.variable.isConst;
}

/// Whether [expr] is `x.length` where `x` is a fixed-shape list.
bool _isFixedLength(Expression expr) {
  final Expression read = expr.unParenthesized;
  if (read is! PrefixedIdentifier || read.identifier.name != 'length') {
    return false;
  }
  final Element? element = read.prefix.element;
  Element? variable;
  if (element is LocalVariableElement && (element.isFinal || element.isConst)) {
    variable = element;
  } else if (element is GetterElement) {
    final Element stored = element.variable;
    // A public field can be read and filled by other files, so only constants
    // and private finals are trusted.
    final bool private = stored.name?.startsWith('_') ?? false;
    if (element.variable.isConst || (element.variable.isFinal && private)) {
      variable = stored.baseElement;
    }
  }
  if (variable == null) return false;
  final Expression? source = sameUnitVariable(read, variable)?.initializer;
  if (source == null || !_isFixedList(source)) return false;
  // Bug fix: a `final` list built from a literal is still growable, so
  // `final _q = <String>[]; ... _q.add(s); assert(_q.length <= 10);` checks
  // runtime input, not a developer invariant. Only a const (unmodifiable)
  // list, or one this file provably never resizes or hands out, qualifies.
  return _isConstVariable(variable) ||
      _isConstList(source) ||
      _isNeverResized(read, variable);
}

/// Whether [variable] is declared `const`, which makes its list unmodifiable.
bool _isConstVariable(Element variable) =>
    (variable is LocalVariableElement && variable.isConst) ||
    (variable is PropertyInducingElement && variable.isConst);

/// Whether [source] is a `const [...]` literal (explicit or inferred), whose
/// list throws on any attempt to change its length.
bool _isConstList(Expression source) {
  final Expression value = source.unParenthesized;
  return value is ListLiteral && value.isConst;
}

/// Methods that never change a list's length. Anything else called on the
/// list (`add`, `clear`, `cast` returning a writable view, an extension
/// method) may resize it.
const Set<String> _lengthPreservingCalls = <String>{
  'any',
  'contains',
  'elementAt',
  'every',
  'expand',
  'fillRange',
  'firstWhere',
  'fold',
  'followedBy',
  'forEach',
  'getRange',
  'indexOf',
  'indexWhere',
  'join',
  'lastIndexOf',
  'lastIndexWhere',
  'lastWhere',
  'map',
  'reduce',
  'setAll',
  'setRange',
  'shuffle',
  'singleWhere',
  'skip',
  'skipWhile',
  'sort',
  'sublist',
  'take',
  'takeWhile',
  'toList',
  'toSet',
  'toString',
  'where',
  'whereType',
};

/// Whether every reference to [variable] in this compilation unit leaves the
/// list's length alone and keeps the list inside this file's code.
///
/// A reference passed as an argument, assigned elsewhere, returned or
/// cascaded is treated as resizing: the receiving code is not inspected.
bool _isNeverResized(AstNode from, Element variable) {
  final _ResizeFinder finder = _ResizeFinder(variable);
  from.root.accept(finder);
  return !finder.mayResize;
}

/// Flags any reference to [variable] that may change the list's length.
class _ResizeFinder extends RecursiveAstVisitor<void> {
  _ResizeFinder(this.variable);

  final Element variable;
  bool mayResize = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_refersTo(node) && !_isLengthPreservingUse(node)) mayResize = true;
    super.visitSimpleIdentifier(node);
  }

  /// Whether [node] reads [variable]: a local directly, a field through its
  /// getter.
  bool _refersTo(SimpleIdentifier node) {
    final Element? element = node.element;
    if (element == null) return false;
    if (element == variable) return true;
    return element is GetterElement && element.variable.baseElement == variable;
  }

  /// Whether the reference [id] only reads the list in place.
  static bool _isLengthPreservingUse(SimpleIdentifier id) {
    // `this._q` / `other._q`: the whole access is the reference.
    Expression ref = id;
    final AstNode? holder = id.parent;
    if ((holder is PropertyAccess && identical(holder.propertyName, id)) ||
        (holder is PrefixedIdentifier && identical(holder.identifier, id))) {
      ref = holder as Expression;
    }
    final AstNode? use = ref.parent;
    if (use is MethodInvocation && identical(use.target, ref)) {
      return _lengthPreservingCalls.contains(use.methodName.name);
    }
    // Element writes (`_q[0] = x`) keep the length.
    if (use is IndexExpression && identical(use.target, ref)) return true;
    if (use is ForEachParts && identical(use.iterable, ref)) return true;
    if (use is InterpolationExpression) return true;
    final String? property = switch (use) {
      PrefixedIdentifier() when identical(use.prefix, ref) =>
        use.identifier.name,
      PropertyAccess() when identical(use.target, ref) => use.propertyName.name,
      _ => null,
    };
    if (property == null) return false;
    // Bug fix: every `_q.name` was accepted, so a method tear-off such as
    // `reg(_q.add)` or `onReset = _q.clear` handed a resizing method to code
    // this file cannot see. Only known read-only properties are harmless.
    if (!_readOnlyProperties.contains(property)) return false;
    // `_q.length = 0` (or `_q.length++`) resizes through the property.
    return property != 'length' || !_isWritten(use!);
  }

  /// List properties that read the list without resizing it or exposing a
  /// method. `length` is listed because a READ is harmless; a write is
  /// rejected separately above.
  static const Set<String> _readOnlyProperties = <String>{
    'first',
    'hashCode',
    'isEmpty',
    'isNotEmpty',
    'iterator',
    'last',
    'length',
    'reversed',
    'runtimeType',
    'single',
  };

  /// Whether [node] is the target of an assignment or `++` / `--`.
  static bool _isWritten(AstNode node) {
    final AstNode? parent = node.parent;
    if (parent is AssignmentExpression) {
      return identical(parent.leftHandSide, node);
    }
    return (parent is PrefixExpression &&
            parent.operator.type.isIncrementOperator) ||
        (parent is PostfixExpression &&
            parent.operator.type.isIncrementOperator);
  }
}

/// A plain list literal, or a call to a private or local function in this
/// file that only returns plain list literals.
bool _isFixedList(Expression source) {
  final Expression value = source.unParenthesized;
  if (value is ListLiteral) return _isPlainList(value);
  if (value is! MethodInvocation) return false;
  final Element? target = value.methodName.element;
  // A public method can be overridden by another library.
  if (target is! LocalFunctionElement &&
      !(target?.name?.startsWith('_') ?? false)) {
    return false;
  }
  final FunctionBody? body = sameUnitBodyOf(value);
  if (body == null || body.isAsynchronous || body.isGenerator) return false;
  final List<Expression> results = returnedExpressions(body);
  return results.isNotEmpty &&
      results.every((Expression r) {
        final Expression result = r.unParenthesized;
        return result is ListLiteral && _isPlainList(result);
      });
}

/// Whether every element is an ordinary expression: spreads, `if`, `for` and
/// null-aware elements make the length depend on runtime data.
bool _isPlainList(ListLiteral list) =>
    list.elements.every((CollectionElement e) => e is Expression);
