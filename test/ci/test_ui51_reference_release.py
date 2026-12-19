import copy
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
VERIFIER = ROOT / "scripts/verify_reference_release_approval.py"
UI51_SOURCE = "f8ab45ab9fbf8aadce801b314dce2372cc1b8a9a"
BUILD52_SOURCE = "f59171fd64f0fb029ada8ac514df7ec6bee20d11"
BUILD52_TREE = "c72732772a281b568b0ec9091809c959f2985f65"


class Ui51ReferenceReleaseTest(unittest.TestCase):
    def test_historical_approval_and_evidence_remain_bound_to_build_51(self):
        path = ROOT / f"release/qa-evidence/{UI51_SOURCE}.json"
        self.assertEqual("7b030df7eaee9e8c99d042e903eae6d736edea7189de87c6d44e9b9b0fac22a5",
                         hashlib.sha256(path.read_bytes()).hexdigest())
        self.assertEqual(UI51_SOURCE, json.loads(path.read_bytes())["source_sha"])
        for build, expected in (("51", True), ("50", False)):
            with self.subTest(build=build):
                result = subprocess.run([
                    "python3", str(VERIFIER),
                    "--approval", str(ROOT / f"release/reference-approvals/{UI51_SOURCE}.json"),
                    "--expected-approval-sha256", "3158d974446c160525f68d491fb11d6122d81108586c0b3b71e2507e521436a2",
                    "--expected-source-sha", UI51_SOURCE, "--expected-version", "0.1.0",
                    "--expected-minimum-build-number", "51", "--requested-build-number", build,
                    "--expected-approver", "maikrais98", "--expected-decision", "publish-testflight",
                    "--expected-visual-status", "waived-by-owner",
                ], capture_output=True, text=True)
                self.assertEqual(expected, result.returncode == 0, result.stderr)


