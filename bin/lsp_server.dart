/// Standalone Saropa Lints LSP server.
///
/// Implements JSON-RPC 2.0 over stdin/stdout with Content-Length framing.
/// Phase 2: real diagnostics + quick fixes via ScanRunner + AnalysisContextCollection.
///
/// Run: `dart run saropa_lints:lsp_server`
/// Pass `--trace` to enable verbose logging from startup (otherwise trace
/// output is suppressed until the client sends `$/setTrace` with `verbose`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart'
    show ResolvedLibraryResult, ResolvedUnitResult;
import 'package:analyzer_plugin/protocol/protocol_common.dart'
    show SourceChange;
import 'package:path/path.dart' as p;
import 'package:saropa_lints/scan.dart';
import 'package:saropa_lints/src/accepted/accepted_findings_roots.dart'
    show filterAcceptedByNearestRoot;
// Bulk quick fixes ("Fix All"): shared with the `fix` CLI so both pick the
// same fix per finding and skip the same findings for the same reasons.
import 'package:saropa_lints/src/bulk_fix/bulk_fix_collector.dart'
    show collectFileFixes, fixableDiagnostics, skipAllFindings;
import 'package:saropa_lints/src/bulk_fix/bulk_fix_lsp_json.dart'
    show
        bulkFixProtocolVersion,
        candidateToJson,
        offsetToLspPosition,
        skipToJson;
import 'package:saropa_lints/src/bulk_fix/bulk_fix_models.dart'
    show BulkFixCandidate, BulkFixSkip, BulkFixSkipReason;
import 'package:saropa_lints/src/bulk_fix/bulk_fix_planner.dart'
    show planBulkFixes;
import 'package:saropa_lints/src/bulk_fix/fix_generator_runner.dart'
    show fixGeneratorsFor, runFixGenerator;
import 'package:saropa_lints/src/lsp/ignore_code_actions.dart'
    show
        IgnoreEditPlanner,
        IgnoreInsertion,
        ignoreFileActionTitle,
        ignoreLineActionTitle;
import 'package:saropa_lints/src/lsp/lsp_document_key.dart' show lspDocumentKey;
import 'package:saropa_lints/src/lsp/scan_progress_notification.dart'
    show buildScanProgressNotification;
import 'package:saropa_lints/src/report/analysis_reporter.dart'
    show AnalysisReporter;

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

/// Whether trace-level logging is active. Set by --trace CLI flag or
/// $/setTrace notification with value 'verbose'. When false, _logTrace
/// calls are suppressed to reduce Output channel noise.
bool _traceEnabled = false;

/// Project root extracted from the initialize request's rootUri, falling
/// back to the server's working directory. Used as the scan target path.
String? _projectRoot;

/// Tier loaded from the project's analysis_options.yaml (saropa_lints.tier).
/// Passed to ScanRunner so it knows which rules to enable.
String? _tier;

/// Shared analyzer context — built once after initialize, reused for all
/// subsequent scan requests. Null while warming up or if the build failed.
AnalysisContextCollection? _collection;

/// True while the collection is being built, so didOpen/didSave handlers
/// know to skip analysis rather than queueing indefinitely.
bool _collectionBuilding = false;

/// Queued messages waiting for sequential async processing. Messages are
/// extracted from the byte buffer synchronously and appended here; the
/// async _processQueue loop handles them one at a time.
final _messageQueue = <Map<String, dynamic>>[];

/// Whether the async message processor is currently running. Guards
/// against spawning duplicate processing loops.
bool _processing = false;

/// Debounce timer for didOpen — prevents the 200+-file flood that VS Code
/// sends on activation from triggering 200+ full scans. Only the LAST file
/// opened within the debounce window gets analyzed.
Timer? _didOpenDebounce;

/// The URI of the most recently opened file, waiting for the debounce
/// timer to fire. Each new didOpen overwrites this so only the final file
/// in a burst gets analyzed.
Map<String, dynamic>? _pendingDidOpenParams;

/// Files already analyzed via didOpen in this session — avoids re-analyzing
/// the same file on every didOpen flood (VS Code re-sends didOpen after
/// window reload). Cleared on didSave or didClose so edits still trigger
/// fresh analysis.
final _analyzedOnOpen = <String>{};

/// How long to wait after the last didOpen before triggering analysis.
/// 1.5s is long enough to absorb the 200+-file burst that VS Code sends
/// on activation, but short enough to feel responsive for a single
/// user-initiated file open.
const _didOpenDebounceMs = 1500;

/// Per-file diagnostic cache — keyed by file URI, stores the diagnostics
/// from the most recent analysis. Used by textDocument/codeAction to find
/// which diagnostics overlap the requested range and produce quick fixes.
///
/// Always keyed through [lspDocumentKey]: the workspace scan and the client
/// spell the same Windows file differently (`file:///D:/a.dart` vs
/// `file:///d%3A/a.dart`), and a raw-string key made workspace-scanned files
/// miss on every codeAction until they were saved.
final _fileDiagnostics = <String, List<ScanDiagnostic>>{};

/// Latest full buffer text from `didChange`, per [lspDocumentKey], for
/// documents edited since their last save. Every code-action edit is
/// computed from the file on disk, so when this differs from disk the
/// buffer is unsaved and the edit positions could land on the wrong lines;
/// codeAction then offers nothing. Dropped on save and close.
final _unsavedBufferTexts = <String, String>{};

/// Disk modification time of each file when its diagnostics were last
/// computed, per [lspDocumentKey]. The bulk-fix collector compares it with
/// the current mtime: a file changed on disk without a didSave (another
/// tool, a git checkout) has stale offsets, so it is re-analyzed before any
/// fix is computed instead of producing edits that land on the wrong text.
final _analyzedMtimes = <String, DateTime>{};

/// Per-rule config loaded from the project's analysis_options.yaml and
/// analysis_options_custom.yaml. Applied as overrides on top of the tier.
/// Null until _buildCollection reads the config.
ScanConfig? _scanConfig;

/// Whether to run a full workspace scan after the analyzer warms up.
/// Read from initializationOptions.workspaceScan (default: true).
/// Configurable via saropaLints.lspServer.workspaceScan in VS Code settings.
bool _workspaceScanEnabled = true;

/// Directories to scan during the startup workspace scan, relative to the
/// project root. Read from initializationOptions.scanDirectories
/// (default: ['lib', 'bin', 'test']). Configurable via
/// saropaLints.lspServer.scanDirectories in VS Code settings.
List<String> _scanDirectories = const ['lib', 'bin', 'test'];

/// Seconds to wait after the analyzer is ready before starting the workspace
/// scan. Lets VS Code finish its startup didOpen/didClose burst first so
/// the scan doesn't compete with initial file analysis. Read from
/// initializationOptions.workspaceScanDelay (default: 5). Clamped to 0–60.
int _workspaceScanDelaySecs = 5;

/// Timer for the deferred workspace scan. Stored so the shutdown handler
/// can cancel it — without this, a delayed scan would fire against a
/// stale or null _collection after a server restart.
Timer? _workspaceScanTimer;

/// Last-known modification time per file path, populated after each
/// workspace scan. Used for incremental re-scans: if a file's mtime
/// hasn't changed since the last scan, it's skipped. This lives in memory
/// (lost on server restart) so the first scan is always full; subsequent
/// re-scans (e.g. triggered by config changes) are incremental.
final Map<String, DateTime> _lastScannedMtimes = {};

/// Maximum concurrent async file I/O operations allowed during the workspace
/// scan's mtime-check phase. Caps the number of OS threads the Dart VM can
/// allocate for blocking I/O at any instant, preventing the "Could not start
/// thread" crash on projects with thousands of files. 20 is well within the
/// default thread-pool size (~32 on most platforms) while still saturating
/// disk I/O.
const _maxConcurrentFileOps = 20;

/// Set to true to cancel an in-progress workspace scan. Checked between
/// each file in the analysis loop so the scan aborts promptly when the
/// server shuts down, config reloads trigger a fresh scan, or a new
/// workspace scan supersedes the current one. Reset to false at the start
/// of each new scan.
bool _workspaceScanCanceled = false;

// ---------------------------------------------------------------------------
// Entry point
// ---------------------------------------------------------------------------

