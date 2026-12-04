// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Firebase and database lint rules for Flutter applications.
///
/// These rules help identify common Firebase/Firestore issues including
/// unbounded queries, missing limits, and improper database usage patterns.
library;

import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../firebase_rule_utils.dart';
import '../../fixes/packages/firebase/remove_fcm_topics_prefix_fix.dart';
import '../../fixes/packages/firebase/use_field_value_increment_fix.dart';
import '../../guarded_caller_utils.dart';
import '../../saropa_lint_rule.dart';

/// Warns when Firestore query doesn't have a limit.
///
/// Since: v1.5.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: firestore_query_limit, no_unbounded_query
///
/// Firestore queries without limits can return unbounded amounts of data,
/// causing performance issues and high costs. Always limit query results.
///
/// **BAD:**
/// ```dart
/// final snapshot = await FirebaseFirestore.instance
///     .collection('users')
///     .get(); // Could return millions of documents!
/// ```
///
/// **GOOD:**
/// ```dart
/// final snapshot = await FirebaseFirestore.instance
///     .collection('users')
///     .limit(100)
///     .get();
/// ```
class AvoidFirestoreUnboundedQueryRule extends SaropaLintRule {
  AvoidFirestoreUnboundedQueryRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_firestore_unbounded_query',
    '[avoid_firestore_unbounded_query] Firestore query without limit() returns unbounded data from the entire collection. This triggers excessive bandwidth consumption, inflated Firestore read costs, slow UI rendering, and out-of-memory crashes on low-end devices when the collection grows large. {v3}',
    correctionMessage:
        'Add .limit(n) to cap the number of documents returned and prevent unbounded queries. Unbounded reads can result in high bills, slow apps, and out-of-memory errors.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// True when `.get` / `.snapshots` on a collection chain has no `limit` / doc.
  static bool isUnboundedCollectionTerminal(MethodInvocation node) {
    final String methodName = node.methodName.name;
    if (methodName != 'get' && methodName != 'snapshots') return false;

    bool hasCollection = false;
    bool hasLimit = false;
    bool hasDoc = false;

    Expression? current = node.target;
    while (current is MethodInvocation) {
      final MethodInvocation methodCall = current;
      final String name = methodCall.methodName.name;

      if (name == 'collection' || name == 'collectionGroup') {
        hasCollection = true;
      }
      if (name == 'limit' || name == 'limitToLast') {
        hasLimit = true;
      }
      if (name == 'doc') {
        hasDoc = true;
      }

      current = methodCall.target;
    }

    return hasCollection && !hasLimit && !hasDoc;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (!isUnboundedCollectionTerminal(node)) return;
      reporter.atNode(node.methodName, code);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _AvoidFirestoreUnboundedQueryFix(context: context),
  ];
}

/// Inserts [.limit(100)] before terminal [.get] / [.snapshots] on collection queries.
class _AvoidFirestoreUnboundedQueryFix extends SaropaFixProducer {
  _AvoidFirestoreUnboundedQueryFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.avoidFirestoreUnboundedQuery',
    80,
    "Insert '.limit(100)' before '.get' / '.snapshots'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    MethodInvocation? terminal;
    if (node is MethodInvocation) {
      terminal = node;
    } else if (node is SimpleIdentifier) {
      final parent = node.parent;
      if (parent is MethodInvocation && parent.methodName == node) {
        terminal = parent;
      }
    }
    if (terminal == null) return;
    if (!AvoidFirestoreUnboundedQueryRule.isUnboundedCollectionTerminal(
      terminal,
    )) {
      return;
    }

    final insertAt = terminal.methodName.offset;
    await builder.addDartFileEdit(file, (b) {
      b.addInsertion(insertAt, (eb) {
        eb.write('limit(100).');
      });
    });
  }
}

/// Warns when database operations are performed directly in widget build.
///
/// Since: v1.5.0 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: no_database_in_build, cache_database_query, avoid_firestore_in_widget_build
///
/// Database operations in build() cause queries on every rebuild, leading
/// to performance issues and unnecessary reads/costs. Use state management
/// or move queries to initState/dedicated methods.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return FutureBuilder(
///     future: db.collection('users').get(), // Query on every rebuild!
///     builder: ...,
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// late Future<QuerySnapshot> _usersFuture;
///
/// @override
/// void initState() {
///   super.initState();
///   _usersFuture = db.collection('users').limit(100).get();
/// }
///
/// Widget build(BuildContext context) {
///   return FutureBuilder(
///     future: _usersFuture,
///     builder: ...,
///   );
/// }
/// ```
class AvoidDatabaseInBuildRule extends SaropaLintRule {
  AvoidDatabaseInBuildRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_database_in_build',
    '[avoid_database_in_build] Running database queries inside build() causes the query to execute on every rebuild, leading to repeated database hits, slow UI, increased backend load, and degraded app performance. This can also cause inconsistent data, race conditions, and higher costs for cloud databases. {v4}',
    correctionMessage:
        'Move database queries to initState(), use cached futures, or employ state management solutions to avoid repeated queries. Document query logic to ensure efficient and predictable data access.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      // Check for database operations in FutureBuilder/StreamBuilder
      node.body.visitChildren(_DatabaseInBuildVisitor(reporter, code));
    });
  }
}

class _DatabaseInBuildVisitor extends RecursiveAstVisitor<void> {
  _DatabaseInBuildVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  bool _isInFutureOrStreamBuilder = false;

  static const Set<String> _databasePatterns = <String>{
    'collection',
    'collectionGroup',
    'rawQuery',
    'query',
    'database',
    'firestore',
  };
  static final List<RegExp> _databasePatternRegexps = _databasePatterns
      .map((p) => RegExp('\\b${RegExp.escape(p)}\\b'))
      .toList();

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String? name = node.constructorName.type.element?.name;
    if (name == 'FutureBuilder' || name == 'StreamBuilder') {
      _isInFutureOrStreamBuilder = true;
      super.visitInstanceCreationExpression(node);
      _isInFutureOrStreamBuilder = false;
      return;
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (!_isInFutureOrStreamBuilder) {
      super.visitMethodInvocation(node);
      return;
    }

    // Check if this looks like a database query
    final String methodName = node.methodName.name;
    final Expression? target = node.target;

    if (target != null) {
      final String targetSource = target.toSource().toLowerCase();
      final bool looksLikeDatabase = _databasePatternRegexps.any(
        (re) => re.hasMatch(targetSource),
      );

      if (looksLikeDatabase &&
          (methodName == 'get' || methodName == 'snapshots')) {
        reporter.atNode(node);
      }
    }

    super.visitMethodInvocation(node);
  }
}

/// Warns when flutter_secure_storage is used in web builds.
///
/// Since: v1.5.0 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: no_secure_storage_web, web_storage_insecure
///
/// flutter_secure_storage uses localStorage on web, which is not secure.
/// Sensitive data on web should use different approaches like encrypted
/// cookies with HttpOnly flag or server-side storage.
///
/// **BAD:**
/// ```dart
/// // On web platform:
/// final storage = FlutterSecureStorage();
/// await storage.write(key: 'token', value: token); // Uses localStorage!
/// ```
///
/// **GOOD:**
/// ```dart
/// // Check platform and use appropriate storage
/// if (kIsWeb) {
///   // Use encrypted cookies or server-side storage
/// } else {
///   final storage = FlutterSecureStorage();
///   await storage.write(key: 'token', value: token);
/// }
/// ```
class AvoidSecureStorageOnWebRule extends SaropaLintRule {
  AvoidSecureStorageOnWebRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_secure_storage_on_web',
    '[avoid_secure_storage_on_web] flutter_secure_storage uses localStorage on web, which is not secure. Sensitive data stored in localStorage may be exposed to attackers, browser extensions, or other scripts, violating user privacy and security requirements. This can lead to credential theft, data breaches, and app store rejection. {v4}',
    correctionMessage:
        'Check kIsWeb and use an alternative secure storage solution for web platforms, such as IndexedDB or encrypted cookies. Document platform-specific storage logic to ensure data security.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Web gate runs inside the visitor — [context.filePath] is not reliable
    // at [registerNodeProcessors] time (often empty until a unit is active).
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      // PERF: constructor-name check first — it rejects virtually every
      // instance creation for free, so the web-support gate (project-root
      // resolution) runs only on actual FlutterSecureStorage constructions
      // instead of all 1.4k creations seen on the baseline scan.
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'FlutterSecureStorage') return;

      if (!ProjectContext.hasWebSupport(context.filePath)) return;

      // Check if there's a kIsWeb check in the surrounding context
      AstNode? current = node.parent;
      bool hasWebCheck = false;

      while (current != null) {
        if (current is IfStatement) {
          final String condition = current.expression.toSource();
          if (condition.contains('kIsWeb') ||
              condition.contains('Platform.') ||
              condition.contains('defaultTargetPlatform')) {
            hasWebCheck = true;
            break;
          }
        }
        if (current is ConditionalExpression) {
          final String condition = current.condition.toSource();
          if (condition.contains('kIsWeb') || condition.contains('Platform.')) {
            hasWebCheck = true;
            break;
          }
        }
        current = current.parent;
      }

      if (!hasWebCheck) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when Firebase services are used before initialization.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: firebase_init_first, no_firebase_before_init
///
/// Firebase.initializeApp() must complete before accessing any Firebase
/// service. Without it, all provider access throws errors.
///
/// **BAD:**
/// ```dart
/// void main() {
///   runApp(MyApp());
/// }
///
/// class MyApp extends StatelessWidget {
///   Widget build(context) {
///     // Crashes! Firebase not initialized
///     return StreamBuilder(
///       stream: FirebaseFirestore.instance.collection('users').snapshots(),
///       ...
///     );
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void main() async {
///   WidgetsFlutterBinding.ensureInitialized();
///   await Firebase.initializeApp();
///   runApp(MyApp());
/// }
/// ```
class RequireFirebaseInitBeforeUseRule extends SaropaLintRule {
  RequireFirebaseInitBeforeUseRule() : super(code: _code);

  /// Each occurrence is a serious issue that should be fixed immediately.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_firebase_init_before_use',
    '[require_firebase_init_before_use] Firebase services crash if accessed '
        'before initializeApp() completes. App fails on startup. {v2}',
    correctionMessage:
        'Ensure Firebase.initializeApp() completes in main() before runApp().',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Firebase service access patterns
  static const Set<String> _firebaseServices = <String>{
    'FirebaseFirestore',
    'FirebaseAuth',
    'FirebaseStorage',
    'FirebaseMessaging',
    'FirebaseAnalytics',
    'FirebaseCrashlytics',
    'FirebaseRemoteConfig',
    'FirebaseDynamicLinks',
    'FirebaseDatabase',
    'FirebaseFunctions',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check main() function for Firebase usage without initialization
    context.addFunctionDeclaration((FunctionDeclaration node) {
      if (node.name.lexeme != 'main') return;

      final String mainSource = node.toSource();

      // Skip if main initializes Firebase. We match `initializeApp` broadly
      // (not only the `Firebase.initializeApp` form) so qualified, aliased,
      // or partially-wrapped calls all count as initialization.
      if (mainSource.contains('initializeApp')) return;

      // Skip if main delegates startup to a helper that very likely performs
      // initialization. Cross-function init (a `bootstrap()` / `setup*()` /
      // `configure*()` wrapper that calls Firebase.initializeApp) is common
      // and invisible to this file-local check; firing through it would be a
      // false positive, so when main awaits any such call we stay silent.
      if (RegExp(
        r'\b(?:bootstrap|setup|configure|init)\w*\s*\(',
        caseSensitive: false,
      ).hasMatch(mainSource)) {
        return;
      }

      // Check if main uses any Firebase service
      for (final String service in _firebaseServices) {
        if (mainSource.contains('$service.instance') ||
            mainSource.contains('$service(')) {
          reporter.atToken(node.name, code);
          return;
        }
      }
    });
  }
}

/// Warns when database schema changes lack migration support.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: schema_versioning
///
/// Breaking schema changes without migrations corrupt existing user data.
/// Use versioned migrations for schema evolution.
///
/// **BAD:**
/// ```dart
/// @HiveType(typeId: 1)
/// class User {
///   @HiveField(0)
///   String id;
///
///   @HiveField(1)
///   String name;
///
///   @HiveField(2) // Added field - breaks existing data!
///   String email;
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class DatabaseMigrator {
///   static const int currentVersion = 2;
///
///   static Future<void> migrate(int fromVersion) async {
///     if (fromVersion < 2) {
///       await _addEmailField();
///     }
///   }
/// }
/// ```
class RequireDatabaseMigrationRule extends SaropaLintRule {
  RequireDatabaseMigrationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  // Gate to Hive/Isar model files. The annotation checks below already self-gate
  // on `@HiveType`/`@collection`, but this skips unrelated files entirely.
  @override
  Set<String>? get requiredPatterns => const <String>{'hive', 'isar'};

  static const LintCode _code = LintCode(
    'require_database_migration',
    '[require_database_migration] Database models must support versioned migrations to handle schema changes safely. Without migration logic, updates to the schema can break data, cause runtime errors, and result in data loss or corruption. Versioned migrations are required for any persistent storage solution to remain forward-compatible across releases. {v4}',
    correctionMessage:
        'Implement versioned migrations for all database schema changes. Document migration steps and test upgrades to ensure data integrity and smooth user updates.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final String classSource = node.toSource();

      // Check for Hive model patterns
      if (classSource.contains('@HiveType') ||
          classSource.contains('@HiveField')) {
        // Check if project has migration infrastructure
        // (This is a heuristic - real check would need project context)

        // Check for versioning in class or nearby
        if (!classSource.contains('version') &&
            !classSource.contains('Version') &&
            !classSource.contains('migration') &&
            !classSource.contains('Migration') &&
            !classSource.contains('schema') &&
            !classSource.contains('Schema')) {
          // Count HiveFields to estimate complexity
          final int fieldCount = RegExp(
            r'@HiveField\(\d+\)',
          ).allMatches(classSource).length;

          // If many fields, more likely to evolve and need migrations
          if (fieldCount >= 5) {
            reporter.atNode(node);
          }
        }
      }

      // Check for Isar model patterns
      if (classSource.contains('@collection') ||
          classSource.contains('@Collection')) {
        if (!classSource.contains('migration') &&
            !classSource.contains('Migration') &&
            !classSource.contains('schema') &&
            !classSource.contains('version')) {
          final String className = node.nameToken.lexeme;
          if (!className.contains('Migration') &&
              !className.contains('Version')) {
            reporter.atNode(node);
          }
        }
      }
    });
  }
}

