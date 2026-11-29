import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jotter/models/jotter_preferences.dart';
import 'package:jotter/modules/profile/preferences/preferences_api.dart';
import 'package:jotter/modules/profile/preferences/preferences_state.dart';
import 'package:jotter/modules/profile/preferences/preferences_store.dart';

/// Lives for the whole app because the theme sits above the router.
class PreferencesCubit extends Cubit<PreferencesState> {
  PreferencesCubit(
    this._store, {
    this.minRefreshGap = const Duration(seconds: 10),
  }) : super(const PreferencesState());

  final PreferencesStore _store;

  /// Syncs can come in bursts while a shared note is being edited live.
  final Duration minRefreshGap;

  PreferencesApi? _api;
  StreamSubscription<void>? _updates;
  DateTime? _lastRefresh;
  bool _refreshing = false;

  /// [updates] fires after each workspace sync, so a change made on another
  /// device shows up here without signing in again.
  Future<void> bind(PreferencesApi? api, {Stream<void>? updates}) async {
    _api = api;
    await _updates?.cancel();
    _updates = null;
    _lastRefresh = null;
    if (api == null) {
      emit(const PreferencesState());
      return;
    }
    _updates = updates?.listen((_) => unawaited(_refresh(api)));
    final cached = await _store.read(api.accountId);
    if (cached != null && identical(api, _api)) {
      emit(
        PreferencesState(
          preferences: cached.preferences,
          pendingSync: cached.pending,
        ),
      );
    }
    _lastRefresh = DateTime.now();
    if (cached?.pending ?? false) {
      await _push(cached!.preferences);
    } else {
      await _pull();
    }
  }

  /// Applies immediately; the server copy follows when it can be reached.
  Future<void> update(JotterPreferences preferences) async {
    final api = _api;
    emit(PreferencesState(preferences: preferences, pendingSync: true));
    if (api == null) return;
    await _store.write(api.accountId, preferences, pending: true);
    await _push(preferences);
  }

  Future<void> _refresh(PreferencesApi api) async {
    final last = _lastRefresh;
    if (_refreshing ||
        !identical(api, _api) ||
        (last != null && DateTime.now().difference(last) < minRefreshGap)) {
      return;
    }
    _refreshing = true;
    _lastRefresh = DateTime.now();
    try {
      // A change made offline here is sent first so it is not overwritten.
      if (state.pendingSync) {
        await _push(state.preferences);
      } else {
        await _pull();
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _pull() async {
    final api = _api;
    if (api == null) return;
    final before = state.preferences;
    try {
      final remote = await api.fetch();
      if (!identical(api, _api) || isClosed) return;
      // A local change made while this request ran must win.
      if (!identical(state.preferences, before)) return;
      emit(PreferencesState(preferences: remote));
      await _store.write(api.accountId, remote, pending: false);
    } catch (_) {
      // Offline: the cached preferences stay in effect.
    }
  }

  Future<void> _push(JotterPreferences preferences) async {
    final api = _api;
    if (api == null) return;
    try {
      final saved = await api.save(preferences);
      if (!identical(api, _api) || isClosed) return;
      // A newer local change made while this request ran must win.
      if (!identical(state.preferences, preferences)) return;
      emit(PreferencesState(preferences: saved));
      await _store.write(api.accountId, saved, pending: false);
    } catch (_) {
      // Stays pending and is retried on the next sync or start.
    }
  }

  @override
  Future<void> close() async {
    await _updates?.cancel();
    return super.close();
  }
}
