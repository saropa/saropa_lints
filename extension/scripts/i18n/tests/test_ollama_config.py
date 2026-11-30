"""Ollama endpoint and model options come from configuration, not literals.

No network: only URL building and env parsing are exercised.
"""
from __future__ import annotations

import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import bad_translations as bt  # noqa: E402
import ollama_config as oc  # noqa: E402
import qwen_engine as q  # noqa: E402


class TestOllamaBaseUrl(unittest.TestCase):
    def test_forms_ollama_accepts(self) -> None:
        cases = {
            "": "http://localhost:11434",
            "   ": "http://localhost:11434",
            "127.0.0.1": "http://127.0.0.1:11434",
            "gpu-box:9000": "http://gpu-box:9000",
            # Explicit scheme without a port: that scheme's port, as Ollama does.
            "https://gpu-box": "https://gpu-box:443",
            "http://gpu-box": "http://gpu-box:80",
            "http://gpu-box:8080/": "http://gpu-box:8080",
            # Bind-address wildcards are not connectable; use loopback.
            "0.0.0.0": "http://localhost:11434",
            "0.0.0.0:9000": "http://localhost:9000",
            "[::]:9000": "http://localhost:9000",
            "[::1]:9000": "http://[::1]:9000",
            # Bare IPv6 used to raise at import; a path prefix used to be dropped.
            "::1": "http://[::1]:11434",
            "::": "http://localhost:11434",
            "http://::1/ollama": "http://[::1]:80/ollama",
            "gpu-box:9000/ollama/": "http://gpu-box:9000/ollama",
            "https://proxy/a/b": "https://proxy:443/a/b",
        }
        for raw, want in cases.items():
            with self.subTest(raw=raw):
                self.assertEqual(oc.ollama_base_url(raw), want)

    def test_reads_ollama_host_env(self) -> None:
        with mock.patch.dict(os.environ, {"OLLAMA_HOST": "gpu-box:9000"}):
            self.assertEqual(oc.ollama_base_url(), "http://gpu-box:9000")
        with mock.patch.dict(os.environ, {}, clear=True):
            self.assertEqual(oc.ollama_base_url(), "http://localhost:11434")

    def test_bad_port_fails_loudly(self) -> None:
        # Silently defaulting would talk to a different daemon than configured.
        with self.assertRaises(ValueError):
            oc.ollama_base_url("gpu-box:notaport")


class TestQwenModelOptions(unittest.TestCase):
    def test_defaults_match_previous_literals(self) -> None:
        with mock.patch.dict(os.environ, {}, clear=True):
            self.assertEqual(q._model_options(), {"temperature": 0.1, "num_ctx": 2048})

    def test_env_overrides_are_clamped(self) -> None:
        env = {"SAROPA_QWEN_NUM_CTX": "4096", "SAROPA_QWEN_TEMPERATURE": "0.3"}
        with mock.patch.dict(os.environ, env, clear=True):
            self.assertEqual(q._model_options(), {"temperature": 0.3, "num_ctx": 4096})
        env = {"SAROPA_QWEN_NUM_CTX": "999999", "SAROPA_QWEN_TEMPERATURE": "-1"}
        with mock.patch.dict(os.environ, env, clear=True):
            self.assertEqual(q._model_options(), {"temperature": 0.0, "num_ctx": 32768})
        env = {"SAROPA_QWEN_NUM_CTX": "lots", "SAROPA_QWEN_TEMPERATURE": "warm"}
        with mock.patch.dict(os.environ, env, clear=True):
            self.assertEqual(q._model_options(), {"temperature": 0.1, "num_ctx": 2048})


class TestReportDefaults(unittest.TestCase):
    def test_bad_translations_out_defaults_under_ext_reports(self) -> None:
        # The default used to be D:\tmp\bad_translations.json on every machine.
        with tempfile.TemporaryDirectory() as tmp, \
             mock.patch.object(bt, "scan_shipped", return_value={}):
            self.assertEqual(bt.main(["--ext", tmp]), 0)
            written = list((Path(tmp) / "reports").glob("*/*_bad_translations.json"))
            self.assertEqual(len(written), 1)


if __name__ == "__main__":
    unittest.main()
