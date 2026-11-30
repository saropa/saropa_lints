/**
 * Owns the lifetime of the one scan daemon per window: lazy spawn on first
 * scan, crash detection with exponential respawn backoff, and teardown on
 * config change or extension deactivation. The controller talks only to
 * this manager; `ScanDaemonClient` handles the wire protocol.
 *
 * Backoff matters because a daemon that dies during startup (broken SDK,
 * bad tier, target project missing pubspec) would otherwise be respawned
 * on every save, each attempt burning a full analyzer warmup.
 */
import { ScanDaemonClient } from './scanDaemonClient';
import { resolveExcludeLane, resetLivenessCache } from '../config/laneConfig';
import { l10n } from '../i18n/runtime';
import { autoProjectToolSpawn } from '../compat/projectTool';
import { resolveCliCwd } from '../views/devCliRoot';
import type { ScanOnSaveResult } from './scanOnSaveRunner';

export const RESPAWN_BACKOFF_BASE_MS = 1_000;
export const RESPAWN_BACKOFF_MAX_MS = 30_000;

/** Exponential backoff: 1s, 2s, 4s … capped at 30s. Zero failures → no wait. */
export function respawnBackoffMs(consecutiveFailures: number): number {
  if (consecutiveFailures <= 0) return 0;
  return Math.min(RESPAWN_BACKOFF_MAX_MS, RESPAWN_BACKOFF_BASE_MS * 2 ** (consecutiveFailures - 1));
}

// Same PATH-tool shell rule as ScanDaemonClient (bare `dart` on Windows is a
// .bat that needs a shell); used only when the project SDK is the PATH one.
const SPAWN_USE_SHELL = process.platform === 'win32';

/** A daemon spawn the project's SDK rules refused, with the localized reason. */
export interface DaemonRefusal {
  readonly refused: string;
}

export class ScanDaemonManager {
  /** The one live daemon client, or undefined between spawns. */
  private _client: ScanDaemonClient | undefined;
  /** Project root the current client was spawned for (spawn-arg identity). */
  private _clientRoot: string | undefined;
  /** Tier the current client was spawned with — a tier change invalidates it. */
  private _clientTier: string | undefined;
  /** Consecutive unexpected exits since the last successful scan; drives backoff. */
  private _consecutiveFailures = 0;
  /** Epoch ms before which _ensureClient refuses to respawn (backoff window). */
  private _blockedUntilEpochMs = 0;

  /** Bumped by {@link dispose}, so a spawn still being vetted is abandoned. */
  private _disposeGeneration = 0;

  /** True while the daemon exists but has not answered its first request. */
  get isWarming(): boolean {
    return this._client?.isWarming ?? false;
  }

  /** True when a daemon process is alive (spawned and not yet exited). */
  get isAlive(): boolean {
    return this._client?.isAlive ?? false;
  }

  /** True when the manager is refusing to respawn (backoff window active). */
  get isInBackoff(): boolean {
    return Date.now() < this._blockedUntilEpochMs;
  }

  /**
   * Scans [files] via the daemon, spawning or respawning it as needed.
   * Never rejects; failures settle with `payload: null` + `errorMessage`.
   */
  async scan(root: string, files: readonly string[], tier: string): Promise<ScanOnSaveResult> {
    const client = await this._ensureClient(root, tier);
    // Pinned SDK missing, or the spawn could rewrite pubspec.lock: a failed
    // scan carrying the reason, which the controller shows.
    if (client && 'refused' in client) {
      return { payload: null, exitCode: -1, errorMessage: client.refused };
    }
    if (!client) {
      return {
        payload: null,
        exitCode: -1,
        errorMessage: l10n('notify.commands.scanOnSaveDaemonBackoff'),
      };
    }
    // Two-lane de-duplication. resolveExcludeLane returns 'light' ONLY when
    // the project configures the light lane AND the in-process plugin is
    // verifiably reporting; any doubt means scan everything, so a finding can
    // never fall between the two lanes (see config/laneConfig.ts).
    const result = await client.scan(files, resolveExcludeLane(root));
    if (result.payload) this._consecutiveFailures = 0;
    return result;
  }

  /**
   * Lists the project's Dart files via the daemon (spawning/respawning as
   * needed), for the baseline scan to chunk before issuing per-chunk `scan`
   * calls. Null on daemon-down/backoff, matching {@link scan}'s never-reject
   * contract.
   */
  async listFiles(root: string, tier: string): Promise<string[] | null | DaemonRefusal> {
    const client = await this._ensureClient(root, tier);
    if (!client) return null;
    // Passed through so the baseline scan reports the reason, not "daemon down".
    if ('refused' in client) return client;
    return client.listFiles();
  }

  /** Drops the current daemon (config change / disable); next save respawns fresh. */
  restart(): void {
    // A restart follows a config change, which may have flipped the lane or
    // enabled/disabled the plugin — the cached liveness verdict describes the
    // old configuration and must not decide the next scan's exclusion.
    resetLivenessCache();
    this._dropClient();
  }

  dispose(): void {
    this._disposeGeneration += 1;
    this._dropClient();
  }

  private _dropClient(): void {
    this._client?.dispose();
    this._client = undefined;
  }

  /** The live client for [root]/[tier] when there is one, without spawning. */
  private _currentClient(root: string, tier: string): ScanDaemonClient | undefined {
    const current = this._client;
    return current?.isAlive && this._clientRoot === root && this._clientTier === tier ? current : undefined;
  }

  private async _ensureClient(root: string, tier: string): Promise<ScanDaemonClient | DaemonRefusal | undefined> {
    const current = this._currentClient(root, tier);
    if (current) return current;
    if (Date.now() < this._blockedUntilEpochMs) return undefined;
    // Only a NEW daemon needs vetting: its `dart run` is the step that can
    // re-resolve packages. In an FVM-pinned project it must use the pinned
    // SDK and must not rewrite pubspec.lock (nobody clicked this run). A
    // refusal is not a crash, so it never feeds the respawn backoff.
    const generation = this._disposeGeneration;
    const tool = await autoProjectToolSpawn(resolveCliCwd(root), 'dart', SPAWN_USE_SHELL);
    // Disposed (suspend, shed, shutdown) while the guard ran: spawning now would
    // leave a daemon nobody asked for and that dispose() can no longer reach.
    if (generation !== this._disposeGeneration) return undefined;
    if (!tool.ok) return { refused: tool.reason };
    // A concurrent call may have spawned the daemon while the guard ran.
    const raced = this._currentClient(root, tier);
    if (raced) return raced;
    this._dropClient();
    const client = new ScanDaemonClient(root, tier, () => this._onUnexpectedExit(), tool.spawn);
    client.start();
    this._client = client;
    this._clientRoot = root;
    this._clientTier = tier;
    return client;
  }

  private _onUnexpectedExit(): void {
    this._consecutiveFailures += 1;
    this._blockedUntilEpochMs = Date.now() + respawnBackoffMs(this._consecutiveFailures);
    this._client = undefined;
  }
}
