/**
 * Manages a standalone Saropa Lints LSP server process from the VS Code
 * extension. Spawns `dart run saropa_lints:lsp_server` as a
 * `LanguageClient`, wiring its diagnostics into VS Code's Problems panel
 * and its logs into a dedicated output channel.
 *
 * Lifecycle mirrors `ScanDaemonManager` — start/stop/restart/dispose — but
 * delegates the wire protocol to `vscode-languageclient` instead of raw
 * NDJSON, because the server speaks LSP.
 *
 * `vscode-languageclient` is listed in extension/package.json dependencies.
 */

import * as path from 'node:path';
import * as vscode from 'vscode';
import {
  LanguageClient,
  type LanguageClientOptions,
  type ServerOptions,
} from 'vscode-languageclient/node';
import { findLspServerMissing, isSaropaLintsResolved, MIN_LSP_VERSION, MIN_LSP_DART, isDartSdkTooOld, resolveDartExecutable, buildLspServerArgs } from './lspResolution';
import { l10n } from '../i18n/runtime';
import { HealthPanel } from '../systemHealth/healthPanel';

/** Output channel name surfaced in VS Code's "Output" dropdown. */
const OUTPUT_CHANNEL_NAME = 'Saropa Lints LSP';

/**
 * WP4 (`plans/PLAN_ext_ui_dart_deferred.md`): payload shape of the server's
 * custom `saropa/scanProgress` notification — see
 * `lib/src/lsp/scan_progress_notification.dart` (the Dart side's pinned
 * builder) for the authoritative schema this mirrors.
 */
export interface LspScanProgress {
  readonly filesScanned: number;
  readonly totalFiles: number;
  readonly diagnosticsPublished: number;
  /**
   * True when the scan has terminated (completed or canceled). Without this,
   * a canceled scan whose `filesScanned < totalFiles` leaves the engine card
   * stuck on "scanning" forever. Optional: older servers that don't send the
   * field fall back to the filesScanned < totalFiles ratio.
   */
  readonly done?: boolean;
}

/**
 * Wraps a single `LanguageClient` instance that talks to
 * `bin/lsp_server.dart`. The extension creates one per project root and
 * disposes it on deactivation.
 */
export class SaropaLspClient implements vscode.Disposable {
  /** The active language client, or undefined when stopped. */
  private _client: LanguageClient | undefined;

  /** Dedicated output channel for server logs and lifecycle messages. */
  // A log channel: vscode-languageclient 10's `outputChannel` option requires one.
  private readonly _outputChannel: vscode.LogOutputChannel;

  /** Subscriptions pushed during start(); cleared on stop(). */
  private readonly _disposables: vscode.Disposable[] = [];

  /**
   * WP4: most recent `saropa/scanProgress` tick, or undefined before the
   * server's first workspace scan has emitted one (e.g. workspace scan
   * disabled, or an older engine that predates this notification entirely —
   * absence here is exactly how the Health Panel tells "no progress data"
   * from "0/0 scanned").
   */
  private _lastScanProgress: LspScanProgress | undefined;

  /** Read-only snapshot of the latest workspace-scan progress (see [_lastScanProgress]). */
  get lastScanProgress(): LspScanProgress | undefined {
    return this._lastScanProgress;
  }

  /** Last running state reported to the UI, so only real transitions redraw it. */
  private _reportedRunning = false;

  /**
   * Tell the UI when `isRunning` flips. The client library emits several state
   * events per start/stop; redrawing on each would re-query processes.
   */
  private _reportRunningState(): void {
    const running = this.isRunning;
    if (running === this._reportedRunning) return;
    this._reportedRunning = running;
    HealthPanel.notifyEngineStateChanged();
  }