/// Warns when frequently queried database fields lack indices.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: index_database_field, add_query_index
///
/// Queries on non-indexed fields are slow. Add indices for fields
/// used in where clauses, especially in large collections.
///
/// **BAD:**
/// ```dart
/// @collection
/// class Product {
///   Id id = Isar.autoIncrement;
///   String category; // Queried but not indexed
///   double price;
/// }
///
/// // Slow query!
/// final products = await isar.products
///     .filter()
///     .categoryEqualTo('electronics')
///     .findAll();
/// ```
///
/// **GOOD:**
/// ```dart
/// @collection
/// class Product {
///   Id id = Isar.autoIncrement;
///
///   @Index()
///   String category;
///
///   @Index()
///   double price;
/// }
/// ```
class RequireDatabaseIndexRule extends SaropaLintRule {
  RequireDatabaseIndexRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  // Gate to embedded-DB files. The query/source heuristics below (`.users`,
  // `.items`, `.products`, `where(`) otherwise match ordinary in-memory
  // collection access in projects that use no database at all.
  @override
  Set<String>? get requiredPatterns => const <String>{
    'isar',
    'realm',
    'objectbox',
  };

  static const LintCode _code = LintCode(
    'require_database_index',
    '[require_database_index] Query on non-indexed field causes full table scan. Queries on non-indexed fields are slow. Add indices for fields used in where clauses, especially in large collections. {v4}',
    correctionMessage:
        'Add @Index() annotation to fields used in queries and filters. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  static final List<RegExp> _queryMethodPatterns = [
    RegExp(r'\bfilter\b'),
    RegExp(r'\bwhere\b'),
    RegExp(r'\bquery\b'),
    RegExp(r'\bfind\b'),
  ];
  static final List<RegExp> _dbSourcePatterns = [
    RegExp(r'\.products\b'),
    RegExp(r'\.users\b'),
    RegExp(r'\.items\b'),
    RegExp(r'\.documents\b'),
    RegExp(r'\bcollection\s*\('),
    RegExp(r'\bisar\.'),
    RegExp(r'\brealm\.'),
  ];
  static final List<RegExp> _filterQueryPatterns = [
    RegExp(r'\bEqualTo\b'),
    RegExp(r'\bGreaterThan\b'),
    RegExp(r'\bLessThan\b'),
    RegExp(r'\bBetween\b'),
    RegExp(r'\bwhere\s*\('),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      final bool hasQueryMethod = _queryMethodPatterns.any(
        (re) => re.hasMatch(methodName),
      );
      if (!hasQueryMethod) return;

      AstNode? current = node.parent;
      bool isDatabaseQuery = false;

      while (current != null) {
        final String source = current.toSource();
        if (_dbSourcePatterns.any((re) => re.hasMatch(source))) {
          isDatabaseQuery = true;
          break;
        }
        if (current is MethodDeclaration) break;
        current = current.parent;
      }

      if (!isDatabaseQuery) return;

      final String nodeSource = node.toSource();
      if (_filterQueryPatterns.any((re) => re.hasMatch(nodeSource))) {
        reporter.atNode(node.methodName, code);
      }
    });
  }
}

/// Warns when multiple database writes are not batched in transactions.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: batch_database_writes, use_transaction
///
/// Individual writes are slower and can leave data inconsistent.
/// Use transactions or batch writes for multiple related changes.
///
/// Uses AST type resolution to distinguish database writes from in-memory
/// collection operations (List.add, Set.add, Map.put, etc.).
///
/// **BAD:**
/// ```dart
/// await box.put('user1', user1);
/// await box.put('user2', user2);
/// await box.put('user3', user3);
/// // Three separate writes - slow and not atomic
/// ```
///
/// **GOOD:**
/// ```dart
/// await isar.writeTxn(() async {
///   await isar.users.putAll([user1, user2, user3]);
/// });
///
/// // Or with Firestore:
/// final batch = firestore.batch();
/// batch.set(ref1, data1);
/// batch.set(ref2, data2);
/// await batch.commit();
/// ```
class PreferTransactionForBatchRule extends SaropaLintRule {
  PreferTransactionForBatchRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_transaction_for_batch',
    '[prefer_transaction_for_batch] Multiple sequential database writes. Use transaction for atomicity. Individual writes are slower and can leave data inconsistent. Use transactions or batch writes for multiple related changes. {v3}',
    correctionMessage:
        'Wrap related writes in a transaction or use batch operations. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      final _DatabaseWriteCounter counter = _DatabaseWriteCounter();
      node.body.accept(counter);
      if (counter.hasTransaction || counter.writeCount < 3) return;

      // Writes on mutually exclusive branches (each ended by return/throw)
      // never run together: count the worst single execution path instead.
      final _Flow flow = _flowOf(_bodyStatements(node.body));
      if (flow.best < 3) return;

      reporter.atNode(node);
    });
  }
}

class _Flow {
  const _Flow(this.best, this.cont);

  /// Max writes along any path, including early exits.
  final int best;

  /// Max writes on paths that fall through to the next statement; -1 if none.
  final int cont;
}

List<Statement> _bodyStatements(FunctionBody body) =>
    body is BlockFunctionBody ? body.block.statements : <Statement>[];

int _countWrites(AstNode? node) {
  if (node == null) return 0;
  final _DatabaseWriteCounter c = _DatabaseWriteCounter();
  node.accept(c);
  return c.writeCount;
}

_Flow _flowOf(List<Statement> statements) {
  int acc = 0;
  int best = 0;
  for (final Statement stmt in statements) {
    if (stmt is ReturnStatement ||
        (stmt is ExpressionStatement && stmt.expression is ThrowExpression)) {
      final int total = acc + _countWrites(stmt);
      return _Flow(total > best ? total : best, -1);
    }
    final List<_Flow> branches = <_Flow>[];
    int pre = 0;
    if (stmt is IfStatement) {
      pre = _countWrites(stmt.expression);
      branches.add(_flowOf(_asList(stmt.thenStatement)));
      branches.add(
        stmt.elseStatement == null
            ? const _Flow(0, 0)
            : _flowOf(_asList(stmt.elseStatement!)),
      );
    } else if (stmt is Block) {
      branches.add(_flowOf(stmt.statements));
    } else if (stmt is TryStatement) {
      final int fin = _countWrites(stmt.finallyBlock);
      pre = fin;
      branches.add(_flowOf(stmt.body.statements));
      for (final CatchClause c in stmt.catchClauses) {
        branches.add(_flowOf(c.body.statements));
      }
    } else {
      acc += _countWrites(stmt);
      if (acc > best) best = acc;
      continue;
    }
    int next = -1;
    for (final _Flow b in branches) {
      if (acc + pre + b.best > best) best = acc + pre + b.best;
      if (b.cont >= 0 && acc + pre + b.cont > next) next = acc + pre + b.cont;
    }
    if (next < 0) return _Flow(best, -1);
    acc = next;
  }
  return _Flow(acc > best ? acc : best, acc);
}

List<Statement> _asList(Statement s) =>
    s is Block ? s.statements : <Statement>[s];

/// Walks a method body's AST to count potential database write operations,
/// skipping known in-memory collection types to avoid false positives.
class _DatabaseWriteCounter extends RecursiveAstVisitor<void> {
  int writeCount = 0;
  bool hasTransaction = false;

  /// Method names that indicate individual write operations.
  static const Set<String> _writeMethodNames = <String>{
    'add',
    'delete',
    'insert',
    'put',
    'set',
    'update',
  };

  /// Method names that indicate batch or transaction usage.
  static const Set<String> _batchMethodNames = <String>{
    'addAll',
    'batch',
    'commit',
    'deleteAll',
    'insertAll',
    'putAll',
    'transaction',
    'updateAll',
    'writeTxn',
  };

  /// Known in-memory collection types where write-like method names
  /// are not database operations.
  static const Set<String> _safeCollectionTypes = <String>{
    'DoubleLinkedQueue',
    'HashMap',
    'HashSet',
    'Iterable',
    'LinkedHashMap',
    'LinkedHashSet',
    'LinkedList',
    'List',
    'ListQueue',
    'Map',
    'Queue',
    'Set',
    'SplayTreeMap',
    'SplayTreeSet',
    'UnmodifiableListView',
    'UnmodifiableMapView',
    // Stream/sink types: `add` pushes an event, it is not a database write.
    'EventSink',
    'IOSink',
    'Sink',
    'StreamController',
    'StreamSink',
    'StringBuffer',
    'StringSink',
    'SynchronousStreamController',
  };

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String name = node.methodName.name;

    if (_batchMethodNames.contains(name)) {
      hasTransaction = true;
    }

    if (_writeMethodNames.contains(name)) {
      _countIfDatabaseTarget(node);
    }

    super.visitMethodInvocation(node);
  }

  void _countIfDatabaseTarget(MethodInvocation node) {
    final Expression? target = node.target;
    if (target == null) return; // Implicit this — unlikely to be a DB call

    final DartType? type = target.staticType;
    if (type == null) return; // Unresolvable type — skip to avoid FP

    final String? elementName = type.element?.name;
    if (elementName == null) return; // dynamic or unresolvable

    if (_safeCollectionTypes.contains(elementName)) return;
    if (type is InterfaceType &&
        type.allSupertypes.any(
          (InterfaceType t) => _safeCollectionTypes.contains(t.element.name),
        )) {
      return;
    }
    writeCount++;
  }
}

/// Warns when Firebase Analytics event name doesn't follow conventions.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: firebase_event_naming, analytics_event_format
///
/// Firebase Analytics has strict naming conventions:
/// - Must start with a letter
/// - Can only contain alphanumeric characters and underscores
/// - Must be 1-40 characters
/// - Cannot start with 'firebase_', 'google_', or 'ga_' (reserved)
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// analytics.logEvent(name: 'User-Clicked-Button'); // Hyphens not allowed
/// analytics.logEvent(name: 'firebase_custom'); // Reserved prefix
/// analytics.logEvent(name: '123_event'); // Must start with letter
/// ```
///
/// #### GOOD:
/// ```dart
/// analytics.logEvent(name: 'user_clicked_button');
/// analytics.logEvent(name: 'purchase_completed');
/// ```
class IncorrectFirebaseEventNameRule extends SaropaLintRule {
  IncorrectFirebaseEventNameRule() : super(code: _code);

  /// Invalid event names are silently dropped — analytics data is lost.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  // Gate to files that reference Firebase. `logEvent(name:)` is also exposed by
  // non-Firebase analytics SDKs (Mixpanel, Segment, Amplitude) whose naming
  // rules differ; without this gate the rule fired at ERROR on their valid
  // calls. Mirrors the other Firebase rules' `requiredPatterns` gate.
  @override
  Set<String>? get requiredPatterns => const <String>{'firebase'};

