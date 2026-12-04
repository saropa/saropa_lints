/// Canonical table of compound (context-aware) Flutter performance patterns —
/// an expensive widget made costly by a parent that re-runs it every frame or
/// every scrolled item.
///
/// This is the SINGLE SOURCE OF TRUTH shared by two consumers, so the knowledge
/// "Opacity inside AnimatedBuilder is bad" lives in exactly one place:
/// - the lint rules in `compound_performance_rules.dart` report these as
///   editor diagnostics (one rule per widget/parent grouping);
/// - the Project Health `perf_gravity.dart` scanner sums [CompoundPerfPattern.weight]
///   per feature into a dashboard "gravity" score.
///
/// The two consumers differ only in what they do with a match (diagnose vs.
/// score); the detection facts — which widgets, which parents, the AST walk —
/// are defined here once.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Scrollable widgets that lazily build/scroll their children, so any per-child
/// offscreen-layer or filter cost recurs on every visible item as it scrolls.
const Set<String> kScrollableWidgets = <String>{
  'ListView',
  'GridView',
  'CustomScrollView',
  'PageView',
};

/// Widgets that rebuild their `builder` subtree on every animation frame or
/// notification. Used by compound-performance rules (costly widget inside
/// rebuilder) and `avoid_gradient_in_build` (exempt gradient construction
/// inside these closures).
const Set<String> kAnimatedRebuilders = <String>{
  'AnimatedBuilder',
  'ListenableBuilder',
  'TweenAnimationBuilder',
  'ValueListenableBuilder',
};

/// One "expensive widget inside a costly parent" pattern plus its gravity weight.
///
/// [weight] is a relative severity used only for the dashboard gravity score; it
/// is NOT a frame-time measurement. Higher = worse. The lint rules ignore the
/// weight (a diagnostic is binary) and use only [widget] / [parents].
class CompoundPerfPattern {
  const CompoundPerfPattern({
    required this.widget,
    required this.parents,
    required this.weight,
  });

  /// Type name of the costly child widget (e.g. `Opacity`).
  final String widget;

  /// Ancestor widget types that make [widget] a per-frame / per-item hazard.
  final Set<String> parents;

  /// Relative severity (dashboard scoring only). See class doc.
  final int weight;
}

/// The canonical pattern set, ordered worst-first so a first-match scan attributes
/// the heaviest applicable weight when a widget could match more than one parent.
const List<CompoundPerfPattern> kCompoundPerfPatterns = <CompoundPerfPattern>[
  CompoundPerfPattern(
    widget: 'BackdropFilter',
    parents: kScrollableWidgets,
    weight: 100,
  ),
  CompoundPerfPattern(
    widget: 'ShaderMask',
    parents: kScrollableWidgets,
    weight: 87,
  ),
  CompoundPerfPattern(
    widget: 'ImageFiltered',
    parents: kScrollableWidgets,
    weight: 87,
  ),
  CompoundPerfPattern(
    widget: 'ClipPath',
    parents: kAnimatedRebuilders,
    weight: 62,
  ),
  CompoundPerfPattern(
    widget: 'Opacity',
    parents: kAnimatedRebuilders,
    weight: 50,
  ),
  CompoundPerfPattern(
    widget: 'Opacity',
    parents: kScrollableWidgets,
    weight: 50,
  ),
  CompoundPerfPattern(
    widget: 'ColorFiltered',
    parents: kScrollableWidgets,
    weight: 50,
  ),
];

/// Simple type name of a widget construction, resolving the element name when
/// available (IDE / `dart analyze`) and falling back to the syntactic identifier
/// when the tree is unresolved (`parseString` — the scan and health CLIs). Without
/// the fallback the detectors would silently no-op under those CLIs.
String? widgetConstructionName(InstanceCreationExpression node) =>
    node.constructorName.type.element?.name ??
    node.constructorName.type.name.lexeme;