  /**
   * @param _context  Extension context — used to register disposables so
   *                  VS Code tears them down on deactivation.
   * @param _projectRoot  Absolute path to the Dart project root whose
   *                      `pubspec.yaml` depends on `saropa_lints`. The
   *                      LSP server is spawned with this as its `cwd`.
   */
  constructor(
    private readonly _context: vscode.ExtensionContext,
    private readonly _projectRoot: string,
  ) {
    // Create the output channel once — it survives stop/start cycles so
    // the user doesn't lose earlier log lines when the server restarts.
    this._outputChannel = vscode.window.createOutputChannel(OUTPUT_CHANNEL_NAME, { log: true });

    // Register for VS Code deactivation teardown exactly once per instance,
    // so the spawned dart process is stopped even if dispose() is never
    // called explicitly. Done in the constructor (not at each call site)
    // to prevent duplicate pushes across toggle/restart/config-change paths.
    this._context.subscriptions.push(this);
  }

  // ── Lifecycle ──────────────────────────────────────────────────────

  /**
   * Spawns the LSP server and connects the language client. If the client
   * is already running this is a no-op — call `restart()` to cycle it.
   */
  async start(): Promise<void> {
    if (this._client) {
      // Already running — avoid double-spawning.
      this._outputChannel.appendLine('[SaropaLspClient] start() called but client already running — skipping.');
      return;
    }

    this._outputChannel.appendLine(
      `[SaropaLspClient] Starting LSP server for project: ${this._projectRoot}`,
    );

    // Do not spawn when the package is not resolved: dart exits 255 and the
    // client would restart 5x with stacked error toasts. One warning instead.
    if (!isSaropaLintsResolved(this._projectRoot)) {
      this._outputChannel.appendLine(
        '[SaropaLspClient] saropa_lints not found in .dart_tool/package_config.json — not starting.',
      );
      void vscode.window.showWarningMessage(
        "Saropa Lints: saropa_lints is not resolved in this project. Run 'dart pub get' and restart the server.",
      );
      return;
    }

    // Resolved but too old to ship the lsp_server executable (e.g. 4.15.1):
    // spawning would crash-loop 5x and disable the server. Name the installed
    // version, the minimum, and the real blocker (an old Dart SDK makes a
    // dependency bump alone fail at `pub get`).
    const outdated = findLspServerMissing(this._projectRoot);
    if (outdated) {
      const need = `saropa_lints ${MIN_LSP_VERSION} or newer (requires Dart ${MIN_LSP_DART.join('.')}+)`;
      this._outputChannel.appendLine(
        `[SaropaLspClient] Installed saropa_lints ${outdated.version} has no bin/lsp_server.dart — not starting. Needs ${need}.`,
      );
      const fix = isDartSdkTooOld(this._projectRoot)
        ? `This project's Dart SDK is below ${MIN_LSP_DART.join('.')}, so no LSP-capable version can be installed. Upgrade the Dart/Flutter SDK (or the .fvmrc pin) first, then set saropa_lints to ^${MIN_LSP_VERSION}.`
        : `In pubspec.yaml set saropa_lints to ^${MIN_LSP_VERSION}, then run 'dart pub get'.`;
      void vscode.window
        .showWarningMessage(
          `Saropa Lints: the LSP server needs ${need}, but this project uses ${outdated.version}. ${fix}`,
          'Open pubspec.yaml',
        )
        .then((pick) => {
          if (pick === 'Open pubspec.yaml') {
            void vscode.commands.executeCommand(
              'vscode.open',
              vscode.Uri.file(path.join(this._projectRoot, 'pubspec.yaml')),
            );
          }
        });
      return;
    }

    // Use the SDK the workspace is pinned to (Dart-Code settings / FVM), not the
    // PATH `dart`: a mismatched SDK made `dart run` re-resolve and rewrite
    // pubspec.lock and package_config.json on every server start.
    const dartCfg = vscode.workspace.getConfiguration('dart');
    const dart = resolveDartExecutable(this._projectRoot, {
      dartSdkPath: dartCfg.get<string>('sdkPath'),
      flutterSdkPath: dartCfg.get<string>('flutterSdkPath'),
    });
    this._outputChannel.appendLine(`[SaropaLspClient] Using dart (${dart.source}): ${dart.command}`);

    // Identical for run and debug (no separate debug profile needed).
    // buildLspServerArgs runs the script directly (no pub resolution). The shell is
    // only used for the bare PATH `dart` on Windows so `dart.bat` resolves via
    // PATHEXT; a resolved absolute exe is spawned directly.
    const lspArgs = buildLspServerArgs(this._projectRoot);
    this._outputChannel.appendLine(`[SaropaLspClient] Args: ${lspArgs.join(' ')}`);
    const spawnOptions = { cwd: this._projectRoot, shell: dart.useShell };
    const serverOptions: ServerOptions = {
      run: { command: dart.command, args: lspArgs, options: spawnOptions },
      debug: { command: dart.command, args: lspArgs, options: spawnOptions },
    };

    // Client configuration — route Dart files through this server and
    // send log output to the dedicated channel. The middleware filter
    // prevents the 200+-file didOpen flood VS Code sends on activation —
    // only files in visible editors get forwarded, so the server only
    // analyzes what the user is actually looking at.
    // Pass user-configurable LSP settings as initialization options so the
    // server knows which directories to scan and whether to run a startup
    // workspace scan at all. These mirror the saropaLints.lspServer.*
    // settings in package.json.
    const lspConfig = vscode.workspace.getConfiguration('saropaLints.lspServer');
    // Deletions only (create and change ignored): the server forgets a Dart
    // file deleted after it was closed and clears its Problems entries,
    // which no didClose reports. Disposed with the client's disposables.
    const deleteWatcher = vscode.workspace.createFileSystemWatcher('**/*.dart', true, true, false);
    this._disposables.push(deleteWatcher);
    const clientOptions: LanguageClientOptions = {
      documentSelector: [{ scheme: 'file', language: 'dart' }],
      synchronize: { fileEvents: deleteWatcher },
      outputChannel: this._outputChannel,
      outputChannelName: OUTPUT_CHANNEL_NAME,
      initializationOptions: {
        workspaceScan: lspConfig.get<boolean>('workspaceScan', true),
        workspaceScanDelay: lspConfig.get<number>('workspaceScanDelay', 5),
        scanDirectories: lspConfig.get<string[]>('scanDirectories', ['lib', 'bin', 'test']),
      },
      middleware: {
        didOpen: (document, next) => {
          // Only forward didOpen for files the user has in a visible editor
          // tab. VS Code's LanguageClient sends didOpen for ALL matching
          // documents on connect (~200+ Dart files in a real workspace),
          // each of which triggers a full ScanRunner pass in the LSP server.
          // This filter reduces that to ~1-3 files (the visible tabs).
          const isVisible = vscode.window.visibleTextEditors.some(
            (editor) => editor.document.uri.toString() === document.uri.toString(),
          );
          if (isVisible) {
            return next(document);
          }
          // Silently drop — the server will analyze on didSave when the
          // user actually edits this file.
          return Promise.resolve();
        },
      },
    };

    const client = new LanguageClient(
      'saropaLintsLsp',           // Internal client id (unique per extension).
      OUTPUT_CHANNEL_NAME,        // Human-readable name shown in status bar.
      serverOptions,
      clientOptions,
    );

    // Track the client in local disposables only — pushing to
    // _context.subscriptions on every start() grows unbounded across
    // restart cycles. The class's own dispose() is the teardown path.
    this._disposables.push(client);
    // Catches transitions no caller sees: a server crash and the library's
    // automatic restart.
    this._disposables.push(client.onDidChangeState(() => this._reportRunningState()));

    try {
      await client.start();
      this._client = client;
      this._outputChannel.appendLine('[SaropaLspClient] LSP server started successfully.');
      // The library's own "running" event fired before _client was assigned,
      // while isRunning still read false, so report again here.
      this._reportRunningState();
      // WP4: listen for the server's custom scan-progress notification. Not
      // part of the LSP spec (see bin/lsp_server.dart's `_sendScanProgress`
      // doc comment for why this is a plain notification rather than the
      // standard `$/progress`), so `onNotification` is given the raw method
      // name string rather than a typed request descriptor.
      this._disposables.push(
        client.onNotification('saropa/scanProgress', (params: LspScanProgress) => {
          this._lastScanProgress = params;
          // Live-refresh the Health Panel's engine card if it's open. Uses
          // refreshIfOpen (not addLogEntry) so a long scan's many ticks
          // don't spam the Activity log — only the server's own "scan
          // complete" log line does that.
          HealthPanel.refreshIfOpen();
        }),
      );
    } catch (err) {
      // Surface the spawn failure so it's visible in the output channel
      // and doesn't silently vanish.
      const message = err instanceof Error ? err.message : String(err);
      this._outputChannel.appendLine(`[SaropaLspClient] Failed to start LSP server: ${message}`);
      void vscode.window.showErrorMessage(l10n('notify.lsp.startFailed', { reason: message }));
      // Don't hold a half-started client reference.
      this._client = undefined;
    }
  }

