#!/usr/bin/env python3
"""Stage one immutable receipt from a completed baseline upload run on main."""

import hashlib
import io
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import zipfile


def github(path):
    return subprocess.check_output(["gh", "api", "--method", "GET", path])


def verify_upload_job(run_path, run_id, attempt, fetch):
    response = json.loads(fetch(f"{run_path}/attempts/{attempt}/jobs?per_page=100"))
    jobs = response["jobs"]
    uploads = [job for job in jobs if job["name"] == "upload-testflight"]
    if response["total_count"] != len(jobs) or len(uploads) != 1:
        raise ValueError("receipt requires exactly one upload-testflight job in the receipt run attempt")

    job = uploads[0]
    if str(job["run_id"]) != run_id or job["status"] != "completed":
        raise ValueError("upload-testflight job identity or status mismatch")

    # The upload step writes the receipt only after ASC observes the uploaded build.
    # Group assignment can fail later in that step, so the receipt publication proves the handoff.
    for name, conclusions in (
        ("Upload exact IPA once and prove TestFlight readiness", {"success", "failure"}),
        ("Retain verified upload receipt", {"success"}),
    ):
        steps = [step for step in job["steps"] if step["name"] == name]
        if len(steps) != 1 or steps[0]["status"] != "completed" or steps[0]["conclusion"] not in conclusions:
            raise ValueError("upload-testflight did not publish a verified receipt")


def read_receipt(repository, run_id, source, build, fetch=github):
    if not (
        re.fullmatch(r"[a-zA-Z0-9._-]+/[a-zA-Z0-9._-]+", repository)
        and re.fullmatch(r"[1-9][0-9]*", run_id)
        and re.fullmatch(r"[0-9a-f]{40}", source)
        and re.fullmatch(r"[1-9][0-9]*", build)
    ):
        raise ValueError("invalid upload run or release identity")
    base = f"repos/{repository}/actions"
    run_path = f"{base}/runs/{run_id}"
    run = json.loads(fetch(run_path))
    workflow_path, _, workflow_ref = run["path"].partition("@")
    if not (
        str(run["id"]) == run_id
        and workflow_path == ".github/workflows/ios-baseline.yml"
        and workflow_ref in ("", "main", "refs/heads/main")
        and run["head_branch"] == "main"
        and run["event"] == "workflow_dispatch"
        and run["status"] == "completed"
        and run["head_repository"]["full_name"] == repository
    ):
        raise ValueError("receipt requires a completed baseline workflow dispatch on main")

    pattern = re.compile(rf"ios-baseline-upload-receipt-{source}-{build}-attempt-([1-9][0-9]*)")
    arts = json.loads(fetch(f"{run_path}/artifacts?per_page=100"))
    matches = [
        (artifact, match[1]) for artifact in arts["artifacts"]
        if (match := pattern.fullmatch(artifact["name"]))
    ]
    if arts["total_count"] != len(arts["artifacts"]) or len(matches) != 1:
        raise ValueError("expected exactly one receipt artifact for the requested source and build")
    artifact, attempt = matches[0]
    if not (
        int(attempt) <= run["run_attempt"]
        and artifact["expired"] is False
        and str(artifact["workflow_run"]["id"]) == run_id
        and type(artifact["id"]) is int and artifact["id"] > 0
        and 0 < artifact["size_in_bytes"] <= 16384
    ):
        raise ValueError("receipt artifact identity mismatch")

    verify_upload_job(run_path, run_id, attempt, fetch)
    archive = fetch(f"{base}/artifacts/{artifact['id']}/zip")
    if len(archive) > 16384 or artifact["digest"] != f"sha256:{hashlib.sha256(archive).hexdigest()}":
        raise ValueError("receipt artifact archive digest mismatch")
    with zipfile.ZipFile(io.BytesIO(archive)) as bundle:
        records = bundle.infolist()
        if len(records) != 1 or records[0].filename != "upload-receipt.json" or records[0].file_size > 8192:
            raise ValueError("unexpected files in receipt artifact")
        return bundle.read(records[0])


def main():
    try:
        raw = read_receipt(
            os.environ["GITHUB_REPOSITORY"], os.environ["UPLOAD_RUN_ID"], os.environ["SOURCE_SHA"],
            os.environ["BUILD_NUMBER"],
        )
        with Path(sys.argv[1]).open("xb") as receipt:
            receipt.write(raw)
    except (OSError, ValueError, KeyError, TypeError, IndexError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
        raise SystemExit(f"Cannot stage trusted upload receipt: {error}") from None


if __name__ == "__main__":
    main()
