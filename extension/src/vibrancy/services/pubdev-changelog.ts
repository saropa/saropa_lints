/**
 * Module overview (comment coverage pass).
 * comment-coverage: module overview (batch).
 *
 * Vibrancy UI experiment: scoring, providers, and webview assets.
 */

import { CacheService } from './cache-service';
import { fetchWithRetry } from './fetch-retry';

/**
 * Fetch changelog HTML from pub.dev and convert to markdown.
 * Used as fallback when GitHub API changelog is unavailable.
 */
export async function fetchPubDevChangelog(
    packageName: string,
    cache?: CacheService,
): Promise<string | null> {
    const cacheKey = `changelog.pubdev.${packageName}`;
    const cached = cache?.get<string>(cacheKey);
    if (cached !== null && cached !== undefined) { return cached; }

    try {
        const url = `https://pub.dev/packages/${packageName}/changelog`;
        const resp = await fetchWithRetry(url);
        if (!resp.ok) { return null; }

        const html = await resp.text();
        const md = parseChangelogHtml(html);
        if (!md) { return null; }

        await cache?.set(cacheKey, md);
        return md;
    } catch {
        return null;
    }
}

/** Convert pub.dev changelog HTML into markdown for parseAllEntries. */
export function parseChangelogHtml(html: string): string | null {
    const lines: string[] = [];

    // Split on h2 tags to isolate version sections
    const sections = html.split(/<h2[^>]*>/i);
    if (sections.length < 2) { return null; }

    for (let i = 1; i < sections.length; i++) {
        const section = sections[i];
        const closeIdx = section.indexOf('</h2>');
        if (closeIdx === -1) { continue; }

        const headingHtml = section.substring(0, closeIdx);
        const version = extractVersionFromHeading(headingHtml);
        if (!version) { continue; }

        lines.push(`## ${version}`);

        const body = section.substring(closeIdx + 5);
        lines.push(htmlBodyToMarkdown(body));
    }

    return lines.length > 0 ? lines.join('\n') : null;
}

/**
 * Strip all HTML tags from a string, looping until no angle-bracket
 * fragments remain (handles malformed / nested markup that a single
 * pass would miss — CodeQL alert #3).
 */
/**
 * Max iterations for the tag-stripping loop — guards against pathological
 * input that keeps producing new angle-bracket sequences.
 */
const MAX_STRIP_PASSES = 10;

function stripHtmlTags(html: string): string {
    let result = html;
    let prev: string;
    let passes = 0;
    do {
        prev = result;
        result = result.replace(/<[^>]*>/g, '');
        passes++;
    } while (result !== prev && passes < MAX_STRIP_PASSES);
    // Remove any orphaned angle brackets left after all passes
    return result.replace(/[<>]/g, '');
}

/**
 * Decode HTML entities in a single pass.  Runs AFTER tag stripping.
 * Ampersand is decoded LAST to prevent double-unescaping: if `&amp;`
 * were first, `&amp;lt;` would become `&lt;` and then `<` — injecting
 * a bracket that was never in the original text (CodeQL #19 / CWE-116).
 */
function decodeHtmlEntities(text: string): string {
    return text
        .replace(/&lt;/g, '<')
        .replace(/&gt;/g, '>')
        .replace(/&quot;/g, '"')
        .replace(/&#39;/g, "'")
        .replace(/&amp;/g, '&');
}

function extractVersionFromHeading(html: string): string | null {
    const text = stripHtmlTags(html).trim();
    const match = text.match(/(\d+\.\d+\.\d+)/);
    return match ? match[1] : null;
}

function htmlBodyToMarkdown(html: string): string {
    // Convert structural elements to markdown before stripping remaining tags.
    // Code and sub-headings are kept: backticks carry the API names, and the
    // headings ("Breaking changes") decide each bullet's category.
    const structured = html
        // Heading permalink anchors would otherwise leave a stray "#".
        .replace(/<a [^>]*>\s*#\s*<\/a>/gi, '')
        // Code blocks first, so their inner <code> does not become backticks.
        .replace(/<pre[^>]*>\s*(?:<code[^>]*>)?([\s\S]*?)(?:<\/code>)?\s*<\/pre>/gi,
            '\n```\n$1\n```\n')
        .replace(/<\/?code\b[^>]*>/gi, '`')
        .replace(/<h[3-6][^>]*>\s*/gi, '\n\n### ')
        // Swallow a loose list's inner <p> so the marker keeps its text.
        .replace(/<li[^>]*>\s*(?:<p[^>]*>\s*)?/gi, '\n- ')
        .replace(/<\/li>/gi, '\n')
        .replace(/<br\s*\/?>/gi, '\n')
        // A blank line after each block stops following text being read as a
        // wrapped continuation of the last bullet.
        .replace(/<\/(?:ul|ol|div|section|h[3-6])>/gi, '\n\n')
        .replace(/<p[^>]*>/gi, '\n');
    // Strip tags first, then decode entities (never the reverse — avoids double-unescape)
    return decodeHtmlEntities(stripHtmlTags(structured));
}
