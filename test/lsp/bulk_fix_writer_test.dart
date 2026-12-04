/// Unit tests for the `fix` CLI's file writer: UTF-8 BOM preservation,
/// shared-edit dedupe, and failures reported instead of swallowed.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/bulk_fix/bulk_fix_models.dart';
import 'package:saropa_lints/src/bulk_fix/bulk_fix_writer.dart';
import 'package:test/test.dart';

import '../support/safe_delete.dart';

/// Edit in [path] replacing [length] chars at [offset].
BulkFixEdit _edit(String path, int offset, int length, String text) =>
    BulkFixEdit(
      filePath: path,
      offset: offset,
      length: length,
      replacement: text,
    );

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('saropa_fix_writer_'));
  tearDown(() => safeDeleteDir(dir));

  test('keeps a UTF-8 BOM and applies offsets to the BOM-less text', () {
    final path = p.join(dir.path, 'a.dart');
    File(path).writeAsBytesSync([0xEF, 0xBB, 0xBF, ...'var a;'.codeUnits]);
    expect(writeBulkFixEdits(path, [_edit(path, 4, 1, 'b')]), isNull);
    final bytes = File(path).readAsBytesSync();
    // Regression: a string round trip dropped these three bytes.
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    expect(String.fromCharCodes(bytes.skip(3)), 'var b;');
  });

  test('writes no BOM when the file had none', () {
    final path = p.join(dir.path, 'a.dart');
    File(path).writeAsStringSync('var a;');
    expect(writeBulkFixEdits(path, [_edit(path, 4, 1, 'b')]), isNull);
    expect(File(path).readAsBytesSync().first, 'v'.codeUnitAt(0));
  });

  test('a shared edit listed twice is written once', () {
    final path = p.join(dir.path, 'a.dart');
    File(path).writeAsStringSync('x');
    final shared = _edit(path, 0, 0, 'I;');
    expect(writeBulkFixEdits(path, [shared, shared]), isNull);
    expect(File(path).readAsStringSync(), 'I;x');
  });

  test('returns the error for a path that cannot be read', () {
    // A directory cannot be read as a file: the error comes back, no throw.
    expect(writeBulkFixEdits(dir.path, const []), isNotNull);
  });
}
