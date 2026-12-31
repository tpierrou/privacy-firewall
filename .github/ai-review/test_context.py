import importlib.util
import json
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("context", Path(__file__).with_name("context.py"))
context = importlib.util.module_from_spec(spec)
spec.loader.exec_module(context)
SHA = "a" * 40


def entry(name, mode="100644", size=5):
    return f"{mode} blob {SHA} {size}\t{name}\0".encode()


class ContextTests(unittest.TestCase):
    def test_includes_project_docs_code_and_tests_without_image_bytes(self):
        names = ["README.md", "docs/privacy-architecture.md", "lib/main.dart", "test/a.swift"]
        tree = b"".join(entry(name) for name in names + ["logo.png"])
        with patch.object(context, "git", side_effect=[tree] + [b"hello"] * len(names)), \
                patch.object(subprocess, "run") as scan:
            data = json.loads(context.screened_payload(SHA))
        self.assertEqual(data["files"], dict.fromkeys(names, "hello"))
        self.assertEqual(data["images_omitted"], ["logo.png"])
        self.assertIn(b"hello", scan.call_args.kwargs["input"])
        self.assertTrue(scan.call_args.kwargs["check"])

    def test_unsafe_inputs_stop_before_reading_contents(self):
        for tree in [entry(".env"), entry("credentials.json"), entry("foo.swift", "120000"),
                     entry("external", "160000"), entry("sample.log"),
                     entry("file.py", size=context.MAX_BYTES + 1)]:
            with self.subTest(tree=tree), patch.object(context, "git", return_value=tree) as git:
                with self.assertRaises(ValueError):
                    context.snapshot(SHA)
                self.assertEqual(git.call_count, 1)

    def test_scan_failure_blocks_output(self):
        for error in [FileNotFoundError(), subprocess.CalledProcessError(1, "betterleaks"),
                      subprocess.TimeoutExpired("betterleaks", 60)]:
            with patch.object(context, "git", side_effect=[entry("source.py"), b"hello"]), \
                    patch.object(subprocess, "run", side_effect=error):
                with self.assertRaises(type(error)):
                    context.screened_payload(SHA)

    def test_no_revision_expressions(self):
        with self.assertRaises(ValueError):
            context.snapshot("HEAD~1")


if __name__ == "__main__":
    unittest.main()
