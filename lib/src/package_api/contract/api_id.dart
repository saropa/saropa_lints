/// The API id rule (plan section 3.1) and the advice item id rule.
///
/// An API id is `<public library URI>#<qualified name>`. It deliberately
/// never contains the declaring file, so moving a declaration between files
/// under `lib/src/` is not reported as a removal plus an addition. Every
/// component (extractor, differ, counter, tiering) and both consumers key on
/// these strings, so the rule lives in exactly one place.
library;

/// Separator between the library URI and the qualified name.
const String apiIdSeparator = '#';

/// Name used for an unnamed constructor in a qualified name.
///
/// `Tooltip.new` (Dart tear-off syntax) keeps the unnamed constructor
/// distinct from the class `Tooltip` itself, which an id must do because
/// both appear in a surface file.
const String unnamedConstructorName = 'new';

/// Builds an API id from a library URI and a qualified name.
///
/// [qualifiedName] is `Name` for top-level declarations, `Owner.member` for
/// members, and `Owner.new` for an unnamed constructor.
String apiId(String libraryUri, String qualifiedName) =>
    '$libraryUri$apiIdSeparator$qualifiedName';

/// Builds the id of one parameter of a callable.
///
/// Named parameters end with a colon (`Tooltip.new(showOnFocus:)`) so a
/// named and a positional parameter of the same name cannot collide.
String parameterId(
  String callableId,
  String parameterName, {
  required bool named,
}) => '$callableId($parameterName${named ? ':' : ''})';

/// Splits an id into library URI and qualified name, or null when [id]
/// has no separator (a corrupt or foreign id).
({String library, String qualifiedName})? parseApiId(String id) {
  final at = id.indexOf(apiIdSeparator);
  // A library URI never contains '#', so the first one is the separator.
  if (at <= 0 || at == id.length - 1) return null;
  return (library: id.substring(0, at), qualifiedName: id.substring(at + 1));
}

/// Picks the library URI used in the id when several libraries export one
/// declaration (plan 3.1):
///
/// 1. `package:<name>/<name>.dart`, if it is among [libraries];
/// 2. otherwise the library with the fewest path segments, ties broken
///    alphabetically.
///
/// Returns null when [libraries] is empty (the declaration is not public).
String? chooseIdLibrary(String packageName, Iterable<String> libraries) {
  final list = libraries.toList();
  if (list.isEmpty) return null;
  final main = 'package:$packageName/$packageName.dart';
  // The main library wins outright: it is what users import by default.
  if (list.contains(main)) return main;
  list.sort((a, b) {
    final bySegments = _segmentCount(a).compareTo(_segmentCount(b));
    // Alphabetical tie-break keeps the choice deterministic across runs and
    // platforms, so ids are stable between two extractions.
    return bySegments != 0 ? bySegments : a.compareTo(b);
  });
  return list.first;
}

/// Counts path segments after the `package:` scheme, e.g.
/// `package:a/x/y.dart` has 3 (`a`, `x`, `y.dart`).
int _segmentCount(String libraryUri) {
  final colon = libraryUri.indexOf(':');
  final path = colon < 0 ? libraryUri : libraryUri.substring(colon + 1);
  return path.split('/').where((s) => s.isNotEmpty).length;
}

/// Builds the id for a declaration given all its exporting libraries.
///
/// Returns null when no library exports it, so callers skip non-public
/// declarations instead of inventing an id from the declaring file.
String? apiIdFor(
  String packageName,
  Iterable<String> libraries,
  String qualifiedName,
) {
  final library = chooseIdLibrary(packageName, libraries);
  return library == null ? null : apiId(library, qualifiedName);
}

/// Whether two versions hold the same declaration (plan 3.1): same kind,
/// same qualified name, and at least one exporting library in common.
///
/// This is how the differ matches across versions instead of comparing ids
/// directly, because adding a declaration to the main library changes its
/// id without it being a removal.
bool isSameDeclaration({
  required String kindA,
  required String qualifiedNameA,
  required Iterable<String> librariesA,
  required String kindB,
  required String qualifiedNameB,
  required Iterable<String> librariesB,
}) {
  if (kindA != kindB || qualifiedNameA != qualifiedNameB) return false;
  final setA = librariesA.toSet();
  return librariesB.any(setA.contains);
}

/// Builds the stable id of an advice item that comes from a diff change.
///
/// Prefixing the change kind keeps `deprecated` and `removed` advice about
/// the same API separately dismissible.
String changeItemId(String changeKind, String changeApiId) =>
    '$changeKind:$changeApiId';

/// Builds the stable id of an advice item that comes from a changelog
/// bullet no diff item matched.
///
/// The text is hashed (FNV-1a, 64-bit, hex) because bullets are long and
/// contain characters unsafe on a command line; whitespace is collapsed
/// first so re-wrapping a bullet keeps its id.
String changelogItemId(String package, String version, String text) {
  final normalized = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  return 'changelog:$package@$version:${fnv1a64Hex(normalized)}';
}

/// The package an advice item id belongs to, or null for a malformed id.
///
/// `dismiss` and `done` take only an item id, so the package whose state
/// to update must be recoverable from it: changelog ids carry
/// `<package>@<version>`, change ids carry a `package:<name>/` library URI.
String? packageOfItemId(String itemId) {
  if (itemId.startsWith('changelog:')) {
    final rest = itemId.substring('changelog:'.length);
    final at = rest.indexOf('@');
    return at > 0 ? rest.substring(0, at) : null;
  }
  // Change ids: "<kind>:package:<name>/<path>#<qualified name>".
  final match = RegExp(r'^[A-Za-z]+:package:([^/]+)/').firstMatch(itemId);
  return match?.group(1);
}

/// FNV-1a 64-bit hash of [text]'s UTF-16 code units as 16 hex digits.
///
/// Chosen over a cryptographic hash because ids need stability, not
/// secrecy, and this avoids adding a dependency. Implemented with two
/// 32-bit halves so no intermediate value needs unsigned 64-bit
/// arithmetic, which Dart's signed `int` does not offer directly. For
/// ASCII text the output matches the published FNV-1a test vectors
/// (verified in `test/package_api/api_id_test.dart`).
String fnv1a64Hex(String text) {
  // 64-bit offset basis 0xcbf29ce484222325 split into high and low halves.
  var hi = 0xcbf29ce4;
  var lo = 0x84222325;
  for (final unit in text.codeUnits) {
    lo ^= unit;
    // Multiply by the 64-bit FNV prime 0x100000001b3 = 2^40 + 0x1b3.
    // Low product: lo * 0x1b3; high gets hi * 0x1b3 + lo << 8 (the 2^40
    // term shifted into the high word) plus the low product's carry.
    final loProduct = lo * 0x1b3;
    final hiProduct = hi * 0x1b3 + ((lo << 8) & 0xffffffff);
    lo = loProduct & 0xffffffff;
    hi = (hiProduct + (loProduct ~/ 0x100000000)) & 0xffffffff;
  }
  return hi.toRadixString(16).padLeft(8, '0') +
      lo.toRadixString(16).padLeft(8, '0');
}
