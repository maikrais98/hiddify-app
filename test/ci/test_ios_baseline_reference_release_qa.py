import copy
import hashlib
import io
import json
from pathlib import Path
import sys
import unittest
import zipfile


sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from stage_ios_baseline_upload_receipt import read_receipt
from verify_ios_baseline_qa import analyze, flutter_results


class AnalyzeBaselineTest(unittest.TestCase):
    BASELINE = "lib/a.dart\tupstream_rule\tExisting info\n"

    def test_existing_info_can_move_to_another_line_and_duplicates_are_counted(self):
        diagnostic = "   info • Existing info • lib/a.dart:20:2 • upstream_rule\n"
        self.assertEqual(0, analyze(diagnostic + "1 issue found. (ran in 0.1s)\n", self.BASELINE)["new_issues"])
        self.assertEqual(1, analyze(diagnostic * 2 + "2 issues found. (ran in 0.1s)\n", self.BASELINE)["new_issues"])

    def test_new_info_message_or_path_and_warning_and_error_are_detected(self):
        log = (
            "   info • New message • lib/a.dart:20:2 • upstream_rule\n"
            "   info • Existing info • lib/other.dart:1:2 • upstream_rule\n"
            "warning • A warning • lib/a.dart:1:1 • warning_rule\n"
            "  error • An error • lib/a.dart:2:1 • compile_error\n"
            "4 issues found. (ran in 1.0s)\n"
        )
        self.assertEqual(
            {"errors": 1, "warnings": 1, "new_issues": 2, "upstream_info_baseline": 1, "current_infos": 2},
            analyze(log, self.BASELINE),
        )

    def test_incomplete_or_unrecognized_analyzer_output_is_rejected(self):
        for log in ("Analyzing app...\n", "Analyzer crashed\n", "1 info not in expected format\n",
                    "1 issue found. (ran in 1.5s)\n"):
            with self.subTest(log=log), self.assertRaises(ValueError):
                analyze(log, self.BASELINE)


class FlutterResultTest(unittest.TestCase):
    @staticmethod
    def done(test_id, *, hidden=False, skipped=False, result="success"):
        return dict(type="testDone", testID=test_id, result=result, hidden=hidden, skipped=skipped)

    def test_counts_only_real_tests_and_captures_suite_load_failures(self):
        log = "\n".join(map(json.dumps, [
            {"type": "start"}, [{"event": "test.startedProcess", "params": {}}],
            self.done(1, hidden=True), self.done(2), self.done(3, skipped=True),
            self.done(4, hidden=True, result="error"), {"type": "done", "success": False},
        ]))
        self.assertEqual({"passed": 1, "failed": 1, "skipped": 1}, flutter_results(log))

    def test_truncated_result_fails(self):
        log = "\n".join(map(json.dumps, [{"type": "start"}, self.done(1)]))
        with self.assertRaises(ValueError):
            flutter_results(log)


