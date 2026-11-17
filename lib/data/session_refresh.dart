import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Why this file exists
//
// Android's 15-minute worker runs in its own isolate with its own auth
// client. When it refreshes the session the refresh token rotates, and the
// token the main isolate still holds in memory is revoked. If the main isolate
// then refreshes with that stale token, GoTrue may revoke the whole token
// family and sign the user out everywhere.
//
// supabase_flutter's lifecycle observer calls startAutoRefresh() on resume,
// whose first tick runs after a zero delay, before we could re-read storage.
// So token refresh is under our control instead (autoRefreshToken: false) and
// the order is always: adopt the persisted session, then start auto refresh.
//
// With autoRefreshToken off, gotrue's recoverSession() signs out locally when
// the stored session is expired, and supabase_flutter calls it at start-up. So
// the storage below hides an expired stored session from that start-up path,
// and [adoptPersistedSession] restores it with setInitialSession() instead; the
// next refresh tick, or the next request (which refreshes an expired session on
// demand), then refreshes it.

/// The SharedPreferences key supabase_flutter 2.x persists the session under
/// (see `Supabase.initialize` in supabase_flutter's `src/supabase.dart`).
String persistSessionKey(String supabaseUrl) =>
    'sb-${Uri.parse(supabaseUrl).host.split('.').first}-auth-token';

/// Auth options for every isolate: refresh is started by us (see above).
FlutterAuthClientOptions myuseAuthOptions(String supabaseUrl) =>
    FlutterAuthClientOptions(
      autoRefreshToken: false,
      localStorage: StartupSessionStorage(supabaseUrl),
    );

/// True when the stored session JSON is missing data or expired (with
/// gotrue's margin).
bool storedSessionExpired(String stored) =>
    _parseSession(stored)?.isExpired ?? true;

Session? _parseSession(String stored) {
  try {
    return Session.fromJson(jsonDecode(stored) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

/// supabase_flutter's own storage, except that an expired stored session is
/// hidden from its start-up restore (which would sign out with
/// autoRefreshToken off). Persisting and removing are unchanged.
class StartupSessionStorage extends SharedPreferencesLocalStorage {
  StartupSessionStorage(String supabaseUrl)
    : super(persistSessionKey: persistSessionKey(supabaseUrl));

  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;

  @override
  Future<String?> accessToken() async {
    final stored = await super.accessToken();
    if (stored == null || storedSessionExpired(stored)) return null;
    return stored;
  }
}

/// True when [stored] holds a different refresh token than [current]. A null
/// [current] (signed out here) never adopts, so a sign-out isn't undone.
bool storedSessionDiffers(Session? current, String? stored) {
  if (current == null || stored == null) return false;
  final storedRefresh = (jsonDecode(stored) as Map)['refresh_token'];
  return storedRefresh is String && storedRefresh != current.refreshToken;
}

/// Makes the persisted session this isolate's current one when it differs
/// from the in-memory one. At start-up ([atStartup]) it also adopts when there
/// is no in-memory session, which restores an expired session that
/// [StartupSessionStorage] hid. Uses setInitialSession (no expiry check, no
/// network), never recoverSession. Never throws.
Future<void> adoptPersistedSession(
  String supabaseUrl, {
  bool atStartup = false,
}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final stored = prefs.getString(persistSessionKey(supabaseUrl));
    // setInitialSession signs out on unparseable data, so check first.
    if (stored == null || _parseSession(stored) == null) return;
    final auth = Supabase.instance.client.auth;
    final current = auth.currentSession;
    final adopt = current == null
        ? atStartup
        : storedSessionDiffers(current, stored);
    if (!adopt) return;
    await auth.setInitialSession(stored);
  } catch (e) {
    debugPrint('Adopting the persisted session failed: $e');
  }
}

/// The Android resume order: adopt what the worker may have persisted, then
/// start auto refresh (so it can't spend a stale token), then sync.
Future<void> resumeInOrder({
  required Future<void> Function() adopt,
  required void Function() startAutoRefresh,
  required Future<void> Function() sync,
}) async {
  await adopt();
  startAutoRefresh();
  await sync();
}
