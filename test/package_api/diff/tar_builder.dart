/// Builds `.tar.gz` bytes in memory, including hostile entries a real tar
/// tool would refuse to create.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// One entry: [type] '0' is a regular file, '2' a symlink.
typedef TarSpec = ({String name, String content, String type});

/// A regular file entry.
TarSpec tarFile(String name, [String content = '']) =>
    (name: name, content: content, type: '0');

/// A gzipped ustar archive of [entries].
Uint8List tarGz(List<TarSpec> entries) {
  final out = BytesBuilder();
  for (final entry in entries) {
    final body = utf8.encode(entry.content);
    final header = Uint8List(512);
    void put(int at, String text) => header.setAll(at, utf8.encode(text));
    put(0, entry.name);
    put(124, body.length.toRadixString(8).padLeft(11, '0'));
    put(156, entry.type);
    put(257, 'ustar');
    // The checksum is computed with its own field filled with spaces.
    header.fillRange(148, 156, 32);
    final sum = header.fold<int>(0, (a, b) => a + b);
    put(148, '${sum.toRadixString(8).padLeft(6, '0')}\u0000 ');
    out
      ..add(header)
      ..add(body)
      ..add(Uint8List((512 - body.length % 512) % 512));
  }
  out.add(Uint8List(1024));
  return Uint8List.fromList(gzip.encode(out.takeBytes()));
}
