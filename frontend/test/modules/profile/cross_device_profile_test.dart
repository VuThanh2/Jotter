import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jotter/models/jotter_preferences.dart';
import 'package:jotter/modules/profile/preferences/preferences_api.dart';
import 'package:jotter/modules/profile/preferences/preferences_cubit.dart';
import 'package:jotter/modules/profile/preferences/preferences_store.dart';
import 'package:jotter/modules/profile/shared/me_api.dart';
import 'package:jotter/modules/profile/shared/me_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_api.dart';

/// Another device edits the profile on the server; this device only learns
/// about it through workspace syncs.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Map<String, dynamic> profile(String name, {String? avatar}) => {
    'userId': 'owner',
    'email': 'owner@example.com',
    'displayName': name,
    'isActivated': true,
    'avatarUrl': avatar,
  };

  test(
    'a name and avatar changed on another device show after a sync',
    () async {
      var server = profile('Owner');
      var avatarDownloads = 0;
      final api = fakeApi((request) async {
        if (request.url.path == '/api/me') return jsonResponse(server);
        if (request.url.path.startsWith('/api/users/')) {
          avatarDownloads++;
          return jsonResponse({'ok': true});
        }
        return jsonResponse(null, 404);
      });
      final syncs = StreamController<void>.broadcast();
      var persisted = 0;
      final me = MeCubit(
        MeApi(api),
        onAccountChanged: () => persisted++,
        updates: syncs.stream,
        minRefreshGap: Duration.zero,
      );
      addTearDown(() async {
        await me.close();
        await syncs.close();
        api.dispose();
      });

      await me.refresh();
      expect(me.state.account.displayName, 'Owner');
      expect(persisted, 0, reason: 'nothing changed, nothing to persist');

      server = profile('Renamed on phone', avatar: '/api/users/owner/avatar/a');
      syncs.add(null);
      await pumpEventQueue();
      expect(me.state.account.displayName, 'Renamed on phone');
      expect(me.state.avatar, isNotNull);
      expect(persisted, 1);
      expect(avatarDownloads, 1);

      // The same avatar URL is not downloaded again on every poll.
      syncs.add(null);
      await pumpEventQueue();
      expect(avatarDownloads, 1);

      server = profile('Renamed on phone');
      syncs.add(null);
      await pumpEventQueue();
      expect(me.state.avatar, isNull);
    },
  );

  test('bursts of syncs are throttled', () async {
    var requests = 0;
    final api = fakeApi((request) async {
      requests++;
      return jsonResponse(profile('Owner'));
    });
    final syncs = StreamController<void>.broadcast();
    final me = MeCubit(
      MeApi(api),
      onAccountChanged: () {},
      updates: syncs.stream,
    );
    addTearDown(() async {
      await me.close();
      await syncs.close();
      api.dispose();
    });
    await me.refresh();
    for (var i = 0; i < 5; i++) {
      syncs.add(null);
    }
    await pumpEventQueue();
    expect(requests, 1);
  });

  group('preferences', () {
    Map<String, dynamic> prefs(String theme) => {
      'noteFontSize': 16,
      'defaultNoteColor': '#FFFFFF',
      'themeMode': theme,
      'listViewMode': 'Grid',
    };

    test('a theme changed on another device applies after a sync', () async {
      var server = prefs('Dark');
      final api = fakeApi((request) async {
        if (request.method == 'PUT') {
          server = Map<String, dynamic>.from(jsonDecode(request.body) as Map);
        }
        return jsonResponse(server);
      });
      final syncs = StreamController<void>.broadcast();
      final cubit = PreferencesCubit(
        PreferencesStore(),
        minRefreshGap: Duration.zero,
      );
      addTearDown(() async {
        await cubit.close();
        await syncs.close();
        api.dispose();
      });

      await cubit.bind(PreferencesApi(api), updates: syncs.stream);
      expect(cubit.state.preferences.themeMode, 'Dark');

      server = prefs('Light');
      syncs.add(null);
      await pumpEventQueue();
      expect(cubit.state.preferences.themeMode, 'Light');
    });

    test('an offline change here is pushed, not overwritten', () async {
      var online = true;
      var server = prefs('Dark');
      final api = fakeApi((request) async {
        if (!online) throw Exception('offline');
        if (request.method == 'PUT') {
          server = Map<String, dynamic>.from(jsonDecode(request.body) as Map);
        }
        return jsonResponse(server);
      });
      final syncs = StreamController<void>.broadcast();
      final cubit = PreferencesCubit(
        PreferencesStore(),
        minRefreshGap: Duration.zero,
      );
      addTearDown(() async {
        await cubit.close();
        await syncs.close();
        api.dispose();
      });
      await cubit.bind(PreferencesApi(api), updates: syncs.stream);

      online = false;
      await cubit.update(JotterPreferences.fromJson(prefs('Light')));
      expect(cubit.state.pendingSync, isTrue);

      online = true;
      syncs.add(null);
      await pumpEventQueue();
      expect(cubit.state.preferences.themeMode, 'Light');
      expect(cubit.state.pendingSync, isFalse);
      expect(server['themeMode'], 'Light');
    });
  });
}
