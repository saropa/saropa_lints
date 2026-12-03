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
}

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

  /// Spawns the server on [project] with an immediate lib/-only scan.
  static Future<_Session> start(String project) async {
    final root = Directory.current.path;
    final server = await Process.start(Platform.resolvedExecutable, [
      '--packages=${p.join(root, '.dart_tool', 'package_config.json')}',
      p.join(root, 'bin', 'lsp_server.dart'),
    ], workingDirectory: project);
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
          'workspaceScanDelay': 0,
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

  /// Waits for a publishDiagnostics for a URI ending in [fileName].
  Future<void> waitForDiagnostics(String fileName) => _firstWhere((m) {
    if (m['method'] != 'textDocument/publishDiagnostics') return false;
    return ((m['params'] as Map)['uri'] as String).endsWith(fileName);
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
}
