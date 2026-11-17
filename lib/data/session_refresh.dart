import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The SharedPreferences key supabase_flutter 2.x persists the session under
/// (see `Supabase.initialize` in supabase_flutter's `src/supabase.dart`).
String persistSessionKey(String supabaseUrl) =>
    'sb-${Uri.parse(supabaseUrl).host.split('.').first}-auth-token';

/// True when [stored] holds a different refresh token than [current]. A null
/// [current] (signed out here) never adopts, so a sign-out isn't undone.
bool storedSessionDiffers(Session? current, String? stored) {
  if (current == null || stored == null) return false;
  final storedRefresh = (jsonDecode(stored) as Map)['refresh_token'];
  return storedRefresh is String && storedRefresh != current.refreshToken;
}

/// Adopts the session the Android background worker may have persisted.
///
/// The 15-minute worker runs in its own isolate with its own auth client. If
/// it refreshes the session, the refresh token rotates and the one this
/// isolate holds in memory is revoked, so this isolate's next refresh would
/// fail and sign the user out. supabase_flutter re-reads storage only at
/// start-up and exposes no public way to do it later, so on resume we reload
/// SharedPreferences (its cache is per isolate) and recover the stored session
/// when it differs. Never throws.
Future<void> adoptPersistedSession(String supabaseUrl) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final stored = prefs.getString(persistSessionKey(supabaseUrl));
    final auth = Supabase.instance.client.auth;
    if (!storedSessionDiffers(auth.currentSession, stored)) return;
    await auth.recoverSession(stored!);
  } catch (e) {
    debugPrint('Adopting the persisted session failed: $e');
  }
}
