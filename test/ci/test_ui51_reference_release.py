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
BUILD54_SOURCE = "dcd2094c7977618a463fb13730946249c7a64aa2"
BUILD54_TREE = "8e16c01156c5e253263ef4ffc0cf709b3190bd53"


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


class Build54ReferenceReleaseTest(unittest.TestCase):
    def setUp(self):
        self.workflow = (ROOT / ".github/workflows/ios-baseline.yml").read_text()
        self.gate = self.workflow.split("      - name: Verify explicit owner reference-release approval\n", 1)[1]
        self.gate, self.script = self.gate.split("        run: |\n", 1)
        self.script = textwrap.dedent(self.script.split("\n  test-metadata:", 1)[0])
        # Fixtures exercise the gate without creating release QA or approval records.
        analysis = {"errors": 0, "warnings": 0, "new_issues": 0, "upstream_info_baseline": 57, "current_infos": 54}
        native = {
            "kind": "unsigned-arm64-build", "compiled": True, "xcode": "27.2 (27B52)", "sdk": "iphoneos27.2",
            "status": "succeeded", "errors": 0,
        }
        self.evidence = {
            "schema": "luma-qa-evidence/v2", "qa_profile": "hiddify610-build54",
            "source_sha": BUILD54_SOURCE, "source_tree": BUILD54_TREE, "source_tree_sha": BUILD54_TREE,
            "native_captures": {"screenshots": 0, "videos": 0}, "native_acceptance": "pending-testflight-install",
            "historical_qa_evidence_reused": False, "delivery": "testflight", "app_store_submission": False,
            "build_defines": {"BLIZZARD_VISUALS": True},
            "automated": {
                "full_flutter": {"passed": 1137, "failed": 0, "skipped": 0},
                "release_contracts": {"passed": 26, "failed": 0, "skipped": 0},
                "analyze": analysis,
            },
            "native_archive": {**native, "mode": "incremental", "warnings": 0},
            "native_clean_archive": {**native, "mode": "clean", "warnings": 53, "new_warnings_vs_build52": 0},
            "native_product_sha256": {"clean": "a" * 64, "incremental": "a" * 64},
            "core": {
                "version": "6.1.0", "archive_sha256": self.pin("CORE_ARCHIVE_SHA256"),
                "archive_size": int(self.pin("CORE_ARCHIVE_SIZE")), "manifest_sha256": self.pin("CORE_MANIFEST_SHA256"),
            },
        }
        self.evidence_raw = json.dumps(self.evidence).encode()
        self.evidence_digest = hashlib.sha256(self.evidence_raw).hexdigest()
        self.approval_raw = json.dumps({
            "schema": "blizzard-release-reference-approval/v1",
            "decision": "publish-testflight", "approval_label": "explicit OWNER APPROVAL",
            "source_sha": BUILD54_SOURCE, "marketing_version": "0.1.0", "minimum_build_number": 54,
            "approver": {
                "identity": self.pin("EXPECTED_APPROVER"), "role": "owner", "approval": "explicit",
                "created_at": "2000-01-01T00:00:00Z",
            },
            "visual_acceptance": {
                "status": "waived-by-owner", "design_parity_claimed": False,
                "reason": f"Synthetic fixture. evidence-sha256={self.evidence_digest}",
            },
            "reference_scope": "Synthetic fixture to exercise the exact release gate.",
        }).encode()

    def pin(self, name):
        return re.search(rf"^\s+{name}: ['\"]?([^'\"\n]+)['\"]?$", self.workflow, re.MULTILINE).group(1)

    def run_gate(self, *, registered=True, synthetic=False, approval=None, evidence=None, repin=False, **changes):
        approval_path = ROOT / f"release/reference-approvals/{BUILD54_SOURCE}.json"
        approval_pin = self.pin("EXPECTED_REFERENCE_APPROVAL_SHA256")
        if synthetic:
            approval = self.approval_raw if approval is None else approval
            approval_pin = hashlib.sha256(self.approval_raw).hexdigest()
        elif approval_path.is_file():
            approval = approval_path.read_bytes()
        evidence_pin = self.evidence_digest if synthetic else self.pin("QA_EVIDENCE_SHA256")
        if evidence is None:
            evidence_path = ROOT / f"release/qa-evidence/{BUILD54_SOURCE}.json"
            evidence = self.evidence_raw if synthetic else (evidence_path.read_bytes() if evidence_path.is_file() else None)
        if repin:
            evidence_digest = hashlib.sha256(evidence).hexdigest()
            approval = approval.replace(evidence_pin.encode(), evidence_digest.encode())
            approval_pin, evidence_pin = hashlib.sha256(approval).hexdigest(), evidence_digest
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "scripts").mkdir()
            shutil.copyfile(VERIFIER, root / "scripts" / VERIFIER.name)
            for folder, raw in (("reference-approvals", approval), ("qa-evidence", evidence)):
                target = root / "release" / folder / f"{BUILD54_SOURCE}.json"
                target.parent.mkdir(parents=True, exist_ok=True)
                if registered and raw is not None:
                    target.write_bytes(raw)
            env = {
                **os.environ,
                "EXPECTED_APPROVAL_SHA256": approval_pin, "EXPECTED_EVIDENCE_SHA256": evidence_pin,
                "REQUESTED_SOURCE_SHA": BUILD54_SOURCE, "REQUESTED_VERSION": "0.1.0", "REQUESTED_BUILD_NUMBER": "54",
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
        self.assertEqual(BUILD54_SOURCE, self.pin("TRUSTED_RELEASE_SOURCE_SHA"))
        self.assertEqual(BUILD54_SOURCE, self.pin("EXPECTED_SOURCE_SHA"))
        self.assertEqual(BUILD54_TREE, self.pin("SOURCE_TREE"))
        self.assertEqual("54", self.pin("EXPECTED_MINIMUM_BUILD_NUMBER"))
        self.assertEqual("3.50.3", self.pin("FLUTTER_VERSION"))
        self.assertEqual("493b58a7f990b9f69491a0116208c713946ece77", self.pin("FLUTTER_FRAMEWORK_REVISION"))
        self.assertEqual("174032038", self.pin("CORE_ARCHIVE_SIZE"))
        self.assertEqual("4e38009c17e2383ae51ad70778fee3d240ee0783d751fd5424a666c023afb02b",
                         self.pin("CORE_ARCHIVE_SHA256"))
        self.assertTrue(self.pin("CORE_ARCHIVE_URL").endswith("/v6.1.0/hiddify-lib-ios.tar.gz"))

    def test_controller_blocks_release_while_owner_approval_is_pending(self):
        pending = "pending-owner-approval"
        result = self.run_gate(synthetic=True, EXPECTED_APPROVAL_SHA256=pending)
        self.assertNotEqual(0, result.returncode)
        self.assertIn("BUILD_54_OWNER_APPROVAL_REQUIRED", result.stdout)

        # Verify the checked-in gate as well as the synthetic pending case.
        actual = self.run_gate()
        if self.pin("EXPECTED_REFERENCE_APPROVAL_SHA256") == pending:
            self.assertFalse((ROOT / f"release/reference-approvals/{BUILD54_SOURCE}.json").exists())
            self.assertNotEqual(0, actual.returncode)
            self.assertIn("BUILD_54_OWNER_APPROVAL_REQUIRED", actual.stdout)
        else:
            self.assertEqual(0, actual.returncode, actual.stderr)
        self.assertNotEqual(0, self.run_gate(synthetic=True, registered=False).returncode)

    def test_only_exact_candidate_with_matching_evidence_and_owner_approval_passes(self):
        result = self.run_gate(synthetic=True)
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertEqual({"passed": 1137, "failed": 0, "skipped": 0}, self.evidence["automated"]["full_flutter"])
        self.assertEqual(
            {"errors": 0, "warnings": 0, "new_issues": 0, "upstream_info_baseline": 57, "current_infos": 54},
            self.evidence["automated"]["analyze"],
        )
        native = self.evidence["native_archive"]
        self.assertEqual(("succeeded", 0), (native["status"], native["errors"]))
        self.assertIs(type(native["warnings"]), int)
        self.assertGreaterEqual(native["warnings"], 0)
        for changes in (
            {"REQUESTED_SOURCE_SHA": UI51_SOURCE},
            {"REQUESTED_BUILD_NUMBER": "53"},
            {"REQUESTED_BUILD_NUMBER": "55"},
            {"REQUESTED_VERSION": "6.1.0"},
            {"EXPECTED_APPROVAL_SHA256": "0" * 64},
            {"EXPECTED_EVIDENCE_SHA256": "0" * 64},
            {"approval": self.approval_raw + b" "},
            {"evidence": self.evidence_raw + b" "},
        ):
            with self.subTest(field=next(iter(changes))):
                self.assertNotEqual(0, self.run_gate(synthetic=True, **changes).returncode)

    def test_forged_evidence_link_is_rejected_even_with_recomputed_approval_digest(self):
        approval = self.approval_raw.replace(self.evidence_digest.encode(), b"0" * 64)
        result = self.run_gate(synthetic=True, approval=approval, EXPECTED_APPROVAL_SHA256=hashlib.sha256(approval).hexdigest())
        self.assertNotEqual(0, result.returncode)
        self.assertIn("approval evidence digest mismatch", result.stderr)

    def test_mismatched_review_pins_are_rejected_for_inventory(self):
        inventory = (ROOT / ".github/workflows/ios-baseline-inventory.yml").read_text()
        for pin in (
            "SOURCE_TREE", "QA_EVIDENCE_SHA256", "EXPECTED_REFERENCE_APPROVAL_SHA256",
            "ANALYZER_BASELINE_SHA256", "INVENTORY_SCRIPT_SHA256",
        ):
            self.assertIn(f"  {pin}: {self.pin(pin)}\n", inventory)
        self.assertIn(f"TRUSTED_SOURCE_SHA: {BUILD54_SOURCE}", inventory)
        baseline = ROOT / "release/analyzer-baselines/hiddify-6.1.0-info-baseline.txt"
        self.assertEqual(self.pin("ANALYZER_BASELINE_SHA256"), hashlib.sha256(baseline.read_bytes()).hexdigest())
        records = baseline.read_text().splitlines()
        self.assertEqual(57, len(records))
        self.assertEqual(sorted(records), records)

    def test_inventory_remains_read_only_and_available_without_approval(self):
        inventory = (ROOT / ".github/workflows/ios-baseline-inventory.yml").read_text()
        step = inventory.split("      - name: Verify reviewed release evidence pins\n", 1)[1]
        script = textwrap.dedent(step.split("        run: |\n", 1)[1].split("\n  inventory:", 1)[0])
        env = {
            **os.environ,
            "TRUSTED_SOURCE_SHA": BUILD54_SOURCE,
            "EXPECTED_REFERENCE_APPROVAL_SHA256": "pending-owner-approval",
            "QA_EVIDENCE_SHA256": self.evidence_digest,
            "ANALYZER_BASELINE_SHA256": self.pin("ANALYZER_BASELINE_SHA256"),
        }
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            evidence_path = root / f"release/qa-evidence/{BUILD54_SOURCE}.json"
            evidence_path.parent.mkdir(parents=True)
            evidence_path.write_bytes(self.evidence_raw)
            baseline = Path("release/analyzer-baselines/hiddify-6.1.0-info-baseline.txt")
            (root / baseline).parent.mkdir(parents=True)
            shutil.copyfile(ROOT / baseline, root / baseline)
            command = ["bash", "-e", "-o", "pipefail", "-c", script]
            result = subprocess.run(command, cwd=root, env=env, capture_output=True, text=True)
            self.assertEqual(0, result.returncode, result.stderr)
            # A real approval digest still requires a matching file.
            env["EXPECTED_REFERENCE_APPROVAL_SHA256"] = "0" * 64
            result = subprocess.run(command, cwd=root, env=env, capture_output=True, text=True)
            self.assertNotEqual(0, result.returncode)

    def test_historical_or_incomplete_qa_is_rejected_even_with_recomputed_digests(self):
        original = self.evidence
        automated = original["automated"]
        for key, value in (
            ("source_tree", "0" * 40), ("historical_qa_evidence_reused", True),
            ("native_acceptance", "verified"), ("native_captures", {"screenshots": 1, "videos": 0}),
            ("app_store_submission", True), ("core", {**original["core"], "archive_size": 0}),
            ("native_archive", {**original["native_archive"], "warnings": 53}),
            ("native_archive", {**original["native_archive"], "mode": "clean"}),
            ("native_clean_archive", None),
            ("native_clean_archive", {**original["native_clean_archive"], "warnings": 0}),
            ("native_clean_archive", {**original["native_clean_archive"], "new_warnings_vs_build52": 1}),
            ("native_product_sha256", {"clean": "a" * 64, "incremental": "b" * 64}),
            ("automated", {**automated, "analyze": {**automated["analyze"], "new_issues": 1}}),
            ("automated", {**automated, "analyze": {**automated["analyze"], "warnings": 1}}),
            ("automated", {**automated, "full_flutter": {**automated["full_flutter"], "skipped": 1}}),
            ("automated", {**automated, "full_flutter": {**automated["full_flutter"], "passed": 10}}),
        ):
            with self.subTest(key=key, value=value):
                changed = json.dumps({**original, key: value}).encode()
                self.assertNotEqual(0, self.run_gate(synthetic=True, evidence=changed, repin=True).returncode)


if __name__ == "__main__":
    unittest.main()
