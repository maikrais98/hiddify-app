#!/usr/bin/env python3
"""Verify the Build 52 analyzer baseline and full Flutter result."""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re


DIAGNOSTIC = re.compile(r"(info|warning|error) • (.*) • (.*):[0-9]+:[0-9]+ • ([a-z0-9_]+)")


def analyze(log, baseline):
    diagnostics = Counter()
    summary = None
    for line in log.splitlines():
        line = line.strip()
        if not line or line.startswith("Analyzing ") or line == "Waiting for another flutter command to release the startup lock...":
            continue
        if match := DIAGNOSTIC.fullmatch(line):
            diagnostics[match.groups()] += 1
        elif match := re.fullmatch(r"([0-9]+) issues? found\. \(ran in [0-9.]+s\)", line):
            if summary is not None:
                raise ValueError("duplicate analyzer summary")
            summary = int(match[1])
        elif re.fullmatch(r"No issues found! \(ran in [0-9.]+s\)", line) and summary is None:
            summary = 0
        else:
            raise ValueError(f"unrecognized analyzer output: {line}")
    if summary != sum(diagnostics.values()):
        raise ValueError("missing or inconsistent analyzer summary")

    allowed = Counter(baseline.splitlines())
    info = Counter()
    totals = Counter()
    for (severity, message, file, rule), count in diagnostics.items():
        totals[severity] += count
        if severity == "info":
            info[f"{file}\t{rule}\t{message}"] += count
    new_issues = info - allowed
    for diagnostic, count in sorted(new_issues.items()):
        print(f"New analyzer info ({count}): {diagnostic}")
    result = {
        "errors": totals["error"],
        "warnings": totals["warning"],
        "new_issues": sum(new_issues.values()),
        "upstream_info_baseline": sum(allowed.values()),
        "current_infos": sum(info.values()),
    }
    return result


def flutter_results(log):
    counts = dict.fromkeys(("passed", "failed", "skipped"), 0)
    started = False
    done = None
    completed = set()
    for line in log.splitlines():
        if not line.strip():
            continue
        event = json.loads(line)
        # Flutter forwards the native asset runner's daemon notifications on stdout.
        if isinstance(event, list) and event and all(
            isinstance(item, dict) and item.get("event") in {"test.startedProcess", "test.finishedProcess"}
            for item in event
        ):
            continue
        kind = event["type"]
        if done is not None:
            raise ValueError("events after the Flutter test summary")
        if kind == "start":
            if started:
                raise ValueError("duplicate Flutter test start")
            started = True
        elif kind == "done":
            done = event.get("success")
        elif kind == "testDone":
            test_id = event["testID"]
            if test_id in completed:
                raise ValueError("duplicate Flutter test result")
            completed.add(test_id)
            if event["result"] != "success":
                counts["failed"] += 1
            elif not event["hidden"]:
                counts["skipped" if event["skipped"] else "passed"] += 1
    if not started or type(done) is not bool or counts["passed"] == 0:
        raise ValueError("incomplete Flutter test results")
    if done != (counts["failed"] == 0):
        raise ValueError("Flutter test summary disagrees with reported test results")
    return counts


def verify_digest(path, expected):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != expected:
        raise ValueError(f"pinned file digest mismatch: {path.name}")
    return raw


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    analyzer = commands.add_parser("analyze")
    analyzer.add_argument("log", type=Path)
    analyzer.add_argument("baseline", type=Path)
    analyzer.add_argument("baseline_sha256")
    flutter = commands.add_parser("flutter")
    flutter.add_argument("log", type=Path)
    flutter.add_argument("evidence", type=Path)
    flutter.add_argument("evidence_sha256")
    args = parser.parse_args()

    try:
        log = args.log.read_text(encoding="utf-8")
        if args.command == "analyze":
            baseline = verify_digest(args.baseline, args.baseline_sha256).decode("utf-8")
            result = analyze(log, baseline)
            passed = not any(result[key] for key in ("errors", "warnings", "new_issues"))
        else:
            expected = json.loads(verify_digest(args.evidence, args.evidence_sha256))["automated"]["full_flutter"]
            result = flutter_results(log)
            passed = result["failed"] == 0 and result["passed"] >= expected["passed"] and result["skipped"] == expected["skipped"]
        print(json.dumps(result, sort_keys=True))
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.exit(1, f"Build 52 QA verification failed: {error}\n")
    if not passed:
        parser.exit(1, "Build 52 QA results violated the reviewed contract\n")


if __name__ == "__main__":
    main()
