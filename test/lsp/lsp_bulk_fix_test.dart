/// End-to-end checks of the bulk-fix requests (`saropa/bulkFixSummary`,
/// `saropa/bulkFixCollect`) through the real `bin/lsp_server.dart`.
///
/// Why end-to-end: the requests depend on the server's per-file diagnostic
/// cache, its unsaved-buffer tracking, and its capability advertisement —
/// state no unit test of the shared planner can reach.
@Timeout(Duration(minutes: 4))
@Tags(['slow'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/lsp/lsp_test_hooks.dart';
import 'package:test/test.dart';

import '../support/safe_delete.dart';

/// Rule the fixture triggers once per `print()` call; it has a real fix
/// generator, so a bulk collect always yields a candidate for it.
const _rule = 'prefer_logger_over_print';

void main() {
  late Directory dir;
  late String project;
  late String mainUri;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('saropa_lsp_bulk_');
    // Resolve 8.3 short names so the server's paths and ours agree.
    project = dir.resolveSymbolicLinksSync();
    _write(
      project,
      'pubspec.yaml',
      "name: t\nenvironment:\n  sdk: '>=3.0.0 <4.0.0'\n",
    );
    _write(
      project,
      'analysis_options.yaml',
      'saropa_lints:\n  tier: pedantic\n',
    );
    _write(project, 'lib/main.dart', "void f() {\n  print('a');\n}\n");
    mainUri = Uri.file(p.join(project, 'lib', 'main.dart')).toString();
  });

  tearDown(() => safeDeleteDir(dir));

  test('initialize advertises the bulk-fix protocol version', () async {
    final lsp = await _Session.start(project);
    final init = await lsp.response(1);
    final caps = (init['result']! as Map)['capabilities']! as Map;
    expect((caps['experimental']! as Map)['saropaBulkFix'], 1);
  });

  test('summary counts the fixable finding by rule and file', () async {
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    final summary = await lsp.request('saropa/bulkFixSummary', {});
    expect(summary['ready'], isTrue);
    expect((summary['byRule']! as Map)[_rule], greaterThanOrEqualTo(1));
    expect((summary['files']! as List).single, endsWith('main.dart'));
  });

  test('summary with a rule filter excludes other rules', () async {
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    final summary = await lsp.request('saropa/bulkFixSummary', {
      'rule': 'no_such_rule_for_bulk_fix_test',
    });
    expect(summary['fixes'], 0);
  });

  test('collect returns the real fix, never an ignore action', () async {
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    final result = await lsp.request('saropa/bulkFixCollect', {
      'uris': [mainUri],
      'rule': _rule,
    });
    final candidates = (result['candidates']! as List).cast<Map>();
    expect(candidates, isNotEmpty);
    expect(candidates.first['rule'], _rule);
    expect(candidates.first['edits'], isNotEmpty);
    expect(
      candidates.map((c) => c['title'] as String),
      everyElement(isNot(startsWith('Ignore'))),
    );
  });

  test('collect skips a file with unsaved edits and says why', () async {
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    // A line inserted above the finding: disk-based edits would misplace.
    lsp.send({
      'method': 'textDocument/didChange',
      'params': {
        'textDocument': {'uri': mainUri, 'version': 2},
        'contentChanges': [
          {'text': "// new\nvoid f() {\n  print('a');\n}\n"},
        ],
      },
    });
    final result = await lsp.request('saropa/bulkFixCollect', {
      'uris': [mainUri],
    });
    expect(result['candidates'], isEmpty);
    final reasons = (result['skipped']! as List).map(
      (s) => (s as Map)['reason'],
    );
    expect(reasons, everyElement('unsavedBuffer'));
    expect(reasons, isNotEmpty);
  });

  test('a closed file stays in the workspace Fix All summary', () async {
    // Regression: didClose deleted the cached diagnostics, so a workspace
    // Fix All silently omitted every file that had been opened and closed.
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    lsp.send({
      'method': 'textDocument/didClose',
      'params': {
        'textDocument': {'uri': mainUri},
      },
    });
    final summary = await lsp.request('saropa/bulkFixSummary', {});
    expect((summary['files']! as List).single, endsWith('main.dart'));
  });

  test('a buffer restored unsaved via didOpen is skipped, not fixed', () async {
    // Regression: only didChange text was recorded, so a dirty buffer that
    // arrived through didOpen (window reload) passed as saved.
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    lsp.send({
      'method': 'textDocument/didOpen',
      'params': {
        'textDocument': {
          'uri': mainUri,
          'languageId': 'dart',
          'version': 1,
          'text': "// unsaved\nvoid f() {\n  print('a');\n}\n",
        },
      },
    });
    final result = await lsp.request('saropa/bulkFixCollect', {
      'uris': [mainUri],
    });
    expect(result['candidates'], isEmpty);
    final reasons = (result['skipped']! as List).map(
      (s) => (s as Map)['reason'],
    );
    expect(reasons, isNotEmpty);
    expect(reasons, everyElement('unsavedBuffer'));
  });

  test(
    'codeAction re-analyzes a file changed on disk without didSave',
    () async {
      // Regression: cached diagnostics kept their old lines after an on-disk
      // change (git checkout), so the fix landed on the wrong text.
      final lsp = await _Session.start(project);
      await lsp.waitForDiagnostics('main.dart');
      final file = File(p.join(project, 'lib', 'main.dart'))
        ..writeAsStringSync("// a\n// b\nvoid f() {\n  print('a');\n}\n");
      // Force a distinct mtime even on coarse-grained file systems.
      file.setLastModifiedSync(DateTime.now().add(const Duration(minutes: 1)));
      final actions = await lsp.requestList('textDocument/codeAction', {
        'textDocument': {'uri': mainUri},
        'range': {
          'start': {'line': 3, 'character': 2},
          'end': {'line': 3, 'character': 2},
        },
        'context': {'diagnostics': <Object?>[]},
      });
      final fix = actions.cast<Map>().firstWhere(
        (a) => !(a['title'] as String).startsWith('Ignore'),
      );
      final changes = (fix['edit'] as Map)['documentChanges'] as List;
      // Start lines of every edit (an import insertion may sit at line 0).
      final lines = [
        for (final change in changes)
          for (final e in (change as Map)['edits'] as List)
            (((e as Map)['range'] as Map)['start'] as Map)['line'],
      ];
      // The print() call is now on line 3 (0-based); the old cache said 1.
      expect(lines, contains(3));
      expect(lines, isNot(contains(1)));
    },
  );

  test(
    'a saved file with mixed CRLF/LF breaks is not read as unsaved',
    () async {
      // Regression: the buffer VS Code sends has its breaks unified, and the
      // byte-for-byte comparison with the mixed-break disk text called every
      // such file unsaved, so Fix All skipped all of its findings.
      _write(project, 'lib/main.dart', "void f() {\r\n  print('a');\n}\n");
      final lsp = await _Session.start(project);
      await lsp.waitForDiagnostics('main.dart');
      lsp.send(_didOpen(mainUri, "void f() {\n  print('a');\n}\n"));
      final result = await lsp.request('saropa/bulkFixCollect', {
        'uris': [mainUri],
        'rule': _rule,
      });
      expect(result['candidates'], isNotEmpty);
      expect(result['skipped'], isEmpty);
    },
  );

  test(
    'collect returns the exact text every edited file was positioned on',
    () async {
      // Regression: the client could only snapshot after the batch returned,
      // so a save during collection went unnoticed. The server now sends the
      // text itself (no hash to collide or drift between Dart and TypeScript).
      final lsp = await _Session.start(project);
      await lsp.waitForDiagnostics('main.dart');
      final result = await lsp.request('saropa/bulkFixCollect', {
        'uris': [mainUri],
        'rule': _rule,
      });
      final texts = (result['fileTexts']! as Map).cast<String, Object?>();
      final disk = File(p.join(project, 'lib', 'main.dart')).readAsStringSync();
      final mainText = texts.entries
          .firstWhere((e) => e.key.endsWith('main.dart'))
          .value;
      expect(mainText, disk);
      expect(result.containsKey('fileStamps'), isFalse);
    },
  );

  test('a failed re-analysis is reported, cleared and retried', () async {
    // The real server path end to end (it was only unit-tested through the
    // ledger): the test hook makes the analysis of a marked file throw.
    final lsp = await _Session.start(project, testHooks: true);
    await lsp.waitForDiagnostics('main.dart', ruleCount: (_rule, 1));
    _touch(
      project,
      "// $lspTestFailAnalysisMarker\nvoid f() {\n  print('a');\n}\n",
    );
    final failed = await lsp.request('saropa/bulkFixSummary', {});
    // Stale findings dropped (no fix counted at old offsets), file reported.
    expect(failed['failedFiles'], 1);
    expect(failed['files'], isEmpty);
    await lsp.waitForDiagnostics('main.dart', empty: true);
    // Repaired: the next summary retries the failed file and counts it.
    _touch(project, "void f() {\n  print('a');\n}\n");
    final repaired = await lsp.request('saropa/bulkFixSummary', {});
    expect(repaired['failedFiles'], 0);
    expect((repaired['files']! as List).single, endsWith('main.dart'));
  });

  test('a canceled summary answers with the request-canceled error', () async {
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    _touch(project, "void f() {\n  print('b');\n}\n");
    // Cancel queued before the request: the summary must see it at its
    // first check instead of re-analyzing and answering normally.
    const id = 900;
    lsp.send({
      'method': r'$/cancelRequest',
      'params': {'id': id},
    });
    lsp.send({'id': id, 'method': 'saropa/bulkFixSummary', 'params': {}});
    final reply = await lsp.response(id);
    expect((reply['error']! as Map)['code'], -32800);
    // The server keeps working: a fresh summary still answers.
    final next = await lsp.request('saropa/bulkFixSummary', {});
    expect(next['ready'], isTrue);
  });

  test(
    'a deleted file is forgotten and its squiggles cleared on didClose',
    () async {
      // Regression: didClose kept the cache of a deleted or renamed file, so
      // it stayed in every Fix All summary and in the Problems panel.
      final lsp = await _Session.start(project);
      await lsp.waitForDiagnostics('main.dart');
      File(p.join(project, 'lib', 'main.dart')).deleteSync();
      lsp.send({
        'method': 'textDocument/didClose',
        'params': {
          'textDocument': {'uri': mainUri},
        },
      });
      await lsp.waitForDiagnostics('main.dart', empty: true);
      final summary = await lsp.request('saropa/bulkFixSummary', {});
      expect(summary['files'], isEmpty);
      expect(summary['analyzedFiles'], 0);
    },
  );

  test('a file deleted without didClose leaves the summary', () async {
    // Same leak through the summary's freshness check (git, terminal rm).
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    File(p.join(project, 'lib', 'main.dart')).deleteSync();
    final summary = await lsp.request('saropa/bulkFixSummary', {});
    expect(summary['files'], isEmpty);
    await lsp.waitForDiagnostics('main.dart', empty: true);
  });

  test('summary re-analyzes a cached file changed on disk', () async {
    // Regression: the summary skipped any cached file (and never checked
    // the workspace scope), so it counted the findings of the old text.
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    final before = await lsp.request('saropa/bulkFixSummary', {});
    final beforeCount = (before['byRule']! as Map)[_rule] as int;
    _touch(project, "void f() {\n  print('a');\n  print('b');\n}\n");
    final listed = await lsp.request('saropa/bulkFixSummary', {
      'uris': [mainUri],
    });
    expect((listed['byRule']! as Map)[_rule], beforeCount + 1);
    _touch(
      project,
      "void f() {\n  print('a');\n  print('b');\n  print('c');\n}\n",
    );
    final workspace = await lsp.request('saropa/bulkFixSummary', {});
    expect((workspace['byRule']! as Map)[_rule], beforeCount + 2);
    expect(workspace['failedFiles'], 0);
  });

  test(
    'the workspace scan re-analyzes a file changed after its analysis',
    () async {
      // Regression: the startup scan skipped every file already cached (by an
      // earlier didSave), even one queued because its mtime had changed.
      final lsp = await _Session.start(project, scanDelaySeconds: 6);
      // didSave is ignored until the analyzer is ready; repeat until it lands.
      final saved = lsp.waitForDiagnostics('main.dart');
      for (var i = 0; i < 120; i++) {
        lsp.send({
          'method': 'textDocument/didSave',
          'params': {
            'textDocument': {'uri': mainUri},
          },
        });
        final done = await saved
            .then((_) => true)
            .timeout(const Duration(milliseconds: 500), onTimeout: () => false);
        if (done) break;
      }
      _touch(project, "void f() {\n  print('a');\n  print('b');\n}\n");
      // Only the scan can publish two findings: nothing else re-analyzes.
      // Bounded so the old behavior fails in a minute, not at the suite timeout.
      await lsp
          .waitForDiagnostics('main.dart', ruleCount: (_rule, 2))
          .timeout(const Duration(seconds: 60));
    },
  );

  test('collect reports a file it has no analysis for as skipped', () async {
    // Regression: a requested file with no cached analysis (deleted, failed
    // or excluded since the summary) was silently omitted from the result.
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    File(p.join(project, 'lib', 'main.dart')).deleteSync();
    final result = await lsp.request('saropa/bulkFixCollect', {
      'uris': [mainUri],
      'rule': _rule,
    });
    expect(result['candidates'], isEmpty);
    final skip = (result['skipped']! as List).cast<Map>().single;
    expect(skip['reason'], 'unresolved');
    expect(skip['uri'] as String, endsWith('main.dart'));
    expect(skip['line'], 0);
  });

  test('a closed file outside the workspace scan leaves Fix All', () async {
    // Regression: didClose kept the cache of a file the workspace scan never
    // covers (generated code, a folder outside scanDirectories), so a
    // workspace Fix All edited it. extra/ is outside this session's
    // ['lib'] scan, and the rule reports there (in this fixture it reported
    // nothing under bin/ or build/, so those cannot carry the check).
    _write(project, 'extra/tool.dart', "void g() {\n  print('t');\n}\n");
    final toolUri = Uri.file(p.join(project, 'extra', 'tool.dart')).toString();
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    lsp.send({
      'method': 'textDocument/didSave',
      'params': {
        'textDocument': {'uri': toolUri},
      },
    });
    await lsp
        .waitForDiagnostics('tool.dart')
        .timeout(const Duration(seconds: 60));
    // Open: still excluded from the workspace scope, file scope keeps it.
    final open = await lsp.request('saropa/bulkFixSummary', {});
    expect(open['files'], isNot(contains(endsWith('tool.dart'))));
    final fileScope = await lsp.request('saropa/bulkFixSummary', {
      'uris': [toolUri],
    });
    expect((fileScope['files']! as List).single, endsWith('tool.dart'));
    lsp.send({
      'method': 'textDocument/didClose',
      'params': {
        'textDocument': {'uri': toolUri},
      },
    });
    await lsp
        .waitForDiagnostics('tool.dart', empty: true)
        .timeout(const Duration(seconds: 60));
    final closed = await lsp.request('saropa/bulkFixSummary', {});
    expect((closed['files']! as List).single, endsWith('main.dart'));
  });

  test(
    'collect sends the analyzer text its edits were positioned on',
    () async {
      // Regression: fileTexts was a fresh disk read, so a change the analyzer
      // had not seen matched the client's snapshot while the edits still
      // belonged to the older text. The mtime is restored so the server's
      // freshness check cannot notice the rewrite; only the text differs.
      final lsp = await _Session.start(project);
      await lsp.waitForDiagnostics('main.dart');
      final file = File(p.join(project, 'lib', 'main.dart'));
      final analyzed = file.readAsStringSync();
      final mtime = file.lastModifiedSync();
      file
        ..writeAsStringSync("// pad\nvoid f() {\n  print('a');\n}\n")
        ..setLastModifiedSync(mtime);
      final result = await lsp.request('saropa/bulkFixCollect', {
        'uris': [mainUri],
        'rule': _rule,
      });
      final texts = (result['fileTexts']! as Map).cast<String, Object?>();
      final sent = texts.entries.firstWhere((e) => e.key.endsWith('main.dart'));
      expect(sent.value, analyzed);
    },
  );

  test('a file deleted after close is cleared on the watcher event', () async {
    // Regression: a closed file deleted later sent no didClose, so its
    // squiggles stayed in the Problems panel until a Fix All checked it.
    final lsp = await _Session.start(project);
    await lsp.waitForDiagnostics('main.dart');
    lsp.send({
      'method': 'textDocument/didClose',
      'params': {
        'textDocument': {'uri': mainUri},
      },
    });
    File(p.join(project, 'lib', 'main.dart')).deleteSync();
    lsp.send({
      'method': 'workspace/didChangeWatchedFiles',
      'params': {
        'changes': [
          {'uri': mainUri, 'type': 3},
        ],
      },
    });
    // Bounded: the old server ignored the notification and never cleared.
    await lsp
        .waitForDiagnostics('main.dart', empty: true)
        .timeout(const Duration(seconds: 30));
  });

  test('a request whose handler throws still gets an error response', () async {
    // Regression: the throw reached only the queue's catch, which logged it
    // and sent nothing, so the client waited on the request forever.
    final lsp = await _Session.start(project);
    const id = 901;
    lsp.send({
      'id': id,
      'method': 'textDocument/codeAction',
      'params': {
        // Not a file URI: converting it to a path throws in the handler.
        'textDocument': {'uri': 'untitled:Untitled-1'},
        'range': {
          'start': {'line': 0, 'character': 0},
          'end': {'line': 0, 'character': 0},
        },
      },
    });
    final reply = await lsp.response(id).timeout(const Duration(seconds: 30));
    expect((reply['error']! as Map)['code'], -32603);
    // The server keeps answering afterwards.
    await lsp.waitForDiagnostics('main.dart');
    final next = await lsp.request('saropa/bulkFixSummary', {});
    expect(next['ready'], isTrue);
  });
}