  /**
   * Gracefully stops the language client and clears any diagnostics it
   * published. Safe to call when already stopped.
   */
  async stop(): Promise<void> {
    if (!this._client) {
      return;
    }

    this._outputChannel.appendLine('[SaropaLspClient] Stopping LSP server…');

    try {
      await this._client.stop();
    } catch (err) {
      // The server may have already exited — log but don't propagate.
      const message = err instanceof Error ? err.message : String(err);
      this._outputChannel.appendLine(`[SaropaLspClient] Error during stop: ${message}`);
    }

    // Clear diagnostics so stale squigglies don't linger after shutdown.
    this._client.diagnostics?.clear();
    this._client = undefined;
    // A stopped server cannot still be "scanning 812/1900" — stale progress
    // from before the stop would otherwise linger and mislead the card.
    this._lastScanProgress = undefined;
    // Report after _client is cleared so the UI reads "stopped".
    this._reportRunningState();

    this._outputChannel.appendLine('[SaropaLspClient] LSP server stopped.');
  }

  /**
   * Full stop-then-start cycle. Useful after config changes that require
   * the server to re-read its analysis context.
   */
  async restart(): Promise<void> {
    this._outputChannel.appendLine('[SaropaLspClient] Restarting LSP server…');
    await this.stop();
    await this.start();
  }

