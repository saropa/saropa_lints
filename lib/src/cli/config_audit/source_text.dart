/// Position helpers shared by every config-audit check.
///
/// Findings carry both offsets (for machine edits) and 1-based line/column
/// (for humans and for VS Code `Position`s), so one conversion lives here.
library;

import 'jsonc_nodes.dart';

/// Removes a leading UTF-8 byte-order mark.
///
/// VS Code hides the BOM from `TextDocument` text, so offsets measured after
/// stripping it line up with the offsets the extension will apply edits at.
String stripBom(String text) =>
    text.isNotEmpty && text.codeUnitAt(0) == 0xFEFF ? text.substring(1) : text;

/// Fingerprint of decoded [text] as the audit read it (BOM removed):
/// `utf16-fnv1a32:<length>:<8 hex digits>`, FNV-1a (32-bit) over UTF-16 code
/// units.
///
/// Emitted in `fileFingerprints` so the extension can verify that a file a
/// fix depends on is still the text this run read, rather than whatever the
/// file held when the extension looked after the run. A small hash both
/// sides compute without a crypto dependency (the extension's
/// `cliTextFingerprint` must stay in step); it detects edits, it is not a
/// security boundary. The length guards the rare same-hash collision.
String textFingerprint(String text) {
  int hash = 0x811C9DC5;
  for (int i = 0; i < text.length; i++) {
    // Product stays below 2^57, inside the VM's 64-bit int; masked to 32.
    hash = ((hash ^ text.codeUnitAt(i)) * 0x01000193) & 0xFFFFFFFF;
  }
  final String hex = hash.toRadixString(16).padLeft(8, '0');
  return 'utf16-fnv1a32:${text.length}:$hex';
}

/// 1-based line and column of an offset.
typedef LineColumn = ({int line, int column});

/// Maps UTF-16 offsets to 1-based line/column pairs for one document.
class LineIndex {
  /// Indexes [text] once; lookups are then a binary search.
  LineIndex(String text) : _lineStarts = _computeLineStarts(text);

  final List<int> _lineStarts;

  /// Offsets at which each line begins; a line ends at LF (CRLF included).
  static List<int> _computeLineStarts(String text) {
    final List<int> starts = <int>[0];
    for (int i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
    }
    return starts;
  }

  /// Line and column (both 1-based, column in UTF-16 units) of [offset].
  LineColumn at(int offset) {
    int low = 0;
    int high = _lineStarts.length - 1;
    // Find the last line start that is <= offset.
    while (low < high) {
      final int mid = (low + high + 1) >> 1;
      if (_lineStarts[mid] <= offset) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return (line: low + 1, column: offset - _lineStarts[low] + 1);
  }
}

/// Source offset of decoded character [index] inside string node [node].
///
/// A decoded index differs from a source offset once an escape such as
/// `\n` or `\u00e9` precedes it, so the raw literal is re-walked. Only called
/// when a finding is reported, which keeps the parser's hot path lean.
int sourceOffsetInString(String text, JsonString node, int index) {
  int offset = node.start + 1;
  int decoded = 0;
  while (decoded < index && offset < node.end - 1) {
    // A backslash escape is 2 source units, except `\uXXXX` which is 6.
    if (text.codeUnitAt(offset) == 0x5C) {
      offset += text.codeUnitAt(offset + 1) == 0x75 ? 6 : 2;
    } else {
      offset++;
    }
    decoded++;
  }
  return offset;
}