/// A `didOpen` notification for [uri] carrying [text].
Map<String, Object?> _didOpen(String uri, String text) => {
  'method': 'textDocument/didOpen',
  'params': {
    'textDocument': {
      'uri': uri,
      'languageId': 'dart',
      'version': 1,
      'text': text,
    },
  },
};

/// Rewrites lib/main.dart with [text] and a distinct future mtime, so the
/// change is visible even on file systems with coarse timestamps.
void _touch(String project, String text) {
  File(p.join(project, 'lib', 'main.dart'))
    ..writeAsStringSync(text)
    ..setLastModifiedSync(DateTime.now().add(Duration(minutes: ++_touchCount)));
}

/// Bumped per [_touch] so consecutive rewrites get different mtimes.
var _touchCount = 0;

/// Writes [text] to [relative] under [project], creating parent folders.
void _write(String project, String relative, String text) {
  final file = File(p.join(project, relative));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
}

/// One running language server plus a framed-message reader. A trimmed
/// copy of the session in lsp_code_action_test.dart with a generic
/// request helper; kept separate so each test file stays self-contained.
class _Session {
  _Session._(this._server) {
    // latin1 keeps one char per byte so Content-Length applies directly.
    _server.stdout.transform(latin1.decoder).listen(_onChunk);
  }

