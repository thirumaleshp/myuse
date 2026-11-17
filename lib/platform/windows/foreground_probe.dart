import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

class ForegroundSample {
  /// Lower-cased exe file name (e.g. `chrome.exe`); null if the process
  /// couldn't be read (credited as "Other").
  final String? appId;
  final String? appName;
  final int idleMs;

  /// True when there was no foreground window at all (locked desktop, UAC
  /// prompt); such time is not credited to any app.
  final bool noForeground;

  const ForegroundSample({
    required this.appId,
    required this.appName,
    required this.idleMs,
  }) : noForeground = false;

  const ForegroundSample.none({required this.idleMs})
    : appId = null,
      appName = null,
      noForeground = true;
}

const _processQueryLimitedInformation = 0x1000;

/// Exe path -> display name.
final Map<String, String> _nameCache = {};

ForegroundSample probeForeground() {
  final idleMs = _idleMs();
  final hwnd = GetForegroundWindow();
  if (hwnd == 0) return ForegroundSample.none(idleMs: idleMs);
  final path = _exePathOf(hwnd);
  if (path == null) {
    return ForegroundSample(appId: null, appName: null, idleMs: idleMs);
  }
  final base = exeBaseName(path);
  final appId = base.toLowerCase();
  final appName = _nameCache.putIfAbsent(
    path,
    () => _fileDescription(path) ?? base,
  );
  return ForegroundSample(appId: appId, appName: appName, idleMs: idleMs);
}

int _idleMs() {
  final lii = calloc<LASTINPUTINFO>();
  try {
    lii.ref.cbSize = sizeOf<LASTINPUTINFO>();
    if (GetLastInputInfo(lii) == 0) return 0;
    // Unsigned 32-bit subtraction so GetTickCount wraparound is safe.
    return (GetTickCount() - lii.ref.dwTime) & 0xFFFFFFFF;
  } finally {
    calloc.free(lii);
  }
}

String? _exePathOf(int hwnd) {
  final pid = calloc<Uint32>();
  try {
    GetWindowThreadProcessId(hwnd, pid);
    if (pid.value == 0) return null;
    final h = OpenProcess(_processQueryLimitedInformation, 0, pid.value);
    if (h == 0) return null;
    final buf = calloc<Uint16>(32768).cast<Utf16>();
    final size = calloc<Uint32>()..value = 32768;
    try {
      if (QueryFullProcessImageName(h, 0, buf, size) == 0) return null;
      return buf.toDartString(length: size.value);
    } finally {
      calloc.free(buf);
      calloc.free(size);
      CloseHandle(h);
    }
  } finally {
    calloc.free(pid);
  }
}

String? _fileDescription(String path) {
  final pPath = path.toNativeUtf16();
  final handle = calloc<Uint32>();
  Pointer<Uint8>? data;
  final sub = calloc<Pointer>();
  final len = calloc<Uint32>();
  try {
    final size = GetFileVersionInfoSize(pPath, handle);
    if (size == 0) return null;
    data = calloc<Uint8>(size);
    if (GetFileVersionInfo(pPath, 0, size, data) == 0) return null;

    // Prefer the first language/codepage in the translation table.
    var lang = '040904b0';
    final qTrans = r'\VarFileInfo\Translation'.toNativeUtf16();
    try {
      if (VerQueryValue(data, qTrans, sub, len) != 0 && len.value >= 4) {
        final w = sub.value.cast<Uint16>();
        String hex(int v) => v.toRadixString(16).padLeft(4, '0');
        lang = '${hex(w[0])}${hex(w[1])}';
      }
    } finally {
      calloc.free(qTrans);
    }

    final q = '\\StringFileInfo\\$lang\\FileDescription'.toNativeUtf16();
    try {
      if (VerQueryValue(data, q, sub, len) == 0 || len.value == 0) return null;
      final s = sub.value.cast<Utf16>().toDartString().trim();
      return s.isEmpty ? null : s;
    } finally {
      calloc.free(q);
    }
  } finally {
    calloc.free(pPath);
    calloc.free(handle);
    calloc.free(sub);
    calloc.free(len);
    if (data != null) calloc.free(data);
  }
}

/// File name of [path], splitting on both `\` and `/`.
String exeBaseName(String path) => path.split(RegExp(r'[\\/]')).last;