  static const LintCode _code = LintCode(
    'incorrect_firebase_event_name',
    '[incorrect_firebase_event_name] Invalid event name is silently dropped '
        'by Firebase Analytics. Your analytics data will be incomplete. {v2}',
    correctionMessage:
        'Event names must: start with a letter, contain only alphanumeric '
        'and underscores, be 1-40 chars, and not use reserved prefixes.',
    severity: DiagnosticSeverity.ERROR,
  );

  /// Valid event name pattern
  static final RegExp _validEventName = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]{0,39}$');

  /// Reserved prefixes
  static const List<String> _reservedPrefixes = <String>[
    'firebase_',
    'google_',
    'ga_',
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'logEvent') return;

      // Find the 'name' argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'name') {
          final Expression value = arg.argumentExpression;
          if (value is StringLiteral) {
            final String? eventName = value.stringValue;
            if (eventName != null && !_isValidEventName(eventName)) {
              reporter.atNode(value);
            }
          }
        }
      }
    });
  }

  bool _isValidEventName(String name) {
    // Check reserved prefixes
    for (final String prefix in _reservedPrefixes) {
      if (name.toLowerCase().startsWith(prefix)) {
        return false;
      }
    }

    // Check pattern
    return _validEventName.hasMatch(name);
  }
}

/// Warns when Firebase Analytics parameter name doesn't follow conventions.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: firebase_param_naming, analytics_param_format
///
/// Firebase Analytics parameters have strict naming conventions:
/// - Must start with a letter
/// - Can only contain alphanumeric characters and underscores
/// - Must be 1-40 characters
/// - Cannot start with 'firebase_', 'google_', or 'ga_' (reserved)
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// analytics.logEvent(
///   'purchase',
///   parameters: {
///     'item-id': '123', // Hyphens not allowed
///     'firebase_custom': 'value', // Reserved prefix
///   },
/// );
/// ```
///
/// #### GOOD:
/// ```dart
/// analytics.logEvent(
///   'purchase',
///   parameters: {
///     'item_id': '123',
///     'item_name': 'Widget',
///   },
/// );
/// ```
class IncorrectFirebaseParameterNameRule extends SaropaLintRule {
  IncorrectFirebaseParameterNameRule() : super(code: _code);

  /// Invalid parameter names are silently dropped — analytics data is lost.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'incorrect_firebase_parameter_name',
    '[incorrect_firebase_parameter_name] Invalid parameter names are '
        'silently dropped by Firebase. Event data will be missing fields. {v2}',
    correctionMessage:
        'Parameter names must: start with a letter, contain only alphanumeric '
        'and underscores, be 1-40 chars, and not use reserved prefixes.',
    severity: DiagnosticSeverity.ERROR,
  );

  /// Valid parameter name pattern
  static final RegExp _validParamName = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]{0,39}$');

  /// Reserved prefixes
  static const List<String> _reservedPrefixes = <String>[
    'firebase_',
    'google_',
    'ga_',
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'logEvent') return;

      // Find the 'parameters' argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'parameters') {
          final Expression value = arg.argumentExpression;
          if (value is SetOrMapLiteral) {
            _checkMapLiteral(value, reporter);
          }
        }
      }
    });
  }

  void _checkMapLiteral(
    SetOrMapLiteral mapLiteral,
    SaropaDiagnosticReporter reporter,
  ) {
    for (final CollectionElement element in mapLiteral.elements) {
      if (element is MapLiteralEntry) {
        final Expression key = element.key;
        if (key is StringLiteral) {
          final String? paramName = key.stringValue;
          if (paramName != null && !_isValidParamName(paramName)) {
            reporter.atNode(key);
          }
        }
      }
    }
  }

  bool _isValidParamName(String name) {
    // Check reserved prefixes
    for (final String prefix in _reservedPrefixes) {
      if (name.toLowerCase().startsWith(prefix)) {
        return false;
      }
    }

    // Check pattern
    return _validParamName.hasMatch(name);
  }

  /// When the only issue is hyphens in the key, returns the underscore form.
  static String? hyphenOnlyFix(String name) {
    for (final String prefix in _reservedPrefixes) {
      if (name.toLowerCase().startsWith(prefix)) return null;
    }
    if (!name.contains('-')) return null;
    final fixed = name.replaceAll('-', '_');
    return _validParamName.hasMatch(fixed) ? fixed : null;
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _IncorrectFirebaseParameterNameHyphenFix(context: context),
  ];
}

/// Replaces hyphens with underscores in Analytics parameter map keys when valid.
class _IncorrectFirebaseParameterNameHyphenFix extends SaropaFixProducer {
  _IncorrectFirebaseParameterNameHyphenFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.incorrectFirebaseParameterNameHyphens',
    80,
    "Replace '-' with '_' in parameter name",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node is! SimpleStringLiteral) return;
    final lit = node;
    final replacement = IncorrectFirebaseParameterNameRule.hyphenOnlyFix(
      lit.value,
    );
    if (replacement == null) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(lit.contentsOffset, lit.value.length),
        replacement,
      );
    });
  }
}

/// Warns when multiple individual Firestore writes could be batched.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: firestore_batch_write, batch_firestore_ops
///
/// Multiple individual write operations are slower and more expensive than
/// batch writes. Use WriteBatch for multiple related operations.
///
/// **BAD:**
/// ```dart
/// await doc1.set(data1);
/// await doc2.set(data2);
/// await doc3.set(data3);
/// ```
///
/// **GOOD:**
/// ```dart
/// final batch = FirebaseFirestore.instance.batch();
/// batch.set(doc1, data1);
/// batch.set(doc2, data2);
/// batch.set(doc3, data3);
/// await batch.commit();
/// ```
class PreferFirestoreBatchWriteRule extends SaropaLintRule {
  PreferFirestoreBatchWriteRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static final RegExp _docParen = RegExp(r'\.doc\s*\(');
  static final RegExp _documentReference = RegExp(r'\bDocumentReference\b');
  static final RegExp _firestoreWord = RegExp(r'\bFirestore\b');

  static const LintCode _code = LintCode(
    'prefer_firestore_batch_write',
    '[prefer_firestore_batch_write] Individual writes increase latency and billing costs. Multiple individual write operations are slower and more expensive than batch writes. Use WriteBatch for multiple related operations. {v3}',
    correctionMessage:
        'Use WriteBatch for multiple related write operations. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block node) {
      int firestoreWriteCount = 0;
      MethodInvocation? firstWrite;

      for (final Statement statement in node.statements) {
        if (statement is ExpressionStatement) {
          final Expression expr = statement.expression;
          if (expr is AwaitExpression) {
            final Expression awaited = expr.expression;
            if (awaited is MethodInvocation) {
              final String methodName = awaited.methodName.name;
              if (methodName == 'set' ||
                  methodName == 'update' ||
                  methodName == 'delete') {
                // Check if it's a Firestore operation (word-boundary regex)
                final String source = awaited.toSource();
                if (_docParen.hasMatch(source) ||
                    _documentReference.hasMatch(source) ||
                    _firestoreWord.hasMatch(source)) {
                  firestoreWriteCount++;
                  firstWrite ??= awaited;
                }
              }
            }
          }
        }
      }

      // Report if there are 3 or more consecutive writes
      if (firestoreWriteCount >= 3 && firstWrite != null) {
        reporter.atNode(firstWrite);
      }
    });
  }
}

/// Warns when Firestore operations are performed in widget build method.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: no_firestore_in_build, firestore_query_in_build
///
/// Firestore queries in build() execute on every rebuild, causing performance
/// issues and unnecessary reads. Use StreamBuilder, FutureBuilder, or state
/// management instead.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   final data = FirebaseFirestore.instance.collection('users').get();
///   // ...
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return StreamBuilder<QuerySnapshot>(
///     stream: FirebaseFirestore.instance.collection('users').snapshots(),
///     builder: (context, snapshot) => ...,
///   );
/// }
/// ```
class AvoidFirestoreInWidgetBuildRule extends SaropaLintRule {
  AvoidFirestoreInWidgetBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_firestore_in_widget_build',
    '[avoid_firestore_in_widget_build] Performing Firestore operations (get, collection, doc) inside build() causes the query to run on every rebuild, leading to excessive database reads, slow UI, increased backend costs, and potential quota exhaustion. This can also cause inconsistent data, race conditions, and degraded user experience, especially in dynamic UIs. {v2}',
    correctionMessage:
        'Move Firestore queries to StreamBuilder, FutureBuilder, or state management logic outside build(). Cache results and avoid triggering database reads on every rebuild. Document query logic for maintainability and test for correct data flow.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for Firestore get or collection operations
      final String methodName = node.methodName.name;
      if (methodName != 'get' &&
          methodName != 'collection' &&
          methodName != 'doc') {
        return;
      }

      // Check if it's Firestore-related (word-boundary to avoid FP)
      final String source = node.toSource();
      if (!RegExp(r'\bFirestore\b').hasMatch(source) &&
          !RegExp(r'\bfirestore\b').hasMatch(source)) {
        return;
      }

      // Check if inside build method
      if (!_isInsideBuildMethod(node)) return;

      // Allow if inside StreamBuilder or FutureBuilder
      if (_isInsideBuilder(node)) return;

      reporter.atNode(node);
    });
  }

  bool _isInsideBuildMethod(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodDeclaration && current.name.lexeme == 'build') {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  bool _isInsideBuilder(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression) {
        final String typeName = current.constructorName.type.name.lexeme;
        if (typeName.endsWith('Builder')) {
          return true;
        }
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when RemoteConfig is used without setting defaults.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: remote_config_defaults, set_remote_defaults
///
/// RemoteConfig values may not be fetched immediately. Without defaults,
/// the app may have undefined behavior on first launch or offline.
///
/// **BAD:**
/// ```dart
/// final value = remoteConfig.getString('feature_key');
/// ```
///
/// **GOOD:**
/// ```dart
/// await remoteConfig.setDefaults({
///   'feature_key': 'default_value',
/// });
/// final value = remoteConfig.getString('feature_key');
/// ```
class PreferFirebaseRemoteConfigDefaultsRule extends SaropaLintRule {
  PreferFirebaseRemoteConfigDefaultsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_firebase_remote_config_defaults',
    '[prefer_firebase_remote_config_defaults] Missing defaults cause '
        'null/zero values when fetch fails, breaking app behavior. {v3}',
    correctionMessage: 'Call setDefaults() with fallback values.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Track if setDefaults is called
    bool hasSetDefaults = false;

    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      if (methodName == 'setDefaults' || methodName == 'setConfigSettings') {
        hasSetDefaults = true;
        return;
      }

      // Check for RemoteConfig get methods without setDefaults
      if (methodName.startsWith('get') &&
          (methodName == 'getString' ||
              methodName == 'getBool' ||
              methodName == 'getInt' ||
              methodName == 'getDouble')) {
        final Expression? target = node.target;
        if (target == null) return;

        final String targetSource = target.toSource();
        if (!RegExp(r'\bremoteConfig\b').hasMatch(targetSource) &&
            !RegExp(r'\bRemoteConfig\b').hasMatch(targetSource)) {
          return;
        }

        if (!hasSetDefaults) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when FCM is used without handling token refresh.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: fcm_token_refresh, handle_token_refresh
///
/// FCM tokens can be refreshed at any time. Without handling onTokenRefresh,
/// the server may have stale tokens and messages won't be delivered.
///
/// **BAD:**
/// ```dart
/// final token = await messaging.getToken();
/// // Send to server - but no refresh handling!
/// ```
///
/// **GOOD:**
/// ```dart
/// final token = await messaging.getToken();
/// sendToServer(token);
///
/// messaging.onTokenRefresh.listen((newToken) {
///   sendToServer(newToken);
/// });
/// ```
class RequireFcmTokenRefreshHandlerRule extends SaropaLintRule {
  RequireFcmTokenRefreshHandlerRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_fcm_token_refresh_handler',
    '[require_fcm_token_refresh_handler] FCM tokens expire periodically. '
        'Without onTokenRefresh handling, push notifications will stop working. {v3}',
    correctionMessage:
        'Listen to onTokenRefresh to update server with new tokens.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    bool hasTokenRefreshHandler = false;
    MethodInvocation? getTokenCall;

    context.addPropertyAccess((PropertyAccess node) {
      if (node.propertyName.name == 'onTokenRefresh') {
        hasTokenRefreshHandler = true;
      }
    });

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name == 'getToken') {
        final Expression? target = node.target;
        if (target == null) return;

        final String targetSource = target.toSource();
        if (RegExp(r'\bmessaging\b').hasMatch(targetSource) ||
            RegExp(r'\bMessaging\b').hasMatch(targetSource) ||
            RegExp(r'\bFirebaseMessaging\b').hasMatch(targetSource)) {
          getTokenCall = node;
        }
      }
    });

    // Use addCompilationUnit to report at the end
    context.addCompilationUnit((CompilationUnit unit) {
      if (getTokenCall != null && !hasTokenRefreshHandler) {
        reporter.atNode(getTokenCall!, code);
      }
    });
  }
}

