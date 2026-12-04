/// Builds the text edit that deletes one member from a JSONC object.
///
/// Several checks offer "remove this entry" as their safe fix. Deleting a
/// member naively leaves a dangling comma (`{"a": 1,}` is fine in JSONC but
/// `{"a": 1 "b": 2}` is not) or a blank line, and deleting across a comment
/// would silently throw away the user's notes. This helper handles the comma
/// and the line, and refuses (returns null) when a comment would be lost.
library;

import 'audit_finding.dart';
import 'jsonc_nodes.dart';

/// Deletion edit for `object.members[index]`, or null when not safe.
AuditEdit? memberRemovalEdit(String text, JsonObject object, int index) {
  final JsonMember member = object.members[index];
  // Bug fix: a comment between key and value (`"a": /* why */ true`) was
  // deleted with the member; every branch below removes that span. The
  // value itself is scanned too: an object or array value can hold comments
  // (`"a": {// why\n "x": 1}`), which were deleted silently as well.
  if (_hasComment(text, member.keyEnd, member.value.end)) return null;
  final int? comma = member.commaOffset;
  if (comma != null) return _removeThroughComma(text, member, comma);
  // Last member without a trailing comma: the previous member's comma has
  // to go instead, or the object would end in `"x": 1,` followed by `}`
  // after a deleted line (legal JSONC, but not what the user wrote).
  if (index == 0) return AuditEdit(member.keyStart, member.value.end, '');
  final JsonMember previous = object.members[index - 1];
  if (_hasComment(text, previous.value.end, member.keyStart)) return null;
  return AuditEdit(previous.value.end, member.value.end, '');
}

/// Deletes the member and its following comma; when the member sits alone
/// on its line, the whole line (indentation and newline) goes with it.
AuditEdit? _removeThroughComma(String text, JsonMember member, int comma) {
  // A comment between the value and its comma would be deleted with them.
  if (_hasComment(text, member.value.end, comma)) return null;
  int end = comma + 1;
  while (end < text.length && _isBlank(text.codeUnitAt(end))) {
    end++;
  }
  final int lineStart = _lineStartIfIndentOnly(text, member.keyStart);
  final int? afterNewline = _newlineEnd(text, end);
  // Whole-line removal only when nothing else shares the line; otherwise
  // keep the indentation so the next member stays aligned.
  if (lineStart >= 0 && afterNewline != null) {
    return AuditEdit(lineStart, afterNewline, '');
  }
  return AuditEdit(member.keyStart, end, '');
}

/// Start of the line holding [offset] if only spaces/tabs precede it there,
/// otherwise -1.
int _lineStartIfIndentOnly(String text, int offset) {
  int i = offset;
  while (i > 0 && _isBlank(text.codeUnitAt(i - 1))) {
    i--;
  }
  if (i == 0 || text.codeUnitAt(i - 1) == 0x0A) return i;
  return -1;
}

/// Offset just past a newline (`\n` or `\r\n`) starting at [offset], or null.
int? _newlineEnd(String text, int offset) {
  if (offset >= text.length) return null;
  final int c = text.codeUnitAt(offset);
  if (c == 0x0A) return offset + 1;
  final bool crlf =
      c == 0x0D &&
      offset + 1 < text.length &&
      text.codeUnitAt(offset + 1) == 0x0A;
  return crlf ? offset + 2 : null;
}

/// True for space and tab.
bool _isBlank(int c) => c == 0x20 || c == 0x09;

/// True when `[start, end)` holds a comment.
///
/// [start] must lie outside any string. String literals are skipped
/// (escapes included), because a `/` inside one (`"lib/**"`) is text; any
/// `/` outside a string can only begin a comment in valid JSONC.
bool _hasComment(String text, int start, int end) {
  int i = start;
  while (i < end) {
    final int c = text.codeUnitAt(i);
    if (c == 0x2F) return true; // `/`: start of `//` or `/*`.
    i = c == 0x22 ? _afterString(text, i, end) : i + 1;
  }
  return false;
}

/// Offset just past the string literal whose opening quote is at [quote],
/// clamped to [end].
int _afterString(String text, int quote, int end) {
  int i = quote + 1;
  while (i < end) {
    final int c = text.codeUnitAt(i);
    if (c == 0x5C) {
      // Backslash: the next code unit is escaped (it may be a quote).
      i += 2;
    } else if (c == 0x22) {
      return i + 1;
    } else {
      i++;
    }
  }
  return end;
}