  final Process _server;
  final _messages = StreamController<Map<String, Object?>>.broadcast();
  final _backlog = <Map<String, Object?>>[];
  var _buffer = '';
  var _nextId = 100;

  /// Spawns the server on [project] with a lib/-only scan, immediate unless
  /// [scanDelaySeconds] defers it (to act before the scan runs). With
  /// [testHooks], the server's fault-injection seam is enabled.
  static Future<_Session> start(
    String project, {
    int scanDelaySeconds = 0,
    bool testHooks = false,
  }) async {
    final root = Directory.current.path;
    final server = await Process.start(
      Platform.resolvedExecutable,
      [
        '--packages=${p.join(root, '.dart_tool', 'package_config.json')}',
        p.join(root, 'bin', 'lsp_server.dart'),
      ],
      workingDirectory: project,
      environment: {if (testHooks) lspTestHooksEnvVar: '1'},
    );
    // Wait for the exit so Windows releases the temp project before deletion.
    addTearDown(() async {
      server.kill();
      await server.exitCode;
    });
    unawaited(server.stderr.drain<void>());
    final session = _Session._(server);
    session.send({
      'id': 1,
      'method': 'initialize',
      'params': {
        'rootUri': Uri.directory(project).toString(),
        'initializationOptions': {
          'workspaceScanDelay': scanDelaySeconds,
          'scanDirectories': ['lib'],
        },
      },
    });
    session.send({'method': 'initialized', 'params': <String, Object?>{}});
    return session;
  }

