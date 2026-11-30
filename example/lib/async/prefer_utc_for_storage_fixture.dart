// ignore_for_file: unused_local_variable, avoid_print
// Test fixture for prefer_utc_for_storage rule

// Mock classes for testing
class Database {
  Future<void> insert(Map<String, dynamic> data) async {}
  Future<void> update(Map<String, dynamic> data) async {}
  Future<void> save(Map<String, dynamic> data) async {}
}

class SharedPreferences {
  Future<bool> setString(String key, String value) async => true;
}

class Cache {
  void put(String key, dynamic value) {}
  void cache(String key, dynamic value) {}
  void persist(String key, dynamic value) {}
}

void testPreferUtcForStorage() async {
  final db = Database();
  final prefs = SharedPreferences();
  final cache = Cache();
  final now = DateTime.now();
  final createdAt = DateTime.now();

  // =========================================================================
  // BAD: DateTime serialized without UTC conversion in storage contexts
  // =========================================================================

  // Database insert
  // expect_lint: prefer_utc_for_storage
  await db.insert({'timestamp': DateTime.now().toIso8601String()});

  // Database update
  // expect_lint: prefer_utc_for_storage
  await db.update({'modified': now.toIso8601String()});

  // Database save
  // expect_lint: prefer_utc_for_storage
  await db.save({'created': createdAt.toIso8601String()});

  // SharedPreferences
  // expect_lint: prefer_utc_for_storage
  await prefs.setString('lastSync', DateTime.now().toIso8601String());

  // Cache operations
  // expect_lint: prefer_utc_for_storage
  cache.put('timestamp', now.toIso8601String());

  // expect_lint: prefer_utc_for_storage
  cache.cache('expires', DateTime.now().toIso8601String());

  // expect_lint: prefer_utc_for_storage
  cache.persist('saved', now.toIso8601String());

  // =========================================================================
  // GOOD: DateTime converted to UTC before storage
  // =========================================================================

  // Epoch values count from the UTC epoch, so a local DateTime stores the same
  // number as its UTC form.
  await db.insert({'epoch': DateTime.now().millisecondsSinceEpoch});
  await db.insert({'microEpoch': DateTime.now().microsecondsSinceEpoch});

  // Every value the expression can produce is UTC or null.
  final DateTime? maybe = DateTime.tryParse('2024-01-15');
  await db.insert({
    'ternary': (maybe == null ? null : maybe.toUtc())?.toIso8601String(),
  });
  await db.insert({
    'fallback': (maybe?.toUtc() ?? DateTime.timestamp()).toIso8601String(),
  });

  // Database with UTC
  await db.insert({'timestamp': DateTime.now().toUtc().toIso8601String()});

  // Variable with UTC
  await db.update({'modified': now.toUtc().toIso8601String()});

  // SharedPreferences with UTC
  await prefs.setString('lastSync', DateTime.now().toUtc().toIso8601String());

  // Cache with UTC
  cache.put('timestamp', now.toUtc().toIso8601String());

  // Already UTC DateTime
  final utcNow = DateTime.now().toUtc();
  await db.insert({'timestamp': utcNow.toIso8601String()});

  // DateTime.utc constructor
  final utcDate = DateTime.utc(2024, 1, 15);
  await db.insert({'timestamp': utcDate.toIso8601String()});

  // =========================================================================
  // GOOD: DateTime serialization outside storage context (no lint)
  // =========================================================================

  // Logging - not storage
  print('Current time: ${DateTime.now().toIso8601String()}');

  // Display formatting - not storage
  final displayTime = DateTime.now().toIso8601String();

  // Local variable - not in storage context
  final timestamp = now.toIso8601String();
}

// Test toJson serialization context
class UserModel {
  final String name;
  final DateTime createdAt;

  UserModel(this.name, this.createdAt);

  // BAD: toJson without UTC
  Map<String, dynamic> toJsonBad() {
    return {
      'name': name,
      // expect_lint: prefer_utc_for_storage
      'createdAt': createdAt.toIso8601String(),
    };
  }

  // GOOD: toJson with UTC
  Map<String, dynamic> toJson() {
    return {'name': name, 'createdAt': createdAt.toUtc().toIso8601String()};
  }

  // BAD: toMap without UTC
  Map<String, dynamic> toMapBad() {
    return {
      'name': name,
      // expect_lint: prefer_utc_for_storage
      'createdAt': createdAt.toIso8601String(),
    };
  }

  // GOOD: toMap with UTC
  Map<String, dynamic> toMap() {
    return {'name': name, 'createdAt': createdAt.toUtc().toIso8601String()};
  }
}

// Test serialize context
class DataSerializer {
  // BAD: serialize without UTC
  String serializeBad(DateTime date) {
    // expect_lint: prefer_utc_for_storage
    return serialize(date.toIso8601String());
  }

  // GOOD: serialize with UTC
  String serializeGood(DateTime date) {
    return serialize(date.toUtc().toIso8601String());
  }

  String serialize(String data) => data;
}

// Test encode context
class JsonEncoder {
  // BAD: encode without UTC
  String encodeBad(DateTime date) {
    // expect_lint: prefer_utc_for_storage
    return encode({'date': date.toIso8601String()});
  }

