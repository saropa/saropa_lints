/**
 * Tests scripts/verify-manifest-nls-keys.mjs by running it the way CI does. The
 * fixture cases prove each failure class is caught; the last case guards the
 * real manifest.
 */
import * as assert from 'node:assert';
import { spawnSync } from 'node:child_process';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';

// Compiled to out-test/test/i18n, three levels below the extension root.
const ROOT = path.resolve(__dirname, '..', '..', '..');
const SCRIPT = path.join(ROOT, 'scripts', 'verify-manifest-nls-keys.mjs');

/** Runs the verifier against `dir`, returning its exit code and stderr. */
function verify(dir: string): { status: number | null; stderr: string } {
  const run = spawnSync(process.execPath, [SCRIPT, dir], { encoding: 'utf8' });
  return { status: run.status, stderr: run.stderr };
}

/** Writes a throwaway manifest pair, verifies it, and always cleans up. */
function verifyFixture(pkg: object, nls: object): { status: number | null; stderr: string } {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'nls-verify-'));
  try {
    fs.writeFileSync(path.join(dir, 'package.json'), JSON.stringify(pkg));
    fs.writeFileSync(path.join(dir, 'package.nls.json'), JSON.stringify(nls));
    return verify(dir);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

describe('verify-manifest-nls-keys', () => {
  it('accepts an externalized manifest and leaves the extension id literal', () => {
    const result = verifyFixture(
      { name: 'ext-id', contributes: { commands: [{ command: 'a.b', title: '%t%' }] } },
      { t: 'Title' },
    );
    assert.strictEqual(result.status, 0, result.stderr);
  });

  it('rejects literal titles, descriptions and enum descriptions', () => {
    // A schema property that is itself called "name" must still have its text checked.
    const properties = {
      p: { enumDescriptions: ['Literal'], properties: { name: { description: 'x' } } },
    };
    const result = verifyFixture(
      {
        contributes: {
          commands: [{ command: 'a.b', title: 'Literal title' }],
          configuration: { properties },
        },
      },
      {},
    );
    assert.strictEqual(result.status, 1);
    assert.match(result.stderr, /contributes\.commands\[0\]\.title/);
    assert.match(result.stderr, /p\.enumDescriptions\[0\]/);
    assert.match(result.stderr, /properties\.name\.description/);
  });

  it('rejects an unreferenced key and a missing key', () => {
    const result = verifyFixture(
      { contributes: { commands: [{ command: 'a.b', title: '%absent%' }] } },
      { orphan: 'Unused' },
    );
    assert.strictEqual(result.status, 1);
    assert.match(result.stderr, /missing package\.nls\.json entries: absent/);
    assert.match(result.stderr, /not referenced by package\.json: orphan/);
  });

  it('rejects a missing or drifted English manifest copy', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'nls-verify-'));
    try {
      const listDir = path.join(dir, 'scripts', 'i18n');
      fs.mkdirSync(listDir, { recursive: true });
      fs.writeFileSync(path.join(listDir, 'english_manifest_locales.json'), '{"locales":["zh-tw"]}');
      fs.writeFileSync(path.join(dir, 'package.json'), JSON.stringify({ displayName: '%t%' }));
      fs.writeFileSync(path.join(dir, 'package.nls.json'), JSON.stringify({ t: 'Title' }));
      const copy = path.join(dir, 'package.nls.zh-tw.json');
      assert.match(verify(dir).stderr, /out of sync.*package\.nls\.zh-tw\.json/);
      fs.writeFileSync(copy, JSON.stringify({ t: 'Old title' }));
      assert.strictEqual(verify(dir).status, 1);
      fs.writeFileSync(copy, JSON.stringify({ t: 'Title' }));
      const synced = verify(dir);
      assert.strictEqual(synced.status, 0, synced.stderr);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  // Without its own file VS Code would serve zh-tw the Simplified Chinese strings.
  it('ships zh-tw as a copy of the English manifest strings', () => {
    const read = (name: string): unknown => JSON.parse(fs.readFileSync(path.join(ROOT, name), 'utf8'));
    assert.deepStrictEqual(read('package.nls.zh-tw.json'), read('package.nls.json'));
    const list = read(path.join('scripts', 'i18n', 'english_manifest_locales.json'));
    assert.ok((list as { locales: string[] }).locales.includes('zh-tw'));
  });

  it('passes on the real extension manifest', () => {
    const result = verify(ROOT);
    assert.strictEqual(result.status, 0, result.stderr);
  });
});
