import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The system may start PacketTunnel while Flutter isn't running. The extension
/// reads only an ID; the existing core RPC stores the actual settings. Exclude
/// system starts while either the active row or those settings are changing.
class SystemVpnSelection {
  SystemVpnSelection(Directory working, {required this.prepare, required this.onFailure})
    : _selection = File(p.join(working.path, 'system_vpn_selection.json'));

  final File _selection;
  final Future<String?> Function() prepare;
  final void Function() onFailure;
  bool _needsRestore = false;
  Future<void> _tail = Future.value();

  Future<void> _publish(String? id) async {
    final pending = File('${_selection.path}.tmp');
    await pending.writeAsString(jsonEncode({'profileId': id}), flush: true);
    await pending.rename(_selection.path);
  }

  /// A failed mutation can have rolled back. Always re-read the committed
  /// selection. A failed refresh must never turn a committed edit into a
  /// reported failure (or replace the original validation error).
  Future<T> changing<T>(Future<T> Function() action) {
    final next = _tail.then((_) async {
      // Lock a separate, stable inode. PacketTunnel takes the reciprocal
      // POSIX read lock before opening the atomically replaced selection.
      final lock = await File(p.join(_selection.parent.path, 'system_vpn_selection.lock')).open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        await _publish(null);
        try {
          return await action();
        } finally {
          try {
            final id = await prepare();
            if (id != null) await _publish(id);
            _needsRestore = false;
          } catch (_) {
            _needsRestore = true;
            onFailure();
          }
        }
      } finally {
        await lock.close();
      }
    });
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> restoreIfNeeded() async {
    await _tail;
    if (_needsRestore) await refresh();
  }

  Future<void> refresh() async {
    try {
      await changing(() async {});
    } catch (_) {
      _needsRestore = true;
      onFailure();
    }
  }
}
