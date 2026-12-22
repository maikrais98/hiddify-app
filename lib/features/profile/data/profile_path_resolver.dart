import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

class ProfilePathResolver {
  const ProfilePathResolver(this._workingDir);

  final Directory _workingDir;

  Directory get directory => Directory(p.join(_workingDir.path, "configs"));

  File file(String fileName) {
    return File(p.join(directory.path, "$fileName.json"));
  }

  File tempFile(String fileName) => file("$fileName.tmp");

  File stagedFile(String fileName) => file("$fileName.new.tmp");

  /// A download and a manual edit of the same profile may overlap. Each run
  /// owns both files until cleanup. Database recovery skips both .tmp.json files.
  (File input, File staged) updateFiles() {
    final operation = const Uuid().v4();
    return (tempFile(operation), stagedFile(operation));
  }
}
