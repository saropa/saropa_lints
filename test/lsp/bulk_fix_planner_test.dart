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

    test('identical edits are not skipped and stay on every dependent', () {
      // Two fixes adding the same import: accept both, and each keeps the
      // import so dropping one fix (unchecked in the preview) cannot strip
      // the import the other fix needs.
      final import = _edit(0, 0, "import 'x.dart';\n");
      final plan = planBulkFixes([
        _cand('r1', [import, _edit(20, 1, 'a')]),
        _cand('r2', [import, _edit(40, 1, 'b')]),
      ]);
      expect(plan.accepted, hasLength(2));
      expect(plan.skipped, isEmpty);
      for (final c in plan.accepted) {
        expect(c.edits.where((e) => e.offset == 0), hasLength(1));
      }
    });

    test('a shared edit is written once when both dependents apply', () {
      final import = _edit(0, 0, 'I;');
      final plan = planBulkFixes([
        _cand('r1', [import, _edit(2, 1, 'A')]),
        _cand('r2', [import, _edit(4, 1, 'B')]),
      ]);
      final all = plan.accepted.expand((c) => c.edits).toList();
      expect(applyBulkFixEdits('xxxxxx', all), 'I;xxAxBx');
    });

    test('the second dependent alone still carries the shared edit', () {
      // Regression: the shared edit used to belong only to the first
      // candidate, so applying the second alone lost the import.
      final import = _edit(0, 0, 'I;');
      final plan = planBulkFixes([
        _cand('r1', [import, _edit(2, 1, 'A')]),
        _cand('r2', [import, _edit(4, 1, 'B')]),
      ]);
      expect(applyBulkFixEdits('xxxxxx', plan.accepted[1].edits), 'I;xxxxBx');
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

  group('large runs', () {
    test('plans and applies 5,000 fixes in one file sharing an import', () {
      // A rule firing on every line of a generated file: thousands of
      // candidates in one file, all adding the same import. Checks the plan
      // and the applied text stay correct at that size, and that neither
      // step degrades into minutes of work.
      const lines = 5000;
      // A header line first: an insertion at 0 touching a replacement at 0
      // is a conflict by design, and this test is about scale, not that.
      const header = '//h\n';
      final content = header + List.filled(lines, 'abc;\n').join();
      const import = "import 'log.dart';\n";
      final candidates = [
        for (var i = 0; i < lines; i++)
          _cand('per_line', [
            _edit(0, 0, import),
            _edit(header.length + i * 5, 3, 'xyz'),
          ], line: i + 2),
      ];
      final watch = Stopwatch()..start();
      final plan = planBulkFixes(candidates);
      final fixed = applyBulkFixEdits(content, [
        for (final c in plan.accepted) ...c.edits,
      ]);
      watch.stop();
      expect(plan.accepted, hasLength(lines));
      expect(plan.skipped, isEmpty);
      // The shared import is written once, every line is rewritten.
      expect(fixed, import + header + List.filled(lines, 'xyz;\n').join());
      // Generous bound so a slow CI machine does not flake.
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    });

    test('dedups 60,000 edits by key, not by pairwise scan', () {
      // Regression: applyBulkFixEdits checked each edit against every kept
      // edit (`unique.any`), quadratic in the edit count; 10,000 distinct
      // edits each repeated 6 times (a shared import per fix) took seconds.
      const distinct = 10000;
      final content = List.filled(distinct, 'a').join();
      final edits = [
        for (var copy = 0; copy < 6; copy++)
          for (var i = 0; i < distinct; i++) _edit(i, 1, 'b'),
      ];
      final watch = Stopwatch()..start();
      final fixed = applyBulkFixEdits(content, edits);
      watch.stop();
      // Each duplicate applied once: every 'a' becomes exactly one 'b'.
      expect(fixed, List.filled(distinct, 'b').join());
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });
  });
}
