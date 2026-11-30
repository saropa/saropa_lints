"""The .vsix filename carries the extension version, and is never read back.

Naming: package version in, extension version in the filename. Publishing an
existing file: version and channel come from inside the archive, so the version
is not converted a second time. Nothing here packages or uploads.
"""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from scripts.modules import _extension_publish as ep  # noqa: E402
from scripts.modules import _publish_workflow as pw  # noqa: E402

# The manifest property vsce writes for a --pre-release package.
_PRERELEASE_PROPERTY = (
    '<Property Id="Microsoft.VisualStudio.Code.PreRelease" Value="true" />'
)


def _write_vsix(path: Path, version: str, *, prerelease: bool = False) -> Path:
    """Write a minimal archive holding the metadata publishing reads."""
    manifest = _PRERELEASE_PROPERTY if prerelease else "<PackageManifest />"
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("extension/package.json", json.dumps({"version": version}))
        archive.writestr("extension.vsixmanifest", manifest)
    return path


class TestVsixName(unittest.TestCase):
    """The name is built from the converted version."""

    def test_filename_uses_extension_version(self) -> None:
        table = [
            ("17.11.1", "saropa-lints-17.11.19.vsix"),
            ("17.0.0", "saropa-lints-17.0.9.vsix"),
            ("17.0.1-beta.2", "saropa-lints-17.0.11.vsix"),
        ]
        for package, name in table:
            with self.subTest(package=package):
                self.assertEqual(ep.extension_vsix_path(Path("p"), package).name, name)

    def test_package_command_writes_that_name(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cmd = ep.vsce_package_cmd(Path(td), "17.11.1-beta.1")
        out = Path(cmd[cmd.index("--out") + 1]).name
        self.assertEqual(out, "saropa-lints-17.11.10.vsix")
        # The channel still comes from the package version, not the filename.
        self.assertIn("--pre-release", cmd)


class TestVsixIdentity(unittest.TestCase):
    """Version and channel are read from the archive."""

    def test_contents_win_over_the_filename(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            # Named the old way (package version).
            path = _write_vsix(Path(td) / "saropa-lints-17.11.1.vsix", "17.11.19")
            self.assertEqual(ep.read_vsix_identity(path), ("17.11.19", False))
            _write_vsix(path, "17.11.10", prerelease=True)
            self.assertEqual(ep.read_vsix_identity(path), ("17.11.10", True))

    def test_unreadable_archive_has_no_version(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            path = Path(td) / "x.vsix"
            path.write_bytes(b"x")
            self.assertEqual(ep.read_vsix_identity(path), (None, False))


class TestPublishExistingDoesNotReconvert(unittest.TestCase):
    """Mode 7 passes the archive's version straight to store verification."""

    def test_version_and_channel_reach_upload_and_verification(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            vsix = _write_vsix(
                Path(td) / "saropa-lints-17.11.10.vsix", "17.11.10", prerelease=True
            )
            with mock.patch.object(pw, "extension_exists", return_value=True), \
                    mock.patch.object(pw, "check_manifest_nls_keys", return_value=True), \
                    mock.patch.object(pw, "report_locale_catalog_findings"), \
                    mock.patch.object(pw, "_prompt_extension_install_and_publish",
                                      return_value=True), \
                    mock.patch.object(pw, "publish_extension",
                                      return_value=True) as upload, \
                    mock.patch.object(pw, "get_extension_identity",
                                      return_value=("saropa", "saropa-lints")), \
                    mock.patch.object(pw, "verify_extension_store_publication") as verify:
                verify.return_value.marketplace_ok = True
                pw.run_publish_existing_vsix_mode("publish_existing_vsix", Path(td))
            upload.assert_called_once_with(Path(td), vsix, prerelease=True)
        self.assertEqual(verify.call_args.kwargs["expected_version"], "17.11.10")


if __name__ == "__main__":
    unittest.main()