  /// LSP framing: a Content-Length header, a blank line, then the body.
  void send(Map<String, Object?> message) {
    final body = utf8.encode(jsonEncode({'jsonrpc': '2.0', ...message}));
    _server.stdin.add(ascii.encode('Content-Length: ${body.length}\r\n\r\n'));
    _server.stdin.add(body);
  }

  /// Splits complete frames out of the stdout buffer.
  void _onChunk(String chunk) {
    _buffer += chunk;
    final header = RegExp(r'Content-Length: (\d+)\r\n\r\n');
    for (var m = header.firstMatch(_buffer); m != null;) {
      final end = m.end + int.parse(m.group(1)!);
      if (_buffer.length < end) break;
      final text = utf8.decode(latin1.encode(_buffer.substring(m.end, end)));
      _buffer = _buffer.substring(end);
      m = header.firstMatch(_buffer);
      final message = (jsonDecode(text) as Map).cast<String, Object?>();
      _backlog.add(message);
      _messages.add(message);
    }
  }

  /// First message (past or future) matching [test]; fails fast if the
  /// server exits first instead of hanging until the test timeout.
  Future<Map<String, Object?>> _firstWhere(
    bool Function(Map<String, Object?>) test,
  ) {
    for (final m in _backlog) {
      if (test(m)) return Future.value(m);
    }
    final exited = _server.exitCode.then<Map<String, Object?>>(
      (code) => throw StateError('language server exited with code $code'),
    );
    return Future.any([_messages.stream.firstWhere(test), exited]);
  }

