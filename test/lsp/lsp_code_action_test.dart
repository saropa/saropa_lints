/// End-to-end checks of `textDocument/codeAction` through the real
/// `bin/lsp_server.dart` over JSON-RPC on stdio.
///
/// Why end-to-end: the bugs these guard against live in the server's own
/// state handling (the per-file diagnostic cache and how it is keyed), which
/// no unit test of a helper can reach. The server is a separate process, so
/// the only honest proof is to drive it the way VS Code does.
@Timeout(Duration(minutes: 4))
@Tags(['slow'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/safe_delete.dart';

/// Rule the fixture triggers once per `print()` call. It has a real fix
/// generator (`PreferLoggerOverPrintFix`), so a cache hit always yields at
/// least one action even without the ignore actions.
const _rule = 'prefer_logger_over_print';

void main() {
  late Directory dir;
  late String project;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('saropa_lsp_action_');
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
  });

  tearDown(() => safeDeleteDir(dir));

  test('workspace-scanned file gets fixes for a VS Code-encoded URI', () async {
    final lsp = await _LspSession.start(project);
    // The file is never opened or saved: its diagnostics come only from
    // the startup workspace scan, which is the path that keyed the cache
    // with Uri.file() instead of the client's URI form.
    await lsp.waitForDiagnostics('main.dart');
    final mainPath = p.join(project, 'lib', 'main.dart');
    final actions = await lsp.codeActions(vsCodeStyleUri(mainPath), line: 1);
    expect(actions, isNotEmpty);
  });

  test('control: the same file gets fixes for a Dart-form URI', () async {
    // Proves the fixture yields actions at all, so a failure of the test
    // above can only come from the URI form, not from the rule or its fix.
    final lsp = await _LspSession.start(project);
    await lsp.waitForDiagnostics('main.dart');
    final mainUri = Uri.file(p.join(project, 'lib', 'main.dart')).toString();
    final actions = await lsp.codeActions(mainUri, line: 1);
    expect(actions, isNotEmpty);
  });

  test('ignore actions follow the real fix and are never preferred', () async {
    final lsp = await _LspSession.start(project);
    await lsp.waitForDiagnostics('main.dart');
    final mainUri = Uri.file(p.join(project, 'lib', 'main.dart')).toString();
    final actions = await lsp.codeActions(mainUri, line: 1);
    final titles = actions.map((a) => a['title']).toList();
    expect(titles.sublist(titles.length - 2), [
      'Ignore $_rule for this line',
      'Ignore $_rule for this file',
    ]);
    // At least one real fix precedes them (the rule has a fix generator).
    expect(titles.length, greaterThan(2));
    expect(actions.where((a) => a['isPreferred'] == true), isEmpty);
  });

  for (final scope in ['line', 'file']) {
    test('applying the $scope ignore suppresses the finding', () async {
      final lsp = await _LspSession.start(project);
      await lsp.waitForDiagnostics('main.dart');
      final mainPath = p.join(project, 'lib', 'main.dart');
      final mainUri = Uri.file(mainPath).toString();
      final actions = await lsp.codeActions(mainUri, line: 1);
      final action = actions.singleWhere(
        (a) => a['title'] == 'Ignore $_rule for this $scope',
      );
      // Apply the edit the way the editor would, save, and re-analyze.
      final file = File(mainPath);
      file.writeAsStringSync(_applyEdit(file.readAsStringSync(), action));
      lsp.clearBacklog();
      lsp.send({
        'method': 'textDocument/didSave',
        'params': {
          'textDocument': {'uri': mainUri},
        },
      });
      final diags = await lsp.waitForDiagnostics('main.dart');
      expect(diags.where((d) => (d! as Map)['code'] == _rule), isEmpty);
    });
  }

  test('an unsaved buffer gets no actions', () async {
    final lsp = await _LspSession.start(project);
    await lsp.waitForDiagnostics('main.dart');
    final mainUri = Uri.file(p.join(project, 'lib', 'main.dart')).toString();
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
    expect(await lsp.codeActions(mainUri, line: 1), isEmpty);
  });
}

