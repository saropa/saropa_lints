/**
 * Minimal glob matcher shared by the doc-placement check's archive glob and
 * its folder exclusions. There is no glob dependency in this package.
 */

/**
 * Converts a glob pattern to a RegExp. Supports `**` (any path segment
 * span, including `/`) and `*` (any span within one segment); every other
 * character is escaped literally. Deliberately minimal — no brace
 * expansion, no character classes.
 *
 * The whole pattern is anchored (`^...$`) against the full path — there is
 * no implicit `**` prefix/suffix, so a bare `notes.md` matches only a file
 * whose entire path is exactly that. A pattern meant to match at any depth
 * needs an explicit leading `**\/`, same as the default archive glob.
 */
export function globToRegExp(glob: string): RegExp {
  let out = '';
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    if (c === '*' && glob[i + 1] === '*') {
      i++;
      if (glob[i + 1] === '/') {
        // '**/x' matches whole segments only: 'x' or 'a/b/x', never 'ax'.
        out += '(?:.*/)?';
        i++;
      } else {
        out += '.*';
      }
    } else if (c === '*') {
      out += '[^/]*';
    } else if ('.+?^${}()|[]\\'.includes(c)) {
      out += '\\' + c;
    } else {
      out += c;
    }
  }
  return new RegExp('^' + out + '$');
}

/** True when the (forward-slash-normalized) path matches the archive glob. */
export function matchesArchiveGlob(fsPath: string, archiveGlob: string): boolean {
  const normalized = fsPath.replaceAll('\\', '/');
  try {
    return globToRegExp(archiveGlob).test(normalized);
  } catch {
    return false;
  }
}