/// Warns when FCM is used without a background message handler.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: fcm_background_handler, background_message_handler
///
/// FCM messages received when app is terminated need a top-level background
/// handler. Without it, background messages are lost.
///
/// **BAD:**
/// ```dart
/// FirebaseMessaging.onMessage.listen((message) {
///   // Only handles foreground messages!
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// @pragma('vm:entry-point')
/// Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage msg) async {
///   // Handle background message
/// }
///
/// void main() async {
///   FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
/// }
/// ```
class RequireBackgroundMessageHandlerRule extends SaropaLintRule {
  RequireBackgroundMessageHandlerRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_background_message_handler',
    '[require_background_message_handler] Push notifications received when '
        'app is terminated are silently dropped without handler. {v3}',
    correctionMessage:
        'Add onBackgroundMessage with a top-level handler function.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    bool hasBackgroundHandler = false;
    PropertyAccess? onMessageAccess;

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name == 'onBackgroundMessage') {
        hasBackgroundHandler = true;
      }
    });

    context.addPropertyAccess((PropertyAccess node) {
      if (node.propertyName.name == 'onMessage') {
        final String source = node.toSource();
        if (RegExp(r'\bMessaging\b').hasMatch(source) ||
            RegExp(r'\bmessaging\b').hasMatch(source)) {
          onMessageAccess = node;
        }
      }
      if (node.propertyName.name == 'onBackgroundMessage') {
        hasBackgroundHandler = true;
      }
    });

    context.addCompilationUnit((CompilationUnit unit) {
      if (onMessageAccess != null && !hasBackgroundHandler) {
        reporter.atNode(onMessageAccess!, code);
      }
    });
  }
}

/// Warns when map markers are created in build method.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: cache_map_markers, no_markers_in_build
///
/// Creating markers in build() causes recreation on every rebuild,
/// leading to flickering and performance issues. Cache markers.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return GoogleMap(
///     markers: locations.map((loc) => Marker(
///       markerId: MarkerId(loc.id),
///       position: loc.position,
///     )).toSet(),
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Set<Marker>? _cachedMarkers;
///
/// Set<Marker> get markers {
///   return _cachedMarkers ??= locations.map((loc) => Marker(
///     markerId: MarkerId(loc.id),
///     position: loc.position,
///   )).toSet();
/// }
/// ```
class AvoidMapMarkersInBuildRule extends SaropaLintRule {
  AvoidMapMarkersInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_map_markers_in_build',
    '[avoid_map_markers_in_build] Creating map markers in build() causes flickering. Creating markers in build() causes recreation on every rebuild, leading to flickering and performance issues. Cache markers. {v3}',
    correctionMessage:
        'Cache markers in state and only recreate when needed. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Marker') return;

      // Check if inside build method
      if (!_isInsideBuildMethod(node)) return;

      reporter.atNode(node);
    });
  }

  bool _isInsideBuildMethod(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodDeclaration && current.name.lexeme == 'build') {
        return true;
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when map data is fetched on onCameraMove instead of onCameraIdle.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: map_camera_idle, no_fetch_on_camera_move
///
/// onCameraMove fires continuously during pan/zoom, causing excessive API calls.
/// Use onCameraIdle to fetch data only when movement stops.
///
/// **BAD:**
/// ```dart
/// GoogleMap(
///   onCameraMove: (position) {
///     fetchMarkersForRegion(position.target);  // Fires 60x/second!
///   },
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// GoogleMap(
///   onCameraIdle: () {
///     final position = mapController.camera;
///     fetchMarkersForRegion(position.center);
///   },
/// )
/// ```
class RequireMapIdleCallbackRule extends SaropaLintRule {
  RequireMapIdleCallbackRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_map_idle_callback',
    '[require_map_idle_callback] Data fetching triggered in onCameraMove fires on every frame during map pan and zoom gestures. This spams backend APIs with hundreds of redundant requests per second, causes severe performance degradation with UI jank, and wastes user bandwidth and battery on mobile devices. {v3}',
    correctionMessage:
        'Move data-fetching logic to the onCameraIdle callback, which fires once after the user stops interacting with the map, preventing API spam and frame drops.',
    severity: DiagnosticSeverity.INFO,
  );

  static final List<RegExp> _fetchLoadPatterns = [
    RegExp(r'\bfetch\b'),
    RegExp(r'\bload\b'),
    RegExp(r'\bget\b'),
    RegExp(r'\bhttp\b'),
    RegExp(r'\bHttp\b'),
    RegExp(r'\bapi\b'),
    RegExp(r'\bApi\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedArgument((NamedArgument node) {
      if (node.name.lexeme != 'onCameraMove') return;

      // Check if the callback contains fetch/load/get operations
      final Expression value = node.argumentExpression;
      if (value is! FunctionExpression) return;

      final String bodySource = value.body.toSource();
      if (_fetchLoadPatterns.any((re) => re.hasMatch(bodySource))) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when many individual map markers are used without clustering.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: marker_clustering, cluster_map_markers
///
/// Displaying hundreds of markers individually causes performance issues.
/// Use marker clustering for better performance and UX.
///
/// **BAD:**
/// ```dart
/// GoogleMap(
///   markers: allLocations.map((loc) => Marker(...)).toSet(),  // 500 markers!
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// // Use flutter_map_marker_cluster or google_maps_cluster_manager
/// FlutterMap(
///   children: [
///     MarkerClusterLayerWidget(
///       options: MarkerClusterLayerOptions(
///         markers: markers,
///       ),
///     ),
///   ],
/// )
/// ```
class PreferMarkerClusteringRule extends SaropaLintRule {
  PreferMarkerClusteringRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_marker_clustering',
    '[prefer_marker_clustering] Many markers cause frame drops and memory issues. Displaying hundreds of markers individually causes performance issues. Use marker clustering to improve performance and UX. {v3}',
    correctionMessage:
        'Use marker clustering library for many markers. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedArgument((NamedArgument node) {
      if (node.name.lexeme != 'markers') return;

      // Check if using .map() to create markers from a collection
      final Expression value = node.argumentExpression;
      final String valueSource = value.toSource();

      // Look for patterns that suggest many markers
      if (valueSource.contains('.map(') && valueSource.contains('Marker')) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when FirebaseCrashlytics is used without setting user identifier.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// Setting a user identifier helps track crashes to specific users
/// for better debugging and support. Without it, crashes are anonymous.
///
/// **BAD:**
/// ```dart
/// void initCrashlytics() async {
///   await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true);
///   // Missing setUserIdentifier!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void initCrashlytics(String userId) async {
///   await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true);
///   await FirebaseCrashlytics.instance.setUserIdentifier(userId);
/// }
/// ```
///
/// **Note:** This rule checks within the same method. Cross-method detection
/// is not possible with static analysis.
class RequireCrashlyticsUserIdRule extends SaropaLintRule {
  RequireCrashlyticsUserIdRule() : super(code: _code);

  /// Debugging improvement - not critical but helpful.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_crashlytics_user_id',
    '[require_crashlytics_user_id] Crashlytics setup without setUserIdentifier. Crashes will be anonymous. Setting a user identifier helps track crashes to specific users to improve debugging and support. Without it, crashes are anonymous. {v2}',
    correctionMessage:
        'Add FirebaseCrashlytics.instance.setUserIdentifier(userId). Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((node) {
      final methodName = node.methodName.name;

      // Check for Crashlytics configuration methods
      if (methodName != 'setCrashlyticsCollectionEnabled' &&
          methodName != 'recordError' &&
          methodName != 'log') {
        return;
      }

      // Check target is FirebaseCrashlytics (word-boundary to avoid FP)
      final targetSource = node.target?.toSource() ?? '';
      if (!RegExp(r'\bCrashlytics\b').hasMatch(targetSource)) {
        return;
      }

      // Find enclosing method
      AstNode? current = node.parent;
      MethodDeclaration? enclosingMethod;

      while (current != null) {
        if (current is MethodDeclaration) {
          enclosingMethod = current;
          break;
        }
        current = current.parent;
      }

      if (enclosingMethod == null) {
        return;
      }

      final methodSource = enclosingMethod.toSource();

      // Check if setUserIdentifier is called
      if (!methodSource.contains('setUserIdentifier')) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Firebase services are used without App Check.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// Firebase App Check helps protect your backend resources from abuse.
/// Without it, your Firebase services are vulnerable to unauthorized access.
///
/// **BAD:**
/// ```dart
/// void initFirebase() async {
///   await Firebase.initializeApp();
///   // Using Firestore without App Check
///   FirebaseFirestore.instance.collection('users').get();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void initFirebase() async {
///   await Firebase.initializeApp();
///   await FirebaseAppCheck.instance.activate();
///   FirebaseFirestore.instance.collection('users').get();
/// }
/// ```
///
/// **Note:** This is an INFO-level reminder. App Check activation typically
/// happens once at app startup, not necessarily in the same file.
class RequireFirebaseAppCheckRule extends SaropaLintRule {
  RequireFirebaseAppCheckRule() : super(code: _code);

  /// Security improvement - protects backend from abuse.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_firebase_app_check',
    '[require_firebase_app_check] Firebase initialization without App Check activation. Firebase App Check helps protect your backend resources from abuse. Without it, your Firebase services are vulnerable to unauthorized access. {v2}',
    correctionMessage:
        'Add FirebaseAppCheck.instance.activate() after Firebase.initializeApp(). Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((node) {
      // Check for Firebase.initializeApp()
      final target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Firebase') {
        return;
      }

      if (node.methodName.name != 'initializeApp') {
        return;
      }

      // Find enclosing method
      AstNode? current = node.parent;
      MethodDeclaration? enclosingMethod;

      while (current != null) {
        if (current is MethodDeclaration) {
          enclosingMethod = current;
          break;
        }
        if (current is FunctionDeclaration) {
          // Check function body, then fall back to a reachability-aware
          // whole-file search — App Check activation is commonly deferred
          // to a separate function (e.g. a queued startup task) so it
          // doesn't block first frame.
          final funcSource = current.toSource();
          if (_containsAppCheckActivation(funcSource) ||
              _isAppCheckActivationReachable(node.root)) {
            return;
          }
          reporter.atNode(node);
          return;
        }
        current = current.parent;
      }

      if (enclosingMethod == null) {
        return;
      }

      final methodSource = enclosingMethod.toSource();

      // Check if App Check is activated, in this method or reachably
      // elsewhere in the file (see comment above on deferred activation).
      if (!_containsAppCheckActivation(methodSource) &&
          !_isAppCheckActivationReachable(node.root)) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when setCustomClaims stores large user data.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// Firebase custom claims are meant for access control, not user data storage.
/// They're limited to 1000 bytes and are included in every auth token.
///
/// **BAD:**
/// ```dart
/// await admin.auth().setCustomUserClaims(uid, {
///   'profile': userProfile,  // Large object!
///   'preferences': allPrefs,
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// await admin.auth().setCustomUserClaims(uid, {
///   'role': 'admin',
///   'tier': 'premium',
/// });
/// // Store large data in Firestore instead
/// ```
class AvoidStoringUserDataInAuthRule extends SaropaLintRule {
  AvoidStoringUserDataInAuthRule() : super(code: _code);

  /// Architectural issue - misuse of custom claims.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_storing_user_data_in_auth',
    '[avoid_storing_user_data_in_auth] Large object in setCustomClaims. Claims are for roles, not data storage. Firebase custom claims are meant for access control, not user data storage. They\'re limited to 1000 bytes and are included in every auth token. {v2}',
    correctionMessage:
        'Store user data in Firestore. Use claims only for access control (roles, permissions).',
    severity: DiagnosticSeverity.WARNING,
  );

  static const _dataTerms = [
    'profile',
    'preferences',
    'settings',
    'address',
    'history',
    'data',
    'info',
    'details',
    'metadata',
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((node) {
      final methodName = node.methodName.name;

      if (methodName != 'setCustomUserClaims' &&
          methodName != 'setCustomClaims') {
        return;
      }

      // Check arguments for large data patterns
      for (final arg in node.argumentList.arguments) {
        if (arg is SetOrMapLiteral) {
          // Check if map has data-storage-like keys
          for (final element in arg.elements) {
            if (element is MapLiteralEntry) {
              final keySource = element.key.toSource().toLowerCase();
              final hasDataKey = _dataTerms.any(
                (term) => keySource.contains(term),
              );

              if (hasDataKey) {
                reporter.atNode(arg);
                return;
              }
            }
          }

          // Also warn if map has more than 5 entries (too much data)
          if (arg.elements.length > 5) {
            reporter.atNode(arg);
          }
        }
      }
    });
  }
}

/// Warns when Firebase Auth on web doesn't set persistence to LOCAL.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v2
///
/// By default, Firebase Auth on web uses session persistence, meaning users
/// are logged out when they close the browser tab. For "remember me"
/// functionality, you need to explicitly set persistence to LOCAL.
///
/// **Note:** This rule only applies to web applications.
///
/// **BAD:**
/// ```dart
/// // On web, user will be logged out when closing browser tab
/// await FirebaseAuth.instance.signInWithEmailAndPassword(
///   email: email,
///   password: password,
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// // Set persistence before sign-in for "remember me" on web
/// await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
/// await FirebaseAuth.instance.signInWithEmailAndPassword(
///   email: email,
///   password: password,
/// );
/// ```
class PreferFirebaseAuthPersistenceRule extends SaropaLintRule {
  PreferFirebaseAuthPersistenceRule() : super(code: _code);

  /// Medium impact - affects user experience on web.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_firebase_auth_persistence',
    '[prefer_firebase_auth_persistence] Firebase Auth on web defaults to session persistence. Prefer setting LOCAL persistence. By default, Firebase Auth on web uses session persistence, meaning users are logged out when they close the browser tab. For "remember me" functionality, you need to explicitly set persistence to LOCAL. {v2}',
    correctionMessage:
        'Call FirebaseAuth.instance.setPersistence(Persistence.LOCAL) before sign-in for "remember me".',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _signInMethods = <String>{
    'signInWithEmailAndPassword',
    'signInWithCredential',
    'signInWithPopup',
    'signInWithRedirect',
    'signInWithPhoneNumber',
    'signInAnonymously',
    'signInWithCustomToken',
    'createUserWithEmailAndPassword',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_signInMethods.contains(methodName)) return;

      // Check if this is a FirebaseAuth call
      final Expression? target = node.target;
      if (target == null) return;

      final String targetSource = target.toSource();
      if (!RegExp(r'\bFirebaseAuth\b').hasMatch(targetSource) &&
          !RegExp(r'\bfirebaseAuth\b').hasMatch(targetSource) &&
          !RegExp(r'\b_auth\b').hasMatch(targetSource)) {
        return;
      }

      // Check if there's a setPersistence call in the same function
      AstNode? functionBody;
      AstNode? current = node.parent;
      while (current != null) {
        if (current is FunctionBody) {
          functionBody = current;
          break;
        }
        if (current is MethodDeclaration ||
            current is FunctionDeclaration ||
            current is FunctionExpression) {
          break;
        }
        current = current.parent;
      }

      if (functionBody == null) return;

      final String functionSource = functionBody.toSource();
      if (RegExp(r'\bsetPersistence\b').hasMatch(functionSource)) {
        return;
      }

      // Check if file has web check (kIsWeb) - only relevant for web
      final CompilationUnit? root = node.root as CompilationUnit?;
      if (root != null) {
        final String fullSource = root.toSource();
        if (RegExp(r'\bkIsWeb\b').hasMatch(fullSource) ||
            RegExp(r'\bPlatform\.isWeb\b').hasMatch(fullSource) ||
            RegExp(r'\bdefaultTargetPlatform\b').hasMatch(fullSource)) {
          return;
        }
      }

      reporter.atNode(node.methodName, code);
    });
  }
}

// =============================================================================
// require_firebase_error_handling
// =============================================================================

/// Firebase calls can fail and should have error handling.
///
/// Since: v4.1.5 | Updated: v17.15.1 | Rule version: v4
///
/// Firebase operations are network calls that can fail for many reasons:
/// - No network connection
/// - Permission denied
/// - Quota exceeded
/// - Invalid data
///
/// A Firebase call inside a library-private (or local) async helper is not
/// reported when every reference to that helper in the same library is an
/// awaited call inside a try-catch (directly, or through a private or
/// `@visibleForTesting` function field holding the helper as a tear-off), or
/// is awaited or returned by another private helper that meets the same test.
/// Any other reference, or a library split into `part` files, keeps the report.
///
/// **BAD:**
/// ```dart
/// final doc = await FirebaseFirestore.instance.doc('users/123').get();
/// ```
///
/// **GOOD:**
/// ```dart
/// try {
///   final doc = await FirebaseFirestore.instance.doc('users/123').get();
/// } on FirebaseException catch (e) {
///   // Handle error
/// }
/// ```
class RequireFirebaseErrorHandlingRule extends SaropaLintRule {
  RequireFirebaseErrorHandlingRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_firebase_error_handling',
    '[require_firebase_error_handling] Firebase operation without '
        'error handling. Firebase calls can fail. {v4}',
    correctionMessage:
        'Wrap in try-catch or add .catchError() to handle Firebase errors.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _firebaseClasses = <String>{
    'FirebaseFirestore',
    'FirebaseAuth',
    'FirebaseStorage',
    'FirebaseMessaging',
    'FirebaseAnalytics',
    'FirebaseCrashlytics',
    'FirebaseDatabase',
    'FirebaseFunctions',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAwaitExpression((AwaitExpression node) {
      final Expression expr = node.expression;
      if (expr is! MethodInvocation) return;

      // Check if this is a Firebase call
      if (!_isFirebaseCall(expr)) return;

      // Check if inside try-catch
      if (_isInsideTryCatch(node)) return;

      // Check if has .catchError
      if (_hasCatchError(expr)) return;

      // FALSE-POSITIVE FIX: a thin private wrapper around one Firebase call
      // (often reached through a private / @visibleForTesting function field
      // used as a test seam) moves the try-catch to its callers. The parent
      // walk above stops at the wrapper's own body, so it never saw that
      // handling. Skip only when EVERY reference to the wrapper in this
      // library is a guarded, awaited call — any untraceable reference keeps
      // the report. See plans/history/2026.11/2026.11.26/
      // require_firebase_error_handling_false_positive_private_helper_callers_catch.md.
      // The trace follows chains of private helpers, because stopping at the
      // direct caller reported calls whose try sits two helpers up.
      final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
      if (body != null && body.isAsynchronous && hasOnlyGuardedCallers(body)) {
        return;
      }

      reporter.atNode(node);
    });
  }

  static final List<RegExp> _firebaseClassPatterns = _firebaseClasses
      .map((c) => RegExp('\\b${RegExp.escape(c)}\\b'))
      .toList();

  bool _isFirebaseCall(MethodInvocation node) {
    final Expression? target = node.target;
    if (target == null) return false;

    final String targetSource = target.toSource();
    return _firebaseClassPatterns.any((re) => re.hasMatch(targetSource));
  }

  bool _isInsideTryCatch(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is TryStatement) {
        return true;
      }
      if (current is FunctionBody ||
          current is MethodDeclaration ||
          current is FunctionDeclaration) {
        break;
      }
      current = current.parent;
    }
    return false;
  }

  bool _hasCatchError(MethodInvocation node) {
    // Check if the parent is a cascaded .catchError
    AstNode? parent = node.parent;
    while (parent != null) {
      if (parent is MethodInvocation) {
        if (parent.methodName.name == 'catchError' ||
            parent.methodName.name == 'onError') {
          return true;
        }
      }
      if (parent is! CascadeExpression && parent is! MethodInvocation) {
        break;
      }
      parent = parent.parent;
    }
    return false;
  }
}

