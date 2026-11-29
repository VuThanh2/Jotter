import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jotter/models/jotter_account.dart';
import 'package:jotter/modules/profile/shared/me_api.dart';
import 'package:jotter/modules/profile/shared/me_state.dart';

/// The signed-in user for the whole session.
class MeCubit extends Cubit<MeState> {
  MeCubit(
    this._api, {
    required this.onAccountChanged,
    Stream<void>? updates,
    this.minRefreshGap = const Duration(seconds: 10),
  }) : super(MeState(account: _api.cachedAccount)) {
    // The server has no realtime signal for profile edits, so another device's
    // change is picked up on the next workspace sync.
    _updates = updates?.listen((_) => unawaited(refresh(throttled: true)));
  }

  final MeApi _api;

  /// Lets the session persist account changes for the next app start.
  final void Function() onAccountChanged;

  /// Syncs can come in bursts while a shared note is being edited live.
  final Duration minRefreshGap;

  StreamSubscription<void>? _updates;
  Future<void>? _refreshing;
  DateTime? _lastRefresh;

  Future<void> refresh({bool throttled = false}) {
    final last = _lastRefresh;
    if (throttled &&
        last != null &&
        DateTime.now().difference(last) < minRefreshGap) {
      return Future.value();
    }
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    _lastRefresh = DateTime.now();
    try {
      final previous = state.account;
      final account = await _api.fetchProfile();
      if (isClosed) return;
      final changed = !_sameAccount(previous, account);
      emit(state.copyWith(account: account));
      if (changed) onAccountChanged();
      // The URL names the stored file, so an unchanged URL means the bytes we
      // already hold are current.
      if (state.avatar != null && previous.avatarUrl == account.avatarUrl) {
        return;
      }
      final avatar = await _api.fetchAvatar();
      if (!isClosed && state.account.avatarUrl == account.avatarUrl) {
        emit(state.copyWith(avatar: avatar, clearAvatar: avatar == null));
      }
    } catch (_) {
      // Offline: keep the cached account.
    }
  }

  static bool _sameAccount(JotterAccount a, JotterAccount b) =>
      a.displayName == b.displayName &&
      a.email == b.email &&
      a.isActivated == b.isActivated &&
      a.avatarUrl == b.avatarUrl;

  void accountUpdated(JotterAccount account) {
    emit(state.copyWith(account: account));
    onAccountChanged();
  }

  void avatarUpdated(JotterAccount account, Uint8List? avatar) {
    emit(
      state.copyWith(
        account: account,
        avatar: avatar,
        clearAvatar: avatar == null,
      ),
    );
    onAccountChanged();
  }

  @override
  Future<void> close() async {
    await _updates?.cancel();
    return super.close();
  }
}
