/// Writes planned bulk-fix edits to disk for the `fix` CLI.
///
/// Kept apart from the pure planner because it does file I/O, and kept out
/// of bin/fix.dart so the encoding and failure handling are unit-testable.
library;

import 'dart:convert';
import 'dart:io';

import 'bulk_fix_models.dart';
import 'bulk_fix_planner.dart';

/// UTF-8 byte order mark. `File.readAsStringSync` strips it and
/// `writeAsStringSync` never writes it, so a plain read-modify-write silently
/// removed the BOM from every fixed file.
const List<int> _utf8Bom = [0xEF, 0xBB, 0xBF];

/// Applies [edits] to the file at [path], keeping a leading UTF-8 BOM.
///
/// Returns null on success, or the error text when the file could not be
/// read or written, so the caller can count the failure and exit non-zero.
/// Offsets are relative to the BOM-less text, matching what the analyzer
/// (which decodes through the same BOM-stripping UTF-8 decoder) reported.
String? writeBulkFixEdits(String path, List<BulkFixEdit> edits) {
  final file = File(path);
  try {
    final bytes = file.readAsBytesSync();
    final hasBom = _startsWithBom(bytes);
    final text = utf8.decode(hasBom ? bytes.sublist(3) : bytes);
    final updated = utf8.encode(applyBulkFixEdits(text, edits));
    // Re-attach the BOM only when the original had one.
    file.writeAsBytesSync(hasBom ? [..._utf8Bom, ...updated] : updated);
    return null;
  } on FileSystemException catch (e) {
    return e.osError?.message ?? e.message;
  } on FormatException catch (e) {
    // Not valid UTF-8: rewriting it would corrupt the file, so report it.
    return e.message;
  }
}

/// True when [bytes] begin with the UTF-8 BOM.
bool _startsWithBom(List<int> bytes) =>
    bytes.length >= 3 &&
    bytes[0] == _utf8Bom[0] &&
    bytes[1] == _utf8Bom[1] &&
    bytes[2] == _utf8Bom[2];