// =============================================================================
// avoid_firebase_realtime_in_build
// =============================================================================

/// Don't create Firebase listeners in build method.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Creating stream listeners in build() causes multiple subscriptions
/// as build is called frequently. Cache stream references.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return StreamBuilder(
///     stream: FirebaseFirestore.instance.collection('users').snapshots(),
///     // Creates new listener on every rebuild!
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// late final Stream<QuerySnapshot> _usersStream;
///
/// void initState() {
///   super.initState();
///   _usersStream = FirebaseFirestore.instance.collection('users').snapshots();
/// }
///
/// Widget build(BuildContext context) {
///   return StreamBuilder(stream: _usersStream, ...);
/// }
/// ```
class AvoidFirebaseRealtimeInBuildRule extends SaropaLintRule {
  AvoidFirebaseRealtimeInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_firebase_realtime_in_build',
    '[avoid_firebase_realtime_in_build] Creating Firebase stream/listener '
        'in build causes multiple subscriptions. {v2}',
    correctionMessage:
        'Cache the stream reference in a field and initialize in initState.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _realtimeMethods = <String>{
    'snapshots',
    'onValue',
    'onChildAdded',
    'onChildChanged',
    'onChildRemoved',
    'onAuthStateChanged',
    'authStateChanges',
    'idTokenChanges',
    'userChanges',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_realtimeMethods.contains(methodName)) return;

      // Check if inside build method
      if (!_isInsideBuildMethod(node)) return;

      reporter.atNode(node);
    });
  }

  bool _isInsideBuildMethod(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodDeclaration) {
        return current.name.lexeme == 'build';
      }
      current = current.parent;
    }
    return false;
  }
}

// =============================================================================
// require_firestore_index
// =============================================================================

/// Warns when compound Firestore query may need a composite index.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: firestore_index, composite_index
///
/// Firestore compound queries (multiple where clauses or where + orderBy on
/// different fields) require composite indexes. Without an index, the query
/// fails at runtime with an error.
///
/// **BAD:**
/// ```dart
/// // This query needs a composite index
/// final query = FirebaseFirestore.instance
///     .collection('products')
///     .where('category', isEqualTo: 'electronics')
///     .where('price', isLessThan: 100)
///     .orderBy('rating', descending: true)
///     .get(); // Fails if index doesn't exist!
/// ```
///
/// **GOOD:**
/// ```dart
/// // Ensure composite index exists in firestore.indexes.json:
/// // { "collectionGroup": "products",
/// //   "queryScope": "COLLECTION",
/// //   "fields": [
/// //     { "fieldPath": "category", "order": "ASCENDING" },
/// //     { "fieldPath": "price", "order": "ASCENDING" },
/// //     { "fieldPath": "rating", "order": "DESCENDING" }
/// //   ]
/// // }
/// final query = FirebaseFirestore.instance
///     .collection('products')
///     .where('category', isEqualTo: 'electronics')
///     .where('price', isLessThan: 100)
///     .orderBy('rating', descending: true)
///     .get();
/// ```
class RequireFirestoreIndexRule extends SaropaLintRule {
  RequireFirestoreIndexRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_firestore_index',
    '[require_firestore_index] Compound Firestore query may need a composite '
        'index. Query will fail at runtime without the required index. {v2}',
    correctionMessage:
        'Create a composite index in Firebase Console or firestore.indexes.json.',
    // SEV-01 (downgraded from ERROR): heuristic ("may need"); index-missing is a should-fix, not certain breakage.
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for get(), snapshots(), or getDocuments() on query
      if (methodName != 'get' &&
          methodName != 'snapshots' &&
          methodName != 'getDocuments') {
        return;
      }

      // Count where clauses and orderBy in the chain
      int whereCount = 0;
      int orderByCount = 0;
      final Set<String> whereFields = <String>{};
      final Set<String> orderByFields = <String>{};

      AstNode? current = node;
      while (current != null) {
        if (current is MethodInvocation) {
          final String method = current.methodName.name;

          if (method == 'where') {
            whereCount++;
            // Try to extract field name from first argument
            final NodeList<Argument> args = current.argumentList.arguments;
            if (args.isNotEmpty) {
              final String fieldArg = args.first.toSource();
              whereFields.add(fieldArg);
            }
          } else if (method == 'orderBy') {
            orderByCount++;
            final NodeList<Argument> args = current.argumentList.arguments;
            if (args.isNotEmpty) {
              final String fieldArg = args.first.toSource();
              orderByFields.add(fieldArg);
            }
          } else if (method == 'collection' ||
              method == 'collectionGroup' ||
              method == 'doc') {
            break; // Reached the start of the query
          }
        }
        current = current.parent;
      }

      // Check if composite index is likely needed:
      // 1. Multiple where clauses on different fields
      // 2. where + orderBy on different fields
      // 3. Range query (<, >, <=, >=) + orderBy on different field
      bool needsIndex = false;

      if (whereCount >= 2) {
        needsIndex = true;
      }

      if (whereCount >= 1 && orderByCount >= 1) {
        // Check if orderBy is on a field not in where
        for (final String orderField in orderByFields) {
          if (!whereFields.contains(orderField)) {
            needsIndex = true;
            break;
          }
        }
      }

