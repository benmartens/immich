import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/config/app_config.dart';
import 'package:immich_mobile/domain/models/config/timeline_config.dart';
import 'package:immich_mobile/domain/models/timeline.model.dart';
import 'package:immich_mobile/domain/models/user.model.dart';
import 'package:immich_mobile/domain/services/timeline.service.dart';
import 'package:immich_mobile/providers/infrastructure/settings.provider.dart';
import 'package:immich_mobile/providers/infrastructure/timeline.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:mocktail/mocktail.dart';

import '../../service.mocks.dart';

class _RecordingTimelineFactory implements TimelineFactory {
  RecentDeviceTimeline? recentDevicePhotos;

  @override
  TimelineService main(List<String> users, {RecentDeviceTimeline? recentDevicePhotos}) {
    this.recentDevicePhotos = recentDevicePhotos;
    return TimelineService((
      assetSource: (_, _) async => [],
      bucketSource: () => Stream.value(const []),
      origin: TimelineOrigin.main,
    ));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a recent-device cutoff recheck keeps the timeline until the effective cutoff changes', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final userService = MockUserService();
    when(
      () => userService.tryGetMyUser(),
    ).thenReturn(UserDto(id: 'user', email: 'user@example.com', name: 'User', profileChangedAt: DateTime(2025)));
    when(() => userService.watchMyUser()).thenAnswer((_) => const Stream.empty());

    final cutoffs = StreamController<int?>.broadcast();
    addTearDown(cutoffs.close);
    final factory = _RecordingTimelineFactory();
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(timeline: TimelineConfig(recentDevicePhotos: true, recentDeviceAlbumIds: ['camera'])),
        ),
        currentUserProvider.overrideWith((_) => CurrentUserProvider(userService)),
        recentDeviceCutoffProvider.overrideWith((_) => cutoffs.stream),
        timelineFactoryProvider.overrideWithValue(factory),
        timelineUsersProvider.overrideWith((_) => Stream.value(const ['user'])),
      ],
    );
    addTearDown(container.dispose);
    await container.read(timelineUsersProvider.future);
    final timeline = container.listen(timelineServiceProvider, (_, _) {});
    cutoffs.add(null);
    await container.read(recentDeviceCutoffProvider.future);
    final original = timeline.read();
    expect(factory.recentDevicePhotos?.albumIds, ['camera']);

    container.invalidate(recentDeviceCutoffProvider);
    await container.pump();
    expect(timeline.read(), same(original));

    cutoffs.add(null);
    await container.pump();
    expect(timeline.read(), same(original));

    cutoffs.add(120);
    await container.pump();
    expect(timeline.read(), isNot(same(original)));
    expect(factory.recentDevicePhotos?.cutoffSeconds, 120);
  });
}
