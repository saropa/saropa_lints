/**
 * Bulk-fix provider backed by the standalone Saropa Lints language server
 * (`bin/lsp_server.dart`). One server-side request per file batch replaces
 * thousands of `textDocument/codeAction` round trips, and the server picks
 * the first real fix per finding (never an ignore comment).
 */

import type {
  BulkFixAvailability,
  BulkFixCollectResult,
  BulkFixProvider,
  BulkFixScope,
  BulkFixSummary,
  CancellationLike,
} from './bulkFixTypes';
import type { ScanProgressSnapshot } from '../scanProgressMath';

/** Oldest server bulk-fix protocol this client understands. */
const MIN_PROTOCOL = 1;

/** The slice of `SaropaLspClient` the provider needs; an interface keeps tests free of the real client. */
export interface BulkFixLspClient {
  readonly isRunning: boolean;
  /** Latest `saropa/scanProgress` tick of the server's workspace scan. */
  readonly lastScanProgress?: ScanProgressSnapshot;
  readonly bulkFixProtocolVersion: number | undefined;
  sendRequest<R>(method: string, params: object, token?: CancellationLike): Promise<R>;
}

/** Provider for saropa_lints rule fixes. */
export class SaropaBulkFixProvider implements BulkFixProvider {
  readonly source = 'saropa_lints';

  /**
   * @param _getClient  Returns the current client; read lazily because the
   *                    extension recreates it on every server restart.
   */
  constructor(private readonly _getClient: () => BulkFixLspClient | undefined) {}

  availability(): BulkFixAvailability {
    const client = this._getClient();
    if (!client?.isRunning) return 'off';
    // A running server without the capability is an engine that predates
    // bulk fixes: asking it would get MethodNotFound, not "no fixes".
    const version = client.bulkFixProtocolVersion;
    return version !== undefined && version >= MIN_PROTOCOL ? 'ready' : 'outdated';
  }

  scanProgress(): ScanProgressSnapshot | undefined {
    return this._getClient()?.lastScanProgress;
  }

  async summarize(scope: BulkFixScope): Promise<BulkFixSummary> {
    return this._request<BulkFixSummary>('saropa/bulkFixSummary', scopeParams(scope));
  }

  async collect(
    uris: readonly string[],
    scope: BulkFixScope,
    token?: CancellationLike,
  ): Promise<BulkFixCollectResult> {
    const params = { ...scopeParams(scope), uris: [...uris] };
    const result = await this._request<BulkFixCollectResult>('saropa/bulkFixCollect', params, token);
    // Defensive defaults: a malformed reply must not crash the run halfway.
    return {
      ready: result?.ready ?? false,
      candidates: result?.candidates ?? [],
      skipped: result?.skipped ?? [],
    };
  }

  /** Sends [method]; throws when the server is gone so the caller can say so. */
  private async _request<R>(method: string, params: object, token?: CancellationLike): Promise<R> {
    const client = this._getClient();
    if (!client) throw new Error('Saropa Lints language server is not running');
    return client.sendRequest<R>(method, params, token);
  }
}

/**
 * Request params for [scope]. The workspace scope sends no `uris`, which the
 * server reads as "every file with results"; the file scope sends one URI.
 */
export function scopeParams(scope: BulkFixScope): { uris?: string[]; rule?: string } {
  switch (scope.kind) {
    case 'file':
      return { uris: [scope.uri] };
    case 'rule':
      return { rule: scope.rule };
    default:
      return {};
  }
}
