/// Unit tests for the bulk-fix overlap planner, edit applier, and the LSP
/// wire conversion. These are the pure parts of "Fix All": every decision
/// about which fix is applied and which is skipped is made here, so they
/// are tested directly rather than through the language server.
library;

import 'package:saropa_lints/src/bulk_fix/bulk_fix_lsp_json.dart';
import 'package:saropa_lints/src/bulk_fix/bulk_fix_models.dart';
import 'package:saropa_lints/src/bulk_fix/bulk_fix_planner.dart';
import 'package:test/test.dart';

/// Edit in file `a.dart` replacing [length] chars at [offset].
BulkFixEdit _edit(int offset, int length, String text, {String file = 'a'}) =>
    BulkFixEdit(
      filePath: '/p/$file.dart',
      offset: offset,
      length: length,
      replacement: text,
    );

/// Candidate for rule [rule] made of [edits].
BulkFixCandidate _cand(String rule, List<BulkFixEdit> edits, {int line = 1}) =>
    BulkFixCandidate(
      ruleName: rule,
      filePath: '/p/a.dart',
      line: line,
      column: 1,
      title: 'Fix $rule',
      alternativeCount: 1,
      edits: edits,
    );

void main() {
  group('editsConflict', () {
    test('disjoint replacements do not conflict', () {
      expect(editsConflict(_edit(0, 5, 'x'), _edit(5, 3, 'y')), isFalse);
    });

    test('sharing a character conflicts', () {
      expect(editsConflict(_edit(0, 6, 'x'), _edit(5, 3, 'y')), isTrue);
    });

    test('insertion at the boundary of a replacement conflicts', () {
      // Text order would depend on which edit the editor applies first.
      expect(editsConflict(_edit(5, 0, 'x'), _edit(5, 3, 'y')), isTrue);
      expect(editsConflict(_edit(8, 0, 'x'), _edit(5, 3, 'y')), isTrue);
    });

    test('two insertions at one offset conflict', () {
      expect(editsConflict(_edit(4, 0, 'x'), _edit(4, 0, 'y')), isTrue);
    });

    test('edits in different files never conflict', () {
      final other = _edit(0, 6, 'y', file: 'b');
      expect(editsConflict(_edit(0, 6, 'x'), other), isFalse);
    });
  });

  group('planBulkFixes', () {
    test('keeps non-overlapping candidates', () {
      final plan = planBulkFixes([
        _cand('r1', [_edit(0, 2, 'a')]),
        _cand('r2', [_edit(10, 2, 'b')]),
      ]);
      expect(plan.accepted.map((c) => c.ruleName), ['r1', 'r2']);
      expect(plan.skipped, isEmpty);
    });

    test('skips the later of two overlapping candidates as overlap', () {
      final plan = planBulkFixes([
        _cand('late', [_edit(3, 4, 'b')], line: 2),
        _cand('early', [_edit(0, 5, 'a')]),
      ]);
      // Ordered by offset, so the earlier edit wins regardless of input order.
      expect(plan.accepted.single.ruleName, 'early');
      expect(plan.skipped.single.ruleName, 'late');
      expect(plan.skipped.single.reason, BulkFixSkipReason.overlap);
      expect(plan.skipped.single.line, 2);
    });

    test('identical edits are deduplicated, not skipped', () {
      // Two fixes adding the same import: apply it once, accept both.
      final import = _edit(0, 0, "import 'x.dart';\n");
      final plan = planBulkFixes([
        _cand('r1', [import, _edit(20, 1, 'a')]),
        _cand('r2', [import, _edit(40, 1, 'b')]),
      ]);
      expect(plan.accepted, hasLength(2));
      expect(plan.skipped, isEmpty);
      final allEdits = plan.accepted.expand((c) => c.edits).toList();
      expect(allEdits.where((e) => e.offset == 0), hasLength(1));
    });

    test('seed edits from an earlier batch block overlapping candidates', () {
      final plan = planBulkFixes(
        [
          _cand('r1', [_edit(0, 5, 'a')]),
        ],
        seed: [_edit(2, 2, 'z')],
      );
      expect(plan.accepted, isEmpty);
      expect(plan.skipped.single.reason, BulkFixSkipReason.overlap);
    });
  });

  group('applyBulkFixEdits', () {
    test('applies edits from the end so offsets stay valid', () {
      final out = applyBulkFixEdits('abcdef', [
        _edit(0, 1, 'X'),
        _edit(4, 2, 'YZW'),
      ]);
      expect(out, 'XbcdYZW');
    });

    test('clamps an out-of-range edit instead of throwing', () {
      expect(applyBulkFixEdits('abc', [_edit(10, 5, '!')]), 'abc!');
    });
  });

  group('wire conversion', () {
    test('offsetToLspPosition counts lines and keeps \\r on the line', () {
      const text = 'ab\r\ncd\nef';
      expect(offsetToLspPosition(text, 0), {'line': 0, 'character': 0});
      expect(offsetToLspPosition(text, 4), {'line': 1, 'character': 0});
      expect(offsetToLspPosition(text, 8), {'line': 2, 'character': 1});
    });

    test('candidateToJson carries rule, title, alternatives and ranges', () {
      final c = _cand('r1', [_edit(3, 1, 'Z')]);
      final json = candidateToJson(c, (_) => 'ab\ncd')!;
      expect(json['rule'], 'r1');
      expect(json['source'], bulkFixSourceSaropa);
      expect(json['alternatives'], 1);
      final edit = (json['edits']! as List).single as Map;
      expect(edit['newText'], 'Z');
      expect((edit['range']! as Map)['start'], {'line': 1, 'character': 0});
    });

    test('candidateToJson is null when an edited file is unreadable', () {
      final c = _cand('r1', [_edit(0, 1, 'Z')]);
      expect(candidateToJson(c, (_) => null), isNull);
    });

    test('skipToJson uses the enum name as reason', () {
      const s = BulkFixSkip(
        ruleName: 'r',
        filePath: '/p/a.dart',
        line: 3,
        reason: BulkFixSkipReason.unsavedBuffer,
      );
      expect(skipToJson(s)['reason'], 'unsavedBuffer');
    });
  });
}