class Build52ReferenceReleaseTest(unittest.TestCase):
    def setUp(self):
        self.workflow = (ROOT / ".github/workflows/ios-baseline.yml").read_text()
        self.gate = self.workflow.split("      - name: Verify explicit owner reference-release approval\n", 1)[1]
        self.gate, self.script = self.gate.split("        run: |\n", 1)
        self.script = textwrap.dedent(self.script.split("\n  test-metadata:", 1)[0])
        self.approval = json.loads((ROOT / f"release/reference-approvals/{UI51_SOURCE}.json").read_bytes())
        self.approval.update(source_sha=BUILD52_SOURCE, minimum_build_number=52)
        self.evidence = {
            "schema": "luma-qa-evidence/v2", "qa_profile": "hiddify610-build52",
            "source_sha": BUILD52_SOURCE, "source_tree": BUILD52_TREE,
            "native_captures": {"screenshots": 0, "videos": 0},
            "native_acceptance": "pending-testflight-install",
            "historical_qa_evidence_reused": False, "delivery": "testflight",
            "app_store_submission": False, "build_defines": {"BLIZZARD_VISUALS": True},
            "automated": {
                "full_flutter": {"passed": 10, "failed": 0, "skipped": 0},
                "release_contracts": {"passed": 4, "failed": 0}, "full_analyze_issues": 0,
            },
        }

    def pin(self, name):
        return re.search(rf"^\s+{name}: ['\"]?([^'\"\n]+)['\"]?$", self.workflow, re.MULTILINE).group(1)

    def run_gate(self, *, registered=True, **changes):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "scripts").mkdir()
            shutil.copyfile(VERIFIER, root / "scripts" / VERIFIER.name)
            digests = {}
            for name, folder, data in (
                ("APPROVAL", "reference-approvals", self.approval),
                ("EVIDENCE", "qa-evidence", self.evidence),
            ):
                target = root / "release" / folder / f"{BUILD52_SOURCE}.json"
                target.parent.mkdir(parents=True, exist_ok=True)
                raw = json.dumps(data).encode()
                if registered:
                    target.write_bytes(raw)
                digests[f"EXPECTED_{name}_SHA256"] = (
                    hashlib.sha256(raw).hexdigest() if registered else self.pin(f"EXPECTED_{name}_SHA256")
                )
            env = {
                **os.environ, **digests, "SOURCE_TREE": self.pin("SOURCE_TREE"),
                "EXPECTED_SOURCE_SHA": self.pin("EXPECTED_SOURCE_SHA"),
                "REQUESTED_SOURCE_SHA": BUILD52_SOURCE, "REQUESTED_VERSION": "0.1.0",
                "REQUESTED_BUILD_NUMBER": "52", "EXPECTED_APPROVER": self.pin("EXPECTED_APPROVER"),
                "EXPECTED_VERSION": self.pin("EXPECTED_VERSION"),
                "EXPECTED_MINIMUM_BUILD_NUMBER": self.pin("EXPECTED_MINIMUM_BUILD_NUMBER"),
                **changes,
            }
            return subprocess.run(
                ["bash", "-e", "-o", "pipefail", "-c", self.script],
                cwd=root, env=env, capture_output=True, text=True,
            )

    def test_release_source_core_and_build_pins(self):
        self.assertEqual(BUILD52_SOURCE, self.pin("TRUSTED_RELEASE_SOURCE_SHA"))
        self.assertEqual(BUILD52_SOURCE, self.pin("EXPECTED_SOURCE_SHA"))
        self.assertEqual(BUILD52_TREE, self.pin("SOURCE_TREE"))
        self.assertEqual("52", self.pin("EXPECTED_MINIMUM_BUILD_NUMBER"))
        self.assertEqual("3.50.3", self.pin("FLUTTER_VERSION"))
        self.assertEqual("493b58a7f990b9f69491a0116208c713946ece77", self.pin("FLUTTER_FRAMEWORK_REVISION"))
        self.assertEqual("174032038", self.pin("CORE_ARCHIVE_SIZE"))
        self.assertEqual("4e38009c17e2383ae51ad70778fee3d240ee0783d751fd5424a666c023afb02b",
                         self.pin("CORE_ARCHIVE_SHA256"))
        self.assertTrue(self.pin("CORE_ARCHIVE_URL").endswith("/v6.1.0/hiddify-lib-ios.tar.gz"))

    def test_controller_blocks_upload_and_resume_pending_fresh_evidence_and_approval(self):
        result = self.run_gate(registered=False)
        self.assertNotEqual(0, result.returncode)
        if any(self.pin(name) == "pending-owner-approval"
               for name in ("EXPECTED_APPROVAL_SHA256", "EXPECTED_EVIDENCE_SHA256")):
            self.assertIn("BUILD_52_OWNER_APPROVAL_REQUIRED", result.stdout)

    def test_only_exact_candidate_with_matching_evidence_and_owner_approval_passes(self):
        result = self.run_gate()
        self.assertEqual(0, result.returncode, result.stderr)
        for changes in (
            {"REQUESTED_SOURCE_SHA": UI51_SOURCE},
            {"REQUESTED_BUILD_NUMBER": "51"},
            {"REQUESTED_VERSION": "6.1.0"},
            {"EXPECTED_APPROVAL_SHA256": "0" * 64},
            {"EXPECTED_EVIDENCE_SHA256": "0" * 64},
        ):
            with self.subTest(changes=changes):
                self.assertNotEqual(0, self.run_gate(**changes).returncode)

    def test_historical_or_incomplete_qa_is_rejected_even_with_matching_digest(self):
        original = copy.deepcopy(self.evidence)
        for key, value in (
            ("source_tree", "0" * 40), ("historical_qa_evidence_reused", True),
            ("native_acceptance", "verified"), ("native_captures", {"screenshots": 1, "videos": 0}),
            ("app_store_submission", True), ("automated", {**original["automated"], "full_analyze_issues": 1}),
        ):
            with self.subTest(key=key):
                self.evidence = {**original, key: value}
                self.assertNotEqual(0, self.run_gate().returncode)


if __name__ == "__main__":
    unittest.main()