/// Applies the single insertion of [action]'s WorkspaceEdit to [content].
String _applyEdit(String content, Map<String, Object?> action) {
  final change =
      (((action['edit']! as Map)['documentChanges']! as List).single as Map);
  final edit = ((change['edits']! as List).single as Map);
  final start = (edit['range']! as Map)['start']! as Map;
  final lines = content.split('\n');
  var offset = 0;
  for (var i = 0; i < (start['line']! as int); i++) {
    offset += lines[i].length + 1;
  }
  offset += start['character']! as int;
  return content.replaceRange(offset, offset, edit['newText']! as String);
}

/// The URI form VS Code sends for a Windows file: lower-case drive letter
/// and a percent-encoded colon (`file:///d%3A/src/a.dart`). Dart's
/// `Uri.file` writes `file:///D:/src/a.dart` for the same file. On POSIX
/// there is no drive, so both forms coincide.
String vsCodeStyleUri(String path) {
  final dartForm = Uri.file(path).toString();
  return dartForm.replaceFirstMapped(
    RegExp(r'^file:///([A-Za-z]):'),
    (m) => 'file:///${m[1]!.toLowerCase()}%3A',
  );
}

/// Writes [text] to [relative] under [project], creating parent folders.
void _write(String project, String relative, String text) {
  final file = File(p.join(project, relative));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
}

/// One running language server plus a framed-message reader.
class _LspSession {
  _LspSession._(this._server) {
    // latin1 keeps one char per byte so Content-Length applies directly.
    _server.stdout.transform(latin1.decoder).listen(_onChunk);
  }

  final Process _server;
  final _messages = StreamController<Map<String, Object?>>.broadcast();
  final _backlog = <Map<String, Object?>>[];
  var _buffer = '';
  var _nextId = 100;

  /// Spawns the server on [project] and completes the handshake with an
  /// immediate workspace scan of lib/ only (fast, no didOpen needed).
  static Future<_LspSession> start(String project) async {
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
    final session = _LspSession._(server);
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
      // Partial frame: wait for the next chunk.
      if (_buffer.length < end) break;
      final text = utf8.decode(latin1.encode(_buffer.substring(m.end, end)));
      _buffer = _buffer.substring(end);
      m = header.firstMatch(_buffer);
      final message = (jsonDecode(text) as Map).cast<String, Object?>();
      // Kept so a waiter that subscribes late still sees earlier messages.
      _backlog.add(message);
      _messages.add(message);
    }
  }

  /// Forgets past messages so the next wait sees only fresh ones (e.g. the
  /// diagnostics re-published after a save, not the startup ones).
  void clearBacklog() => _backlog.clear();

  /// First message (past or future) matching [test]. Fails fast if the
  /// server exits first (e.g. it does not compile), instead of hanging
  /// until the test timeout.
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

  /// Waits for a publishDiagnostics for a URI ending in [fileName].
  Future<List<Object?>> waitForDiagnostics(String fileName) async {
    final m = await _firstWhere((m) {
      if (m['method'] != 'textDocument/publishDiagnostics') return false;
      return ((m['params'] as Map)['uri'] as String).endsWith(fileName);
    });
    return ((m['params'] as Map)['diagnostics'] as List).cast<Object?>();
  }

  /// Sends textDocument/codeAction for 0-based [line] of [uri] and returns
  /// the result list.
  Future<List<Map<String, Object?>>> codeActions(
    String uri, {
    required int line,
  }) async {
    final id = _nextId++;
    send({
      'id': id,
      'method': 'textDocument/codeAction',
      'params': {
        'textDocument': {'uri': uri},
        'range': {
          'start': {'line': line, 'character': 0},
          'end': {'line': line, 'character': 0},
        },
        'context': {'diagnostics': <Object?>[]},
      },
    });
    final response = await _firstWhere((m) => m['id'] == id);
    return ((response['result'] as List?) ?? const [])
        .map((a) => (a as Map).cast<String, Object?>())
        .toList();
  }
}