      if (needsIndex) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// require_firebase_composite_index
// =============================================================================

/// Warns when Firebase Realtime Database query uses `orderByChild` with
/// filtering and likely needs a `.indexOn` rule in database security rules.
///
/// Since: v4.15.0 | Rule version: v1
///
/// Alias: rtdb_index, realtime_database_index
///
/// Firebase Realtime Database queries that use `orderByChild` combined with
/// range or equality filters (`equalTo`, `startAt`, `endAt`, `startAfter`,
/// `endBefore`) download **all** data and sort client-side unless a
/// corresponding `.indexOn` rule exists. This causes severe performance
/// degradation on large datasets.
///
/// **BAD:**
/// ```dart
/// // Compound RTDB query — needs .indexOn for 'age'
/// final snapshot = await FirebaseDatabase.instance
///     .ref('users')
///     .orderByChild('age')
///     .startAt(18)
///     .endAt(65)
///     .once();
///
/// // Equality filter on ordered child — needs .indexOn
/// final snapshot = await FirebaseDatabase.instance
///     .ref('users')
///     .orderByChild('status')
///     .equalTo('active')
///     .once();
/// ```
///
/// **GOOD:**
/// ```dart
/// // Ensure .indexOn exists in database.rules.json:
/// // { "users": { ".indexOn": ["age", "status"] } }
/// final snapshot = await FirebaseDatabase.instance
///     .ref('users')
///     .orderByChild('age')
///     .startAt(18)
///     .endAt(65)
///     .once();
/// ```
class RequireFirebaseCompositeIndexRule extends SaropaLintRule {
  RequireFirebaseCompositeIndexRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_firebase_composite_index',
    '[require_firebase_composite_index] Firebase Realtime Database query '
        'uses orderByChild with filtering but may lack a .indexOn rule. '
        'Without the index the SDK downloads all data and sorts client-side, '
        'causing severe performance degradation on large datasets. {v1}',
    correctionMessage:
        'Add a .indexOn rule for the ordered child key in your '
        'database.rules.json or Firebase Console security rules.',
    // SEV-01 (downgraded from ERROR): performance degradation (heuristic "may lack"), not a crash.
    severity: DiagnosticSeverity.WARNING,
  );

  /// Terminal methods that execute an RTDB query.
  /// Note: stream getters (onValue, onChildAdded, etc.) are property accesses,
  /// not method invocations, so they cannot be caught by addMethodInvocation.
  static const Set<String> _terminalMethods = <String>{'once', 'get'};

  /// RTDB filter methods that benefit from an index.
  static const Set<String> _filterMethods = <String>{
    'equalTo',
    'startAt',
    'endAt',
    'startAfter',
    'endBefore',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Only trigger on terminal RTDB query methods
      if (!_terminalMethods.contains(methodName)) return;

      // Walk up the method chain looking for RTDB patterns
      bool hasOrderByChild = false;
      bool hasFilter = false;
      bool hasRef = false;

      Expression? current = node.target;
      while (current is MethodInvocation) {
        final MethodInvocation call = current;
        final String name = call.methodName.name;

        if (name == 'orderByChild') {
          hasOrderByChild = true;
        } else if (_filterMethods.contains(name)) {
          hasFilter = true;
        } else if (name == 'ref' || name == 'reference' || name == 'child') {
          hasRef = true;
        }

        current = call.target;
      }

      // Report when we see orderByChild + filter on an RTDB reference
      if (hasRef && hasOrderByChild && hasFilter) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when too much user data is stored in Firebase Auth custom claims.
///
/// Since: v5.1.0 | Rule version: v1
///
/// Firebase custom claims are limited to 1000 bytes total and are included
/// in every authenticated request. Storing profile data here bloats tokens,
/// slows requests, and risks hitting the size limit.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// final result = await user.getIdTokenResult();
/// final name = result.claims?['name'];
/// final email = result.claims?['email'];
/// final avatar = result.claims?['avatarUrl'];
/// final bio = result.claims?['bio'];
/// final phone = result.claims?['phone'];
/// final address = result.claims?['address']; // 6 claims — too many
/// ```
///
/// #### GOOD:
/// ```dart
/// final result = await user.getIdTokenResult();
/// final role = result.claims?['role'];       // only security data
/// final tier = result.claims?['tier'];
/// // Profile data lives in Firestore
/// ```
class AvoidFirebaseUserDataInAuthRule extends SaropaLintRule {
  AvoidFirebaseUserDataInAuthRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.high;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'firebase'};

  static const int _maxClaims = 5;

  static const LintCode _code = LintCode(
    'avoid_firebase_user_data_in_auth',
    '[avoid_firebase_user_data_in_auth] Accessing more than $_maxClaims '
        'distinct custom claim keys from a Firebase ID token suggests '
        'profile data is being stored in custom claims. Custom claims are '
        'limited to 1000 bytes total and included in every authenticated '
        'request, bloating token size and slowing network calls. Move '
        'profile data to Firestore and keep only security-critical fields '
        'like role and permissions in claims. {v1}',
    correctionMessage:
        'Move non-security data (name, avatar, bio, etc.) to Firestore '
        'and keep only role/permission fields in custom claims.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'getIdTokenResult') return;

      // Find enclosing function body
      final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
      if (body == null) return;

      // Count distinct claims['key'] accesses in the same function
      final String source = body.toSource();
      final Iterable<RegExpMatch> matches = RegExp(
        r"claims\?\?\[|claims\?\[|claims\[",
      ).allMatches(source);
      final Set<String> distinctKeys = {};
      for (final RegExpMatch match in matches) {
        // Extract the key from claims['key'] or claims?['key']
        final int start = match.end;
        final int end = source.indexOf(']', start);
        if (end > start) {
          distinctKeys.add(source.substring(start, end));
        }
      }

      if (distinctKeys.length > _maxClaims) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when a Firebase project does not use Firebase App Check.
///
/// Since: v5.1.0 | Rule version: v1
///
/// Without App Check, your Firebase backend has no protection against
/// request forgery — any HTTP client can call your Cloud Functions and
/// read your Firestore/RTDB data using the public API key.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// await Firebase.initializeApp();
/// // No App Check activation — backend unprotected
/// ```
///
/// #### GOOD:
/// ```dart
/// await Firebase.initializeApp();
/// await FirebaseAppCheck.instance.activate(
///   androidProvider: AndroidProvider.playIntegrity,
/// );
/// ```
class RequireFirebaseAppCheckProductionRule extends SaropaLintRule {
  RequireFirebaseAppCheckProductionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'firebase'};

  static const LintCode _code = LintCode(
    'require_firebase_app_check_production',
    '[require_firebase_app_check_production] Calling '
        'Firebase.initializeApp() without activating Firebase App Check '
        'leaves your backend unprotected against request forgery. Any HTTP '
        'client can call your Cloud Functions and access Firestore or RTDB '
        'using the public API key. Add '
        'FirebaseAppCheck.instance.activate() after initialization. {v1}',
    correctionMessage:
        'Add FirebaseAppCheck.instance.activate() after '
        'Firebase.initializeApp().',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'initializeApp') return;

      // Target must be Firebase
      final Expression? target = node.realTarget;
      if (target == null) return;
      if (target is! SimpleIdentifier || target.name != 'Firebase') return;

      // Check if the same function body contains AppCheck activation. Apps
      // commonly defer activate() to a separate function (e.g. queued as a
      // deferred startup task) so a slow/flaky Play Integrity check can't
      // block first frame — so also fall back to a reachability-aware
      // whole-file search before reporting, matching the class doc's
      // stated intent ("not necessarily in the same file").
      final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
      final String bodySource = body?.toSource() ?? '';
      if (_containsAppCheckActivation(bodySource) ||
          _isAppCheckActivationReachable(node.root)) {
        return;
      }

      reporter.atNode(node);
    });
  }
}

bool _containsAppCheckActivation(String source) =>
    RegExp(r'\bFirebaseAppCheck\b').hasMatch(source) ||
    RegExp(r'\bAppCheck\b').hasMatch(source);

/// A stricter version of [_containsAppCheckActivation] for the reachability
/// walk below: requires an actual `activate(` call, not just the word
/// "AppCheck" anywhere in the body. A bare text/word match is too loose once
/// it's applied to every method in a class — e.g. a `static get instance =>
/// FirebaseAppCheck();` singleton accessor contains the class name
/// "FirebaseAppCheck" without activating anything, and would otherwise be
/// misidentified as the activation site.
bool _looksLikeAppCheckActivationCall(String source) =>
    _containsAppCheckActivation(source) &&
    RegExp(r'activate\(').hasMatch(source);

/// Whether App Check activation exists elsewhere in [root] AND the function
/// containing it is actually referenced from somewhere else in the file —
/// not just mentioned in a comment/string or left as dead code that nothing
/// ever calls. A bare text search for "AppCheck" would also go quiet on
/// those two cases, which is a stronger false-negative than the deferred-
/// activation pattern this fallback exists to support.
///
/// Deliberately conservative: "referenced" means the declaring function's
/// name appears at least once more in the file (a direct call, or a
/// tear-off passed to something like `StartupTaskRunner.run(task: ...)`).
/// This cannot follow indirection through a second file or a dynamic
/// dispatch table — see the class doc note on cross-file activation, which
/// remains out of scope for this syntactic check. Getters/setters are
/// skipped: they can't meaningfully "activate" anything themselves, and are
/// prone to false matches from merely referencing the App Check type (see
/// [_looksLikeAppCheckActivationCall]).
bool _isAppCheckActivationReachable(AstNode root) {
  if (root is! CompilationUnit) return false;

  bool referencedElsewhere(String functionName, String unitSource) {
    final matches = RegExp(
      r'\b' + RegExp.escape(functionName) + r'\b',
    ).allMatches(unitSource).length;
    return matches >= 2;
  }

  String? unitSource;
  for (final declaration in root.declarations) {
    if (declaration is FunctionDeclaration) {
      final FunctionBody funcBody = declaration.functionExpression.body;
      if (!_looksLikeAppCheckActivationCall(funcBody.toSource())) continue;
      unitSource ??= root.toSource();
      if (referencedElsewhere(declaration.name.lexeme, unitSource)) {
        return true;
      }
    } else if (declaration is ClassDeclaration) {
      for (final ClassMember member in declaration.bodyMembers) {
        if (member is! MethodDeclaration) continue;
        if (member.isGetter || member.isSetter) continue;
        if (!_looksLikeAppCheckActivationCall(member.body.toSource())) {
          continue;
        }
        unitSource ??= root.toSource();
        if (referencedElsewhere(member.name.lexeme, unitSource)) {
          return true;
        }
      }
    }
  }
  return false;
}

/// Warns when sensitive Firebase Auth operations are used without reauthentication.
///
/// Firebase Auth requires recent sign-in for sensitive operations: `User.delete`,
/// `User.updateEmail`, `User.updatePassword`, `User.verifyBeforeUpdateEmail`.
/// This rule reports those calls when they appear in a method body before any
/// call to `User.reauthenticateWithCredential` or `User.reauthenticateWithProvider`
/// (by source offset). Only runs when the project depends on `firebase_auth`.
///
/// **Heuristic:** Receiver is matched by name (user, User, currentUser); methods
/// from other types with the same names may cause false positives.
///
/// Since: ROADMAP §5.29 Firebase Advanced | Rule version: v1
class RequireFirebaseReauthenticationRule extends SaropaLintRule {
  RequireFirebaseReauthenticationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{
    'reauthenticate',
    'delete',
    'updateEmail',
    'updatePassword',
    'user',
  };

  static const LintCode _code = LintCode(
    'require_firebase_reauthentication',
    '[require_firebase_reauthentication] Sensitive Firebase Auth operation (delete, updateEmail, updatePassword) used without reauthentication. Call reauthenticateWithCredential or reauthenticateWithProvider first. {v1}',
    correctionMessage:
        'Call reauthenticateWithCredential or reauthenticateWithProvider before the sensitive operation.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _sensitiveMethods = <String>{
    'delete',
    'updateEmail',
    'updatePassword',
    'verifyBeforeUpdateEmail',
  };

  static const Set<String> _reauthMethods = <String>{
    'reauthenticateWithCredential',
    'reauthenticateWithProvider',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    if (!ProjectContext.hasDependency(context.filePath, 'firebase_auth')) {
      return;
    }

    context.addMethodDeclaration((MethodDeclaration node) {
      final _FirebaseAuthVisitor visitor = _FirebaseAuthVisitor(
        sensitiveMethods: _sensitiveMethods,
        reauthMethods: _reauthMethods,
      );
      node.body.visitChildren(visitor);
      // Use earliest reauth offset in source order (visitor order is DFS, not source).
      final int? firstReauthOffset = visitor.reauthOffsets.fold<int?>(
        null,
        (int? a, int b) => a == null ? b : (a < b ? a : b),
      );
      for (final MethodInvocation call in visitor.sensitiveCalls) {
        if (firstReauthOffset == null || call.offset < firstReauthOffset) {
          reporter.atNode(call, _code);
        }
      }
    });
  }
}

class _FirebaseAuthVisitor extends RecursiveAstVisitor<void> {
  _FirebaseAuthVisitor({
    required this.sensitiveMethods,
    required this.reauthMethods,
  });