/// Starts the LSP server, reading JSON-RPC messages from stdin and writing
/// responses to stdout. Lifecycle events go to stderr so VS Code can show
/// them in the Output channel.
///
/// `--trace` enables verbose logging from startup without waiting for
/// the client to send `$/setTrace verbose`.
void main(List<String> args) {
  // Guard the server in a zone to catch Dart-level unhandled async errors
  // (e.g. a failed Future in analysis or message dispatch). Note: native VM
  // crashes like "Could not start thread" (exit code 0xC0000409) happen
  // below the Dart runtime and bypass this handler entirely — the async I/O
  // conversions in _analyzeWorkspace/_prewarm are the real fix for thread-
  // pool exhaustion, not this zone.
  runZonedGuarded(() => _startServer(args), (error, stack) {
    _log('fatal uncaught error: $error');
    _logTrace('stack: $stack');
    // Exit 1 so VS Code shows "server exited" instead of looping.
    exit(1);
  });
}

/// Inner entry point wrapped by runZonedGuarded — reads JSON-RPC messages
/// from stdin and writes responses to stdout.
void _startServer(List<String> args) {
  // Suppress debounced report writes — same reason as the scan daemon:
  // a long-lived server would litter the target project with log files.
  AnalysisReporter.disableForProcess();

  // Parse --trace flag for standalone debugging (no $/setTrace needed).
  _traceEnabled = args.contains('--trace');
  _log('server starting${_traceEnabled ? ' (trace enabled via --trace)' : ''}');

  // Accumulates raw bytes until a complete Content-Length–framed message
  // arrives, then dispatches it.
  final buffer = <int>[];

  stdin.listen(
    (chunk) {
      buffer.addAll(chunk);
      // Synchronously extract complete messages into the queue; the async
      // processor drains them one at a time so analysis can await.
      _drainMessages(buffer);
      _processQueue();
    },
    onError: (Object error) {
      // Catch stdin read failures (e.g. broken pipe, socket disposed) so
      // they surface as a clean exit instead of an unhandled exception.
      _log('stdin error: $error — shutting down');
      exit(1);
    },
    onDone: () => exit(0),
  );
}

// ---------------------------------------------------------------------------
// Message framing (Content-Length header protocol)
// ---------------------------------------------------------------------------

/// Extracts complete LSP messages from [buffer] into [_messageQueue],
/// removing consumed bytes. Leaves any incomplete trailing data in place
/// for the next stdin chunk.
void _drainMessages(List<int> buffer) {
  while (true) {
    // Look for the header/body separator (\r\n\r\n).
    final headerEnd = _indexOfHeaderEnd(buffer);
    if (headerEnd == -1) return; // incomplete header

    // Parse Content-Length from the header block.
    final headerStr = utf8.decode(buffer.sublist(0, headerEnd));
    final contentLength = _parseContentLength(headerStr);
    if (contentLength == null) {
      // Malformed header — skip past the separator and try again.
      buffer.removeRange(0, headerEnd + 4);
      continue;
    }

    // Wait until the full body has arrived.
    final bodyStart = headerEnd + 4;
    final messageEnd = bodyStart + contentLength;
    if (buffer.length < messageEnd) return; // body still incomplete

    // Decode the JSON body and enqueue for async processing.
    final bodyBytes = buffer.sublist(bodyStart, messageEnd);
    buffer.removeRange(0, messageEnd);

    final body = utf8.decode(bodyBytes);
    final message = jsonDecode(body) as Map<String, dynamic>;
    _messageQueue.add(message);
  }
}

/// Scans [buffer] for the `\r\n\r\n` sequence that separates the LSP
/// header block from the JSON body. Returns the index of the first `\r`,
/// or -1 if not found.
int _indexOfHeaderEnd(List<int> buffer) {
  // \r=13, \n=10
  for (var i = 0; i < buffer.length - 3; i++) {
    if (buffer[i] == 13 &&
        buffer[i + 1] == 10 &&
        buffer[i + 2] == 13 &&
        buffer[i + 3] == 10) {
      return i;
    }
  }
  return -1;
}

