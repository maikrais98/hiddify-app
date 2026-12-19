#!/usr/bin/env bash
set -euo pipefail

exec python3 - "$@" <<'PY'
import argparse
import fcntl
import hashlib
import os
from pathlib import Path
import shutil
import stat
import tarfile
import tempfile

ARCHIVE_SIZE = 174032038
ARCHIVE_SHA256 = "4e38009c17e2383ae51ad70778fee3d240ee0783d751fd5424a666c023afb02b"
PACKAGE = "HiddifyCore"
MANIFEST = "framework_manifest.sha256"


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def validated_entries(members):
    entries = {}
    for member in members:
        # The release tar records its paths with a single leading "./".
        name = member.name
        if name.startswith("./"):
            name = name[2:]
        parts = name.split("/")
        if parts[0] != PACKAGE or any(part in ("", ".", "..") for part in parts) or "\\" in name:
            raise ValueError("archive contains an unexpected or unsafe path")
        if member.type not in (tarfile.DIRTYPE, tarfile.REGTYPE, tarfile.AREGTYPE) or member.issparse():
            raise ValueError("archive contains a link or special file")
        if name in entries:
            raise ValueError("archive contains a duplicate path")
        if name == PACKAGE and not member.isdir():
            raise ValueError("archive does not contain a package directory")
        if name == PACKAGE + "/" + MANIFEST:
            raise ValueError("archive contains a reserved manifest path")
        entries[name] = member
    return entries


def prepare(archive, destination):
    info = archive.lstat()
    if not stat.S_ISREG(info.st_mode):
        raise ValueError("archive must be an existing regular file")
    if info.st_size != ARCHIVE_SIZE:
        raise ValueError(f"archive size mismatch: expected {ARCHIVE_SIZE} bytes")

    destination.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".ios-baseline-core.", dir=destination) as workspace:
        work = Path(workspace)
        snapshot = work / "verified.tar.gz"
        shutil.copyfile(archive, snapshot)
        if snapshot.stat().st_size != ARCHIVE_SIZE or sha256(snapshot) != ARCHIVE_SHA256:
            raise ValueError("archive size or SHA-256 mismatch")

        with tarfile.open(snapshot, "r:gz") as payload:
            entries = validated_entries(payload.getmembers())
            # Materialize only validated directories and files. Archive metadata
            # never controls file permissions or ownership.
            for name, member in entries.items():
                target = work / name
                if member.isdir():
                    target.mkdir(parents=True, exist_ok=True)
                else:
                    target.parent.mkdir(parents=True, exist_ok=True)
                    with payload.extractfile(member) as source, target.open("xb") as output:
                        shutil.copyfileobj(source, output)

        prepared = work / PACKAGE
        if not (
            (prepared / "Package.swift").is_file()
            and (prepared / "Sources/HiddifyCore/Bindings.swift").is_file()
            and (prepared / "CHiddifyCore.xcframework/Info.plist").is_file()
        ):
            raise ValueError("archive does not contain the complete HiddifyCore Swift package")

        manifest = prepared / MANIFEST
        manifest.write_text(
            "".join(
                f"{sha256(path)}  {path.relative_to(work).as_posix()}\n"
                for path in sorted(prepared.rglob("*"))
                if path.is_file()
            ),
            encoding="utf-8",
        )
        manifest_digest = sha256(manifest)

        installed = destination / PACKAGE
        previous = work / "previous"
        lock = os.open(destination, os.O_RDONLY)
        try:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if installed.is_symlink() or (installed.exists() and not installed.is_dir()):
                raise ValueError("the installed HiddifyCore path must be a directory")
            if installed.exists():
                installed.rename(previous)
            try:
                prepared.rename(installed)
            except OSError:
                if previous.exists():
                    previous.rename(installed)
                raise
        finally:
            os.close(lock)

    print(f"framework_manifest_sha256={manifest_digest}")


parser = argparse.ArgumentParser(description="Prepare the pinned HiddifyCore v6.1.0 iOS Swift package.")
parser.add_argument("--archive", required=True, type=Path)
parser.add_argument("--destination", required=True, type=Path, help="directory that will contain HiddifyCore")
args = parser.parse_args()
try:
    prepare(args.archive, args.destination)
except (OSError, ValueError, tarfile.TarError) as error:
    parser.exit(1, f"error: {error}\n")
PY