class UploadReceiptOriginTest(unittest.TestCase):
    REPO = "example/app"
    SOURCE = "a" * 40
    ROOT = f"repos/{REPO}/actions"

    def setUp(self):
        self.payload = b'{"schema":"ios-baseline-upload-receipt/v1"}'
        contents = io.BytesIO()
        with zipfile.ZipFile(contents, "w") as archive:
            archive.writestr("upload-receipt.json", self.payload)
        self.archive = contents.getvalue()
        self.run = {
            "id": 123, "path": ".github/workflows/ios-baseline.yml@main", "head_branch": "main",
            "event": "workflow_dispatch", "status": "completed", "run_attempt": 1,
            "head_repository": {"full_name": self.REPO},
        }
        self.jobs_by_attempt = {1: [{
            "name": "upload-testflight", "run_id": 123, "status": "completed", "conclusion": "success",
            "steps": [
                {"name": "Upload exact IPA once and prove TestFlight readiness",
                 "status": "completed", "conclusion": "success"},
                {"name": "Retain verified upload receipt", "status": "completed", "conclusion": "success"},
            ],
        }]}
        self.artifact = {
            "id": 987, "name": f"ios-baseline-upload-receipt-{self.SOURCE}-52-attempt-1", "expired": False,
            "size_in_bytes": len(self.archive), "digest": "sha256:" + hashlib.sha256(self.archive).hexdigest(),
            "workflow_run": {"id": 123},
        }

    def stage(self):
        def fake_api(path):
            if path == f"{self.ROOT}/runs/123":
                return json.dumps(self.run).encode()
            for attempt, jobs in self.jobs_by_attempt.items():
                if path == f"{self.ROOT}/runs/123/attempts/{attempt}/jobs?per_page=100":
                    return json.dumps({"total_count": len(jobs), "jobs": jobs}).encode()
            if path == f"{self.ROOT}/runs/123/artifacts?per_page=100":
                return json.dumps({"total_count": 1, "artifacts": [self.artifact]}).encode()
            if path == f"{self.ROOT}/artifacts/987/zip":
                return self.archive
            self.fail(f"unexpected API call: {path}")

        return read_receipt(self.REPO, "123", self.SOURCE, "52", fetch=fake_api)

    def test_exact_run_artifact_and_digest_stage_the_receipt(self):
        self.assertEqual(self.payload, self.stage())

    def test_rejects_status_run_even_when_the_artifact_looks_valid(self):
        self.jobs_by_attempt[1] = [{"name": "status-testflight", "run_id": 123, "status": "completed", "conclusion": "success"}]
        with self.assertRaisesRegex(ValueError, "exactly one upload-testflight job"):
            self.stage()

    def test_accepts_published_receipt_after_assignment_failure(self):
        self.run["conclusion"] = "failure"
        self.jobs_by_attempt[1][0]["conclusion"] = "failure"
        self.jobs_by_attempt[1][0]["steps"][0]["conclusion"] = "failure"
        self.assertEqual(self.payload, self.stage())

    def test_receipt_from_first_attempt_survives_rejected_rerun(self):
        self.run["run_attempt"] = 2
        self.run["conclusion"] = "failure"
        self.jobs_by_attempt[1][0]["conclusion"] = "failure"
        self.jobs_by_attempt[1][0]["steps"][0]["conclusion"] = "failure"
        self.jobs_by_attempt[2] = copy.deepcopy(self.jobs_by_attempt[1])
        self.jobs_by_attempt[2][0]["steps"][1]["conclusion"] = "skipped"
        self.assertEqual(self.payload, self.stage())

        self.artifact["name"] = f"ios-baseline-upload-receipt-{self.SOURCE}-52-attempt-2"
        with self.assertRaisesRegex(ValueError, "did not publish"):
            self.stage()

    def test_rejects_skipped_upload_and_failed_publication(self):
        for index, outcome in ((0, "skipped"), (1, "failure"), (1, "skipped")):
            with self.subTest(step=index, outcome=outcome):
                step = self.jobs_by_attempt[1][0]["steps"][index]
                step["conclusion"] = outcome
                with self.assertRaisesRegex(ValueError, "did not publish"):
                    self.stage()
                step["conclusion"] = "success"

    def test_rejects_receipt_from_another_workflow_ref_repo_or_unfinished_run(self):
        original = copy.deepcopy(self.run)
        for key, value in (("path", ".github/workflows/other.yml"), ("head_branch", "feature"),
                           ("path", ".github/workflows/ios-baseline.yml@refs/tags/main"),
                           ("head_repository", {"full_name": "other/repo"}), ("status", "in_progress")):
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.run = {**original, key: value}
                self.stage()

    def test_rejects_expired_mismatched_or_modified_artifact(self):
        original = copy.deepcopy(self.artifact)
        for key, value in (("expired", True), ("name", "other"), ("workflow_run", {"id": 999}),
                           ("digest", "sha256:" + "0" * 64)):
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.artifact = {**original, key: value}
                self.stage()


if __name__ == "__main__":
    unittest.main()
