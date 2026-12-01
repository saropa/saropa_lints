/** * Module overview (comment coverage pass). * comment-coverage: module overview (batch). * * Extension Jest tests: validates commands, webviews, parsers, and state against VS Code APIs (often with local mocks). */
import * as assert from 'assert';
import * as sinon from 'sinon';
import * as fs from 'fs';
import * as path from 'path';
import {
    parseChangelogHtml,
    fetchPubDevChangelog,
} from '../../../vibrancy/services/pubdev-changelog';

/** pub.dev changelog HTML parse and fetch (fixtures + stubbed network). */

const fixturesDir = path.join(__dirname, '..', '..', '..', '..', 'src', 'test', 'fixtures');

describe('pubdev-changelog', () => {
    describe('parseChangelogHtml', () => {
        it('should parse pub.dev HTML into markdown entries', () => {
            const html = fs.readFileSync(
                path.join(fixturesDir, 'pub-dev-changelog.html'), 'utf8',
            );
            const md = parseChangelogHtml(html);
            assert.ok(md);
            assert.ok(md!.includes('## 2.0.0'));
            assert.ok(md!.includes('## 1.5.0'));
            assert.ok(md!.includes('## 1.0.0'));
        });

        it('should convert list items to markdown bullets', () => {
            const html = fs.readFileSync(
                path.join(fixturesDir, 'pub-dev-changelog.html'), 'utf8',
            );
            const md = parseChangelogHtml(html)!;
            assert.ok(md.includes('- Breaking: Removed legacy API'));
        });

        it('should keep code names, section headings and loose list items', () => {
            const html = '<h2 class="changelog-version">1.0.0 <a href="#100" class="hash-link">#</a></h2>'
                + '<h3>Breaking changes <a href="#b" class="hash-link">#</a></h3>'
                + '<ul>\n<li>\n<p>Removes <code>Foo.bar</code>.</p>\n</li>\n</ul>\n<p>Footer.</p>';
            const md = parseChangelogHtml(html)!;
            assert.ok(md.includes('### Breaking changes'), md);
            assert.ok(md.includes('- Removes `Foo.bar`.'), md);
            assert.ok(!md.includes('#\n'), md);
        });

        it('should return null for HTML with no version headings', () => {
            assert.strictEqual(parseChangelogHtml('<p>No versions</p>'), null);
        });

        it('should return null for empty HTML', () => {
            assert.strictEqual(parseChangelogHtml(''), null);
        });

        it('should decode HTML entities', () => {
            const html = '<h2>1.0.0</h2><p>Use &amp; enjoy &lt;T&gt;</p>';
            const md = parseChangelogHtml(html)!;
            assert.ok(md.includes('& enjoy <T>'));
        });

        it('should not double-unescape entities (CodeQL #19)', () => {
            // &amp;lt; is the literal text "&lt;" in the source — decoding
            // should yield "&lt;", NOT "<" (which would be double-unescape)
            const html = '<h2>1.0.0</h2><p>Show &amp;lt;T&amp;gt; literally</p>';
            const md = parseChangelogHtml(html)!;
            assert.ok(
                md.includes('&lt;T&gt;'),
                `Expected literal "&lt;T&gt;" but got: ${md}`,
            );
        });
    });

    describe('fetchPubDevChangelog', () => {
        let fetchStub: sinon.SinonStub;

        beforeEach(() => {
            fetchStub = sinon.stub(globalThis, 'fetch');
        });

        afterEach(() => {
            fetchStub.restore();
        });

        it('should fetch and parse pub.dev changelog page', async () => {
            const html = fs.readFileSync(
                path.join(fixturesDir, 'pub-dev-changelog.html'), 'utf8',
            );
            fetchStub.resolves(new Response(html, { status: 200 }));

            const result = await fetchPubDevChangelog('http');
            assert.ok(result);
            assert.ok(result!.includes('## 2.0.0'));
            assert.ok(
                fetchStub.firstCall.args[0].includes(
                    'pub.dev/packages/http/changelog',
                ),
            );
        });

        it('should return null on 404', async () => {
            fetchStub.resolves(new Response('', { status: 404 }));
            const result = await fetchPubDevChangelog('nonexistent');
            assert.strictEqual(result, null);
        });

        it('should return null for unparseable HTML', async () => {
            fetchStub.resolves(
                new Response('<p>No versions</p>', { status: 200 }),
            );
            const result = await fetchPubDevChangelog('broken');
            assert.strictEqual(result, null);
        });
    });
});
