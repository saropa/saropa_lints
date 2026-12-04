/// Tests for file-level ARB reading (`arb_files.dart`): strict UTF-8, strict
/// JSON and BOM handling. Split from `arb_health_test.dart` to keep each
/// test file under the 200-line limit. Fixtures are synthetic temp files.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/cli/config_audit/arb_files.dart';
import 'package:test/test.dart';

import '../../support/safe_delete.dart';

void main() {
  group('file-level reading', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('saropa_arb_'));
    tearDown(() => safeDeleteDir(root));

    /// Writes [bytes] to `app_x.arb` and reads it back through the checker.
    ArbRead read(List<int> bytes) {
      final File f = File(p.join(root.path, 'app_x.arb'))
        ..writeAsBytesSync(bytes);
      return readArbFile(f.path, 'app_x.arb');
    }

    test('invalid UTF-8 is an error at the first bad byte', () {
      final ArbRead r = read(<int>[
        ...'{"a": "x'.codeUnits,
        0xC3,
        0x28,
        ...'"}'.codeUnits,
      ]);
      expect(r.blocking!.messageKey, endsWith('invalidUtf8'));
      // The decoder notices at the byte after the truncated lead byte...
      expect(r.blocking!.args['byteOffset'], '9');
      // ...but the finding points at the lead byte's U+FFFD.
      expect(r.blocking!.start, 8);
      final ArbRead lone = read(<int>[
        ...'{"a": "'.codeUnits,
        0x80,
        0x22,
        0x7D,
      ]);
      expect(lone.blocking!.start, 7);
    });

    test('comments and trailing commas are invalid JSON in ARB', () {
      expect(
        read('{"a": "x",}'.codeUnits).blocking!.messageKey,
        endsWith('invalidJson'),
      );
      expect(read('{"a": "x"}'.codeUnits).blocking, isNull);
    });

    test('BOM is stripped before offsets are measured', () {
      final ArbRead r = read(<int>[
        0xEF,
        0xBB,
        0xBF,
        ...'{"a": "x"}'.codeUnits,
      ]);
      expect(r.blocking, isNull);
      expect(r.document.text, '{"a": "x"}');
    });
  });
}
