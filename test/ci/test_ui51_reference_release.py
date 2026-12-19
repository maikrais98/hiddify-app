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
BUILD52_SOURCE = "0ec53a7c6030a9943fd3d7a7b83417e5d2768c47"
BUILD52_TREE = "980e973db6d082537a50e4e2dbb3fe3a3aa46a88"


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
        self.approval_raw = (ROOT / f"release/reference-approvals/{BUILD52_SOURCE}.json").read_bytes()
        self.evidence_raw = (ROOT / f"release/qa-evidence/{BUILD52_SOURCE}.json").read_bytes()
        self.evidence = json.loads(self.evidence_raw)

    def pin(self, name):
        return re.search(rf"^\s+{name}: ['\"]?([^'\"\n]+)['\"]?$", self.workflow, re.MULTILINE).group(1)

    def run_gate(self, *, registered=True, approval=None, evidence=None, repin=False, **changes):
        approval = self.approval_raw if approval is None else approval
        evidence = self.evidence_raw if evidence is None else evidence
        approval_pin = self.pin("REFERENCE_APPROVAL_SHA256")
        evidence_pin = self.pin("QA_EVIDENCE_SHA256")
        if repin:
            evidence_digest = hashlib.sha256(evidence).hexdigest()
            approval = approval.replace(evidence_pin.encode(), evidence_digest.encode())
            approval_pin, evidence_pin = hashlib.sha256(approval).hexdigest(), evidence_digest
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "scripts").mkdir()
            shutil.copyfile(VERIFIER, root / "scripts" / VERIFIER.name)
            for folder, raw in (("reference-approvals", approval), ("qa-evidence", evidence)):
                target = root / "release" / folder / f"{BUILD52_SOURCE}.json"
                target.parent.mkdir(parents=True, exist_ok=True)
                if registered:
                    target.write_bytes(raw)
            env = {
                **os.environ,
                "EXPECTED_APPROVAL_SHA256": approval_pin, "EXPECTED_EVIDENCE_SHA256": evidence_pin,
                "REQUESTED_SOURCE_SHA": BUILD52_SOURCE, "REQUESTED_VERSION": "0.1.0", "REQUESTED_BUILD_NUMBER": "52",
                **{name: self.pin(name) for name in (
                    "SOURCE_TREE", "EXPECTED_SOURCE_SHA", "EXPECTED_APPROVER", "EXPECTED_VERSION",
                    "EXPECTED_MINIMUM_BUILD_NUMBER", "FULL_FLUTTER_MIN_PASSED", "FULL_FLUTTER_SKIPPED",
                    "APP_CONTRACT_RUNS", "UPSTREAM_INFO_BASELINE_COUNT", "CORE_ARCHIVE_SHA256",
                    "CORE_ARCHIVE_SIZE", "CORE_MANIFEST_SHA256",
                )},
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

    def test_controller_blocks_upload_and_resume_without_fresh_evidence_and_approval(self):
        self.assertNotEqual(0, self.run_gate(registered=False).returncode)
        result = self.run_gate(EXPECTED_EVIDENCE_SHA256="pending-owner-approval")
        self.assertNotEqual(0, result.returncode)
        self.assertIn("BUILD_52_OWNER_APPROVAL_REQUIRED", result.stdout)

    def test_only_exact_candidate_with_matching_evidence_and_owner_approval_passes(self):
        result = self.run_gate()
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertEqual({"passed": 1039, "failed": 0, "skipped": 0}, self.evidence["automated"]["full_flutter"])
        self.assertEqual(
            {"errors": 0, "warnings": 0, "new_issues": 0, "upstream_info_baseline": 57, "current_infos": 56},
            self.evidence["automated"]["analyze"],
        )
        native = self.evidence["native_build_checks"]["initial_compilation"]
        self.assertEqual(("succeeded", 0), (native["status"], native["errors"]))
        self.assertIs(type(native["warnings"]), int)
        self.assertGreaterEqual(native["warnings"], 0)
        for changes in (
            {"REQUESTED_SOURCE_SHA": UI51_SOURCE},
            {"REQUESTED_BUILD_NUMBER": "51"},
            {"REQUESTED_VERSION": "6.1.0"},
            {"EXPECTED_APPROVAL_SHA256": "0" * 64},
            {"EXPECTED_EVIDENCE_SHA256": "0" * 64},
            {"approval": self.approval_raw + b" "},
            {"evidence": self.evidence_raw + b" "},
        ):
            with self.subTest(field=next(iter(changes))):
                self.assertNotEqual(0, self.run_gate(**changes).returncode)

    def test_forged_evidence_link_is_rejected_even_with_recomputed_approval_digest(self):
        approval = self.approval_raw.replace(self.pin("QA_EVIDENCE_SHA256").encode(), b"0" * 64)
        result = self.run_gate(approval=approval, EXPECTED_APPROVAL_SHA256=hashlib.sha256(approval).hexdigest())
        self.assertNotEqual(0, result.returncode)
        self.assertIn("approval evidence digest mismatch", result.stderr)

    def test_mismatched_review_pins_are_rejected_for_inventory(self):
        inventory = (ROOT / ".github/workflows/ios-baseline-inventory.yml").read_text()
        for pin in (
            "SOURCE_TREE", "QA_EVIDENCE_SHA256", "REFERENCE_APPROVAL_SHA256",
            "ANALYZER_BASELINE_SHA256", "INVENTORY_SCRIPT_SHA256",
        ):
            self.assertIn(f"  {pin}: {self.pin(pin)}\n", inventory)
        self.assertIn(f"TRUSTED_SOURCE_SHA: {BUILD52_SOURCE}", inventory)
        baseline = ROOT / "release/analyzer-baselines/hiddify-6.1.0-info-baseline.txt"
        self.assertEqual(self.pin("ANALYZER_BASELINE_SHA256"), hashlib.sha256(baseline.read_bytes()).hexdigest())
        records = baseline.read_text().splitlines()
        self.assertEqual(57, len(records))
        self.assertEqual(sorted(records), records)

    def test_historical_or_incomplete_qa_is_rejected_even_with_recomputed_digests(self):
        original = self.evidence
        automated = original["automated"]
        for key, value in (
            ("source_tree", "0" * 40), ("historical_qa_evidence_reused", True),
            ("native_acceptance", "verified"), ("native_captures", {"screenshots": 1, "videos": 0}),
            ("app_store_submission", True), ("core", {**original["core"], "archive_size": 0}),
            ("automated", {**automated, "analyze": {**automated["analyze"], "new_issues": 1}}),
            ("automated", {**automated, "analyze": {**automated["analyze"], "warnings": 1}}),
            ("automated", {**automated, "full_flutter": {**automated["full_flutter"], "skipped": 1}}),
            ("automated", {**automated, "full_flutter": {**automated["full_flutter"], "passed": 10}}),
        ):
            with self.subTest(key=key, value=value):
                changed = json.dumps({**original, key: value}).encode()
                self.assertNotEqual(0, self.run_gate(evidence=changed, repin=True).returncode)


if __name__ == "__main__":
    unittest.main()
