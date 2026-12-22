import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/db/db.dart';
import 'package:hiddify/features/connection/data/system_vpn_selection.dart';
import 'package:hiddify/features/profile/data/profile_data_mapper.dart';
import 'package:hiddify/features/profile/data/profile_data_source.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/data/profile_path_resolver.dart';
import 'package:hiddify/features/profile/data/profile_repository.dart';
import 'package:hiddify/features/profile/model/duplicate_profile_choice.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/model/profile_failure.dart';
import 'package:hiddify/features/profile/model/profile_sort_enum.dart';
import 'package:hiddify/features/profile/model/received_subscription.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service.dart';

/// Writes the temp file inside the task, like the real download does.
class _FakeParser implements ProfileParser {
  String input = body;
  ProfileEntriesCompanion metadata = const ProfileEntriesCompanion();

  /// What the server sends, and its headers.
  static const body = '<html><body>Sign in</body></html>';
  static const headers = {
    'content-type': 'text/html',
    'set-cookie': ['a=1', 'b=2'],
  };

  TaskEither<ProfileFailure, ProfileEntriesCompanion> _download(String tempFilePath, ReceivedCallback? onReceived) =>
      TaskEither(() async {
        await File(tempFilePath).writeAsString(input);
        onReceived?.call(ReceivedSubscription(body: utf8.encode(input), headers: headers));
        return right(metadata);
      });

  @override
  TaskEither<ProfileFailure, ProfileEntriesCompanion> addLocal({
    required String id,
    required String content,
    required String tempFilePath,
    required UserOverride? userOverride,
  }) => TaskEither.right(const ProfileEntriesCompanion());

  @override
  TaskEither<ProfileFailure, ProfileEntriesCompanion> addRemote({
    required String id,
    required String url,
    required String tempFilePath,
    required UserOverride? userOverride,
    CancelToken? cancelToken,
    DownloadRetryCallback? onRetry,
    ReceivedCallback? onReceived,
  }) => _download(tempFilePath, onReceived);

  @override
  TaskEither<ProfileFailure, ProfileEntriesCompanion> updateRemote({
    required RemoteProfileEntity rp,
    required String tempFilePath,
    CancelToken? cancelToken,
    DownloadRetryCallback? onRetry,
    ReceivedCallback? onReceived,
  }) => _download(tempFilePath, onReceived);

