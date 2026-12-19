#!/usr/bin/env python3
"""Fail when the home screen widget ships without the App Intents metadata of its intents.

From iOS 17 the widget's Hi button runs ToggleVPNIntent in the widget extension, and from iOS 18
the Control Center toggle runs SetVPNIntent there. iOS finds an intent only through the extension's
Metadata.appintents, which Xcode writes at build time. Without it the button does nothing and the
tap goes to the widget's URL, which opens the app (#2832); the build itself still succeeds, so only
this check sees it.
"""

from pathlib import Path
import plistlib
import subprocess
import sys

INTENTS = ("ToggleVPNIntent", "SetVPNIntent")
RUNNER_PROJECT = Path(__file__).resolve().parents[2] / "ios/Runner.xcodeproj/project.pbxproj"


def fail(message: str) -> None:
    print(f"Widget App Intents: {message}", file=sys.stderr)
    raise SystemExit(1)


def runner_embeds_widget(project: Path = RUNNER_PROJECT) -> bool:
    """Read the Runner target's PlugIns copy phases, including after a widget revert."""
    project_data = subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", str(project)])
    data = plistlib.loads(project_data)
    objects = data["objects"]
    runner, = (
        objects[target]
        for target in objects[data["rootObject"]]["targets"]
        if objects[target]["name"] == "Runner"
    )
    for phase_id in runner["buildPhases"]:
        phase = objects[phase_id]
        if phase["isa"] != "PBXCopyFilesBuildPhase" or str(phase["dstSubfolderSpec"]) != "13":
            continue
        for build_file in phase["files"]:
            product = objects[objects[build_file]["fileRef"]]
            if product["path"] == "HiddifyWidget.appex":
                return True
    return False


def verify_widget_intents(widget: Path) -> None:
    """Checks the widget extension's bundle (the .appex)."""
    if not widget.is_dir():
        fail(f"{widget} is missing")
    actions = widget / "Metadata.appintents" / "extract.actionsdata"
    shown = actions.relative_to(widget.parent)
    if not actions.is_file():
        fail(f"{shown} is missing: iOS cannot run the widget's intents")
    data = actions.read_bytes()
    for intent in INTENTS:
        if intent.encode() not in data:
            fail(f"{shown} does not list {intent}")


def main() -> None:
    if len(sys.argv) != 2:
        fail("usage: verify_ios_widget_intents.py path/to/Hiddify.app")
    app = Path(sys.argv[1]).resolve()
    if not app.is_dir():
        fail(f"{app} is missing")
    widget = app / "PlugIns" / "HiddifyWidget.appex"
    if not runner_embeds_widget():
        if widget.exists() or widget.is_symlink():
            fail(f"{widget} is present but Runner does not embed it")
        print("Runner does not embed HiddifyWidget.")
        return
    verify_widget_intents(widget)
    print(f"Widget App Intents verification passed: {', '.join(INTENTS)}")


if __name__ == "__main__":
    main()
