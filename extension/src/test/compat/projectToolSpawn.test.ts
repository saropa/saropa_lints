/**
 * projectToolSpawn / autoProjectToolSpawn: the spawn decision every remaining
 * `dart run` site (cross-file, stale-ignore, audit, Project Health / Map /
 * Code Health, scan-on-save, scan daemon, fast baseline) now goes through.
 *
 * Pins the FVM-pin follow-up fix: unpinned projects spawn exactly as before
 * (bare tool + the caller's shell choice), a pinned SDK in the FVM cache is
 * spawned by absolute path, a missing pin refuses with a localized reason,
 * and automatic runs in a pinned project also refuse when `dart run` could
 * rewrite pubspec.lock. All collaborators are injected: no SDK is spawned.
 */
import '../vibrancy/register-vscode-mock';
import * as assert from 'node:assert';
import * as path from 'node:path';
import type { ResolvedDart } from '../../debug/lspResolution';
import type { SdkGuardResult } from '../../vibrancy/services/sdk-toolchain';
import { autoProjectToolSpawn, projectToolSpawn, type AutoRunDeps } from '../../compat/projectTool';

const pathDart: ResolvedDart = { command: 'dart', useShell: true, source: 'path' };
const cachedPin = { dir: '/p', pinned: '3.32.8', sdkDir: '/c/3.32.8' };
const missingPin = { dir: '/p', pinned: '3.32.8' };

/** Deps for a project with [pin]; the guard answers [guard] and counts its calls. */
function deps(pin: typeof cachedPin | typeof missingPin | undefined, guard: SdkGuardResult | Error = { safe: true }) {
  const calls = { guard: 0 };
  const d: AutoRunDeps = {
    resolve: () => pathDart,
    findPin: () => pin,
    platform: 'linux',
    guard: async () => {
      calls.guard += 1;
      if (guard instanceof Error) throw guard;
      return guard;
    },
  };
  return { d, calls };
}

describe('projectToolSpawn (user-started runs)', () => {
  it('keeps the bare PATH tool and the caller shell for an unpinned project', () => {
    const t = projectToolSpawn('/p', 'dart', true, deps(undefined).d);
    assert.deepStrictEqual(t, { ok: true, spawn: { command: 'dart', shell: true } });
    // The caller's choice wins, not the resolver's (previous behavior).
    const noShell = projectToolSpawn('/p', 'dart', false, deps(undefined).d);
    assert.ok(noShell.ok && noShell.spawn.shell === false);
  });

  it('spawns the pinned SDK from the FVM cache by absolute path, without a shell', () => {
    const t = projectToolSpawn('/p', 'dart', true, deps(cachedPin).d);
    assert.ok(t.ok);
    assert.strictEqual(t.spawn.command, path.join('/c/3.32.8', 'bin', 'cache', 'dart-sdk', 'bin', 'dart'));
    assert.strictEqual(t.spawn.shell, false);
  });

  it('quotes a Windows flutter.bat path with spaces, which needs a shell', () => {
    const { d } = deps({ dir: '/p', pinned: '3.32.8', sdkDir: 'C:\\fvm cache\\3.32.8' });
    const t = projectToolSpawn('/p', 'flutter', false, { ...d, platform: 'win32' });
    assert.ok(t.ok && t.spawn.shell === true);
    assert.ok(t.ok && t.spawn.command.startsWith('"') && t.spawn.command.endsWith('flutter.bat"'));
  });

  it('refuses with the localized reason when the pinned SDK is not installed', () => {
    const t = projectToolSpawn('/p', 'dart', true, deps(missingPin).d);
    assert.ok(!t.ok && t.reason.includes('3.32.8') && t.reason.includes('fvm install'));
  });
});

describe('autoProjectToolSpawn (runs nobody clicked)', () => {
  it('skips the lock guard for an unpinned project (previous behavior)', async () => {
    const { d, calls } = deps(undefined, { safe: false, reasonKey: 'pubGuard.staleLock' });
    const t = await autoProjectToolSpawn('/p', 'dart', true, d);
    assert.deepStrictEqual(t, { ok: true, spawn: { command: 'dart', shell: true } });
    assert.strictEqual(calls.guard, 0);
  });

  it('runs the pinned SDK when the guard says the lock is safe', async () => {
    const { d, calls } = deps(cachedPin);
    const t = await autoProjectToolSpawn('/p', 'dart', true, d);
    assert.ok(t.ok && t.spawn.command.endsWith(path.join('dart-sdk', 'bin', 'dart')));
    assert.strictEqual(calls.guard, 1);
  });

  it('refuses when dart run would rewrite pubspec.lock, naming the guard reason', async () => {
    const { d } = deps(cachedPin, { safe: false, reasonKey: 'pubGuard.staleLock' });
    const t = await autoProjectToolSpawn('/p', 'dart', true, d);
    assert.ok(!t.ok);
    assert.ok(t.reason.includes('pubspec.lock'), t.reason);
    assert.ok(t.reason.includes('fvm flutter pub get'), t.reason);
  });

  it('refuses when the guard itself fails (doubt never touches the lock)', async () => {
    const { d } = deps(cachedPin, new Error('probe crashed'));
    const t = await autoProjectToolSpawn('/p', 'dart', true, d);
    assert.ok(!t.ok);
  });

  it('refuses a missing pin before probing anything', async () => {
    const { d, calls } = deps(missingPin);
    const t = await autoProjectToolSpawn('/p', 'dart', true, d);
    assert.ok(!t.ok && t.reason.includes('fvm install 3.32.8'));
    assert.strictEqual(calls.guard, 0);
  });
});