/// Extracts the integer value from a `Content-Length: <N>` header line.
/// Returns null if the header is missing or malformed.
int? _parseContentLength(String header) {
  for (final line in header.split('\r\n')) {
    if (line.toLowerCase().startsWith('content-length:')) {
      return int.tryParse(line.substring(15).trim());
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Async message queue
// ---------------------------------------------------------------------------

/// Processes queued messages one at a time. Awaits each handler so that
/// analysis (which calls getResolvedUnit) completes before the next
/// message is dispatched. Re-entrant-safe via the _processing flag.
Future<void> _processQueue() async {
  if (_processing) return; // already running — new messages will be picked up
  _processing = true;
  try {
    while (_messageQueue.isNotEmpty) {
      final message = _messageQueue.removeAt(0);
      try {
        await _handleMessage(message);
      } on Object catch (e, st) {
        // Per-message catch so one bad message doesn't drop the rest of
        // the queue or surface as an uncaught future error.
        _log('unhandled error processing message: $e');
        _logTrace('stack trace: $st');
      }
    }
  } finally {
    _processing = false;
  }
}

// ---------------------------------------------------------------------------
// JSON-RPC dispatch
// ---------------------------------------------------------------------------

/// Routes an incoming JSON-RPC message to the appropriate handler based
/// on its `method` field. Requests (with `id`) get a response; notifications
/// (without `id`) are fire-and-forget.
Future<void> _handleMessage(Map<String, dynamic> message) async {
  final method = message['method'] as String?;
  final id = message['id'];
  final params = message['params'] as Map<String, dynamic>? ?? {};

  switch (method) {
    case 'initialize':
      // Client is asking for our capabilities. Extract the project root
      // from rootUri so we know where to build the analyzer context.
      // Also reads initializationOptions for user-configurable scan settings.
      _log('initialize request received');
      _projectRoot = _extractProjectRoot(params);
      _log('project root: ${_projectRoot ?? '(unknown)'}');
      _parseInitializationOptions(params);
      _sendResponse(id, _handleInitialize());
      _log('initialize response sent');
    case 'initialized':
      // Client acknowledges init — handshake complete. Now safe to build
      // the analyzer context asynchronously (it takes ~1 min on large
      // projects). We don't await it here; didOpen/didSave will skip
      // analysis until it finishes.
      _log('initialized — handshake complete, building analyzer…');
      unawaited(_buildCollection());
    case 'textDocument/didOpen':
      // Debounce: VS Code sends didOpen for every Dart file in the workspace
      // on activation (~200+ for a real project). Without debouncing, each
      // triggers a full ScanRunner pass and the server is unresponsive for
      // minutes. We buffer the most recent file and analyze it after a quiet
      // period, so the user's actual active file gets analyzed promptly.
      _handleDidOpen(params);
    case 'textDocument/didChange':
      // Defer to didSave — full-content sync mode means we could analyze
      // here, but save is the natural trigger and avoids churn. The text is
      // still recorded so codeAction can tell an unsaved buffer apart from
      // the disk content its edits are computed against.
      _logTrace('didChange: ${_uri(params)}');
      _recordBufferText(params);
    case 'textDocument/didSave':
      // Re-analyze the saved file immediately — save is explicit user intent,
      // no debounce. Clear the open-cache so fresh results are computed.
      // The buffer now matches disk, so the unsaved-text record is dropped.
      _log('didSave: ${_uri(params)}');
      _analyzedOnOpen.remove(_uri(params));
      _unsavedBufferTexts.remove(lspDocumentKey(_uri(params)));
      await _analyzeFile(params);
    case 'textDocument/didClose':
      // Clear diagnostics so stale squiggles don't linger, remove from
      // the open-cache so the next didOpen re-analyzes, and drop the
      // diagnostic cache so stale fixes aren't offered.
      // Trace-level: VS Code sends a flood of didClose on startup for files
      // from the previous session — _log would spam the output channel.
      _logTrace('didClose: ${_uri(params)}');
      _analyzedOnOpen.remove(_uri(params));
      // Normalized key: the entry may have been written by the workspace
      // scan under a different spelling of the same URI.
      _fileDiagnostics.remove(lspDocumentKey(_uri(params)));
      _unsavedBufferTexts.remove(lspDocumentKey(_uri(params)));
      // No cached diagnostics left, so the stamp they were computed at is
      // meaningless; dropping it forces a fresh analysis on the next bulk run.
      _analyzedMtimes.remove(lspDocumentKey(_uri(params)));
      _clearDiagnostics(_uri(params));
    case r'$/cancelRequest':
      // Nothing to cancel — analysis runs to completion.
      _logTrace('cancelRequest: id=${params['id'] ?? '(none)'}');
    case r'$/setTrace':
      // LSP spec values: 'off', 'messages', 'verbose'. Only 'verbose'
      // enables high-frequency _logTrace output; 'messages'/'off' suppress.
      final traceValue = params['value'] as String? ?? 'off';
      _traceEnabled = traceValue == 'verbose';
      _log(
        'setTrace: $traceValue (trace logging ${_traceEnabled ? 'on' : 'off'})',
      );
    case 'workspace/didChangeConfiguration':
      // Cancel any running or deferred workspace scan — its results are
      // about to be invalidated by the config change anyway.
      _workspaceScanCanceled = true;
      _workspaceScanTimer?.cancel();
      _workspaceScanTimer = null;
      _log('didChangeConfiguration — reloading tier + re-analyzing open files');
      unawaited(_reloadConfigAndReanalyze());
    case '_internal/analyzeFromDidOpen':
      // Synthetic message enqueued by the didOpen debounce timer. Runs
      // inside _processQueue so analysis is sequential with didSave.
      final pendingUri = _uri(params);
      _log('didOpen (debounce fired): $pendingUri');
      _analyzedOnOpen.add(pendingUri);
      await _analyzeFile(params);
    case 'textDocument/codeAction':
      // Quick fixes: match cached diagnostics to the requested range,
      // then run the rule's fix generators to produce real source edits.
      _logTrace('codeAction: ${_uri(params)}');
      final codeActions = await _handleCodeAction(params);
      _sendResponse(id, codeActions);
    case 'saropa/bulkFixSummary':
      // Fix All, step 1: cheap counts (fixes, files, rules) for the
      // confirmation prompt. No fix is computed here.
      _sendResponse(id, await _handleBulkFixSummary(params));
    case 'saropa/bulkFixCollect':
      // Fix All, step 2: the first real fix per finding for a batch of files.
      // The client sends small batches so it can show progress and cancel
      // between them, and so codeAction/didSave are not starved while a
      // thousand-file workspace is collected.
      _sendResponse(id, await _handleBulkFixCollect(params));
    case 'shutdown':
      // Graceful shutdown — cancel any running or deferred workspace scan,
      // respond, then wait for `exit`.
      _workspaceScanCanceled = true;
      _workspaceScanTimer?.cancel();
      _workspaceScanTimer = null;
      _log('shutdown requested');
      _sendResponse(id, null);
    case 'exit':
      // Hard exit.
      _log('exit — goodbye');
      exit(0);
    default:
      // Unknown method — log it, respond with MethodNotFound for requests.
      if (id != null) {
        _log('unknown request: $method (id=$id) — sending MethodNotFound');
        _sendError(id, -32601, 'Method not found: $method');
      } else {
        _logTrace('unknown notification ignored: $method');
      }
  }
}

// ---------------------------------------------------------------------------
// Handler implementations
// ---------------------------------------------------------------------------

/// Returns the server capabilities payload for the `initialize` response.
/// We advertise full text-document sync (client sends entire content on
/// each change) and code-action support.
Map<String, dynamic> _handleInitialize() {
  return {
    'capabilities': {
      // Open/close notifications + full content on change = 1.
      'textDocumentSync': {
        'openClose': true,
        'change': 1, // Full sync — client sends entire file each time.
        'save': {'includeText': false}, // We re-read from disk on save.
      },
      // We provide quick-fix code actions (Phase 2).
      'codeActionProvider': true,
      // Custom bulk-fix requests (saropa/bulkFixSummary, saropa/bulkFixCollect).
      // Advertised so the extension can tell an engine that predates them
      // apart from one that simply has nothing to fix.
      'experimental': {'saropaBulkFix': bulkFixProtocolVersion},
    },
    'serverInfo': {'name': 'saropa_lints_lsp', 'version': '1.0.0'},
  };
}

/// Extracts the project root path from the initialize params. Tries
/// rootUri first (LSP 3.x), falls back to rootPath (deprecated), then
/// the server's working directory.
String? _extractProjectRoot(Map<String, dynamic> params) {
  // rootUri is a file:// URI string — convert to a local path.
  final rootUri = params['rootUri'] as String?;
  if (rootUri != null) {
    return _fileUriToPath(rootUri);
  }
  // Deprecated rootPath fallback for older clients.
  final rootPath = params['rootPath'] as String?;
  if (rootPath != null) return rootPath;
  // Last resort: the process's working directory. The extension spawns
  // the server with cwd set to the project root, so this is correct.
  return Directory.current.path;
}

/// Converts a file:// URI to a local filesystem path. Handles the
/// platform-specific encoding (e.g. /d%3A/ → d:\ on Windows).
String _fileUriToPath(String uriStr) {
  final uri = Uri.parse(uriStr);
  // Uri.toFilePath handles platform path separators and percent-decoding.
  return uri.toFilePath();
}

/// Reads user-configurable scan settings from the initialize request's
/// initializationOptions. These settings are passed by the VS Code extension
/// from saropaLints.lspServer.* configuration. Falls back to defaults when
/// the client doesn't send options (e.g. standalone CLI usage).
void _parseInitializationOptions(Map<String, dynamic> params) {
  // Defensive: initializationOptions can be any JSON value — a malformed
  // client config (or user-edited settings.json) must not crash the
  // initialize handshake. Log and fall back to defaults on bad input.
  try {
    final raw = params['initializationOptions'];
    if (raw is! Map<String, dynamic>) {
      _log(
        'no initializationOptions — using defaults '
        '(workspaceScan: true, dirs: [lib, bin, test])',
      );
      return;
    }

    // Whether to scan all project files on startup.
    if (raw['workspaceScan'] case final bool scan) {
      _workspaceScanEnabled = scan;
    }

    // Which directories to include in the workspace scan. Validate each
    // element is a String — a bare string value or numeric entries from
    // malformed JSON would otherwise crash later in _analyzeWorkspace.
    if (raw['scanDirectories'] case final List<dynamic> dirs) {
      final valid = dirs.whereType<String>().toList();
      if (valid.isNotEmpty) {
        _scanDirectories = valid;
      }
      if (valid.length != dirs.length) {
        _log(
          'warning: scanDirectories contained non-string entries, '
          'ignored ${dirs.length - valid.length} invalid value(s)',
        );
      }
    }

    // Startup delay before the workspace scan begins, in seconds.
    // Clamped to 0–60 to prevent unreasonable values from user settings.
    if (raw['workspaceScanDelay'] case final int delay) {
      _workspaceScanDelaySecs = delay.clamp(0, 60);
    } else if (raw['workspaceScanDelay'] case final double delay) {
      // JSON numbers can deserialize as double — accept and truncate.
      _workspaceScanDelaySecs = delay.toInt().clamp(0, 60);
    }

    _log(
      'initializationOptions: workspaceScan=$_workspaceScanEnabled, '
      'delay=${_workspaceScanDelaySecs}s, dirs=$_scanDirectories',
    );
  } on Object catch (e) {
    // Parse failure must never break the handshake — fall back to defaults.
    _log(
      'warning: failed to parse initializationOptions ($e), '
      'using defaults',
    );
  }
}

// ---------------------------------------------------------------------------
// Analyzer context
// ---------------------------------------------------------------------------

/// Builds the AnalysisContextCollection for the project root. Called once
/// after the initialized notification. The first getResolvedUnit call
/// against the collection resolves the full import graph (~1 min on large
/// projects), but collection construction itself is fast (~1s).
Future<void> _buildCollection() async {
  final root = _projectRoot;
  if (root == null) {
    _log('cannot build analyzer context — no project root');
    return;
  }

  _collectionBuilding = true;
  // Read tier from analysis_options.yaml. Fall back to 'recommended' when the
  // project uses the plugins: saropa_lints: format (individual rule toggles)
  // instead of the saropa_lints: tier: shorthand — without a tier, ScanRunner
  // tries loadScanConfig() which only reads the old diagnostics: section and
  // returns null for most real projects, producing 0 diagnostics.
  _tier = _readTierFromConfig(root) ?? 'recommended';
  _log('tier: $_tier');

  // Load per-rule overrides from diagnostics: section and severity overrides
  // from analysis_options_custom.yaml. ScanRunner applies these on top of
  // the tier in _applyConfigOverrides, but we also store them for logging.
  _scanConfig = loadScanConfig(p.absolute(root));
  if (_scanConfig != null) {
    final enabled = _scanConfig!.enabledRules;
    final disabled = _scanConfig!.disabledRules;
    if (enabled.isNotEmpty) _log('config overrides enabled: ${enabled.length}');
    if (disabled.isNotEmpty) {
      _log('config overrides disabled: ${disabled.length}');
    }
  }
  _log('building AnalysisContextCollection for $root…');
  final sw = Stopwatch()..start();

  try {
    // buildProjectCollection normalizes the path and creates the collection
    // with PhysicalResourceProvider — same as the scan daemon.
    _collection = ScanRunner.buildProjectCollection(root);
    _log(
      'context built in '
      '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)}s',
    );

    // Prewarm by resolving one file so the first real didOpen is fast.
    await _prewarm(root);
    _log(
      'analyzer ready in '
      '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)}s',
    );

    // Full workspace scan — analyze all Dart files so the Problems panel
    // shows diagnostics project-wide, not just for open files. Runs after
    // the prewarm so the first user interaction isn't delayed.
    // Gated on the user-configurable workspaceScan setting — large projects
    // can disable this to avoid a slow startup.
    if (_workspaceScanEnabled) {
      // Defer the workspace scan so VS Code's startup didOpen/didClose burst
      // settles first — the scan would otherwise compete with initial file
      // analysis and flood the output channel.
      if (_workspaceScanDelaySecs > 0) {
        _log('workspace scan deferred ${_workspaceScanDelaySecs}s');
        // Store the timer so shutdown can cancel it — a fire-and-forget
        // Future.delayed would run _analyzeWorkspace against a null
        // _collection if the server restarts during the delay.
        _workspaceScanTimer = Timer(
          Duration(seconds: _workspaceScanDelaySecs),
          () {
            _workspaceScanTimer = null;
            unawaited(_analyzeWorkspace(root));
          },
        );
      } else {
        unawaited(_analyzeWorkspace(root));
      }
    } else {
      _log('workspace scan disabled by user setting');
    }
  } on Object catch (e) {
    _log('failed to build analyzer context: $e');
    _collection = null;
  } finally {
    _collectionBuilding = false;
  }
}

/// Analyzes all Dart files under the configured scan directories so the
/// Problems panel shows project-wide diagnostics on startup — not just for
/// open files. Runs sequentially in the background after the analyzer is
/// warmed up. Skips generated files, build/, and .dart_tool/ directories.
///
/// The entire scan is wrapped in try/catch so a filesystem error (permission
/// denied, symlink cycle, path deleted mid-scan) doesn't crash the isolate
/// via an unhandled async error from the unawaited() call site.
Future<void> _analyzeWorkspace(String root) async {
  // Reset the cancel flag so a previous cancellation doesn't prevent
  // this scan from starting. A new cancel request during this scan
  // will set it again.
  _workspaceScanCanceled = false;
  final sw = Stopwatch()..start();

  try {
    // Directories to scan — configurable via saropaLints.lspServer.scanDirectories.
    // Defaults to ['lib', 'bin', 'test'] (same scope as the analyzer plugin).
    final scanDirs = _scanDirectories;
    final dartFiles = <String>[];

    for (final dir in scanDirs) {
      final dirPath = p.join(root, dir);
      final directory = Directory(dirPath);
      if (!directory.existsSync()) continue;

      // Walk the directory tree for .dart files, skipping generated/build dirs.
      await for (final entity in directory.list(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;

        final relative = p.relative(entity.path, from: root);
        // Skip code-gen output and build artifacts — these are never
        // user-authored and would just produce noise in the Problems panel.
        // Covers: build_runner (.g.dart), freezed (.freezed.dart),
        // auto_route (.gr.dart). If a new codegen tool appears, add its
        // suffix here.
        if (relative.contains('.g.dart') ||
            relative.contains('.freezed.dart') ||
            relative.contains('.gr.dart') ||
            relative.contains('.dart_tool') ||
            relative.contains('build${p.separator}')) {
          continue;
        }
        dartFiles.add(entity.path);
      }
    }

    if (dartFiles.isEmpty) {
      _log('workspace scan: no Dart files found');
      return;
    }

    // Safety cap: very large monorepos (10k+ Dart files) could exhaust
    // memory or take so long the scan never finishes. Cap at 5000 files —
    // still large enough for any typical project. The user can narrow
    // scanDirectories to stay under the cap.
    const maxFiles = 5000;
    if (dartFiles.length > maxFiles) {
      _log(
        'workspace scan: ${dartFiles.length} files exceeds $maxFiles cap, '
        'scanning first $maxFiles only — narrow scanDirectories to cover all',
      );
      dartFiles.length = maxFiles;
    }

    // Incremental scan: compare each file's mtime against the last-known
    // mtime from a previous scan. Unchanged files are skipped — their
    // diagnostics from the prior scan are still valid. On the first scan
    // (empty _lastScannedMtimes) every file is analyzed.
    // Batched in chunks of _maxConcurrentFileOps to cap the number of
    // concurrent async I/O operations — each lastModified() call may claim
    // an OS thread from the Dart VM's fixed-size pool. Without batching,
    // thousands of concurrent calls exhaust the pool and crash the process
    // with "Could not start thread".
    final filesToAnalyze = <String>[];
    var skippedUnchanged = 0;
    for (var i = 0; i < dartFiles.length; i += _maxConcurrentFileOps) {
      // Check cancellation between batches so shutdown/config-reload
      // aborts the mtime-check phase promptly.
      if (_workspaceScanCanceled) {
        _log(
          'workspace scan: canceled during mtime check '
          '(${filesToAnalyze.length} files queued so far)',
        );
        return;
      }

      final batchEnd = (i + _maxConcurrentFileOps).clamp(0, dartFiles.length);
      final batch = dartFiles.sublist(i, batchEnd);

      // Fire all mtime checks in this batch concurrently, then await them
      // together — parallelizes disk I/O within the concurrency cap.
      // Individual failures (file deleted mid-walk, permission denied) are
      // caught per-file so one bad path doesn't abort the entire batch.
      final mtimes = await Future.wait(
        batch.map((path) async {
          try {
            return await File(path).lastModified();
          } on Object {
            // File vanished or became unreadable between the directory
            // listing and the mtime check — return epoch so it's treated
            // as "changed" and analysis will catch any real error.
            return DateTime.fromMillisecondsSinceEpoch(0);
          }
        }),
      );

      for (var j = 0; j < batch.length; j++) {
        final filePath = batch[j];
        final mtime = mtimes[j];
        final lastMtime = _lastScannedMtimes[filePath];
        if (lastMtime != null && !mtime.isAfter(lastMtime)) {
          // File hasn't been modified since the last scan — skip it.
          skippedUnchanged++;
          continue;
        }
        filesToAnalyze.add(filePath);
        // Record the mtime now so a concurrent didSave won't re-queue it.
        _lastScannedMtimes[filePath] = mtime;
      }
    }

    if (skippedUnchanged > 0) {
      _log(
        'workspace scan: $skippedUnchanged unchanged files skipped '
        '(incremental)',
      );
    }

    final totalToAnalyze = filesToAnalyze.length;
    _log('workspace scan: analyzing $totalToAnalyze files…');
    var analyzed = 0;
    var diagnosticCount = 0;

    // Progress logging interval — log every N files so the Output channel
    // shows the scan is alive on large projects without flooding it. Also
    // gates the WP4 `saropa/scanProgress` notification (same interval) so a
    // large workspace doesn't flood the JSON-RPC channel with one message
    // per file the way a truly per-file notification would.
    const progressInterval = 50;
    // WP4 (PLAN_ext_ui_dart_deferred.md): before the loop even starts, tell
    // the client the total so the Health Panel's engine card can render
    // "0/N" immediately instead of a dead 0% with no denominator — same
    // reasoning as the size-scan `phase` event in
    // lib/src/cli/project_health/scan_progress.dart (WP1).
    _sendScanProgress(
      filesScanned: 0,
      totalFiles: totalToAnalyze,
      diagnosticsPublished: 0,
    );

    for (final filePath in filesToAnalyze) {
      // Check cancellation between files — shutdown, config reload, or a
      // new scan superseding this one sets the flag. Diagnostics published
      // so far remain valid (each _analyzeFile publishes incrementally).
      if (_workspaceScanCanceled || _collection == null) {
        _log(
          'workspace scan: canceled after $analyzed/$totalToAnalyze files, '
          '$diagnosticCount diagnostic(s) published '
          'in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)}s',
        );
        // Terminal tick on cancellation: `done: true` tells the client this
        // scan has ended, even though filesScanned < totalFiles. Without it
        // the engine card stays stuck showing "scanning 300/1900" forever.
        _sendScanProgress(
          filesScanned: analyzed,
          totalFiles: totalToAnalyze,
          diagnosticsPublished: diagnosticCount,
          done: true,
        );
        return;
      }

      final fileUri = Uri.file(p.normalize(p.absolute(filePath))).toString();

      // Skip files that already have published diagnostics (e.g. from a
      // didSave that raced ahead of the workspace scan).
      // Normalized lookup: a didSave entry carries the client's spelling.
      if (_fileDiagnostics.containsKey(lspDocumentKey(fileUri))) {
        analyzed++;
        continue;
      }

      await _analyzeFile({
        'textDocument': {'uri': fileUri},
      });

      analyzed++;
      diagnosticCount += _fileDiagnostics[lspDocumentKey(fileUri)]?.length ?? 0;

      // Log progress periodically so the Output channel shows the scan is
      // alive — especially useful on large projects where the full scan
      // takes minutes.
      if (analyzed % progressInterval == 0) {
        _log(
          'workspace scan: $analyzed/$totalToAnalyze files '
          '($diagnosticCount diagnostics so far)',
        );
        _sendScanProgress(
          filesScanned: analyzed,
          totalFiles: totalToAnalyze,
          diagnosticsPublished: diagnosticCount,
        );
      }

      // Yield to the event loop between files so didSave/codeAction requests
      // aren't starved by a long scan.
      await Future<void>.delayed(Duration.zero);
    }

    _log(
      'workspace scan complete: $analyzed files, $diagnosticCount diagnostic(s) '
      'in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)}s',
    );
    // Final tick at 100% with `done: true` — without this, a scan whose file
    // count isn't a multiple of progressInterval would leave the client's
    // last-seen percentage below 100 forever (the interval-gated ticks above
    // only fire ON the interval boundary, never on the very last file unless
    // it lands exactly on one).
    _sendScanProgress(
      filesScanned: analyzed,
      totalFiles: totalToAnalyze,
      diagnosticsPublished: diagnosticCount,
      done: true,
    );
  } on Object catch (e, st) {
    // A filesystem error (permission denied, symlink cycle, path deleted
    // mid-walk) must not crash the isolate — the scan is fire-and-forget
    // via unawaited(), so an unhandled error would be an uncaught future.
    _log(
      'workspace scan failed after '
      '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)}s: $e',
    );
    _logTrace('workspace scan stack trace: $st');
  }
}

/// Re-reads the tier from analysis_options.yaml and re-analyzes every file
/// with published diagnostics, so a config edit takes effect without a
/// server restart. Per-rule overrides in analysis_options_custom.yaml
/// already reload on every analysis pass (ScanRunner._applyConfigOverrides
/// calls loadScanConfig fresh each time) — what's stale is the cached
/// `_tier` and diagnostics already sitting in the Problems panel for files
/// that won't be saved/reopened soon. The AnalysisContextCollection itself
/// doesn't depend on rule config, so it's left untouched — rebuilding it is
/// the expensive step (~1s+ plus a re-prewarm) and buys nothing here.
Future<void> _reloadConfigAndReanalyze() async {
  final root = _projectRoot;
  if (root == null || _collection == null) {
    _logTrace('didChangeConfiguration: analyzer not ready, skipping reload');
    return;
  }

  final newTier = _readTierFromConfig(root) ?? 'recommended';
  if (newTier != _tier) {
    _log('tier changed: $_tier -> $newTier');
    _tier = newTier;
  }
  _scanConfig = loadScanConfig(p.absolute(root));

  // Re-analyze every file that currently has live diagnostics so the
  // Problems panel reflects the new rule set immediately instead of waiting
  // for the next save.
  final publishedUris = _fileDiagnostics.keys.toList();
  for (final uri in publishedUris) {
    await _analyzeFile({
      'textDocument': {'uri': uri},
    });
  }
  _log('didChangeConfiguration: re-analyzed ${publishedUris.length} file(s)');
}

/// Resolves one representative file to prewarm the analyzer's element
/// models. Same strategy as the scan daemon: main.dart if it exists,
/// else the first .dart file under lib/.
Future<void> _prewarm(String projectRoot) async {
  final root = p.normalize(p.absolute(projectRoot));
  final mainFile = File(p.join(root, 'lib', 'main.dart'));
  String? target;
  if (mainFile.existsSync()) {
    target = mainFile.path;
  } else {
    // Use async list() instead of listSync() to avoid blocking an OS
    // thread — listSync on a large lib/ directory contributes to thread-pool
    // exhaustion that crashes the server.
    final libDir = Directory(p.join(root, 'lib'));
    if (libDir.existsSync()) {
      await for (final entity in libDir.list(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          target = p.normalize(entity.path);
          break;
        }
      }
    }
  }

  if (target == null) {
    _log('no lib/*.dart file found to prewarm with');
    return;
  }

  _logTrace('prewarming analyzer on $target…');
  try {
    final context = _collection!.contextFor(target);
    await context.currentSession.getResolvedUnit(target);
  } on Object catch (e) {
    // Non-fatal — the first real scan will just be slower.
    _log('prewarm failed (continuing cold): $e');
  }
}

// ---------------------------------------------------------------------------
// Diagnostics
// ---------------------------------------------------------------------------

/// Debounced handler for textDocument/didOpen. Absorbs the initial burst
/// of 200+ didOpen notifications VS Code sends on activation by only
/// analyzing the LAST file opened after a quiet period.
void _handleDidOpen(Map<String, dynamic> params) {
  final uri = _uri(params);

  // Already analyzed this file via didOpen — skip until the user saves or
  // closes and re-opens. Without this, window reloads re-flood.
  if (_analyzedOnOpen.contains(uri)) {
    _logTrace('didOpen (already analyzed, skipping): $uri');
    return;
  }

  _logTrace('didOpen (queued for debounce): $uri');

  // Cancel any pending debounce — only the last file in a burst matters.
  _didOpenDebounce?.cancel();
  _pendingDidOpenParams = params;

  _didOpenDebounce = Timer(Duration(milliseconds: _didOpenDebounceMs), () {
    final pending = _pendingDidOpenParams;
    _pendingDidOpenParams = null;
    if (pending == null) return;

    // Enqueue a synthetic message so analysis runs inside _processQueue's
    // sequential loop, preventing concurrent analysis with didSave.
    _messageQueue.add({
      'method': '_internal/analyzeFromDidOpen',
      'params': pending,
    });
    _processQueue();
  });
}

/// Runs saropa_lints rules against the file identified in [params] and
/// publishes the results as LSP diagnostics. Skips gracefully if the
/// analyzer context isn't ready yet.
Future<void> _analyzeFile(Map<String, dynamic> params) async {
  final fileUri = _uri(params);
  final filePath = _fileUriToPath(fileUri);

  if (_collection == null) {
    // Analyzer still warming up — log and skip. The user will see
    // diagnostics after the next save once the context is ready.
    final reason = _collectionBuilding ? 'warming up' : 'unavailable';
    _logTrace('skipping analysis ($reason): $filePath');
    return;
  }

  final root = _projectRoot;
  if (root == null) return;

  _logTrace('analyzing: $filePath');
  final sw = Stopwatch()..start();

  try {
    // Normalize the path so the analyzer recognizes it (Windows drive
    // letter casing, forward slashes, etc.).
    final absPath = p.normalize(p.absolute(filePath));

    // Notify the collection that this file changed so it re-resolves.
    try {
      final ctx = _collection!.contextFor(absPath);
      ctx.changeFile(absPath);
      await ctx.applyPendingFileChanges();
    } on StateError {
      // File is outside the analysis roots or excluded by the project's
      // analysis_options.yaml — skip silently.
      _logTrace('file outside analysis roots, skipping: $absPath');
      return;
    }

    // Run all saropa_lints rules against this single file. The tier is read
    // from the project's analysis_options.yaml so ScanRunner knows which
    // rules to enable — without it, it falls back to the diagnostics: section
    // which many projects don't have.
    // applyExclusionsToFileList: false — the user explicitly opened this file
    // in the editor, so we must analyze it even if it lives under a path the
    // CLI scanner would exclude (e.g. example/, bin/, generated/).
    final runner = ScanRunner(
      targetPath: root,
      dartFiles: [absPath],
      tier: _tier,
      applyExclusionsToFileList: false,
      messageSink: (msg) => _log('scan: $msg'),
    );
    final diagnostics = await runner.runResolvedWithCollection(_collection!);

    // Cache diagnostics per-file so codeAction can look them up later
    // to produce quick fixes for the correct diagnostic range.
    // Accepted-findings lists: drop findings an entry covers before they
    // reach the editor, matching the analyzer plugin: the list is the one of
    // the file's own package, not of the server's root, so a file in a nested
    // package or another workspace folder uses its package's list. Re-read
    // per analysis (one small file) so list edits apply on the next pass.
    // Filtered before caching so codeAction never offers fixes for a hidden
    // finding.
    final fileDiags = filterAcceptedByNearestRoot(diagnostics ?? const []).kept;
    // Normalized key so codeAction finds it whichever URI spelling asks.
    _fileDiagnostics[lspDocumentKey(fileUri)] = fileDiags;
    // Stamp the analysis with the file's mtime so a later bulk-fix request
    // can detect an on-disk change that arrived without a didSave.
    try {
      _analyzedMtimes[lspDocumentKey(fileUri)] = await File(
        absPath,
      ).lastModified();
    } on Object {
      // Unreadable stamp: leave it absent, which the bulk path treats as
      // stale and re-analyzes — the safe direction.
    }

    // Convert ScanDiagnostics to LSP Diagnostic objects and publish.
    final lspDiagnostics = fileDiags.map(_scanDiagnosticToLsp).toList();

    _publishDiagnostics(fileUri, lspDiagnostics);
    _log(
      'published ${lspDiagnostics.length} diagnostic(s) for '
      '${p.basename(filePath)} in '
      '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(2)}s',
    );
  } on Object catch (e, st) {
    _log('analysis failed for $filePath: $e');
    _logTrace('stack trace: $st');
  }
}

/// Converts a [ScanDiagnostic] to an LSP-compatible Diagnostic map.
/// LSP line/column are 0-based; ScanDiagnostic uses 1-based.
Map<String, dynamic> _scanDiagnosticToLsp(ScanDiagnostic d) {
  return {
    'range': {
      'start': {'line': d.line - 1, 'character': d.column - 1},
      'end': {'line': d.endLine - 1, 'character': d.endColumn - 1},
    },
    'severity': _lspSeverity(d.severity),
    'code': d.ruleName,
    'source': 'saropa_lints',
    'message': d.problemMessage ?? d.ruleName,
    // Correction message shown as a related hint when available.
    if (d.correctionMessage != null)
      'relatedInformation': [
        {
          'location': {
            'uri': Uri.file(d.filePath).toString(),
            'range': {
              'start': {'line': d.line - 1, 'character': d.column - 1},
              'end': {'line': d.endLine - 1, 'character': d.endColumn - 1},
            },
          },
          'message': d.correctionMessage,
        },
      ],
  };
}

/// Maps ScanDiagnostic severity strings to LSP DiagnosticSeverity ints.
/// LSP: 1=Error, 2=Warning, 3=Information, 4=Hint.
int _lspSeverity(String severity) {
  return switch (severity.toUpperCase()) {
    'ERROR' => 1,
    'WARNING' => 2,
    'INFO' => 3,
    _ => 4, // HINT or unknown → Hint
  };
}

/// Sends a textDocument/publishDiagnostics notification to the client.
void _publishDiagnostics(String uri, List<Map<String, dynamic>> diagnostics) {
  _sendNotification('textDocument/publishDiagnostics', {
    'uri': uri,
    'diagnostics': diagnostics,
  });
}

/// Clears diagnostics for a file by publishing an empty array.
void _clearDiagnostics(String uri) {
  _publishDiagnostics(uri, []);
  _logTrace('cleared diagnostics for $uri');
}

/// Sends the WP4 `saropa/scanProgress` notification (custom, non-standard
/// LSP method) so the extension's Health Panel engine card can render
/// "scanning 812/1900 files" instead of only the Output-channel log line
/// [_analyzeWorkspace] already writes at the same cadence.
///
/// The standard `$/progress` protocol was the plan's PREFERRED mechanism
/// (`vscode-languageclient` handles it natively via `WorkDoneProgress`), but
/// it requires the server to first send a `window/workDoneProgress/create`
/// REQUEST to the client and await its response — this server has no
/// mechanism yet for a server-initiated request (it only ever sends
/// notifications/responses in reply to a client request; see `_sendResponse`
/// / `_sendNotification`). Adding request/response correlation for a single
/// notification is out of proportion to WP4's scope, so this instead uses
/// the same fire-and-forget notification pattern as `publishDiagnostics` — a
/// real, structured progress signal today, with the `$/progress` upgrade
/// left as a follow-up once the server needs bidirectional requests for
/// another reason too.
void _sendScanProgress({
  required int filesScanned,
  required int totalFiles,
  required int diagnosticsPublished,
  bool done = false,
}) {
  _sendNotification(
    'saropa/scanProgress',
    buildScanProgressNotification(
      filesScanned: filesScanned,
      totalFiles: totalFiles,
      diagnosticsPublished: diagnosticsPublished,
      done: done,
    ),
  );
}

// ---------------------------------------------------------------------------
// Quick fixes (textDocument/codeAction)
// ---------------------------------------------------------------------------

/// Produces LSP CodeAction objects for diagnostics that overlap the requested
/// range: first the rules' real fixes, then "Ignore <rule> for this line" /
/// "Ignore <rule> for this file" for every overlapping finding.
///
/// Returns nothing while the buffer has unsaved edits: every edit here is
/// positioned against the file on disk, so on a modified buffer it could
/// land on the wrong lines.
Future<List<Map<String, dynamic>>> _handleCodeAction(
  Map<String, dynamic> params,
) async {
  final fileUri = _uri(params);
  final filePath = _fileUriToPath(fileUri);

  // The range the editor is asking about (cursor position or selection).
  final range = params['range'] as Map<String, dynamic>?;
  if (range == null) return [];

  // Look up cached diagnostics for this file. Normalized key: the cache may
  // have been filled by the workspace scan under another URI spelling.
  final cached = _fileDiagnostics[lspDocumentKey(fileUri)];
  if (cached == null || cached.isEmpty) return [];

  if (_collection == null) return [];

  final overlapping = _overlappingDiagnostics(cached, range);
  if (overlapping.isEmpty) return [];

  // Disk content doubles as the unsaved-buffer check and the base text the
  // ignore edits are computed from. Null = unreadable or buffer unsaved.
  final diskContent = await _readContentIfSaved(fileUri, filePath);
  if (diskContent == null) return [];

  // Real fixes first, ignore actions last: VS Code keeps the server's order
  // within one provider, so suppression never outranks an actual fix.
  final actions = [
    ...await _fixActions(filePath, overlapping),
    ..._ignoreActions(fileUri, diskContent, overlapping),
  ];
  _log('codeAction: ${actions.length} action(s) for ${p.basename(filePath)}');
  return actions;
}

/// Cached diagnostics whose lines overlap the LSP [range] (0-based lines).
List<ScanDiagnostic> _overlappingDiagnostics(
  List<ScanDiagnostic> cached,
  Map<String, dynamic> range,
) {
  final startLine = _rangeField(range, 'start', 'line');
  final endLine = _rangeField(range, 'end', 'line');
  return cached.where((d) {
    // ScanDiagnostic uses 1-based lines; LSP range is 0-based.
    final dStartLine = d.line - 1;
    final dEndLine = d.endLine - 1;
    return dEndLine >= startLine && dStartLine <= endLine;
  }).toList();
}

/// Records the full text of a `didChange` (full sync: the last content
/// change carries the whole document) for the unsaved-buffer check.
void _recordBufferText(Map<String, dynamic> params) {
  final changes = params['contentChanges'];
  if (changes is! List || changes.isEmpty) return;
  final last = changes.last;
  final text = last is Map ? last['text'] : null;
  if (text is String) _unsavedBufferTexts[lspDocumentKey(_uri(params))] = text;
}

/// The file's disk content, or null when it cannot be read or when the
/// editor buffer holds unsaved edits that differ from it.
///
/// Comparing text (not just "a didChange arrived") keeps actions available
/// after an edit is undone back to the saved state. Known gap: a buffer
/// restored with unsaved content at window reload arrives via didOpen,
/// whose text is not recorded, so that case is not detected.
Future<String?> _readContentIfSaved(String fileUri, String filePath) async {
  final String disk;
  try {
    disk = await File(filePath).readAsString();
  } on Object catch (e) {
    _logTrace('codeAction: cannot read $filePath: $e');
    return null;
  }
  final buffer = _unsavedBufferTexts[lspDocumentKey(fileUri)];
  if (buffer != null && buffer != disk) {
    _logTrace('codeAction: unsaved edits in $filePath, offering nothing');
    return null;
  }
  return disk;
}

/// "Ignore <rule> for this line" (one per rule and line) and "Ignore <rule>
/// for this file" (one per rule) for [overlapping]. Never `isPreferred`:
/// suppressing a finding is a deliberate choice, never the default fix.
List<Map<String, dynamic>> _ignoreActions(
  String fileUri,
  String content,
  List<ScanDiagnostic> overlapping,
) {
  final planner = IgnoreEditPlanner(content);
  final lineActions = <String, Map<String, dynamic>>{};
  final fileActions = <String, Map<String, dynamic>>{};
  for (final diag in overlapping) {
    final rule = diag.ruleName;
    // Keyed so two findings of one rule on one line yield one action.
    lineActions.putIfAbsent('$rule:${diag.line}', () {
      final edit = planner.lineIgnore(rule, diag.line - 1);
      return _ignoreAction(fileUri, ignoreLineActionTitle(rule), edit, diag);
    });
    fileActions.putIfAbsent(rule, () {
      final edit = planner.fileIgnore(rule);
      return _ignoreAction(fileUri, ignoreFileActionTitle(rule), edit, diag);
    });
  }
  // putIfAbsent stores the empty map for "no safe edit"; drop those.
  return [
    ...lineActions.values,
    ...fileActions.values,
  ].where((a) => a.isNotEmpty).toList();
}

/// One quickfix CodeAction inserting [edit]; an empty map when [edit] is
/// null (no safe placement, e.g. the line starts inside a string literal).
Map<String, dynamic> _ignoreAction(
  String fileUri,
  String title,
  IgnoreInsertion? edit,
  ScanDiagnostic diag,
) {
  if (edit == null) return const {};
  final position = {'line': edit.line, 'character': edit.character};
  return {
    'title': title,
    'kind': 'quickfix',
    'diagnostics': [_scanDiagnosticToLsp(diag)],
    'edit': {
      'documentChanges': [
        {
          // The client's own URI, so the edit targets the open document.
          'textDocument': {'uri': fileUri, 'version': null},
          'edits': [
            {
              'range': {'start': position, 'end': position},
              'newText': edit.text,
            },
          ],
        },
      ],
    },
  };
}

/// Real quick fixes from each overlapping rule's fix generators. For each
/// diagnostic we build a CorrectionProducerContext over the resolved file
/// and run the fix to get source edits. Empty when resolution fails.
Future<List<Map<String, dynamic>>> _fixActions(
  String filePath,
  List<ScanDiagnostic> overlapping,
) async {
  // Resolve the file once — all fixes share the same resolved unit.
  final absPath = p.normalize(p.absolute(filePath));
  ResolvedUnitResult resolvedUnit;
  ResolvedLibraryResult resolvedLibrary;
  try {
    final ctx = _collection!.contextFor(absPath);
    final unitResult = await ctx.currentSession.getResolvedUnit(absPath);
    if (unitResult is! ResolvedUnitResult) return [];
    resolvedUnit = unitResult;

    final libResult = await ctx.currentSession.getResolvedLibrary(absPath);
    if (libResult is! ResolvedLibraryResult) return [];
    resolvedLibrary = libResult;
  } on Object catch (e) {
    _log('codeAction resolve failed: $e');
    return [];
  }

  final actions = <Map<String, dynamic>>[];
  for (final diag in overlapping) {
    actions.addAll(await _fixActionsFor(diag, resolvedUnit, resolvedLibrary));
  }
  return actions;
}

/// Runs every fix generator of [diag]'s rule and converts each non-empty
/// result to a CodeAction.
Future<List<Map<String, dynamic>>> _fixActionsFor(
  ScanDiagnostic diag,
  ResolvedUnitResult resolvedUnit,
  ResolvedLibraryResult resolvedLibrary,
) async {
  // The rule's fix generators; the context-building lives in the shared
  // runner so this single-finding path and the bulk "Fix All" path can
  // never compute a fix differently.
  final generators = fixGeneratorsFor(diag.ruleName);
  if (generators.isEmpty) return const [];

  final actions = <Map<String, dynamic>>[];
  // Run each fix generator for this rule.
  for (final generator in generators) {
    try {
      final fix = await runFixGenerator(
        generator,
        diag,
        resolvedUnit,
        resolvedLibrary,
      );
      // Null = the fix declined this code shape; offer the others.
      if (fix == null) continue;

      // Convert analyzer SourceChange to LSP CodeAction with WorkspaceEdit.
      final title = fix.title;
      final lspEdits = await _sourceChangeToWorkspaceEdit(fix.change);
      actions.add({
        'title': title,
        'kind': 'quickfix',
        'diagnostics': [_scanDiagnosticToLsp(diag)],
        'edit': lspEdits,
      });
    } on Object catch (e) {
      // Non-fatal — skip this fix, offer others if available.
      _logTrace('fix failed for ${diag.ruleName}: $e');
    }
  }
  return actions;
}

/// Converts an analyzer SourceChange to an LSP WorkspaceEdit map. Each
/// SourceFileEdit becomes a documentChanges entry with TextEdits. Typed
/// directly against `analyzer_plugin`'s protocol_common SourceChange —
/// those are plain hand-written classes (no protobuf/codegen), so the
/// import carries no extra dependency weight over the `dynamic` casts this
/// replaced.
Future<Map<String, dynamic>> _sourceChangeToWorkspaceEdit(
  SourceChange sourceChange,
) async {
  final documentChanges = <Map<String, dynamic>>[];

  for (final fileEdit in sourceChange.edits) {
    final filePath = fileEdit.file;
    final fileUri = Uri.file(filePath).toString();

    // Read the file content once to convert offsets to line:column.
    // Uses async readAsString to avoid blocking an OS thread — sync file
    // reads contribute to thread-pool exhaustion under load.
    String? content;
    try {
      content = await File(filePath).readAsString();
    } on Object {
      // Skip this file edit if unreadable — non-fatal.
      continue;
    }

    final textEdits = <Map<String, dynamic>>[];
    for (final edit in fileEdit.edits) {
      final startOffset = edit.offset;
      final endOffset = startOffset + edit.length;
      textEdits.add({
        'range': {
          'start': offsetToLspPosition(content, startOffset),
          'end': offsetToLspPosition(content, endOffset),
        },
        'newText': edit.replacement,
      });
    }

    documentChanges.add({
      'textDocument': {'uri': fileUri, 'version': null},
      'edits': textEdits,
    });
  }

  return {'documentChanges': documentChanges};
}

// ---------------------------------------------------------------------------
// Bulk quick fixes (saropa/bulkFixSummary, saropa/bulkFixCollect)
// ---------------------------------------------------------------------------

/// Counts fixable findings for the "Fix All" confirmation prompt.
///
/// Params: `uris` (optional list; absent = every file with cached
/// diagnostics) and `rule` (optional rule-name filter). A listed file with
/// no cached diagnostics is analyzed first, so "Fix All in This File" works
/// on a file the workspace scan has not reached yet.
///
/// Response: `ready` (false while the analyzer warms up), `fixes`, `files`
/// (URIs holding at least one fixable finding), `byRule` (rule -> count),
/// `withoutFix` (findings in scope whose rule has no quick fix) and
/// `analyzedFiles` (how many files the server holds results for, so the
/// client can say the count covers analyzed files only).
Future<Map<String, Object?>> _handleBulkFixSummary(
  Map<String, dynamic> params,
) async {
  if (_collection == null) {
    return {'ready': false, 'warmingUp': _collectionBuilding};
  }
  final rule = params['rule'] as String?;
  final uris = _paramUris(params);
  for (final uri in uris ?? const <String>[]) {
    if (_fileDiagnostics.containsKey(lspDocumentKey(uri))) continue;
    await _analyzeFile({
      'textDocument': {'uri': uri},
    });
  }
  final keys = uris?.map(lspDocumentKey).toList() ?? _fileDiagnostics.keys;
  final files = <String>[];
  final byRule = <String, int>{};
  var fixes = 0;
  var withoutFix = 0;
  for (final key in keys) {
    final inScope = (_fileDiagnostics[key] ?? const <ScanDiagnostic>[])
        .where((d) => rule == null || d.ruleName == rule)
        .toList();
    final fixable = fixableDiagnostics(inScope);
    withoutFix += inScope.length - fixable.length;
    if (fixable.isEmpty) continue;
    files.add(key);
    fixes += fixable.length;
    for (final d in fixable) {
      byRule[d.ruleName] = (byRule[d.ruleName] ?? 0) + 1;
    }
  }
  return {
    'ready': true,
    'fixes': fixes,
    'files': files,
    'byRule': byRule,
    'withoutFix': withoutFix,
    'analyzedFiles': _fileDiagnostics.length,
  };
}

/// Computes the first working fix per fixable finding in `uris` (optionally
/// only `rule`), resolves overlaps within the batch, and returns
/// `candidates` (wire shape in bulk_fix_lsp_json.dart) and `skipped`
/// (rule, uri, line, reason). Ignore-comment actions are never part of
/// this path: only rule fix generators are run.
Future<Map<String, Object?>> _handleBulkFixCollect(
  Map<String, dynamic> params,
) async {
  final collection = _collection;
  if (collection == null) {
    return {'ready': false, 'candidates': const [], 'skipped': const []};
  }
  final rule = params['rule'] as String?;
  final candidates = <BulkFixCandidate>[];
  final skipped = <BulkFixSkip>[];
  // Disk text per normalized path, read once: the unsaved-buffer check
  // and the offset-to-position conversion must see the same content.
  final contents = <String, String>{};
  for (final uri in _paramUris(params) ?? const <String>[]) {
    await _refreshIfStale(uri);
    final diags = fixableDiagnostics(
      _fileDiagnostics[lspDocumentKey(uri)] ?? const [],
      ruleFilter: rule,
    );
    if (diags.isEmpty) continue;
    final path = _fileUriToPath(uri);
    final disk = await _readContentIfSaved(uri, path);
    if (disk == null) {
      // Unsaved buffer (or unreadable file): disk-based edits could land
      // on the wrong lines, so every finding here is reported, not fixed.
      skipped.addAll(skipAllFindings(diags, BulkFixSkipReason.unsavedBuffer));
      continue;
    }
    contents[p.normalize(path)] = disk;
    final result = await collectFileFixes(
      collection: collection,
      filePath: path,
      diagnostics: diags,
      onError: _logTrace,
    );
    candidates.addAll(result.candidates);
    skipped.addAll(result.skipped);
    // Yield between files so queued notifications are not starved.
    await Future<void>.delayed(Duration.zero);
  }
  return _bulkCollectResponse(candidates, skipped, contents);
}

/// Plans [candidates] (overlap -> skipped) and serializes the result.
Map<String, Object?> _bulkCollectResponse(
  List<BulkFixCandidate> candidates,
  List<BulkFixSkip> skipped,
  Map<String, String> contents,
) {
  final plan = planBulkFixes(candidates);
  final all = [...skipped, ...plan.skipped];
  final out = <Map<String, Object?>>[];
  for (final c in plan.accepted) {
    final json = candidateToJson(c, (path) => _diskText(contents, path));
    if (json != null) {
      out.add(json);
    } else {
      // A cross-file edit into a file that cannot be read: not applicable.
      all.add(
        BulkFixSkip(
          ruleName: c.ruleName,
          filePath: c.filePath,
          line: c.line,
          reason: BulkFixSkipReason.unresolved,
        ),
      );
    }
  }
  _log('bulkFixCollect: ${out.length} fix(es), ${all.length} skipped');
  return {
    'ready': true,
    'candidates': out,
    'skipped': all.map(skipToJson).toList(),
  };
}

/// Disk text of [path] from [contents], reading (and caching) files a fix
/// edits that were not themselves in the batch. Null when unreadable.
String? _diskText(Map<String, String> contents, String path) {
  final key = p.normalize(path);
  final cached = contents[key];
  if (cached != null) return cached;
  try {
    return contents[key] = File(key).readAsStringSync();
  } on Object {
    return null;
  }
}

/// Re-analyzes [uri] when its cached diagnostics are missing or older than
/// the file on disk. Without this, a file changed outside the editor would
/// get fixes computed from stale offsets.
Future<void> _refreshIfStale(String uri) async {
  final key = lspDocumentKey(uri);
  final stamp = _analyzedMtimes[key];
  DateTime? current;
  try {
    current = await File(_fileUriToPath(uri)).lastModified();
  } on Object {
    // Deleted or unreadable: nothing to refresh; the collector reports it.
    return;
  }
  if (stamp != null && stamp == current && _fileDiagnostics.containsKey(key)) {
    return;
  }
  await _analyzeFile({
    'textDocument': {'uri': uri},
  });
}

/// The `uris` string list from bulk-fix params, or null when absent (the
/// whole-workspace scope). Non-string entries are dropped.
List<String>? _paramUris(Map<String, dynamic> params) {
  final raw = params['uris'];
  if (raw is! List) return null;
  return raw.whereType<String>().toList();
}

// ---------------------------------------------------------------------------
// JSON-RPC output helpers
// ---------------------------------------------------------------------------

/// Sends a JSON-RPC response (for a request that had an `id`).
void _sendResponse(dynamic id, dynamic result) {
  _send({'jsonrpc': '2.0', 'id': id, 'result': result});
}

/// Sends a JSON-RPC error response.
void _sendError(dynamic id, int code, String message) {
  _send({
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  });
}

/// Sends a JSON-RPC notification (no id — fire-and-forget from server
/// to client). Used for publishDiagnostics.
void _sendNotification(String method, Map<String, dynamic> params) {
  _send({'jsonrpc': '2.0', 'method': method, 'params': params});
}

/// Encodes a JSON-RPC message with Content-Length framing and writes it
/// to stdout. This is the single point of egress for all LSP output.
void _send(Map<String, dynamic> message) {
  final body = jsonEncode(message);
  final bodyBytes = utf8.encode(body);
  // LSP framing: header, blank line, body.
  stdout.write('Content-Length: ${bodyBytes.length}\r\n\r\n');
  stdout.add(bodyBytes);
}

/// Writes a timestamped log line to stderr. VS Code captures stderr and
/// shows it in the language server's Output channel.
void _log(String message) {
  stderr.writeln('saropa_lsp: $message');
}

/// Verbose log for high-frequency messages (didChange, codeAction, cancel).
/// Suppressed unless --trace is passed or the client sends $/setTrace verbose.
void _logTrace(String message) {
  if (!_traceEnabled) return;
  stderr.writeln('saropa_lsp [trace]: $message');
}

// ---------------------------------------------------------------------------
// Config helpers
// ---------------------------------------------------------------------------

/// Reads the `tier:` value from `saropa_lints:` in analysis_options.yaml.
/// Returns null if the file or key is missing.
String? _readTierFromConfig(String projectRoot) {
  final configFile = File(p.join(projectRoot, 'analysis_options.yaml'));
  if (!configFile.existsSync()) return null;

  // Normalize \r\n → \n so the regex works on Windows, where
  // readAsStringSync preserves CRLF from the file on disk.
  final content = configFile.readAsStringSync().replaceAll('\r\n', '\n');
  // Match `tier:` under `saropa_lints:` — the value is the tier name.
  // Regex: look for `saropa_lints:` then any lines, then `tier: <value>`.
  final match = RegExp(
    r'saropa_lints:\s*\n(?:\s+.*\n)*?\s+tier:\s*(\w+)',
  ).firstMatch(content);
  return match?.group(1);
}

// ---------------------------------------------------------------------------
// Param helpers
// ---------------------------------------------------------------------------

/// Extracts the textDocument URI from an LSP params map, falling back to
/// '(unknown)' when the structure is unexpected.
String _uri(Map<String, dynamic> params) {
  final td = params['textDocument'] as Map<String, dynamic>?;
  return td?['uri'] as String? ?? '(unknown)';
}

/// Extracts a nested integer field from an LSP range object.
/// e.g. _rangeField(range, 'start', 'line') reads range.start.line.
int _rangeField(Map<String, dynamic> range, String pos, String field) {
  final position = range[pos] as Map<String, dynamic>?;
  return position?[field] as int? ?? 0;
}