  // GOOD: encode with UTC
  String encodeGood(DateTime date) {
    return encode({'date': date.toUtc().toIso8601String()});
  }

  String encode(Map<String, dynamic> data) => data.toString();
}

// =============================================================================
// BAD: constructor-promoted field, still flagged (field-tracing removed)
// =============================================================================
//
// An earlier version of this rule tried to resolve a field's receiver back
// to its construction site(s) and suppress when every site supplied a UTC
// value. That approximation turned out to still miss several construction
// paths (redirecting factory constructors, subclass constructors forwarding
// through `super(...)`, mixin-application class aliases, tear-offs, and —
// for any non-private class — construction sites in other files/parts a
// single-file scan can never see), so it was removed rather than patched
// further. A caller-supplied field with no `assert(x.isUtc)` is flagged even
// when every construction site visible in this file is UTC, exactly like the
// shape from the originating bug report.
class HostStatement {
  const HostStatement({required this.at});

  final DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    // expect_lint: prefer_utc_for_storage
    'at': at.toIso8601String(),
  };
}

// GOOD: final field UTC by construction (initializer list) — no lint.
class UtcEntry {
  UtcEntry(DateTime now) : at = now.toUtc();

  final DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'at': at.toIso8601String(),
  };
}

// BAD: same shape but the initializer is local time — still lints.
class LocalEntry {
  LocalEntry() : at = DateTime.now();

  final DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    // expect_lint: prefer_utc_for_storage
    'at': at.toIso8601String(),
  };
}

HostStatement makeHostStatement() => HostStatement(at: DateTime.now().toUtc());

// GOOD: caller supplies the value and the class asserts it is UTC. The
// constructor cannot be const, because `isUtc` is not a constant expression.
class AssertedStatement {
  AssertedStatement({required this.at}) : assert(at.isUtc);

  final DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'at': at.toIso8601String(),
  };
}

// GOOD: nullable field, asserted UTC whenever it is present.
class AssertedNullable {
  AssertedNullable({this.at}) : assert(at == null || at.isUtc);

  final DateTime? at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'at': at?.toIso8601String(),
  };
}

// GOOD: UTC-producing constructors, and a null that stores no timestamp.
class UtcConstructed {
  UtcConstructed() : at = DateTime.timestamp();
  UtcConstructed.fromEpoch(int ms)
    : at = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  UtcConstructed.empty() : at = null;

  final DateTime? at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'at': at?.toIso8601String(),
  };
}

// BAD: only one of the two constructors asserts the invariant.
class HalfAsserted {
  HalfAsserted(this.at) : assert(at.isUtc);
  HalfAsserted.unchecked(this.at);

  final DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    // expect_lint: prefer_utc_for_storage
    'at': at.toIso8601String(),
  };
}

// BAD: a non-final field can be reassigned after the constructor assert.
class MutableAsserted {
  MutableAsserted(this.at) : assert(at.isUtc);

  DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    // expect_lint: prefer_utc_for_storage
    'at': at.toIso8601String(),
  };
}

// BAD: a subclass in this file replaces the UTC field with a local getter.
class UtcBase {
  UtcBase(DateTime now) : at = now.toUtc();

  final DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    // expect_lint: prefer_utc_for_storage
    'at': at.toIso8601String(),
  };
}

class LocalOverride extends UtcBase {
  LocalOverride() : super(DateTime.now());

  @override
  DateTime get at => DateTime.now();
}

// =============================================================================
// Declaration boundaries: this file is full of storage calls, and none of them
// may affect a declaration that has no storage context of its own.
// =============================================================================

// GOOD: display-only values with no enclosing statement.
final String startedAt = DateTime.now().toIso8601String();

String describeWhen(DateTime when) => when.toIso8601String();

class EventView {
  EventView(this.when) : title = when.toIso8601String();

  final DateTime when;
  final String title;
  final String openedAt = DateTime.now().toIso8601String();

  String get label => when.toIso8601String();

  String subtitle() => when.toIso8601String();
}

// GOOD: `encoded` and `serializer` are not the serializer words `encode` and
// `serialize`, so this display text is not storage.
String encodedLabel(DateTime d) {
  return 'Seen ${d.toIso8601String()}';
}

String serializerName(DateTime d) => 'Seen ${d.toIso8601String()}';

// BAD: `serialize` is a whole word here; what follows it is not interpreted.
String serializeForLog(DateTime d) {
  // expect_lint: prefer_utc_for_storage
  return 'Seen ${d.toIso8601String()}';
}

// BAD: a private serializer, and an arrow getter that has no parameter list.
class PrivateSerializer {
  PrivateSerializer(this.at);

  DateTime at;

  // expect_lint: prefer_utc_for_storage
  String _encode() => at.toIso8601String();

  // expect_lint: prefer_utc_for_storage
  String get toJson => at.toIso8601String();
}

// BAD: a closure's return that becomes part of a block-bodied toJson result.
Map<String, dynamic> toJsonAll(List<DateTime> all) {
  return {
    'all': all.map((d) {
      // expect_lint: prefer_utc_for_storage
      return d.toIso8601String();
    }).toList(),
  };
}
