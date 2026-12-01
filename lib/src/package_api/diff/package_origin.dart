/// Where the project got a package from, which decides whether other
/// versions may be downloaded and from which host.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../io/installed_packages.dart';

/// The default package host.
const String _pubDev = 'https://pub.dev';

/// Origin of one package.
typedef PackageOrigin = ({
  /// Lock entry, or null when the project does not depend on the package.
  InstalledPackage? installed,

  /// Host to list and download releases from, or null when the package is
  /// not hosted (path, git, sdk).
  String? hostedUrl,
});

/// Reads [package]'s origin from the project's `pubspec.lock`.
///
/// A package from a private host is fetched from that host, never from
/// pub.dev, where the same name could belong to someone else.
Future<PackageOrigin> readPackageOrigin(
  String projectRoot,
  String package,
) async {
  final installed = (await readInstalledPackages(projectRoot))[package];
  // Not a dependency: the user named a public package with --from and --to.
  if (installed == null) return (installed: null, hostedUrl: _pubDev);
  if (installed.source != 'hosted') {
    return (installed: installed, hostedUrl: null);
  }
  final lock = loadYaml(
    await File(p.join(projectRoot, 'pubspec.lock')).readAsString(),
  );
  final description =
      ((lock as YamlMap)['packages'] as YamlMap)[package]['description'];
  final url = description is YamlMap ? description['url']?.toString() : null;
  // The old default host name is the same repository.
  final isDefault = url == null || url == 'https://pub.dartlang.org';
  return (installed: installed, hostedUrl: isDefault ? _pubDev : url);
}
