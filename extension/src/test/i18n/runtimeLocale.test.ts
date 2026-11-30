/**
 * Locale tag resolution: a Traditional Chinese display language must not be
 * served the Simplified `zh` catalog, while Simplified tags and regional tags
 * of other languages still reach their base catalog.
 */
import * as assert from 'node:assert';

import { resolveLocale } from '../../i18n/runtime';

describe('resolveLocale', () => {
  it('falls back to English for Traditional Chinese tags', () => {
    for (const tag of ['zh-tw', 'zh-TW', 'zh_TW', 'zh-hk', 'zh-mo', 'zh-hant', 'zh-Hant-CN']) {
      assert.strictEqual(resolveLocale(tag), 'en', tag);
    }
  });

  it('keeps Simplified Chinese tags on the zh catalog', () => {
    // zh-Hans-HK: an explicit script subtag outranks the region.
    for (const tag of ['zh', 'zh-cn', 'zh-sg', 'zh-hans', 'zh-Hans-HK']) {
      assert.strictEqual(resolveLocale(tag), 'zh', tag);
    }
  });

  it('still resolves regional and legacy tags of other languages', () => {
    assert.strictEqual(resolveLocale('pt-br'), 'pt');
    assert.strictEqual(resolveLocale('pt-pt'), 'pt');
    assert.strictEqual(resolveLocale('de-AT'), 'de');
    assert.strictEqual(resolveLocale('iw'), 'he');
    assert.strictEqual(resolveLocale('xx-yy'), 'en');
  });
});