  /// The response to request [id].
  Future<Map<String, Object?>> response(int id) =>
      _firstWhere((m) => m['id'] == id);

  /// Waits for a publishDiagnostics for a URI ending in [fileName]; with
  /// [empty], only one clearing the file; with [ruleCount], only one holding
  /// exactly that many findings of that rule.
  Future<void> waitForDiagnostics(
    String fileName, {
    bool empty = false,
    (String, int)? ruleCount,
  }) => _firstWhere((m) {
    if (m['method'] != 'textDocument/publishDiagnostics') return false;
    final params = m['params'] as Map;
    if (!(params['uri'] as String).endsWith(fileName)) return false;
    final diagnostics = params['diagnostics'] as List;
    if (empty && diagnostics.isNotEmpty) return false;
    if (ruleCount == null) return true;
    final (rule, count) = ruleCount;
    return diagnostics.where((d) => (d as Map)['code'] == rule).length == count;
  });

  /// Sends request [method] and returns its `result` map.
  Future<Map<String, Object?>> request(
    String method,
    Map<String, Object?> params,
  ) async {
    final id = _nextId++;
    send({'id': id, 'method': method, 'params': params});
    final reply = await response(id);
    return ((reply['result'] as Map?) ?? const {}).cast<String, Object?>();
  }

  /// Sends request [method] whose `result` is a list (codeAction).
  Future<List<Object?>> requestList(
    String method,
    Map<String, Object?> params,
  ) async {
    final id = _nextId++;
    send({'id': id, 'method': method, 'params': params});
    final reply = await response(id);
    return (reply['result'] as List?) ?? const [];
  }
}
