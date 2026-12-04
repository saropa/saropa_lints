"""The locale catalog report never blocks publishing; the manifest check does.

Subprocess and prompt are mocked, so nothing here runs a real check.
"""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from scripts.modules import _extension_publish as ep  # noqa: E402
from scripts.modules import _publish_workflow as pw  # noqa: E402


def _result(code: int) -> SimpleNamespace:
    """Stand-in for a CompletedProcess with the one field the gate reads."""
    return SimpleNamespace(returncode=code)


class TestCatalogReport(unittest.TestCase):
    """Findings and checker crashes warn, and never prompt or stop anything."""

    def _report(self, outcome: object) -> mock.Mock:
        """Run the report with run_command yielding *outcome*; return the warner."""
        with tempfile.TemporaryDirectory() as td, \
                mock.patch.object(ep, "run_command", side_effect=[outcome]), \
                mock.patch.object(ep, "safe_input") as prompt, \
                mock.patch.object(ep, "print_warning") as warn:
            self.assertIsNone(ep.report_locale_catalog_findings(Path(td)))
        prompt.assert_not_called()
        return warn

    def test_clean_run_does_not_warn(self) -> None:
        self._report(_result(0)).assert_not_called()

    def test_findings_warn_without_a_prompt(self) -> None:
        self._report(_result(1)).assert_called_once()

    def test_checker_that_cannot_run_warns(self) -> None:
        self._report(OSError("boom")).assert_called_once()

    def test_packaging_continues_past_findings(self) -> None:
        # A failing catalog check must still reach the first file write.
        with mock.patch.object(ep, "check_manifest_nls_keys", return_value=True), \
                mock.patch.object(ep, "run_command", return_value=_result(1)), \
                mock.patch.object(ep, "print_warning"), \
                mock.patch.object(ep, "set_extension_version", return_value=True) as write, \
                mock.patch.object(ep, "copy_changelog_to_extension", return_value=True), \
                mock.patch.object(ep, "copy_readme_to_extension", return_value=True), \
                mock.patch.object(ep, "audit_extension_locales", return_value=None):
            self.assertTrue(ep.prepare_extension_package(Path("unused"), "1.2.3"))
        write.assert_called_once()

    def test_existing_vsix_is_still_offered_after_findings(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            # A real archive with only allowed content: the content check runs
            # before the offer.
            with zipfile.ZipFile(Path(td) / "saropa-lints-1.2.3.vsix", "w") as archive:
                archive.writestr("extension/package.json", "{}")
            with mock.patch.object(pw, "extension_exists", return_value=True), \
                    mock.patch.object(pw, "check_manifest_nls_keys", return_value=True), \
                    mock.patch.object(ep, "run_command", return_value=_result(1)), \
                    mock.patch.object(ep, "print_warning") as warn, \
                    mock.patch.object(pw, "_prompt_extension_install_and_publish",
                                      return_value=False) as offer:
                code = pw.run_publish_existing_vsix_mode("publish_existing_vsix", Path(td))
        self.assertEqual(code, 0)
        warn.assert_called_once()
        offer.assert_called_once()


class TestExistingVsixContents(unittest.TestCase):
    """An existing .vsix that fails the allowlist is rejected, and kept."""

    def _rejects(self, write) -> str:
        """Run the mode on a file produced by *write*; return the error text."""
        with tempfile.TemporaryDirectory() as td:
            vsix = Path(td) / "saropa-lints-1.2.3.vsix"
            write(vsix)
            with mock.patch.object(pw, "extension_exists", return_value=True), \
                    mock.patch.object(pw, "exit_with_error", side_effect=SystemExit) as stop, \
                    mock.patch.object(pw, "_prompt_extension_install_and_publish") as offer, \
                    self.assertRaises(SystemExit):
                pw.run_publish_existing_vsix_mode("publish_existing_vsix", Path(td))
            offer.assert_not_called()
            self.assertTrue(vsix.is_file(), "an existing .vsix must not be deleted")
        return stop.call_args.args[0]

    def test_unexpected_content_is_rejected_by_name(self) -> None:
        def write(path: Path) -> None:
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("extension/out-test/a.js", "")

        message = self._rejects(write)
        self.assertIn("extension/out-test/a.js", message)
        self.assertIn("left in place", message)

    def test_unreadable_archive_is_rejected(self) -> None:
        self.assertIn("could not be read", self._rejects(lambda p: p.write_bytes(b"x")))


def _vsix(directory: str, entry: str) -> Path:
    """The package for version 1.2.3, holding the single archive entry *entry*."""
    # Named by the production function so the two cannot drift apart.
    path = ep.extension_vsix_path(Path(directory), "1.2.3")
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr(entry, "{}")
    return path


class TestEveryUploadChecksContents(unittest.TestCase):
    """No path reaches a store with a .vsix that fails the allowlist."""

    def test_upload_chokepoint_rejects_and_keeps_the_file(self) -> None:
        with tempfile.TemporaryDirectory() as td, \
                mock.patch.object(ep, "publish_extension_to_marketplace") as market, \
                mock.patch.object(ep, "publish_extension_to_ovsx") as ovsx, \
                mock.patch.object(ep, "print_error"):
            vsix = _vsix(td, "extension/out-test/a.js")
            self.assertFalse(ep.publish_extension(Path(td), vsix, prerelease=False))
            self.assertTrue(vsix.is_file())
        market.assert_not_called()
        ovsx.assert_not_called()

    def _after_failed_packaging(self, entry: str):
        """Full-publish extension step where packaging fails and is ignored."""
        with tempfile.TemporaryDirectory() as td, \
                mock.patch.object(pw, "extension_exists", return_value=True), \
                mock.patch.object(pw, "package_extension", return_value=None), \
                mock.patch.object(pw, "print_error"), \
                mock.patch.object(pw, "print_warning") as warn, \
                mock.patch.object(pw, "_run_step_with_retry") as step, \
                mock.patch.object(pw, "publish_extension") as upload, \
                mock.patch.object(pw, "_prompt_extension_install_and_publish",
                                  return_value=False) as offer:
            vsix = _vsix(td, entry)
            # "Ignore": the step runs once, fails, and the workflow carries on.
            step.side_effect = lambda name, fn, code: self.assertFalse(fn())
            result = pw.run_extension_after_publish(Path(td), "1.2.3", mock.MagicMock())
            self.assertTrue(vsix.is_file())
        upload.assert_not_called()
        return result, offer, warn

    def test_leftover_with_bad_contents_is_not_offered(self) -> None:
        result, offer, _ = self._after_failed_packaging("extension/out-test/a.js")
        self.assertEqual(result, (None, False))
        offer.assert_not_called()

    def test_clean_leftover_is_offered_as_an_earlier_build(self) -> None:
        _, offer, warn = self._after_failed_packaging("extension/package.json")
        offer.assert_called_once()
        self.assertIn("EARLIER", warn.call_args.args[0])

    def test_removing_old_packages_is_announced(self) -> None:
        with tempfile.TemporaryDirectory() as td, \
                mock.patch.object(ep, "print_info") as info:
            old = _vsix(td, "extension/package.json")
            ep.vsce_package_cmd(Path(td), "1.2.4")
            self.assertFalse(old.exists())
        self.assertIn(old.name, info.call_args.args[0])


class TestManifestCheck(unittest.TestCase):
    """The manifest key check stays blocking, with no "ignore" choice."""

    def _check(self, codes: list[int], answers: list[str]) -> bool:
        with tempfile.TemporaryDirectory() as td, \
                mock.patch.object(ep, "run_command", side_effect=[_result(c) for c in codes]), \
                mock.patch.object(ep, "safe_input", side_effect=answers), \
                mock.patch.object(ep, "print_warning"):
            return ep.check_manifest_nls_keys(Path(td))

    def test_pass(self) -> None:
        self.assertTrue(self._check([0], []))

    def test_ignore_and_empty_input_both_abort(self) -> None:
        self.assertFalse(self._check([1], ["i"]))
        self.assertFalse(self._check([1], [""]))

    def test_retry_runs_the_check_again(self) -> None:
        self.assertTrue(self._check([1, 0], ["r"]))

    def _drifted_check(
        self, codes: list[int], answers: list[str], offer_sync: bool = True,
    ) -> tuple[bool, str, mock.Mock, mock.Mock]:
        """Run the check on a fixture extension whose zh-tw copy is stale.

        Returns (result, copy text afterwards, prompt mock, warning mock).
        """
        with tempfile.TemporaryDirectory() as td:
            ext = Path(td) / "extension"
            (ext / "scripts" / "i18n").mkdir(parents=True)
            (ext / "scripts" / "i18n" / "english_manifest_locales.json").write_text(
                json.dumps({"locales": ["zh-tw"]}), encoding="utf-8")
            (ext / "package.nls.json").write_text('{"a": "new"}', encoding="utf-8")
            copy = ext / "package.nls.zh-tw.json"
            copy.write_text('{"a": "old"}', encoding="utf-8")
            with mock.patch.object(ep, "run_command", side_effect=[_result(c) for c in codes]), \
                    mock.patch.object(ep, "safe_input", side_effect=answers) as prompt, \
                    mock.patch.object(ep, "print_success"), \
                    mock.patch.object(ep, "print_warning") as warn:
                result = ep.check_manifest_nls_keys(Path(td), offer_sync=offer_sync)
            return result, copy.read_text(encoding="utf-8"), prompt, warn

    def test_sync_rewrites_the_copy_and_runs_the_check_again(self) -> None:
        result, text, prompt, _ = self._drifted_check([1, 0], ["s"])
        self.assertTrue(result)
        self.assertEqual(text, '{"a": "new"}')
        self.assertIn("[S]ync", prompt.call_args.args[0])

    def test_remaining_failure_after_sync_gets_the_plain_prompt(self) -> None:
        result, _, prompt, _ = self._drifted_check([1, 1], ["s", ""])
        self.assertFalse(result)
        self.assertNotIn("[S]ync", prompt.call_args.args[0])

    def test_sync_prompt_defaults_to_abort(self) -> None:
        result, text, prompt, _ = self._drifted_check([1], [""])
        self.assertFalse(result)
        self.assertEqual(text, '{"a": "old"}')
        # The second argument is what non-interactive mode answers with.
        self.assertEqual(prompt.call_args.args[1], "a")

    def test_sync_prompt_has_no_ignore(self) -> None:
        result, text, _, _ = self._drifted_check([1], ["i"])
        self.assertFalse(result)
        self.assertEqual(text, '{"a": "old"}')

    def test_built_vsix_gets_no_sync_and_is_told_to_repackage(self) -> None:
        result, text, prompt, warn = self._drifted_check([1], ["s"], offer_sync=False)
        self.assertFalse(result)
        self.assertEqual(text, '{"a": "old"}')
        self.assertNotIn("[S]ync", prompt.call_args.args[0])
        self.assertIn("repackage", warn.call_args.args[0])

    def test_only_packaging_offers_sync(self) -> None:
        with mock.patch.object(ep, "check_manifest_nls_keys", return_value=False) as check:
            ep.prepare_extension_package(Path("unused"), "1.2.3")
        self.assertTrue(check.call_args.kwargs["offer_sync"])

    def test_failed_check_stops_before_any_file_is_written(self) -> None:
        with mock.patch.object(ep, "check_manifest_nls_keys", return_value=False), \
                mock.patch.object(ep, "set_extension_version") as write:
            self.assertFalse(ep.prepare_extension_package(Path("unused"), "1.2.3"))
        write.assert_not_called()


if __name__ == "__main__":
    unittest.main()
