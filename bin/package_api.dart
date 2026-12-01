#!/usr/bin/env dart

/// Package API version 1.0.0 command-line entry point.
///
/// Usage:
///   dart run saropa_lints:package_api `<command>` [options]
///   dart run saropa_lints:package_api --help
///
/// This is the same dispatcher as `dart run saropa_lints package-api`. It is
/// registered as its own executable so other tools (Saropa Dart Utils, CI
/// scripts) can call the package API directly without going through the
/// general `saropa_lints` subcommand switch.
library;

import 'dart:io';

import 'package:saropa_lints/saropa_lints.dart' show saropaLintsVersion;
import 'package:saropa_lints/src/package_api/cli/package_api_cli.dart';

/// Runs the package API dispatcher and passes its exit code through.
///
/// The exit codes (0 done, 2 error, 75 lock held) are part of the public
/// contract, so they must reach the process exit code unchanged; the
/// stdout/stderr flush makes sure JSON output is complete before exit.
Future<void> main(List<String> args) async {
  final code = await runPackageApi(args, toolVersion: saropaLintsVersion);
  await stdout.flush();
  await stderr.flush();
  exit(code);
}
