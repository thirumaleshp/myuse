import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'device_identity.dart';

/// A short, user-facing reason for a failed sync, e.g. for
/// "Sync failed: no network — showing last data". Unknown errors fall back to
/// the exception's type name.
String syncFailureReason(Object e) {
  var error = e;
  // Riverpod wraps an error a provider rethrew from another provider.
  while (error is ProviderException) {
    error = error.exception;
  }
  if (error is SocketException ||
      error is TimeoutException ||
      error is HttpException ||
      error is HandshakeException ||
      error is AuthRetryableFetchException) {
    return 'no network';
  }
  if (error is AuthException ||
      (error is StateError && error.message == 'Not signed in')) {
    return 'not signed in';
  }
  if (error is StaleDeviceException) return 'device was removed';
  if (error is PostgrestException) {
    return switch (error.code) {
      '42501' => 'permission denied',
      // JWT invalid or expired / anonymous access disabled.
      'PGRST301' || 'PGRST302' => 'not signed in',
      null || '' => 'server error',
      final code => 'server error $code',
    };
  }
  return error.runtimeType.toString().replaceFirst(RegExp('^_+'), '');
}
