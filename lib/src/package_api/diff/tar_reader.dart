/// A minimal tar reader for pub archives, which are untrusted input.
///
/// Written here because `dart:io` offers gzip but not tar and adding
/// `package:archive` would be a new dependency. Only regular files are ever
/// returned: links, devices and directories are skipped, so nothing in an
/// archive can redirect a later write.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Raised for a corrupt or hostile archive; the whole archive is rejected.
class UnsafeArchiveException implements Exception {
  /// Creates the exception.
  const UnsafeArchiveException(this.message);

  /// What was wrong.
  final String message;

  @override
  String toString() => 'UnsafeArchiveException: $message';
}

/// One regular file inside an archive.
typedef TarEntry = ({String path, Uint8List bytes});

/// Tar block size.
const int _block = 512;

/// Upper bound on entries, far above any real package.
const int maxTarEntries = 50000;

/// Yields the regular files of an uncompressed tar [data], with validated
/// relative paths using `/`.
Iterable<TarEntry> readTar(Uint8List data) sync* {
  var offset = 0;
  var count = 0;
  // A long name from a pax or GNU record applies to the next entry only.
  String? longName;
  while (offset + _block <= data.length) {
    final header = Uint8List.sublistView(data, offset, offset + _block);
    // A zero block marks the end of the archive.
    if (header.every((b) => b == 0)) return;
    _verifyChecksum(header);
    if (++count > maxTarEntries) {
      throw const UnsafeArchiveException('too many entries');
    }
    final size = _number(header, 124, 12);
    final start = offset + _block;
    if (size < 0 || size > data.length - start) {
      throw const UnsafeArchiveException('truncated entry');
    }
    final body = Uint8List.sublistView(data, start, start + size);
    // Content is padded to a whole number of blocks.
    offset = start + ((size + _block - 1) ~/ _block) * _block;
    final type = String.fromCharCode(header[156]);
    if (type == 'x') {
      longName = _paxPath(body) ?? longName;
    } else if (type == 'L') {
      longName = _text(body, 0, body.length);
    } else {
      final name = longName ?? _headerName(header);
      longName = null;
      // '0', NUL and '7' (contiguous file, which POSIX defines as a
      // regular file) carry file content; links, devices and the rest
      // are ignored. '7' used to be dropped silently.
      if (type == '0' || type == '7' || header[156] == 0) {
        final safe = safeEntryPath(name);
        if (safe != null) yield (path: safe, bytes: body);
      }
    }
  }
}

/// Windows device names, which must never be created as files. Includes
/// the console names CONIN$ / CONOUT$ and the superscript-digit forms
/// COM¹-COM³ / LPT¹-LPT³, which Windows also treats as devices and which
/// the first version of this list missed.
final RegExp _reserved = RegExp(
  r'^(con|prn|aux|nul|conin\$|conout\$|com[\d¹²³]|lpt[\d¹²³])(\..*)?$',
  caseSensitive: false,
);

/// Normalizes an entry name to a safe relative path, or null for an entry
/// naming a directory. Throws for anything that could leave the extraction
/// directory, on any platform.
String? safeEntryPath(String name) {
  if (name.startsWith('/') || name.contains(r'\')) {
    throw UnsafeArchiveException('unsafe path "$name"');
  }
  if (name.endsWith('/')) return null;
  final segments = name.split('/').where((s) => s.isNotEmpty && s != '.');
  for (final s in segments) {
    // ':' covers drive letters and NTFS streams. Windows strips trailing
    // dots and spaces, which would turn ".. " into "..".
    if (s == '..' ||
        s.contains(':') ||
        s.endsWith('.') ||
        s.endsWith(' ') ||
        _reserved.hasMatch(s) ||
        s.codeUnits.any((c) => c < 32)) {
      throw UnsafeArchiveException('unsafe path "$name"');
    }
  }
  return segments.isEmpty ? null : segments.join('/');
}

/// Name from the header, including the ustar prefix field.
String _headerName(Uint8List header) {
  final name = _text(header, 0, 100);
  final magic = _text(header, 257, 5);
  final prefix = magic == 'ustar' ? _text(header, 345, 155) : '';
  return prefix.isEmpty ? name : '$prefix/$name';
}

/// A NUL-terminated field decoded as UTF-8.
String _text(Uint8List bytes, int start, int length) {
  final end = min(start + length, bytes.length);
  var stop = start;
  while (stop < end && bytes[stop] != 0) {
    stop++;
  }
  return utf8.decode(
    Uint8List.sublistView(bytes, start, stop),
    allowMalformed: true,
  );
}

/// A numeric field: octal text, or GNU base-256 when the top bit is set.
int _number(Uint8List header, int start, int length) {
  if (header[start] & 0x80 != 0) {
    var value = header[start] & 0x7f;
    for (var i = start + 1; i < start + length; i++) {
      // Anything this large exceeds every limit; stop before overflow.
      if (value > 1 << 40) throw const UnsafeArchiveException('huge entry');
      value = value * 256 + header[i];
    }
    return value;
  }
  final text = _text(header, start, length).trim();
  if (text.isEmpty) return 0;
  final value = int.tryParse(text, radix: 8);
  if (value == null) throw const UnsafeArchiveException('bad number field');
  return value;
}

/// Checks the header checksum, computed with its own field as spaces.
void _verifyChecksum(Uint8List header) {
  var sum = 0;
  for (var i = 0; i < _block; i++) {
    sum += (i >= 148 && i < 156) ? 32 : header[i];
  }
  if (sum != _number(header, 148, 8)) {
    throw const UnsafeArchiveException('bad header checksum');
  }
}

/// The `path` record of a pax extended header (`<len> key=value\n`).
String? _paxPath(Uint8List body) {
  var at = 0;
  while (at < body.length) {
    final space = body.indexOf(0x20, at);
    if (space < 0) break;
    final length = int.tryParse(String.fromCharCodes(body, at, space));
    // The length covers the whole record; reject one that does not fit.
    if (length == null || length <= space - at + 1) break;
    if (at + length > body.length) break;
    final record = utf8.decode(
      Uint8List.sublistView(body, space + 1, at + length - 1),
      allowMalformed: true,
    );
    if (record.startsWith('path=')) return record.substring(5);
    at += length;
  }
  return null;
}