  final Set<String> sensitiveMethods;
  final Set<String> reauthMethods;
  final List<MethodInvocation> sensitiveCalls = <MethodInvocation>[];
  final List<int> reauthOffsets = <int>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String name = node.methodName.name;
    if (reauthMethods.contains(name)) {
      reauthOffsets.add(node.offset);
    }
    if (sensitiveMethods.contains(name)) {
      final Expression? target = node.target;
      if (target != null) {
        final String targetSrc = target.toSource();
        if (RegExp(r'\buser\b').hasMatch(targetSrc) ||
            RegExp(r'\bUser\b').hasMatch(targetSrc) ||
            RegExp(r'\bcurrentUser\b').hasMatch(targetSrc)) {
          sensitiveCalls.add(node);
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when getIdToken() result is stored without idTokenChanges refresh handling.
///
/// Firebase ID tokens expire in one hour. Storing the token (variable, prefs, or
/// API client) without subscribing to `FirebaseAuth.idTokenChanges` or using
/// `User.getIdToken` with `forceRefresh: true` can lead to 401s. Only runs when
/// the project depends on `firebase_auth`.
///
/// **Heuristic:** "Stored" is detected by assignment, VariableDeclaration
/// initializer, or argument to setString/set/write. In-listener check is by
/// walking parents for listen() on idTokenChanges().
///
/// Since: ROADMAP §5.29 Firebase Advanced | Rule version: v1
class RequireFirebaseTokenRefreshRule extends SaropaLintRule {
  RequireFirebaseTokenRefreshRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{
    'getIdToken',
    'idTokenChanges',
    'user',
  };

  static final RegExp _idTokenChanges = RegExp(r'\bidTokenChanges\b');

  static const LintCode _code = LintCode(
    'require_firebase_token_refresh',
    '[require_firebase_token_refresh] getIdToken() result may be stored without token refresh. Use idTokenChanges().listen() or getIdToken(true). {v1}',
    correctionMessage:
        'Use idTokenChanges().listen() to update the stored token, or getIdToken(true) for one-off.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    if (!ProjectContext.hasDependency(context.filePath, 'firebase_auth')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'getIdToken') return;
      final Expression? target = node.target;
      if (target == null) return;
      final String targetSrc = target.toSource();
      if (!RegExp(r'\buser\b').hasMatch(targetSrc) &&
          !RegExp(r'\bUser\b').hasMatch(targetSrc) &&
          !RegExp(r'\bcurrentUser\b').hasMatch(targetSrc)) {
        return;
      }
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isNotEmpty && args.first.toSource() == 'true') {
        return;
      }
      if (_isInsideIdTokenChangesListener(node)) return;
      if (_resultIsStored(node)) {
        reporter.atNode(node, _code);
      }
    });
  }

  bool _isInsideIdTokenChangesListener(MethodInvocation node) {
    AstNode? current = node.parent;
    int depth = 0;
    while (current != null && depth < 15) {
      if (current is MethodInvocation) {
        if (current.methodName.name == 'listen') {
          final Expression? t = current.target;
          if (t != null && _idTokenChanges.hasMatch(t.toSource())) {
            return true;
          }
        }
      }
      current = current.parent;
      depth++;
    }
    return false;
  }

  /// True if the getIdToken() result is stored (variable, assignment, or prefs).
  bool _resultIsStored(MethodInvocation node) {
    AstNode? current = node.parent;
    for (int i = 0; i < 5 && current != null; i++) {
      if (current is AssignmentExpression) return true;
      if (current is VariableDeclaration) {
        return true; // final t = await user.getIdToken()
      }
      if (current is ArgumentList) {
        final AstNode? grand = current.parent;
        if (grand is MethodInvocation) {
          final String name = grand.methodName.name;
          if (name == 'setString' || name == 'set' || name == 'write') {
            return true;
          }
        }
      }
      current = current.parent;
    }
    return false;
  }
}

// =============================================================================
// prefer_firebase_transaction_for_counters
// =============================================================================

/// True when [type] is the class [className] declared by one of the packages in
/// [uriPrefixes], or a subtype of it.
///
/// Matching the declaring library (not just the name) keeps a project's own
/// `DocumentReference` / `FirebaseMessaging` look-alike silent. An unresolved
/// type returns false, so the syntactic scan pass never guesses.
bool _isFirebaseType(
  DartType? type,
  String className,
  List<String> uriPrefixes,
) {
  if (type is! InterfaceType) return false;
  // Supertypes are included so SDK subclasses of the class also match.
  return <InterfaceType>[type, ...type.allSupertypes].any((InterfaceType t) {
    if (t.element.name != className) return false;
    final String uri = t.element.library.uri.toString();
    return uriPrefixes.any(uri.startsWith);
  });
}

/// Warns when a Firestore counter is written as "old value plus/minus amount".
///
/// Since: v4.15.0 | Updated: v17.16.0 | Rule version: v2
///
/// `update({'likes': likes + 1})` writes a value computed from an earlier read.
/// Two clients that read the same value both write the same result, so one
/// increment is lost.
///
/// Reported only when all of these hold:
/// - the receiver is a `cloud_firestore` `DocumentReference` (`update`/`set`);
/// - a map entry value is `a + b` or `a - b`;
/// - one operand reads the same field as the map key (`likes`,
///   `currentLikes`, `post.likes`, `data['likes']`, `snap.get('likes')`);
/// - the other operand is a number literal, or any number when the read is
///   `data['likes']` / `snap.get('likes')`;
/// - the call is not inside a `runTransaction` callback.
///
/// **BAD:**
/// ```dart
/// await ref.update({'likes': likes + 1});
/// ```
///
/// **GOOD:**
/// ```dart
/// await ref.update({'likes': FieldValue.increment(1)});
/// ```
///
/// **Quick fix available:** for `update`, replaces the arithmetic with
/// `FieldValue.increment`.
class PreferFirebaseTransactionForCountersRule extends SaropaLintRule {
  PreferFirebaseTransactionForCountersRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  // Cheap text pre-filter: only the two write methods can be reported.
  @override
  Set<String>? get requiredPatterns => const <String>{'update', 'set'};

  static const LintCode _code = LintCode(
    'prefer_firebase_transaction_for_counters',
    '[prefer_firebase_transaction_for_counters] Counter written to Firestore '
        'as a previously read value plus or minus an amount. Concurrent '
        'writers overwrite each other and updates are silently lost. {v2}',
    correctionMessage:
        'Use FieldValue.increment(n), or read and write inside '
        'FirebaseFirestore.instance.runTransaction.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseFieldValueIncrementFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String method = node.methodName.name;
      if (method != 'update' && method != 'set') return;
      // realTarget also covers cascades (`ref..update(...)`).
      if (!_isFirebaseType(node.realTarget?.staticType, 'DocumentReference', [
        'package:cloud_firestore/',
      ])) {
        return;
      }
      final Argument? data = node.argumentList.arguments.firstOrNull;
      if (data is! SetOrMapLiteral) return;
      // A transaction callback re-runs on conflict, so it is left alone.
      if (_isInsideRunTransaction(node)) return;

      for (final CollectionElement element in data.elements) {
        if (element is! MapLiteralEntry) continue;
        final Expression value = element.value.unParenthesized;
        if (value is! BinaryExpression) continue;
        if (firestoreCounterAmount(value, element.key) == null) continue;
        reporter.atNode(value);
      }
    });
  }

  /// True when [node] sits in a function passed to `runTransaction`.
  static bool _isInsideRunTransaction(AstNode node) {
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (n is! FunctionExpression) continue;
      final AstNode? args = n.parent;
      final AstNode? call = args?.parent;
      if (args is ArgumentList &&
          call is MethodInvocation &&
          call.methodName.name == 'runTransaction') {
        return true;
      }
    }
    return false;
  }
}

// =============================================================================
// prefer_correct_topics
// =============================================================================

/// Warns when an FCM topic literal contains characters FCM does not allow.
///
/// Since: v4.15.0 | Updated: v17.16.0 | Rule version: v2
///
/// `firebase_messaging` requires topic names to match
/// `[a-zA-Z0-9-_.~%]{1,900}` and asserts on anything else, including the
/// `/topics/` prefix used by the server-side HTTP API.
///
/// Checks string literals passed to `FirebaseMessaging.subscribeToTopic` and
/// `unsubscribeFromTopic`. For interpolated strings only the literal parts are
/// checked, because the inserted values are unknown.
///
/// **BAD:**
/// ```dart
/// await FirebaseMessaging.instance.subscribeToTopic('/topics/news');
/// ```
///
/// **GOOD:**
/// ```dart
/// await FirebaseMessaging.instance.subscribeToTopic('news');
/// ```
///
/// **Quick fix available:** removes a leading `/topics/`.
class PreferCorrectTopicsRule extends SaropaLintRule {
  PreferCorrectTopicsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  // `unsubscribeFromTopic` does not contain `subscribeToTopic`, so both.
  @override
  Set<String>? get requiredPatterns => const <String>{
    'subscribeToTopic',
    'unsubscribeFromTopic',
  };

  static const LintCode _code = LintCode(
    'prefer_correct_topics',
    '[prefer_correct_topics] Invalid FCM topic name. Topics must match '
        '[a-zA-Z0-9-_.~%]{1,900}; firebase_messaging rejects other names, '
        'including ones with a /topics/ prefix. {v2}',
    correctionMessage:
        'Use only letters, digits and - _ . ~ % in the topic name, without a '
        '/topics/ prefix.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Any single character outside the allowed set.
  static final RegExp _invalidChar = RegExp(r'[^a-zA-Z0-9\-_.~%]');

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveFcmTopicsPrefixFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String method = node.methodName.name;
      if (method != 'subscribeToTopic' && method != 'unsubscribeFromTopic') {
        return;
      }
      final Argument? topic = node.argumentList.arguments.firstOrNull;
      if (topic is! StringLiteral || !_isInvalidTopic(topic)) return;
      if (!_isFirebaseType(node.realTarget?.staticType, 'FirebaseMessaging', [
        'package:firebase_messaging/',
      ])) {
        return;
      }
      reporter.atNode(topic);
    });
  }

  /// True when [topic] can never satisfy the FCM pattern.
  static bool _isInvalidTopic(StringLiteral topic) {
    final String? value = topic.stringValue;
    if (value != null) return !fcmTopicPattern.hasMatch(value);
    // Interpolated: only the fixed text is knowable.
    return topic is StringInterpolation &&
        topic.elements.whereType<InterpolationString>().any(
          (InterpolationString part) => _invalidChar.hasMatch(part.value),
        );
  }
}

// =============================================================================
// prefer_deep_link_auth
// =============================================================================

/// Prefer validating deep links and requiring auth when needed.
class PreferDeepLinkAuthRule extends SaropaLintRule {
  PreferDeepLinkAuthRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_deep_link_auth',
    '[prefer_deep_link_auth] Validate deep link data and require '
        'authentication for protected routes opened via deep links.',
    correctionMessage:
        'Validate deep link payloads and check auth before showing protected content.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// require_firebase_email_enumeration_protection
// =============================================================================

/// Warns when sign-in errors tell an unknown email apart from a wrong password.
///
/// Since: v4.15.0 | Updated: v17.16.0 | Rule version: v2
///
/// Different messages for `user-not-found` and `wrong-password` let an attacker
/// test which email addresses have accounts.
///
/// Checks a `switch` or `if` chain on the `code` of a `FirebaseAuthException`.
/// Reported only when both codes have their own branch, each branch contains a
/// multi-word string literal (logging calls excluded), and those strings
/// differ. Messages built from localization getters are not detected.
///
/// **BAD:**
/// ```dart
/// } on FirebaseAuthException catch (e) {
///   if (e.code == 'user-not-found') {
///     show('No user found for that email.');
///   } else if (e.code == 'wrong-password') {
///     show('Wrong password provided.');
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// } on FirebaseAuthException catch (e) {
///   if (e.code == 'user-not-found' || e.code == 'wrong-password') {
///     show('Incorrect email or password.');
///   }
/// }
/// ```
///
/// **OWASP:** M3 Insecure Authentication/Authorization, CWE-204.
class RequireFirebaseEmailEnumerationProtectionRule extends SaropaLintRule {
  RequireFirebaseEmailEnumerationProtectionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'packages', 'security'};

