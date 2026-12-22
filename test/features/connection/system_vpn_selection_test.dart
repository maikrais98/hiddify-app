import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/db/db.dart';
import 'package:hiddify/features/connection/data/system_vpn_selection.dart';
import 'package:hiddify/features/profile/data/profile_data_source.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';

void main() {
  late Directory dir;
  late Db db;
  late ProfileDao dao;
  late SystemVpnSelection selection;
  late int failures;
  late bool settingsReady;
  late String? persisted;
  File record() => File('${dir.path}/system_vpn_selection.json');

  Future<void> check(String? id) async {
    expect(jsonDecode(await record().readAsString()), {'profileId': id});
    if (id != null) expect(persisted, id);
  }

  ProfileEntriesCompanion entry(String id, {bool active = true}) => ProfileEntriesCompanion.insert(
    id: id,
    name: 'Service $id',
    type: ProfileType.remote,
    active: active,
    url: Value('https://example.invalid/sub?private=$id'),
    lastUpdate: DateTime.utc(2026),
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('system-vpn-');
    db = Db(NativeDatabase.memory());
    settingsReady = true;
    failures = 0;
    persisted = null;
    selection = SystemVpnSelection(
      dir,
      prepare: () async {
        await check(null);
        if (!settingsReady) throw StateError('settings failed');
        final active = await dao.watchActiveProfile().first;
        return persisted = active?.id;
      },
      onFailure: () => failures++,
    );
    dao = ProfileDao(db);
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('migration, offline change, inactive refresh and deletion publish the committed ID only', () async {
    await ProfileDao(db).insert(entry('a'));
    await selection.refresh();
    await check('a');
    await selection.changing(() => dao.insert(entry('b', active: false)));
    await check('a');
    await selection.changing(() => dao.edit('b', const ProfileEntriesCompanion(active: Value(true))));
    await check('b');
    await selection.changing(() => dao.edit('a', const ProfileEntriesCompanion(name: Value('Edited'))));
    await check('b');
    await selection.changing(() => dao.deleteById('b', true));
    await check('a');
    await selection.changing(() => dao.deleteById('a', true));
    await check(null);
    expect(failures, 0);
  });

  test(
    'a failed refresh leaves the previous profile inaccessible and does not roll back the committed choice',
    () async {
      await selection.changing(() => dao.insert(entry('a')));
      settingsReady = false;
      await selection.changing(() => dao.insert(entry('b')));
      expect((await dao.watchActiveProfile().first)?.id, 'b');
      await check(null);
      expect(failures, 1);
      settingsReady = true;
      await selection.refresh();
      await check('b');
    },
  );

  test('a failed parse restores the active settings and cannot publish an inactive selection', () async {
    await selection.changing(() => dao.insert(entry('a')));
    await expectLater(
      selection.changing<void>(() async {
        persisted = 'b';
        await check(null);
        throw const FormatException('invalid fixture');
      }),
      throwsFormatException,
    );
    await check('a');
    expect(failures, 0);
  });

  test('an active edit cannot overtake validation of another profile', () async {
    await selection.changing(() => dao.insert(entry('a')));
    final entered = Completer<void>();
    final reply = Completer<void>();
    final validation = selection.changing(() async {
      persisted = 'c';
      entered.complete();
      await reply.future;
    });
    await entered.future;
    final edit = selection.changing(() => dao.insert(entry('b')));
    await check(null);
    expect((await dao.watchActiveProfile().first)?.id, 'a');
    reply.complete();
    await validation;
    await edit;
    await check('b');
    expect(failures, 0);
  });
}
