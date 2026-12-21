import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/data/profile_repository.dart';
import 'package:hiddify/features/profile/model/download_problem.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/model/profile_failure.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _RecordingRepository implements ProfileRepository {
  final updates = <({String url, String? profileId, bool activate})>[];
  final activations = <String>[];
  ProfileFailure? failure;

  @override
  TaskEither<ProfileFailure, Unit> upsertRemote(
    String url, {
    String? replaces,
    UserOverride? userOverride,
    CancelToken? cancelToken,
    bool activate = false,
    String? profileId,
    DuplicateProfileCallback? onDuplicate,
    DownloadRetryCallback? onRetry,
  }) => TaskEither(() async {
    updates.add((url: url, profileId: profileId, activate: activate));
    final error = failure;
    return error == null ? right(unit) : left(error);
  });

  @override
  TaskEither<ProfileFailure, Unit> setAsActive(String id) {
    activations.add(id);
    return TaskEither.right(unit);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FixedActiveProfile extends ActiveProfile {
  _FixedActiveProfile(this.profile);

  final ProfileEntity profile;

  @override
  Stream<ProfileEntity?> build() => Stream.value(profile);
}

class _RecordingConnection extends ConnectionNotifier {
  final reconnects = <ProfileEntity?>[];

  @override
  Stream<ConnectionStatus> build() => Stream.value(const Connected());

  @override
  Future<void> reconnect(ProfileEntity? profile) async {
    reconnects.add(profile);
  }
}

class _SilentHaptics extends HapticService {
  @override
  bool build() => false;
}

void main() {
  test('refreshing service B sends only its URL and ID and leaves active service A connected', () async {
    final a = RemoteProfileEntity(
      id: 'a',
      active: true,
      name: 'Same name',
      url: 'https://a.example.com/subscription',
      lastUpdate: DateTime(2026, 12, 21),
    );
    final b = a.copyWith(id: 'b', active: false, url: 'https://b.example.com/subscription');
    final repo = _RecordingRepository();
    final connection = _RecordingConnection();
    final container = ProviderContainer(
      overrides: [
        profileRepositoryProvider.overrideWith((ref) => repo),
        activeProfileProvider.overrideWith(() => _FixedActiveProfile(a)),
        connectionNotifierProvider.overrideWith(() => connection),
        hapticServiceProvider.overrideWith(_SilentHaptics.new),
      ],
    );
    addTearDown(container.dispose);
    // Mirror the mounted Home view so the auto-disposed streams stay subscribed.
    container.listen(activeProfileProvider, (_, _) {});
    container.listen(connectionNotifierProvider, (_, _) {});
    await container.read(profileRepositoryProvider.future);
    expect(await container.read(activeProfileProvider.future), a);
    expect(await container.read(connectionNotifierProvider.future), const Connected());

    final provider = updateProfileNotifierProvider(b.id);
    container.listen(provider, (_, _) {});
    final updater = container.read(provider.notifier);
    await updater.updateProfile(b, reportResult: false);
    expect(container.read(provider).value, unit);

    const failure = ProfileFailure.download(DownloadProblem.timeout);
    repo.failure = failure;
    await updater.updateProfile(b, reportResult: false);
    expect(container.read(provider).error, failure);

    final expectedUpdate = (url: b.url, profileId: b.id, activate: false);
    expect(repo.updates, [expectedUpdate, expectedUpdate]);
    expect(repo.activations, isEmpty);
    expect(connection.reconnects, isEmpty);
    expect(await container.read(activeProfileProvider.future), a);
    expect(await container.read(connectionNotifierProvider.future), const Connected());
  });
}