  @override
  OwaspMapping? get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m3},
    web: <OwaspWeb>{OwaspWeb.a07},
  );

  @override
  List<int> get cweIds => const <int>[204];

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  // Both codes must be spelled out for a report, so one literal is enough.
  @override
  Set<String>? get requiredPatterns => const <String>{'wrong-password'};

  static const LintCode _code = LintCode(
    'require_firebase_email_enumeration_protection',
    '[require_firebase_email_enumeration_protection] Different messages for '
        'user-not-found and wrong-password reveal which email addresses have '
        'accounts, enabling account enumeration. {v2}',
    correctionMessage:
        'Handle both codes in one branch with one generic message, such as '
        '"Incorrect email or password".',
    severity: DiagnosticSeverity.WARNING,
  );

  static const String _noUser = 'user-not-found';
  static const String _badPassword = 'wrong-password';

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // `switch (e.code) { ... }` statement form.
    context.addSwitchStatement((SwitchStatement node) {
      if (_authCodeTarget(node.expression) == null) return;
      final Map<String, (AstNode, List<AstNode>)> branches = {};
      for (int i = 0; i < node.members.length; i++) {
        final SwitchMember member = node.members[i];
        // An empty case falls through to the next member that has a body.
        final List<Statement> body =
            node.members
                .skip(i)
                .map((SwitchMember m) => m.statements)
                .where((NodeList<Statement> s) => s.isNotEmpty)
                .firstOrNull ??
            const <Statement>[];
        for (final String code in _memberCodes(member)) {
          branches.putIfAbsent(code, () => (member, body));
        }
      }
      _compare(reporter, branches[_noUser], branches[_badPassword]);
    });

    // `final msg = switch (e.code) { ... };` expression form.
    context.addSwitchExpression((SwitchExpression node) {
      if (_authCodeTarget(node.expression) == null) return;
      final Map<String, (AstNode, List<AstNode>)> branches = {};
      for (final SwitchExpressionCase c in node.cases) {
        // A guarded case only handles some occurrences of the code.
        if (c.guardedPattern.whenClause != null) continue;
        for (final String code in _patternCodes(c.guardedPattern.pattern)) {
          branches.putIfAbsent(
            code,
            () => (c.guardedPattern, <AstNode>[c.expression]),
          );
        }
      }
      _compare(reporter, branches[_noUser], branches[_badPassword]);
    });

    // `if / else if` chains and sibling `if`s; anchored on user-not-found so
    // each pair is reported once.
    context.addIfStatement((IfStatement node) {
      final (String target, Set<String> codes)? first = _conditionCodes(
        node.expression,
      );
      if (first == null) return;
      if (!first.$2.contains(_noUser) || first.$2.contains(_badPassword)) {
        return;
      }
      for (final IfStatement other in _relatedIfs(node)) {
        final (String, Set<String>)? match = _conditionCodes(other.expression);
        if (match == null || match.$1 != first.$1) continue;
        if (!match.$2.contains(_badPassword)) continue;
        _compare(
          reporter,
          (node.expression, <AstNode>[node.thenStatement]),
          (other.expression, <AstNode>[other.thenStatement]),
        );
        return;
      }
    });
  }

  /// Reports the wrong-password branch when both branches show text and the
  /// text differs. A branch with no message (navigation, rethrow) stays silent.
  static void _compare(
    SaropaDiagnosticReporter reporter,
    (AstNode, List<AstNode>)? noUser,
    (AstNode, List<AstNode>)? badPassword,
  ) {
    if (noUser == null || badPassword == null) return;
    final Set<String> a = _MessageCollector.collect(noUser.$2);
    final Set<String> b = _MessageCollector.collect(badPassword.$2);
    if (a.isEmpty || b.isEmpty) return;
    if (a.length == b.length && a.containsAll(b)) return;
    reporter.atNode(badPassword.$1);
  }

  /// Source of `x` when [expression] is `x.code` on a `FirebaseAuthException`.
  static String? _authCodeTarget(Expression expression) {
    final Expression e = expression.unParenthesized;
    Expression? target;
    if (e is PrefixedIdentifier && e.identifier.name == 'code') {
      target = e.prefix;
    } else if (e is PropertyAccess && e.propertyName.name == 'code') {
      target = e.realTarget;
    }
    // The exception class is declared in the platform interface package.
    if (!_isFirebaseType(target?.staticType, 'FirebaseAuthException', [
      'package:firebase_auth/',
      'package:firebase_auth_platform_interface/',
    ])) {
      return null;
    }
    return target?.toSource();
  }

  /// Error codes a switch member matches; guarded cases are ignored.
  static Set<String> _memberCodes(SwitchMember member) {
    if (member is SwitchPatternCase) {
      if (member.guardedPattern.whenClause != null) return const <String>{};
      return _patternCodes(member.guardedPattern.pattern);
    }
    // Pre-patterns language versions parse `case 'x':` as a SwitchCase.
    if (member is SwitchCase) {
      final Expression e = member.expression;
      if (e is StringLiteral) return <String>{?e.stringValue};
    }
    return const <String>{};
  }

  /// String constants matched by [pattern], including `'a' || 'b'`.
  static Set<String> _patternCodes(DartPattern pattern) {
    if (pattern is LogicalOrPattern) {
      return <String>{
        ..._patternCodes(pattern.leftOperand),
        ..._patternCodes(pattern.rightOperand),
      };
    }
    if (pattern is ConstantPattern) {
      final Expression e = pattern.expression;
      if (e is StringLiteral) return <String>{?e.stringValue};
    }
    return const <String>{};
  }

  /// The exception target and codes tested by an `if` condition.
  static (String, Set<String>)? _conditionCodes(Expression condition) {
    final Expression e = condition.unParenthesized;
    if (e is! BinaryExpression) return null;
    final String op = e.operator.lexeme;
    if (op == '||') {
      final (String, Set<String>)? l = _conditionCodes(e.leftOperand);
      final (String, Set<String>)? r = _conditionCodes(e.rightOperand);
      if (l == null || r == null || l.$1 != r.$1) return null;
      return (l.$1, <String>{...l.$2, ...r.$2});
    }
    // `e is FirebaseAuthException && e.code == ...`: only a type test may
    // accompany the comparison; other conjuncts change what the branch means.
    if (op == '&&') {
      if (e.leftOperand is! IsExpression) return null;
      return _conditionCodes(e.rightOperand);
    }
    if (op != '==') return null;
    for (final (Expression read, Expression value) in [
      (e.leftOperand, e.rightOperand),
      (e.rightOperand, e.leftOperand),
    ]) {
      final String? target = _authCodeTarget(read);
      final String? code = value is StringLiteral ? value.stringValue : null;
      if (target != null && code != null) return (target, <String>{code});
    }
    return null;
  }

  /// Every `if` in the same else-chain as [node], plus the chains of sibling
  /// `if` statements in the same block.
  static Iterable<IfStatement> _relatedIfs(IfStatement node) {
    IfStatement root = node;
    while (true) {
      final AstNode? parent = root.parent;
      if (parent is! IfStatement || parent.elseStatement != root) break;
      root = parent;
    }
    final AstNode? block = root.parent;
    final Iterable<IfStatement> roots = block is Block
        ? block.statements.whereType<IfStatement>()
        : <IfStatement>[root];
    return roots.expand((IfStatement start) sync* {
      for (Statement? s = start; s is IfStatement; s = s.elseStatement) {
        yield s;
      }
    });
  }
}

/// Collects the human-readable strings in a branch.
class _MessageCollector extends RecursiveAstVisitor<void> {
  final Set<String> messages = <String>{};

  /// Calls whose string arguments never reach the user.
  static const Set<String> _logCalls = <String>{
    'print',
    'debugPrint',
    'log',
    'logEvent',
    'recordError',
    'debug',
    'info',
    'warning',
    'warn',
    'error',
    'severe',
    'fine',
    'trace',
    'd',
    'i',
    'w',
    'e',
    'v',
  };

  /// Two words separated by space: filters out codes, keys and route names.
  static final RegExp _sentence = RegExp(r'\S\s+\S');

  static Set<String> collect(List<AstNode> nodes) {
    final _MessageCollector collector = _MessageCollector();
    for (final AstNode node in nodes) {
      node.accept(collector);
    }
    return collector.messages;
  }

  /// Records [node] when its fixed text reads as a sentence.
  void _add(StringLiteral node, String text) {
    if (_sentence.hasMatch(text)) messages.add(node.stringValue ?? '$node');
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_logCalls.contains(node.methodName.name)) return;
    super.visitMethodInvocation(node);
  }

  @override
  void visitAssertStatement(AssertStatement node) {}

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) =>
      _add(node, node.value);

  @override
  void visitAdjacentStrings(AdjacentStrings node) =>
      _add(node, node.stringValue ?? node.toSource());

  @override
  void visitStringInterpolation(StringInterpolation node) => _add(
    node,
    // Inserted values stand in as a single word.
    node.elements
        .map(
          (InterpolationElement e) => e is InterpolationString ? e.value : 'x',
        )
        .join(),
  );
}

// =============================================================================
// require_firebase_offline_persistence
// =============================================================================

class RequireFirebaseOfflinePersistenceRule extends SaropaLintRule {
  RequireFirebaseOfflinePersistenceRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'cloud_firestore'};

  static const LintCode _code = LintCode(
    'require_firebase_offline_persistence',
    '[require_firebase_offline_persistence] Consider Firestore offline persistence.',
    correctionMessage: 'Enable Firestore.settings with cacheSizeBytes.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// require_firestore_security_rules
// =============================================================================

/// Requires a `firestore.rules` file when Cloud Firestore is used from Dart.
///
/// Since: v12.5.0 | Rule version: v1
///
/// Server-side rules are mandatory for secure Firestore access; missing rules
/// files usually mean the project never wired Firebase CLI defaults.
class RequireFirestoreSecurityRulesRule extends SaropaLintRule {
  RequireFirestoreSecurityRulesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'packages', 'security', 'firebase'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_firestore_security_rules',
    '[require_firestore_security_rules] FirebaseFirestore is referenced but no firestore.rules file was found at the project root. Deploy security rules before shipping Firestore-backed features. {v1}',
    correctionMessage:
        'Add firestore.rules (Firebase CLI default) and deploy via firebase deploy.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    if (!ProjectContext.hasDependency(context.filePath, 'cloud_firestore')) {
      return;
    }
    final root = ProjectContext.findProjectRoot(context.filePath);
    if (root == null) return;
    if (File('$root/firestore.rules').existsSync()) return;

    context.addPrefixedIdentifier((PrefixedIdentifier node) {
      if (node.prefix.name != 'FirebaseFirestore') return;
      if (node.identifier.name != 'instance') return;
      reporter.atNode(node);
    });
  }
}

/// Warns when analytics calls lack error handling.
///
/// Since: v4.15.0 | Rule version: v1
///
/// Analytics SDK calls (logEvent, setUserProperty, setCurrentScreen) can
/// throw when the SDK is not initialized, the network is unavailable, or
/// event parameters exceed limits. Without try-catch, a failed analytics
/// call crashes the entire app — analytics should never break the user
/// experience.
///
/// **BAD:**
/// ```dart
/// await analytics.logEvent(name: 'purchase', parameters: data);
/// ```
///
/// **GOOD:**
/// ```dart
/// try {
///   await analytics.logEvent(name: 'purchase', parameters: data);
/// } catch (e) {
///   // Analytics failure should not crash the app
/// }
/// ```
class RequireAnalyticsErrorHandlingRule extends SaropaLintRule {
  RequireAnalyticsErrorHandlingRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'packages'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_analytics_error_handling',
    '[require_analytics_error_handling] Analytics method call without error handling. Analytics SDKs (Firebase Analytics, Mixpanel, Amplitude) can throw when the SDK is not initialized, the network is unavailable, or event parameters are invalid. A failed analytics call should never crash the app or interrupt user workflows — wrap analytics calls in try-catch and silently log failures instead. {v1}',
    correctionMessage:
        'Wrap the analytics call in a try-catch block. Log the failure for debugging but do not rethrow — analytics errors should be silent.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Common analytics method names across SDKs.
  static const Set<String> _analyticsMethods = <String>{
    'logEvent',
    'setCurrentScreen',
    'setUserProperty',
    'setUserId',
    'logScreenView',
    'logPurchase',
    'logSignUp',
    'logLogin',
    'logShare',
    'logSearch',
    'track',
    'identify',
    'screen',
    'flush',
  };

  /// Target name patterns that indicate analytics instances.
  static const Set<String> _analyticsTargets = <String>{
    'analytics',
    'Analytics',
    'mixpanel',
    'Mixpanel',
    'amplitude',
    'Amplitude',
    'segment',
    'Segment',
    'tracker',
    'Tracker',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (!_analyticsMethods.contains(node.methodName.name)) return;

      // Check if target looks like an analytics instance
      final String? targetSource = node.target?.toSource();
      if (targetSource == null) return;

      final bool isAnalytics = _analyticsTargets.any(
        (t) => RegExp(r'\b' + RegExp.escape(t) + r'\b').hasMatch(targetSource),
      );
      if (!isAnalytics) return;

      // Check if wrapped in try-catch
      AstNode? current = node.parent;
      while (current != null) {
        if (current is TryStatement) return; // Has try-catch, OK
        if (current is FunctionBody) break;
        current = current.parent;
      }

      reporter.atNode(node);
    });
  }
}