  @override
  Either<ProfileFailure, ProfileEntriesCompanion> offlineUpdate({
    required ProfileEntity profile,
    required String tempFilePath,
  }) => right(metadata);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDataSource implements ProfileDataSource {
  _FakeDataSource([this.entry, this.entries = const []]);

  final ProfileEntry? entry;
  final List<ProfileEntry> entries;

  @override
  Stream<List<ProfileEntry>> watchAll({required ProfilesSort sort, required SortMode sortMode}) =>
      Stream.value(entries);

  @override
  Future<ProfileEntry?> getById(String id) async => entry?.id == id ? entry : null;

  // the link itself, as the DAO finds it
  @override
  Future<ProfileEntry?> getByUrl(String url) async => entry?.url?.toLowerCase() == url.toLowerCase() ? entry : null;

  /// The profiles a new add inserted, in order.
  final inserts = <ProfileEntriesCompanion>[];

  @override
  Future<void> insert(ProfileEntriesCompanion entry) async => inserts.add(entry);

  /// The edits made, in order.
  final edits = <(String, ProfileEntriesCompanion)>[];

  Future<void> Function()? onEdit;
  @override
  Future<void> edit(String id, ProfileEntriesCompanion entry) async {
    await onEdit?.call();
    edits.add((id, entry));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedCore implements HiddifyCoreService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedOptions implements ConfigOptionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Stands in for the core check: it records whether the temp file still exists when the config is validated.
class _Repo extends ProfileRepositoryImpl {
  _Repo(
    ProfileDataSource dataSource,
    ProfilePathResolver paths, {
    this.valid = true,
    SystemVpnSelection? selection,
    ProfileParser? parser,
  }) : super(
         systemVpn: selection,
         profileDataSource: dataSource,
         profilePathResolver: paths,
         singbox: _UnusedCore(),
         configOptionRepository: _UnusedOptions(),
         profileParser: parser ?? _FakeParser(),
       );

  final bool valid;
  bool? tempFileSeen;

  /// What the core writes at the config path when the profile is valid.
  String converted = '{}';
  Future<void> Function(File input, File staged)? afterValidation;

  @override
  TaskEither<ProfileFailure, Unit> validateConfig(String path, String tempPath, String? profileOverride, bool debug) =>
      TaskEither(() async {
        tempFileSeen = File(tempPath).existsSync();
        if (!valid) return left(const ProfileFailure.invalidConfig());
        // as the core does: the converted config at the path it is given
        await File(path).writeAsString(converted);
        await afterValidation?.call(File(tempPath), File(path));
        return right(unit);
      });
}

void main() {
  late Directory root;
  late ProfilePathResolver paths;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('hiddify_profile_test');
    paths = ProfilePathResolver(root);
    await paths.directory.create();
  });

  tearDown(() => root.delete(recursive: true));

  /// Temporary inputs and outputs left in the configs folder.
  List<String> leftTempFiles() =>
      paths.directory.listSync().map((f) => f.path).where((path) => path.endsWith('.tmp.json')).toList();

  final remoteEntry = ProfileEntry(
    id: 'remote-id',
    type: ProfileType.remote,
    active: true,
    name: 'remote',
    url: 'https://example.com/sub',
    lastUpdate: DateTime(2026),
    pinned: false,
  );

  for (final failCommit in [false, true]) {
    test('iOS withdraws the system start across config replacement and row commit, failure=$failCommit', () async {
      final config = paths.file(remoteEntry.id);
      await config.writeAsString('old');
      final record = File('${root.path}/system_vpn_selection.json');
      final source = _FakeDataSource(remoteEntry);
      final selection = SystemVpnSelection(
        root,
        prepare: () async => remoteEntry.id,
        onFailure: () => fail('prepare failed'),
      );
      await selection.refresh();
      Object? observed;
      String? contents;
      source.onEdit = () async {
        observed = jsonDecode(await record.readAsString());
        contents = await config.readAsString();
        if (failCommit) throw StateError('database unavailable');
      };
      final repo = _Repo(source, paths, selection: selection)..converted = 'new';
      final result = await repo.upsertRemote('https://example.com/sub').run();
      expect(result.isLeft(), failCommit);
      expect(observed, {'profileId': null});
      expect(contents, 'new');
      expect(await config.readAsString(), failCommit ? 'old' : 'new');
      expect(jsonDecode(await record.readAsString()), {'profileId': remoteEntry.id});
      expect(leftTempFiles(), isEmpty);
    });
  }

  for (final (first, second) in [('remote', 'remote'), ('remote', 'offline'), ('offline', 'offline')]) {
    test('overlapping $first and $second updates publish matching config and settings for one ID', () async {
      final config = paths.file(remoteEntry.id);
      await config.writeAsString('{}');
      final source = _FakeDataSource(remoteEntry);
      final published = <(String, int)>[];
      final selection = SystemVpnSelection(
        root,
        prepare: () async {
          final settings = ProfileParser.profileOverrideHelper(profile: source.edits.last.$2);
          published.add((await config.readAsString(), (jsonDecode(settings) as Map)['keep-top'] as int));
          return remoteEntry.id;
        },
        onFailure: () => fail('settings preparation failed'),
      );
      final parser = _FakeParser();
      final repo = _Repo(source, paths, selection: selection, parser: parser);
      final ready = [Completer<(File, File)>(), Completer<(File, File)>()];
      final resume = [Completer<void>(), Completer<void>()];
      var index = 0;
      repo.afterValidation = (input, staged) {
        final n = index++;
        ready[n].complete((input, staged));
        return resume[n].future;
      };
      Future<Either<ProfileFailure, Unit>> update(String method, int version) {
        parser.input = 'input $version';
        parser.metadata = ProfileEntriesCompanion(populatedHeaders: Value('{"keep-top":"$version"}'));
        repo.converted = '{"version":$version}';
        return method == 'remote'
            ? repo.upsertRemote(remoteEntry.url!, profileId: remoteEntry.id).run()
            : repo.offlineUpdate(remoteEntry.toEntity(), parser.input).run();
      }

      // Both conversions finish before either rename. Let the first operation clean
      // up while the second still needs both of its files.
      final a = update(first, 1);
      final (inputA, stagedA) = await ready[0].future;
      final b = update(second, 2);
      final (inputB, stagedB) = await ready[1].future;
      resume[0].complete();
      final resultA = await a;
      final survivingInput = inputB.existsSync() ? inputB.readAsStringSync() : null;
      final survivingOutput = stagedB.existsSync() ? stagedB.readAsStringSync() : null;
      resume[1].complete();
      final resultB = await b;

      expect(published, [('{"version":1}', 1), ('{"version":2}', 2)]);
      expect(resultA.isRight(), isTrue);
      expect(resultB.isRight(), isTrue);
      expect(inputA.path, isNot(inputB.path));
      expect(stagedA.path, isNot(stagedB.path));
      expect(survivingInput, 'input 2');
      expect(survivingOutput, '{"version":2}');
      expect(await config.readAsString(), '{"version":2}');
      expect(jsonDecode(await File('${root.path}/system_vpn_selection.json').readAsString()), {
        'profileId': remoteEntry.id,
      });
      expect(leftTempFiles(), isEmpty);
    });
  }

  test('without system VPN a failed row edit rolls back and releases the next update', () async {
    final config = paths.file(remoteEntry.id);
    await config.writeAsString('old');
    final source = _FakeDataSource(remoteEntry);
    final repo = _Repo(source, paths)..converted = 'first';
    source.onEdit = () async => throw StateError('database unavailable');
    final failure = await repo.offlineUpdate(remoteEntry.toEntity(), 'first').run();
    expect(failure.isLeft(), isTrue);
    expect(await config.readAsString(), 'old');
    expect(source.edits, isEmpty);

    source.onEdit = null;
    repo.converted = 'second';
    final success = await repo.upsertRemote(remoteEntry.url!).run();
    expect(success.isRight(), isTrue);
    expect(await config.readAsString(), 'second');
    expect(source.edits.single.$1, remoteEntry.id);
    expect(leftTempFiles(), isEmpty);
  });

  group("temp file is deleted after the task", () {
    test("upsertRemote adds a profile", () async {
      final repo = _Repo(_FakeDataSource(), paths);
      final result = await repo.upsertRemote('https://example.com/sub').run();
      expect(result.isRight(), true);
      expect(repo.tempFileSeen, true);
      expect(leftTempFiles(), isEmpty);
    });

    test("upsertRemote fails to add a profile", () async {
      final repo = _Repo(_FakeDataSource(), paths, valid: false);
      final result = await repo.upsertRemote('https://example.com/sub').run();
      expect(result.isLeft(), true);
      expect(repo.tempFileSeen, true);
      expect(leftTempFiles(), isEmpty);
    });

    test("upsertRemote updates a profile", () async {
      final repo = _Repo(_FakeDataSource(remoteEntry), paths);
      final result = await repo.upsertRemote('https://example.com/sub').run();
      expect(result.isRight(), true);
      expect(repo.tempFileSeen, true);
      expect(leftTempFiles(), isEmpty);
    });

    test("an update carries the OpenVPN credentials into the new config before it is stored", () async {
      final stored = paths.file(remoteEntry.id);
      await stored.writeAsString('{"endpoints":[{"type":"openvpn-client","tag":"vpn","username":"u","password":"p"}]}');
      final repo = _Repo(_FakeDataSource(remoteEntry), paths)
        ..converted = '{"endpoints":[{"type":"openvpn-client","tag":"vpn"}]}';
      final result = await repo.upsertRemote('https://example.com/sub').run();
      expect(result.isRight(), true);
      final endpoint = ((jsonDecode(await stored.readAsString()) as Map)['endpoints'] as List).single as Map;
      expect(endpoint['username'], 'u');
      expect(endpoint['password'], 'p');
      expect(leftTempFiles(), isEmpty, reason: "the staged config took the stored one's place");
    });

    test("a failed update leaves the stored config as it was", () async {
      final stored = paths.file(remoteEntry.id);
      await stored.writeAsString('{"outbounds":[]}');
      final result = await _Repo(
        _FakeDataSource(remoteEntry),
        paths,
        valid: false,
      ).upsertRemote('https://example.com/sub').run();
      expect(result.isLeft(), true);
      expect(await stored.readAsString(), '{"outbounds":[]}');
      expect(leftTempFiles(), isEmpty);
    });

    test("offlineUpdate updates a profile", () async {
      final repo = _Repo(_FakeDataSource(remoteEntry), paths);
      final result = await repo.offlineUpdate(remoteEntry.toEntity(), '{}').run();
      expect(result.isRight(), true);
      expect(repo.tempFileSeen, true);
      expect(leftTempFiles(), isEmpty);
    });
  });

  group("adding a profile that is already there", () {
    /// Whether [source] was told to make [id] the active profile.
    bool activated(_FakeDataSource source, String id) =>
        source.edits.any((edit) => edit.$1 == id && edit.$2.active == const Value(true));

    test("selects it", () async {
      final source = _FakeDataSource(remoteEntry.copyWith(active: false));
      final result = await _Repo(source, paths).upsertRemote(remoteEntry.url!, activate: true).run();
      expect(result.isRight(), true);
      expect(activated(source, remoteEntry.id), true);
    });

    test("selects it even when its update fails", () async {
      final source = _FakeDataSource(remoteEntry.copyWith(active: false));
      final result = await _Repo(source, paths, valid: false).upsertRemote(remoteEntry.url!, activate: true).run();
      expect(result.isLeft(), true);
      expect(activated(source, remoteEntry.id), true);
    });

    test("an update does not select it", () async {
      final source = _FakeDataSource(remoteEntry.copyWith(active: false));
      await _Repo(source, paths).upsertRemote(remoteEntry.url!).run();
      expect(activated(source, remoteEntry.id), false);
    });

    test("the active one is left as it is", () async {
      final source = _FakeDataSource(remoteEntry.copyWith(active: true));
      await _Repo(source, paths).upsertRemote(remoteEntry.url!, activate: true).run();
      expect(activated(source, remoteEntry.id), false);
    });

    /// Answers [choice] and counts the questions.
    DuplicateProfileCallback answer(DuplicateProfileChoice? choice, List<ProfileEntity> asked) => (existing) async {
      asked.add(existing);
      return choice;
    };

    test("asks, and uses the existing one by default (#2865)", () async {
      final source = _FakeDataSource(remoteEntry.copyWith(active: false));
      final asked = <ProfileEntity>[];
      final result = await _Repo(source, paths)
          .upsertRemote(
            remoteEntry.url!,
            activate: true,
            onDuplicate: answer(DuplicateProfileChoice.useExisting, asked),
          )
          .run();
      expect(result.isRight(), true);
      expect(asked.map((p) => p.id), [remoteEntry.id]);
      expect(activated(source, remoteEntry.id), true);
      expect(source.inserts, isEmpty);
    });

    test("adds a copy, a new profile, when the user asks for one", () async {
      final source = _FakeDataSource(remoteEntry);
      final asked = <ProfileEntity>[];
      final result = await _Repo(source, paths)
          .upsertRemote(remoteEntry.url!, activate: true, onDuplicate: answer(DuplicateProfileChoice.addCopy, asked))
          .run();
      expect(result.isRight(), true);
      expect(asked, hasLength(1));
      expect(source.inserts, hasLength(1));
      expect(source.edits, isEmpty);
    });

    test("adds nothing and changes nothing when the user cancels", () async {
      final source = _FakeDataSource(remoteEntry.copyWith(active: false));
      final result = await _Repo(
        source,
        paths,
      ).upsertRemote(remoteEntry.url!, activate: true, onDuplicate: answer(null, [])).run();
      expect(result.getLeft().toNullable(), isA<ProfileCancelByUserFailure>());
      expect(source.inserts, isEmpty);
      expect(source.edits, isEmpty);
    });

    // the second download of _withBasicAuth: the link with the credentials is not a profile, the one it
    // replaces is; the copy the user chose must not update that one
    test("a copy stays a copy on the download with the server's credentials", () async {
      final source = _FakeDataSource(remoteEntry);
      final result = await _Repo(source, paths)
          .upsertRemote(
            'https://user:pass@example.com/sub',
            replaces: remoteEntry.url,
            activate: true,
            onDuplicate: answer(DuplicateProfileChoice.addCopy, []),
          )
          .run();
      expect(result.isRight(), true);
      expect(source.inserts, hasLength(1));
      expect(source.edits, isEmpty);
    });

    test("a link that only contains another profile's is not that profile", () async {
      final source = _FakeDataSource(remoteEntry.copyWith(url: const Value('https://example.com/sub?user=2')));
      final asked = <ProfileEntity>[];
      final result = await _Repo(source, paths)
          .upsertRemote(
            remoteEntry.url!,
            activate: true,
            onDuplicate: answer(DuplicateProfileChoice.useExisting, asked),
          )
          .run();
      expect(result.isRight(), true);
      expect(asked, isEmpty);
      expect(source.inserts, hasLength(1));
    });

    test("a new profile does not ask", () async {
      final source = _FakeDataSource();
      final asked = <ProfileEntity>[];
      final result = await _Repo(source, paths)
          .upsertRemote(
            'https://example.com/sub',
            activate: true,
            onDuplicate: answer(DuplicateProfileChoice.useExisting, asked),
          )
          .run();
      expect(result.isRight(), true);
      expect(asked, isEmpty);
      expect(source.inserts, hasLength(1));
    });
  });

  group("updating a profile by its id", () {
    test("updates that profile and does not ask", () async {
      final source = _FakeDataSource(remoteEntry);
      final asked = <ProfileEntity>[];
      final result = await _Repo(source, paths)
          .upsertRemote(
            remoteEntry.url!,
            profileId: remoteEntry.id,
            onDuplicate: (existing) async {
              asked.add(existing);
              return DuplicateProfileChoice.addCopy;
            },
          )
          .run();
      expect(result.isRight(), true);
      expect(asked, isEmpty);
      expect(source.inserts, isEmpty);
      expect(source.edits.map((edit) => edit.$1), [remoteEntry.id]);
    });

    test("keeps the link with the credentials once the update succeeds", () async {
      final source = _FakeDataSource(remoteEntry);
      const withCredentials = 'https://user:pass@example.com/sub';
      final result = await _Repo(source, paths).upsertRemote(withCredentials, profileId: remoteEntry.id).run();
      expect(result.isRight(), true);
      expect(source.inserts, isEmpty);
      expect(source.edits.map((edit) => edit.$2.url), contains(const Value(withCredentials)));
    });

    test("keeps its link when the update fails", () async {
      final source = _FakeDataSource(remoteEntry);
      final result = await _Repo(
        source,
        paths,
        valid: false,
      ).upsertRemote('https://user:pass@example.com/sub', profileId: remoteEntry.id).run();
      expect(result.isLeft(), true);
      expect(source.edits.where((edit) => edit.$2.url.present), isEmpty);
    });

    test("a profile removed since is not added again", () async {
      final source = _FakeDataSource();
      final result = await _Repo(source, paths).upsertRemote(remoteEntry.url!, profileId: remoteEntry.id).run();
      expect(result.getLeft().toNullable(), isA<ProfileNotFoundFailure>());
      expect(source.inserts, isEmpty);
    });
  });

  // hiddify-app#2689: a profile the core can not read showed only the core's words; the user sees
  // what was received, its headers and its content, in the failure's details
  group("a profile that can not be read carries what was received", () {
    ReceivedSubscription? receivedOf(Either<ProfileFailure, Object?> result) => switch (result.getLeft().toNullable()) {
      ProfileInvalidConfigFailure(:final received) => received,
      _ => null,
    };

    test("added from a link: the body and the headers", () async {
      final result = await _Repo(_FakeDataSource(), paths, valid: false).upsertRemote('https://example.com/sub').run();
      final received = receivedOf(result)!;
      expect(received.text, _FakeParser.body);
      expect(received.kind, ReceivedKind.html);
      expect(received.headerLines, 'content-type: text/html\nset-cookie: a=1\nset-cookie: b=2');
    });

    test("updated from its link", () async {
      final result = await _Repo(
        _FakeDataSource(remoteEntry),
        paths,
        valid: false,
      ).upsertRemote(remoteEntry.url!).run();
      expect(receivedOf(result)?.text, _FakeParser.body);
    });

    test("pasted: the content, no headers", () async {
      final result = await _Repo(_FakeDataSource(), paths, valid: false).addLocal('happ://crypt/abc').run();
      final received = receivedOf(result)!;
      expect(received.text, 'happ://crypt/abc');
      expect(received.headers, isEmpty);
    });

    test("is not in the failure's text, which goes to the logs", () async {
      final result = await _Repo(_FakeDataSource(), paths, valid: false).upsertRemote('https://example.com/sub').run();
      expect(result.getLeft().toNullable().toString(), isNot(contains('Sign in')));
    });
  });

  // hiddify-app#2422: one profile saved with data this version can not read failed the whole list
  test("watchAll lists the profiles saved with data that can not be read", () async {
    final entries = [
      remoteEntry,
      remoteEntry.copyWith(id: 'null-headers', populatedHeaders: const Value('null')),
      remoteEntry.copyWith(id: 'bad-headers', populatedHeaders: const Value('{not json')),
      remoteEntry.copyWith(id: 'bad-choices', userOverride: const Value('{not json')),
      remoteEntry.copyWith(id: 'no-url', url: const Value(null)),
    ];
    final repo = _Repo(_FakeDataSource(null, entries), paths);
    final result = await repo.watchAll().first;
    expect(result.getOrElse((f) => throw f).map((p) => p.id), entries.map((e) => e.id));
  });
}
