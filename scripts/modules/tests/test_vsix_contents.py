"""The .vsix listing check: runtime files pass, build and test output do not."""

from __future__ import annotations

import tempfile
import unittest
import zipfile
from pathlib import Path

from scripts.modules._extension_publish import (
    check_vsix_contents,
    unexpected_vsix_entries,
)

# Names as vsce writes them into the archive.
_RUNTIME = [
    "[Content_Types].xml",
    "extension.vsixmanifest",
    "extension/package.json",
    "extension/package.nls.json",
    "extension/package.nls.zh.json",
    # Hyphenated locale: the English copy that keeps zh-tw off Simplified Chinese.
    "extension/package.nls.zh-tw.json",
    "extension/readme.md",
    "extension/changelog.md",
    "extension/dist/extension.js",
    "extension/icon.png",
    "extension/sidebar-icon.svg",
    "extension/media/codicons/codicon.ttf",
]
_LEAKS = [
    "extension/.pytest_cache/CACHEDIR.TAG",
    "extension/.watcher.log",
    "extension/out-test/i18n/locales/de.json",
    "extension/out-ux/test/ux/generate-pages.js",
    "extension/test-results/.last-run.json",
    "extension/tsconfig.ux.json",
]


class VsixContentsTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.vsix = Path(self._tmp.name) / "x.vsix"

    def _write(self, names: list[str]) -> None:
        with zipfile.ZipFile(self.vsix, "w") as archive:
            for name in names:
                archive.writestr(name, "")

    def test_runtime_files_are_accepted_and_kept(self) -> None:
        self._write(_RUNTIME)
        self.assertTrue(check_vsix_contents(self.vsix))
        self.assertTrue(self.vsix.is_file())

    def test_leaked_files_are_listed_and_the_archive_removed(self) -> None:
        self._write(_RUNTIME + _LEAKS)
        self.assertEqual(unexpected_vsix_entries(self.vsix), sorted(_LEAKS))
        # Left on disk, a rejected archive would count as a successful package.
        self.assertFalse(check_vsix_contents(self.vsix))
        self.assertFalse(self.vsix.exists())


if __name__ == "__main__":
    unittest.main()
