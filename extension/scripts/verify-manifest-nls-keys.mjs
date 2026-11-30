#!/usr/bin/env node
/**
 * Validates the manifest <-> package.nls.json (English source) contract:
 *
 *  1. every `%key%` in package.json resolves to a package.nls.json entry;
 *  2. every user-facing manifest field is a `%key%`, not literal English (a
 *     literal never reaches the translation pipeline, so it ships untranslated);
 *  3. every package.nls.json key is referenced by package.json (an orphan costs
 *     translation work in every locale and is never shown);
 *  4. every locale listed in scripts/i18n/english_manifest_locales.json has a
 *     package.nls.<locale>.json equal to package.nls.json (those are intentionally
 *     English, see scripts/i18n/english_manifest.py).
 *
 * Run from repo root: node extension/scripts/verify-manifest-nls-keys.mjs
 * An optional argument names another extension directory; tests use it to point
 * the checks at a temporary fixture.
 */
import fs from 'node:fs';
import path from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
// Default to the real extension root; the argument exists only for fixtures.
const extRoot = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.resolve(__dirname, '..');
const pkgPath = path.join(extRoot, 'package.json');
const nlsPath = path.join(extRoot, 'package.nls.json');

/**
 * Manifest field names whose string values VS Code shows to the user. A JSON
 * schema property that merely happens to be *named* e.g. "name" holds an
 * object, not a string, so it is not itself reported.
 */
const USER_FACING_FIELDS = new Set([
  'category',
  'contents',
  'deprecationMessage',
  'description',
  'displayName',
  'enumDescriptions',
  'enumItemLabels',
  'label',
  'markdownDeprecationMessage',
  'markdownDescription',
  'markdownEnumDescriptions',
  'name',
  'patternErrorMessage',
  'shortTitle',
  'title',
]);

/** A localized field must be exactly one placeholder, with no literal around it. */
const WHOLE_PLACEHOLDER = /^%[^%]+%$/;

/** Gathers every `%key%` referenced anywhere in the manifest. */
function collectPercentKeys(val, found) {
  if (typeof val === 'string') {
    const re = /%([^%]+)%/g;
    let m;
    while ((m = re.exec(val)) !== null) {
      found.add(m[1]);
    }
    return;
  }
  if (Array.isArray(val)) {
    for (const item of val) collectPercentKeys(item, found);
    return;
  }
  if (val && typeof val === 'object') {
    for (const k of Object.keys(val)) collectPercentKeys(val[k], found);
  }
}

/**
 * Records the location of each user-facing string that is not a placeholder.
 * `field` is the nearest object key, so members of an array such as
 * `enumDescriptions` are judged by the array's name.
 */
function collectLiterals(val, field, location, found) {
  if (typeof val === 'string') {
    // An empty string displays nothing, so there is nothing to translate.
    if (USER_FACING_FIELDS.has(field) && val !== '' && !WHOLE_PLACEHOLDER.test(val)) {
      found.push(location);
    }
    return;
  }
  if (Array.isArray(val)) {
    val.forEach((item, i) => collectLiterals(item, field, `${location}[${i}]`, found));
    return;
  }
  if (val && typeof val === 'object') {
    for (const [k, v] of Object.entries(val)) {
      collectLiterals(v, k, `${location}.${k}`, found);
    }
  }
}

/**
 * Names the intentionally-English manifest copies that are absent or differ from
 * the English source. A directory without the list (test fixtures) has none.
 */
function englishCopyDrift(nls) {
  const listPath = path.join(extRoot, 'scripts', 'i18n', 'english_manifest_locales.json');
  if (!fs.existsSync(listPath)) return [];
  const { locales } = JSON.parse(fs.readFileSync(listPath, 'utf8'));
  return locales
    .map((code) => `package.nls.${code}.json`)
    .filter((name) => {
      const file = path.join(extRoot, name);
      if (!fs.existsSync(file)) return true;
      // Structural comparison: key order and line endings are not drift.
      return !isDeepStrictEqual(JSON.parse(fs.readFileSync(file, 'utf8')), nls);
    });
}

function main() {
  const nls = JSON.parse(fs.readFileSync(nlsPath, 'utf8'));
  const nlsKeys = new Set(Object.keys(nls));

  const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8'));
  const needed = new Set();
  collectPercentKeys(pkg, needed);

  const missing = [...needed].filter((k) => !nlsKeys.has(k)).sort();
  const orphaned = [...nlsKeys].filter((k) => !needed.has(k)).sort();

  // Only the displayed parts of the manifest are scanned: the top-level `name`
  // is the extension identifier and must stay literal.
  const literals = [];
  for (const field of ['displayName', 'description', 'contributes']) {
    collectLiterals(pkg[field], field, field, literals);
  }

  const problems = [
    ['missing package.nls.json entries', missing],
    ['literal user-facing strings in package.json (use %key%)', literals],
    ['package.nls.json keys not referenced by package.json', orphaned],
    [
      'English manifest copies out of sync (run: python extension/scripts/i18n/generate_locales.py --sync-english)',
      englishCopyDrift(nls),
    ],
  ].filter(([, items]) => items.length > 0);

  if (problems.length === 0) {
    console.log(`verify-manifest-nls-keys: OK (${needed.size} keys).`);
    return;
  }

  // Report all problem classes in one run so a fix does not take three passes.
  for (const [label, items] of problems) {
    console.error(`verify-manifest-nls-keys: ${label}: ${items.join(', ')}`);
  }
  process.exitCode = 1;
}

main();