/// Walks ancestors of [node] for a widget whose type is in [parentTypes];
/// returns the matched type name, or null if none is found.
///
/// Handles both AST forms a parent widget takes: an [InstanceCreationExpression]
/// (`ListView(...)`, named constructors like `ListView.builder(...)` in resolved
/// trees) and a target-less [MethodInvocation] (the same calls in an unresolved
/// tree). Checking both makes detection identical in the IDE and the CLIs.
String? enclosingWidgetOfType(AstNode node, Set<String> parentTypes) {
  AstNode? current = node.parent;
  while (current != null) {
    if (current is InstanceCreationExpression) {
      final String? name = widgetConstructionName(current);
      if (name != null && parentTypes.contains(name)) {
        return name;
      }
    } else if (current is MethodInvocation) {
      final Expression? target = current.target;
      // `ListView.builder(...)` — the scrollable is the target identifier.
      if (target is SimpleIdentifier && parentTypes.contains(target.name)) {
        return target.name;
      }
      // `ListView(...)` parsed without resolution — the method name is the type.
      if (parentTypes.contains(current.methodName.name)) {
        return current.methodName.name;
      }
    }
    current = current.parent;
  }
  return null;
}

/// True when the `ClipPath` construction [node] is a reveal transition: inside
/// an `AnimatedBuilder`/`ListenableBuilder`, its `clipper` reads that
/// animation's `.value` AND the clip is removed once the animation completes
/// (a completion-guarded branch, or `clipBehavior` switching to `Clip.none`).
/// Both halves are required: a clip that merely follows the value, or a fixed
/// clip that is dropped late, still pays the cost this pattern describes.
bool isTransientRevealClip(AstNode node) {
  final ArgumentList? args = _argumentsOf(node);
  if (args == null) return false;
  final Expression? clipper = _namedArgument(args, 'clipper');
  if (clipper == null) return false;
  final String? animation = _enclosingAnimation(node);
  if (animation == null) return false;
  final _ValueReadFinder finder = _ValueReadFinder(animation);
  clipper.accept(finder);
  if (!finder.found) return false;
  return _dropsClipBehavior(args, animation) ||
      _isBuiltOnlyWhileRunning(node, animation);
}

/// Argument list of a widget construction in either AST form.
ArgumentList? _argumentsOf(AstNode node) => switch (node) {
  InstanceCreationExpression() => node.argumentList,
  MethodInvocation() => node.argumentList,
  _ => null,
};

/// Value of the argument labeled [name], or null.
Expression? _namedArgument(ArgumentList args, String name) {
  for (final Argument argument in args.arguments) {
    if (argument is NamedArgument && argument.name.lexeme == name) {
      return argument.argumentExpression;
    }
  }
  return null;
}

/// Source of the `animation:`/`listenable:` of the nearest enclosing builder.
String? _enclosingAnimation(AstNode node) {
  AstNode? current = node.parent;
  while (current != null) {
    final ArgumentList? args = _argumentsOf(current);
    if (args != null) {
      final Expression? animation =
          _namedArgument(args, 'animation') ??
          _namedArgument(args, 'listenable');
      if (animation != null) return animation.toSource();
    }
    current = current.parent;
  }
  return null;
}

/// True when `clipBehavior` is a conditional yielding `Clip.none` on the
/// completed branch.
bool _dropsClipBehavior(ArgumentList args, String animation) {
  final Expression? behavior = _namedArgument(args, 'clipBehavior');
  if (behavior is! ConditionalExpression) return false;
  final bool? completed = _meansCompleted(behavior.condition, animation);
  if (completed == null) return false;
  final Expression done = completed
      ? behavior.thenExpression
      : behavior.elseExpression;
  return done.toSource() == 'Clip.none';
}