  /** Whether the language client is currently running and connected. */
  get isRunning(): boolean {
    return this._client?.isRunning() ?? false;
  }

  /**
   * Version of the server's bulk-fix requests (`saropa/bulkFixSummary`,
   * `saropa/bulkFixCollect`), read from the `experimental.saropaBulkFix`
   * capability. Undefined when stopped or when the installed engine predates
   * bulk fixes — the caller tells the user to upgrade instead of reporting
   * "no fixes", which would be a false answer.
   */
  get bulkFixProtocolVersion(): number | undefined {
    const experimental = this._client?.initializeResult?.capabilities.experimental as
      | { saropaBulkFix?: unknown }
      | undefined;
    const version = experimental?.saropaBulkFix;
    return typeof version === 'number' ? version : undefined;
  }

  /**
   * Sends a custom request to the running server. Exposed for the bulk-fix
   * commands, whose requests are not part of the LSP spec and so have no
   * typed wrapper in `vscode-languageclient`. Throws when the client is not
   * running so the caller surfaces a message instead of waiting forever.
   */
  async sendRequest<R>(method: string, params: object, token?: vscode.CancellationToken): Promise<R> {
    const client = this._client;
    if (!client?.isRunning()) {
      // Shown to the user through the Fix All failure notification, so it
      // goes through l10n() (shared key with the bulk-fix provider).
      throw new Error(l10n('bulkFix.serverNotRunning'));
    }
    return client.sendRequest<R>(method, params, token);
  }

  // ── Disposable ─────────────────────────────────────────────────────

  /**
   * Clean shutdown for extension deactivation. Stops the server, disposes
   * the output channel, and releases all held subscriptions.
   */
  dispose(): void {
    // Best-effort synchronous teardown — `stop()` is async but
    // `dispose()` is called during extension deactivation which may not
    // await. The SaropaLspClient is registered in context.subscriptions
    // at each creation site in extension.ts as the deactivation backstop.
    if (this._client) {
      // Fire-and-forget — deactivation doesn't await promises.
      void this.stop();
    }

    // Dispose everything registered during start() cycles.
    for (const d of this._disposables) {
      d.dispose();
    }
    this._disposables.length = 0;

    this._outputChannel.dispose();
  }
}
