/// Output of `package-api status --format json` (plan 3.7, 4.5): which
/// contract files are missing or stale, why, and which command fixes each.
///
/// Printed to stdout, never written to disk, so it always reflects the
/// moment it was asked. The extension maps it onto `PackageDataStatus`.
library;

import 'json_read.dart';
import 'schema.dart';
import 'wire_enums.dart';

/// Status of one contract file (or one expected-but-missing file).
class FileStatus {
  /// Creates a file status.
  const FileStatus({
    required this.kind,
    required this.path,
    required this.state,
    this.package,
    this.reason,
    this.command,
  });

  /// Reads a file status.
  factory FileStatus.fromJson(Map<String, Object?> json) => FileStatus(
    kind: ContractFileKind.parse(json['kind']),
    path: reqString(json, 'path'),
    state: FileState.parse(json['state']),
    package: optString(json, 'package'),
    reason: optString(json, 'reason'),
    command: optString(json, 'command'),
  );

  /// File kind.
  final ContractFileKind kind;

  /// Project-relative path with forward slashes.
  final String path;

  /// Ready, stale or missing.
  final FileState state;

  /// Package the file is about, for surface and diff files.
  final String? package;

  /// Why it is not ready (e.g. "pubspec.lock changed"); null when ready.
  final String? reason;

  /// Full command that fixes it, e.g.
  /// `dart run saropa_lints package-api usage`; null when ready.
  final String? command;

  /// Serializes; reason and command are omitted for ready files.
  Map<String, Object?> toJson() => {
    'kind': kind.wire,
    'path': path,
    'state': state.wire,
    if (package != null) 'package': package,
    if (reason != null) 'reason': reason,
    if (command != null) 'command': command,
  };
}

/// The whole status report.
class StatusReport {
  /// Creates a status report.
  const StatusReport({
    required this.generator,
    required this.state,
    required this.files,
    this.generatedAt,
    this.reason,
    this.command,
  });

  /// Reads and validates a status report.
  factory StatusReport.fromJson(Object? decoded) {
    final json = asObject(decoded, 'status report');
    checkSchemaHeader(json, PackageApiSchemas.status);
    return StatusReport(
      generator: Generator.fromJson(optObject(json, 'generator')),
      generatedAt: optDate(json, 'generatedAt'),
      state: DataState.parse(json['state']),
      reason: optString(json, 'reason'),
      command: optString(json, 'command'),
      files: objectList(json, 'files', FileStatus.fromJson),
    );
  }

  /// Producer.
  final Generator generator;

  /// When the report was produced.
  final DateTime? generatedAt;

  /// Overall state: the worst file state, or `running` while another
  /// `package-api` run holds the project lock.
  final DataState state;

  /// Top-level reason when not ready (mirrors `PackageDataStatus.reason`).
  final String? reason;

  /// The single command that fixes the most, when not ready.
  final String? command;

  /// Per-file detail, sorted by path.
  final List<FileStatus> files;

  /// Serializes with the shared header first.
  Map<String, Object?> toJson() => {
    ...schemaHeader(PackageApiSchemas.status, generator),
    'generatedAt': generatedAt == null ? null : isoUtc(generatedAt!),
    'state': state.wire,
    if (reason != null) 'reason': reason,
    if (command != null) 'command': command,
    'files': [for (final f in files) f.toJson()],
  };
}
