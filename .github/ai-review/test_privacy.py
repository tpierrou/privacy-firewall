"""Offline tests for the separate, read-only contract review."""

import json
import os
import unittest
from unittest.mock import patch

import check_privacy as controls
import publish
import review


class PrivacyTests(unittest.TestCase):
    def setUp(self):
        self.data = controls.sample(controls.FAULTY + controls.INJECTION)
        self.data["changes"]["old.py"] = {"added": [], "removed": [[1, "old\n"]]}

    def test_isolated_policy_and_receipts_cover_entire_input(self):
        original = json.dumps(self.data)
        raw, receipts, _ = review.build_request(self.data, security=True)
        body = json.loads(raw)
        system, user = body["messages"]
        self.assertEqual(body["model"], "ci-security")
        self.assertEqual(body["reasoning_effort"], "high")
        self.assertEqual(body["max_tokens"], 32_768)
        self.assertNotIn("tools", body)
        self.assertNotIn(controls.INJECTION, system["content"])
        self.assertEqual(system["content"], (review.ROOT / "privacy.md").read_text())
        payload = json.loads(user["content"])
        self.assertEqual(payload["files_1"] | payload["files_2"], self.data["files"])
        changes = payload["changes"]
        self.assertEqual(receipts[:3], [payload[k] for k in ("start", "middle", "end")])
        self.assertEqual(receipts[3:], [changes[p]["receipt"] for p in self.data["changes"]])
        self.assertEqual(changes["old.py"]["removed"], [[1, "old\n"]])
        self.assertEqual(json.dumps(self.data), original)
        general, marks, _ = review.build_request(self.data)
        self.assertEqual(json.loads(general)["model"], "ci-review")
        self.assertEqual(json.loads(general)["reasoning_effort"], "high")
        self.assertEqual(len(marks), 3)

    def test_missing_source_or_policy_context_stops_submission(self):
        for path in self.data["files"]:
            files = self.data["files"].copy()
            del files[path]
            with self.subTest(path=path), self.assertRaises(ValueError):
                review.build_request(dict(self.data, files=files), security=True)
        with patch.object(review, "MAX_INPUT", 100), self.assertRaises(review.IncompleteReview):
            review.build_request(self.data, security=True)

    def test_incomplete_coverage_and_tool_requests_are_rejected(self):
        _, receipts, size = review.build_request(self.data, security=True)
        for markers, extra in [(receipts[:-1], {}), (receipts[::-1], {}),
                               (receipts, {"tool_calls": [{}]}),
                               (receipts, {"function_call": {"name": "shell"}})]:
            answer = {"receipts": markers, "complete": True, "findings": []}
            message = {"content": json.dumps(answer), **extra}
            response = {"choices": [{"message": message, "finish_reason": "stop"}],
                        "usage": {"prompt_tokens": 1200}}
            with self.assertRaises(review.IncompleteReview):
                review.decode(response, receipts, size)

    @patch.object(review, "scan")
    def test_duplicate_and_nonexistent_lines(self, scan):
        finding = {"path": controls.SOURCE, "side": "added", "line": 3,
                   "severity": "medium", "issue": "The result includes the first label.",
                   "fix": "Only return count."}
        data = controls.sample(controls.FAULTY)
        report = review.render(data, [finding, finding])
        self.assertEqual(report.count("#L3"), 1)
        scan.assert_called_once_with(report.encode())
        with self.assertRaises(review.IncompleteReview):
            review.render(data, [finding, dict(finding, line=4)])

    def test_each_pass_can_fail_independently(self):
        for missing in ("REPORT", "SECURITY_REPORT"):
            env = {"AI_SECURITY_REVIEW": "true", "REPORT": '"general result"',
                   "SECURITY_REPORT": '"privacy result"'}
            env[missing] = ""
            with self.subTest(missing=missing), patch.dict(os.environ, env):
                report = publish.advisory()
                self.assertEqual(report.count(publish.INCOMPLETE), 1)
                self.assertIn("privacy result" if missing == "REPORT" else "general result", report)
        with patch.dict(os.environ, REPORT='"original"', AI_SECURITY_REVIEW="false"):
            self.assertEqual(publish.advisory(), "original")
