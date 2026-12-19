# frozen_string_literal: true

require "minitest/autorun"
require "open3"
require "tmpdir"

class PrepareIOSBaselineCoreTest < Minitest::Test
  SCRIPT = File.expand_path("../../scripts/prepare_ios_baseline_core.sh", __dir__)
  HARNESS = <<~'PYTHON'
    import hashlib
    import io
    from pathlib import Path
    import sys
    import tarfile
    from unittest.mock import patch

    script, work, case = sys.argv[1:]
    work = Path(work)
    body = Path(script).read_text().split("<<'PY'\n", 1)[1]
    definitions = body.split("\nparser = argparse.ArgumentParser", 1)[0]
    namespace = {}
    exec(compile(definitions, script, "exec"), namespace)
    archive = work / "fixture.tar.gz"
    destination = work / "install"
    with tarfile.open(archive, "w:gz") as payload:
        good = tarfile.TarInfo("HiddifyCore/Package.swift")
        good.size = 2
        payload.addfile(good, io.BytesIO(b"ok"))
        if case in ("traversal", "symlink"):
            entry = tarfile.TarInfo("HiddifyCore/../marker" if case == "traversal" else "HiddifyCore/link")
            if case == "symlink":
                entry.type = tarfile.SYMTYPE
                entry.linkname = "Package.swift"
            payload.addfile(entry)

    namespace["ARCHIVE_SIZE"] = archive.stat().st_size + (case == "size")
    namespace["ARCHIVE_SHA256"] = "0" * 64 if case == "digest" else hashlib.sha256(archive.read_bytes()).hexdigest()
    api = (tarfile, "open") if case in ("size", "digest") else (tarfile.TarFile, "extractfile")
    with patch.object(*api, side_effect=AssertionError("archive read or extracted before validation")) as blocked:
        try:
            namespace["prepare"](archive, destination)
        except ValueError as error:
            print(error)
        else:
            raise AssertionError("invalid archive accepted")
        blocked.assert_not_called()
    if destination.exists():
        assert not list(destination.iterdir()), "invalid archive left output behind"
  PYTHON

  def test_rejects_wrong_size_without_opening_archive
    check("size", "archive size mismatch")
  end

  def test_rejects_wrong_digest_without_opening_archive
    check("digest", "archive size or SHA-256 mismatch")
  end

  def test_rejects_parent_segments_before_extracting_any_member
    check("traversal", "unexpected or unsafe path")
  end

  def test_rejects_symlink_before_extracting_any_member
    check("symlink", "link or special file")
  end

  private

  def check(scenario, message)
    Dir.mktmpdir("core-test-") do |dir|
      stdout, stderr, status = Open3.capture3("python3", "-c", HARNESS, SCRIPT, dir, scenario)
      assert status.success?, stderr
      assert_includes stdout, message
    end
  end
end
