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

/// The last foreground window's exe path.
final _exePaths = ExePathCache();

/// Remembers the exe path of the last (window, process) pair, so a window
/// that stays in front isn't re-opened with OpenProcess on every tick.
class ExePathCache {
  int? _hwnd;
  int? _pid;
  String? _path;

  /// The path for ([hwnd], [pid]); [resolve] runs only when either differs
  /// from the last call or the last lookup failed.
  String? lookup(int hwnd, int pid, String? Function() resolve) {
    if (hwnd == _hwnd && pid == _pid && _path != null) return _path;
    _hwnd = hwnd;
    _pid = pid;
    return _path = resolve();
  }
}

const _smallPathChars = 1024;
const _largePathChars = 32768;

/// Reads an image path with a 1024-char buffer, retrying once with 32768
/// chars only when [query] fails with ERROR_INSUFFICIENT_BUFFER.
String? queryImagePath(
  ({String? path, int error}) Function(int capacity) query,
) {
  final first = query(_smallPathChars);
  if (first.path != null) return first.path;
  if (first.error != ERROR_INSUFFICIENT_BUFFER) return null;
  return query(_largePathChars).path;
}

ForegroundSample probeForeground() {
  final idleMs = _idleMs();
  final hwnd = GetForegroundWindow();
  if (hwnd == 0) return ForegroundSample.none(idleMs: idleMs);
  final pid = _pidOf(hwnd);
  final path = pid == 0
      ? null
      : _exePaths.lookup(hwnd, pid, () => _exePathOf(pid));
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

int _pidOf(int hwnd) {
  final pid = calloc<Uint32>();
  try {
    GetWindowThreadProcessId(hwnd, pid);
    return pid.value;
  } finally {
    calloc.free(pid);
  }
}

String? _exePathOf(int pid) {
  final h = OpenProcess(_processQueryLimitedInformation, 0, pid);
  if (h == 0) return null;
  try {
    return queryImagePath((capacity) => _queryImageName(h, capacity));
  } finally {
    CloseHandle(h);
  }
}

({String? path, int error}) _queryImageName(int process, int capacity) {
  final buf = calloc<Uint16>(capacity).cast<Utf16>();
  final size = calloc<Uint32>()..value = capacity;
  try {
    if (QueryFullProcessImageName(process, 0, buf, size) == 0) {
      return (path: null, error: GetLastError());
    }
    return (path: buf.toDartString(length: size.value), error: 0);
  } finally {
    calloc.free(buf);
    calloc.free(size);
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
