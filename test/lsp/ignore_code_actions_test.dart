/// Unit tests for the language server's ignore-comment edit planner and its
/// URI cache key. Each test applies the planned insertion and asserts on the
/// resulting text, so placement errors show up as readable diffs.
library;

import 'package:saropa_lints/src/lsp/ignore_code_actions.dart';
import 'package:saropa_lints/src/lsp/lsp_document_key.dart';
import 'package:test/test.dart';

/// Applies [edit] to [content] (positions are 0-based line/character).
String _apply(String content, IgnoreInsertion? edit) {
  expect(edit, isNotNull, reason: 'expected an insertion');
  final lines = content.split('\n');
  var offset = 0;
  for (var i = 0; i < edit!.line; i++) {
    offset += lines[i].length + 1;
  }
  return content.replaceRange(
    offset + edit.character,
    offset + edit.character,
    edit.text,
  );
}

void main() {
  group('lspDocumentKey', () {
    test('VS Code and Dart spellings of one Windows file agree', () {
      // The repro: these two raw strings differ, which is why the cache
      // missed for workspace-scanned files.
      const vsCode = 'file:///d%3A/src/a.dart';
      final dart = Uri.file(r'D:\src\a.dart', windows: true).toString();
      expect(dart, isNot(vsCode));
      expect(lspDocumentKey(dart), lspDocumentKey(vsCode));
      expect(lspDocumentKey(vsCode), 'file:///d:/src/a.dart');
    });

    test('key stays a usable file URI', () {
      final key = lspDocumentKey('file:///d%3A/my%20dir/a.dart');
      expect(Uri.parse(key).toFilePath(windows: true), r'd:\my dir\a.dart');
    });

    test('POSIX and non-file URIs are left as they are', () {
      expect(lspDocumentKey('file:///home/a.dart'), 'file:///home/a.dart');
      expect(lspDocumentKey('untitled:Untitled-1'), 'untitled:Untitled-1');
    });
  });

  group('lineIgnore', () {
    test('inserts above with the target line indentation', () {
      const src = 'void f() {\n    print(1);\n}\n';
      final out = _apply(src, IgnoreEditPlanner(src).lineIgnore('r', 1));
      expect(out, 'void f() {\n    // ignore: r\n    print(1);\n}\n');
    });

    test('keeps CRLF line endings', () {
      const src = 'void f() {\r\n  print(1);\r\n}\r\n';
      final out = _apply(src, IgnoreEditPlanner(src).lineIgnore('r', 1));
      expect(out, 'void f() {\r\n  // ignore: r\r\n  print(1);\r\n}\r\n');
    });

    test('merges into a standalone ignore above, keeping the reason', () {
      const src = 'void f() {\r\n  // ignore: a -- why\r\n  print(1);\r\n}\r\n';
      final out = _apply(src, IgnoreEditPlanner(src).lineIgnore('r', 2));
      expect(
        out,
        'void f() {\r\n  // ignore: a, r -- why\r\n  print(1);\r\n}\r\n',
      );
    });

    test('does not merge into an ignore_for_file above', () {
      const src = '// ignore_for_file: a\nvoid f() {}\n';
      final out = _apply(src, IgnoreEditPlanner(src).lineIgnore('r', 1));
      expect(out, '// ignore_for_file: a\n// ignore: r\nvoid f() {}\n');
    });

    test('no line action when the line starts inside a multi-line string', () {
      const src = "var s = '''\nabc\n''';\n";
      expect(IgnoreEditPlanner(src).lineIgnore('r', 1), isNull);
      expect(IgnoreEditPlanner(src).lineIgnore('r', 2), isNull);
    });

    test('directive-looking text inside a string is not merged into', () {
      const src = "var s = '''\n// ignore: a\n''';\nvar t = 1;\n";
      // Line 3 is code; the line above it is string content, not a comment.
      final out = _apply(src, IgnoreEditPlanner(src).lineIgnore('r', 3));
      expect(
        out,
        "var s = '''\n// ignore: a\n''';\n// ignore: r\nvar t = 1;\n",
      );
    });

    test('line after a closed multi-line string is offered', () {
      const src = "var s = '''\nabc''';\nvar t = 1;\n";
      expect(IgnoreEditPlanner(src).lineIgnore('r', 2), isNotNull);
    });
  });

  group('fileIgnore', () {
    test('no header: goes first, blank line before code', () {
      const src = "import 'a.dart';\n";
      final out = _apply(src, IgnoreEditPlanner(src).fileIgnore('r'));
      expect(out, "// ignore_for_file: r\n\nimport 'a.dart';\n");
    });

    test('after a copyright header, separated by blank lines', () {
      const src = '// Copyright x\n// License y\n\nvoid f() {}\n';
      final out = _apply(src, IgnoreEditPlanner(src).fileIgnore('r'));
      expect(
        out,
        '// Copyright x\n// License y\n\n// ignore_for_file: r\n\nvoid f() {}\n',
      );
    });

    test('before a library doc comment, not between it and library', () {
      const src = '/// Docs.\nlibrary;\n';
      final out = _apply(src, IgnoreEditPlanner(src).fileIgnore('r'));
      expect(out, '// ignore_for_file: r\n\n/// Docs.\nlibrary;\n');
    });

    test('after a block-comment header, CRLF kept', () {
      const src = '/*\r\n * License\r\n */\r\nvoid f() {}\r\n';
      final out = _apply(src, IgnoreEditPlanner(src).fileIgnore('r'));
      expect(
        out,
        '/*\r\n * License\r\n */\r\n\r\n// ignore_for_file: r\r\n\r\nvoid f() {}\r\n',
      );
    });

    test('merges into an existing ignore_for_file', () {
      const src = '// ignore_for_file: a, b\r\nvoid f() {}\r\n';
      final out = _apply(src, IgnoreEditPlanner(src).fileIgnore('r'));
      expect(out, '// ignore_for_file: a, b, r\r\nvoid f() {}\r\n');
    });

    test('already listed (prefixed form) yields no edit', () {
      const src = '// ignore_for_file: saropa_lints/r\nvoid f() {}\n';
      expect(IgnoreEditPlanner(src).fileIgnore('r'), isNull);
    });
  });

  // Pins the exact lightbulb labels, since editors show them verbatim.
  test('action titles name the rule and the line or file scope', () {
    expect(ignoreLineActionTitle('r'), 'Ignore r for this line');
    expect(ignoreFileActionTitle('r'), 'Ignore r for this file');
  });
}