/// True when [node] sits on the not-completed side of a completion test:
/// `done ? child : ClipPath(...)`, an `if` element or statement, or code after
/// `if (done) return ...;`.
bool _isBuiltOnlyWhileRunning(AstNode node, String animation) {
  AstNode child = node;
  AstNode? current = node.parent;
  while (current != null) {
    if (current is ConditionalExpression) {
      if (_isRunningBranch(
        current.condition,
        animation,
        child,
        whenTrue: current.thenExpression,
        whenFalse: current.elseExpression,
      )) {
        return true;
      }
    } else if (current is IfStatement) {
      if (_isRunningBranch(
        current.expression,
        animation,
        child,
        whenTrue: current.thenStatement,
        whenFalse: current.elseStatement,
      )) {
        return true;
      }
    } else if (current is IfElement) {
      if (_isRunningBranch(
        current.expression,
        animation,
        child,
        whenTrue: current.thenElement,
        whenFalse: current.elseElement,
      )) {
        return true;
      }
    } else if (current is Block &&
        _returnedWhenDone(current, child, animation)) {
      return true;
    }
    child = current;
    current = current.parent;
  }
  return false;
}

/// True when [child] is the branch of [condition] taken while still running.
bool _isRunningBranch(
  Expression condition,
  String animation,
  AstNode child, {
  required AstNode whenTrue,
  required AstNode? whenFalse,
}) {
  final bool? completed = _meansCompleted(condition, animation);
  if (completed == null) return false;
  return child == (completed ? whenFalse : whenTrue);
}

/// True when an `if (done) return ...;` precedes [child] in [block].
bool _returnedWhenDone(Block block, AstNode child, String animation) {
  for (final Statement statement in block.statements) {
    if (statement == child) return false;
    if (statement is IfStatement &&
        _meansCompleted(statement.expression, animation) == true &&
        _returns(statement.thenStatement)) {
      return true;
    }
  }
  return false;
}

/// True when [statement] is, or ends with, a `return`.
bool _returns(Statement statement) =>
    statement is ReturnStatement ||
    (statement is Block &&
        statement.statements.isNotEmpty &&
        statement.statements.last is ReturnStatement);

/// Interprets [condition] as a completion test of [animation]: true when a
/// true condition means completed, false when it means still running, null
/// when it is not such a test. Follows a local `final isDone = ...;`.
bool? _meansCompleted(Expression condition, String animation) {
  final Expression expr = condition.unParenthesized;
  if (expr is PrefixExpression && expr.operator.lexeme == '!') {
    final bool? inner = _meansCompleted(expr.operand, animation);
    return inner == null ? null : !inner;
  }
  if (expr.toSource() == '$animation.isCompleted') return true;
  if (expr is BinaryExpression) {
    final Set<String> sides = <String>{
      expr.leftOperand.toSource(),
      expr.rightOperand.toSource(),
    };
    if (!sides.contains('$animation.status') ||
        !sides.contains('AnimationStatus.completed')) {
      return null;
    }
    return switch (expr.operator.lexeme) {
      '==' => true,
      '!=' => false,
      _ => null,
    };
  }
  if (expr is! SimpleIdentifier) return null;
  final Expression? initializer = _finalLocalInitializer(expr);
  return initializer == null ? null : _meansCompleted(initializer, animation);
}

/// Initializer of the `final` local [use] names, searching enclosing blocks.
/// A reassignable flag cannot be trusted to still hold its initial test.
Expression? _finalLocalInitializer(SimpleIdentifier use) {
  AstNode? scope = use.parent;
  while (scope != null) {
    if (scope is Block) {
      for (final Statement statement in scope.statements) {
        if (statement is! VariableDeclarationStatement) continue;
        if (!statement.variables.isFinal) continue;
        for (final VariableDeclaration v in statement.variables.variables) {
          if (v.name.lexeme == use.name) return v.initializer;
        }
      }
    }
    scope = scope.parent;
  }
  return null;
}

/// Finds `<animation>.value` in a subtree.
class _ValueReadFinder extends RecursiveAstVisitor<void> {
  _ValueReadFinder(this.animation);

  final String animation;
  bool found = false;

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (node.toSource() == '$animation.value') found = true;
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (node.toSource() == '$animation.value') found = true;
    super.visitPropertyAccess(node);
  }
}
