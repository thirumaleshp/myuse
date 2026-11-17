# MyUse Cross-device Screen Time Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A single Flutter app for Android and Windows. It tracks per-app screen time on each device, syncs daily totals to Supabase, and shows a combined Today/Week dashboard on both.

**Architecture:** Platform collectors produce per-day, per-app second totals. Android pairs `UsageStatsManager` events in Dart; Windows uses a 5 s foreground-window sampler. Totals go into a local SQLite store, then are upserted to Supabase as whole-day totals, which makes the sync idempotent. The dashboard reads every device's rows from Supabase and aggregates them in pure Dart.

**Tech Stack:** Flutter (stable, Dart 3), `supabase_flutter`, `sqflite` + `sqflite_common_ffi` (Windows), `win32` + `ffi`, `tray_manager`, `window_manager`, `launch_at_startup`, `workmanager`, `fl_chart`, `flutter_riverpod`, `shared_preferences`. Kotlin is used for one Android method channel.

**Spec:** `docs/superpowers/specs/2026-11-17-myuse-screentime-design.md`

**Deviations from spec (builder's calls, allowed by spec §7/§10):**
- `sqflite`/`sqflite_common_ffi` replaces `drift`, so there's no code generation step.
- `devices` gets a `last_seen_at timestamptz` column, which the "synced X ago" line in spec §5.4 needs.
- Lock detection uses foreground exe `lockapp.exe` plus the tick-gap rule instead of WTS notifications (spec §10 left this to the builder).
- The fullscreen-media idle exception is skipped in v1 (spec §5.1 allows this).
- All app tiles use a generic icon with initials in v1, including Android apps. Real Android icons are a follow-up.

## Global Constraints

- Only the app id, app name, day and seconds are ever stored or sent. No window titles, URLs or keystrokes.
- Platforms: Android and Windows only. The Flutter project is created with `--platforms=android,windows`.
- Windows sample interval is **5 s**. Idle threshold is **5 min** (`300000` ms). A gap of **more than 15 s** between ticks is not counted. In-memory deltas are flushed to SQLite about every **30 s**. Sync runs every **5 min** and on exit.
- The Android periodic sync runs every **15 min** through `workmanager`.
- Windows `app_id` is the lower-cased exe file name (e.g. `chrome.exe`). Android `app_id` is the package name.
- `day` is the device-local calendar date with no time-zone conversion.
- Sync upserts whole-day totals on the primary key `(device_id, day, app_id)`. Deltas are never uploaded.
- Supabase URL and anon key come from `--dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…`. Secrets are never committed.
- Auth is Supabase email + password only.
- UI is Material 3 with light and dark themes.

## Review Focus

1. **Midnight rollover.** A session that crosses 00:00 is split between the two days on both platforms, never credited to one day. (Tests: Task 3 `splits session across midnight`, Task 4 `tick across midnight splits seconds`.)
2. **An Android app still open when the query runs, or one opened before the window began.** A `RESUMED` event with no `PAUSED` counts up to `endMs`. A `PAUSED` event with no earlier `RESUMED` counts from `startMs`. (Task 3 tests.)
3. **PC sleep, hibernate or a long freeze.** A tick gap of more than 15 s credits nothing, and the PC must not show hours of fake usage after waking. (Task 4 `gap over 15s credits nothing`.)
4. **Sync failure or offline.** A failed upload leaves the day marked unsynced, and it's retried next time. Re-uploading the same day doesn't double the numbers. (Task 5 `unsynced day stays unsynced until marked`, Task 6 payload test.)
5. **The foreground process can't be read** (elevated or protected process, or `QueryFullProcessImageName` fails). Time is credited to `app_id` `unknown` with the name `Other`, and the tracker doesn't crash. (Task 4 `null appId counts as Other`.)

---

## File Structure

```
myuse/
  pubspec.yaml
  supabase/migrations/0001_init.sql
  lib/
    main.dart                         # bootstrap: Supabase init, platform shell, runApp
    app.dart                          # MaterialApp, themes, auth-gated routing
    core/models.dart                  # AppUsage, DeviceInfo, UsageRow, DayAppDelta
    core/day.dart                     # dayOf(DateTime) -> DateTime (local midnight), dayKey(DateTime) -> 'yyyy-MM-dd'
    core/summary.dart                 # summarize(): totals, per-device, top apps, per-day
    platform/android/usage_events.dart     # UsageEvent + foregroundSeconds() (pure)
    platform/android/android_channel.dart  # MethodChannel wrapper + AndroidCollector
    platform/windows/accumulator.dart      # UsageAccumulator (pure)
    platform/windows/foreground_probe.dart # Win32 FFI: foreground exe, idle ms
    platform/windows/win_tracker.dart      # Timer loop: probe -> accumulator -> LocalStore
    data/local_store.dart             # SQLite: day totals + dirty flags
    data/sync_repository.dart         # Supabase table access + payload builder
    data/sync_service.dart            # syncNow(): local -> Supabase
    data/device_identity.dart         # register/load this device's id
    background/windows_shell.dart     # tray, hide-on-close, autostart, sync timer
    background/android_worker.dart    # workmanager callback -> syncNow
    ui/sign_in_screen.dart
    ui/permission_screen.dart
    ui/dashboard_screen.dart          # Today | Week tabs
    ui/device_detail_screen.dart
    ui/settings_screen.dart
    ui/widgets/total_card.dart, app_tile.dart, week_chart.dart, device_status.dart
    ui/providers.dart                 # riverpod providers wiring repos/services
  android/app/src/main/kotlin/<pkg>/MainActivity.kt   # registers 'myuse/usage' channel
  android/app/src/main/AndroidManifest.xml            # PACKAGE_USAGE_STATS, QUERY_ALL_PACKAGES
  test/... mirrors lib/
```

---

### Task 1: Project scaffold, models and day helpers

**Files:**
- Create: the Flutter project in the repo root, `lib/core/models.dart`, `lib/core/day.dart`, `.gitignore` additions
- Test: `test/core/day_test.dart`

**Interfaces:**
- Produces:
  - `class AppUsage { final String appId; final String appName; final int seconds; }` (const ctor, `==`/`hashCode`)
  - `class DeviceInfo { final String id; final String name; final String platform; final DateTime? lastSeenAt; }` with `platform` ∈ `'android'|'windows'`
  - `class UsageRow { final String deviceId; final DateTime day; final String appId; final String appName; final int seconds; }`
  - `class DayAppDelta { final DateTime day; final String appId; final String appName; final int seconds; }`
  - `DateTime dayOf(DateTime t)` returns local midnight of `t`. `String dayKey(DateTime day)` returns `'yyyy-MM-dd'`. `DateTime parseDayKey(String)`.

- [ ] **Step 1:** Run `git init`, then `flutter create --org com.myuse --project-name myuse --platforms=android,windows .` in `C:\Users\thiru\Projects\myuse`. Add all packages from Tech Stack with `flutter pub add`. Expected: `flutter analyze` shows no errors.
- [ ] **Step 2: Write the failing tests** in `test/core/day_test.dart`:
  - `dayOf strips time`: `dayOf(DateTime(2026,11,17,23,59,59)) == DateTime(2026,11,17)`
  - `dayKey pads`: `dayKey(DateTime(2026,1,5)) == '2026-01-05'`
  - `parseDayKey round-trips`: `parseDayKey('2026-01-05') == DateTime(2026,1,5)`
- [ ] **Step 3:** Run `flutter test test/core/day_test.dart`. Expected: FAIL (undefined).
- [ ] **Step 4:** Implement `lib/core/day.dart` and `lib/core/models.dart`.
- [ ] **Step 5:** Run `flutter test test/core/day_test.dart`. Expected: PASS.
- [ ] **Step 6:** Commit with message `chore: scaffold Flutter app with core models`.

### Task 2: Dashboard summary aggregation

**Files:** Create `lib/core/summary.dart`. Test `test/core/summary_test.dart`.

**Interfaces:**
- Consumes: `UsageRow`, `DeviceInfo`.
- Produces:
  - `class RankedApp { final String deviceId; final String platform; final String appId; final String appName; final int seconds; }`
  - `class DashboardSummary { final int totalSeconds; final Map<String,int> secondsByDevice; final List<RankedApp> topApps; final Map<DateTime, Map<String,int>> secondsByDayByDevice; }`
  - `DashboardSummary summarize(List<UsageRow> rows, List<DeviceInfo> devices, {required DateTime from, required DateTime to})`. `from` and `to` are inclusive days. Rows outside the range are ignored. `topApps` is sorted by seconds descending, with ties broken by `appName` ascending. The same `appId` on different devices stays as **separate** entries (spec non-goal). `secondsByDayByDevice` has an entry for every day in the range, including days with zero usage.

- [ ] **Step 1: Write the failing tests:**
  - `totals and device split`: with rows PC chrome.exe 3600 and phone youtube 1800 on 2026-11-17, `totalSeconds == 5400` and `secondsByDevice == {'pc':3600,'ph':1800}`.
  - `same app on two devices stays separate`: chrome on pc and com.android.chrome on phone give 2 `topApps` entries.
  - `top apps sorted desc`.
  - `week range fills empty days`: for from 11-11 to 11-17 with data only on 11-17, `secondsByDayByDevice.length == 7` and the 11-11 value is `{}`.
  - `rows outside range ignored`.
- [ ] **Step 2:** Run `flutter test test/core/summary_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement `summarize`.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit with message `feat: aggregate usage rows into dashboard summary`.

### Task 3: Android usage collection

**Files:**
- Create: `lib/platform/android/usage_events.dart`, `lib/platform/android/android_channel.dart`
- Modify: `android/app/src/main/kotlin/com/myuse/myuse/MainActivity.kt`, `android/app/src/main/AndroidManifest.xml`
- Test: `test/platform/android/usage_events_test.dart`

**Interfaces:**
- Produces:
  - `class UsageEvent { final String packageName; final int type; final int timestampMs; }`, with constants `UsageEvent.resumed = 1`, `paused = 2`, `screenNonInteractive = 16`
  - `Map<String,int> foregroundSeconds(List<UsageEvent> events, {required int startMs, required int endMs})` returns whole seconds per package within `[startMs, endMs)`.
  - `class AndroidCollector { Future<bool> hasPermission(); Future<void> openPermissionSettings(); Future<List<AppUsage>> collectDay(DateTime day); }`. `collectDay` queries `[day 00:00, min(next day 00:00, now))`, drops excluded packages, and resolves labels.
  - Kotlin `MethodChannel('myuse/usage')` methods:
    - `hasPermission → bool`, using the `AppOpsManager` `OPSTR_GET_USAGE_STATS` check
    - `openSettings`, which launches `Settings.ACTION_USAGE_ACCESS_SETTINGS`
    - `queryEvents({startMs,endMs}) → List<Map{pkg,type,ts}>`, returning only types 1, 2 and 16
    - `appLabels({packages}) → Map<String,String>`
    - `excludedPackages → List<String>`, which returns the default launcher(s), `com.android.systemui` and our own package

**Pairing algorithm** (the tests don't fully determine it, so it's stated here): walk events sorted by time while keeping one `current` foreground package and its `openedAt`.
- On `resumed(P)`: close `current` at this timestamp if it's set and different from P, then open P.
- On `paused(P)`: if `current == P`, close it. If `current` is null and nothing has been opened yet, credit P from `startMs`, because it was already open when the window began.
- On `screenNonInteractive`: close `current`.
- At the end: close any open package at `endMs`.
- Clamp every interval to `[startMs, endMs)`.

- [ ] **Step 1: Write the failing tests:**
  - `simple resume pause`: resumed A at 0 and paused A at 60000 give `{'A':60}`.
  - `switch closes previous`: resumed A 0, resumed B 30000, paused B 90000 give `{'A':30,'B':60}`.
  - `still open at end counts to endMs`: resumed A at 0, with endMs 120000, gives `{'A':120}`.
  - `paused without resume counts from start`: paused A at 45000 with startMs 0 gives `{'A':45}`.
  - `screen off closes`: resumed A 0, screenNonInteractive 10000, endMs 100000 give `{'A':10}`.
  - `splits session across midnight`: run the same events with two windows `[d0, d1)` and `[d1, d2)`. Resumed A at d1−600000 and paused A at d1+600000 give 600 s in each window.
- [ ] **Step 2:** Run `flutter test test/platform/android/usage_events_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement `foregroundSeconds` using the algorithm above.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Implement the Kotlin channel in `MainActivity.kt` and `AndroidCollector`. Add `<uses-permission android:name="android.permission.PACKAGE_USAGE_STATS" tools:ignore="ProtectedPermissions"/>` and `QUERY_ALL_PACKAGES` to the manifest.
- [ ] **Step 6:** Run `flutter build apk --debug`. Expected: builds with no errors.
- [ ] **Step 7:** Commit with message `feat: Android usage event collection`.

### Task 4: Windows tracker

**Files:**
- Create: `lib/platform/windows/accumulator.dart`, `foreground_probe.dart`, `win_tracker.dart`
- Test: `test/platform/windows/accumulator_test.dart`

**Interfaces:**
- Consumes: `DayAppDelta`, `dayOf`, and `LocalStore.addDeltas` from Task 5. Build the accumulator first; wire the tracker after Task 5 or behind a constructor-injected `Future<void> Function(List<DayAppDelta>) flush`.
- Produces:
  - `class ForegroundSample { final String? appId; final String? appName; final int idleMs; }`. A null `appId` means the process couldn't be read.
  - `class UsageAccumulator { static const maxGap = Duration(seconds: 15); static const idleLimitMs = 300000; void tick(DateTime now, ForegroundSample sample); List<DayAppDelta> drain(); }`. Each tick credits the time since the previous tick to the **current** sample's app. It credits nothing when the elapsed time is ≤ 0 or > `maxGap`, when `idleMs >= idleLimitMs`, or when `appId == 'lockapp.exe'`. A null `appId` is credited as `('unknown', 'Other')`. Time crossing local midnight is split between the two days. `drain()` returns the accumulated deltas, merged by (day, appId), and clears them.
  - `ForegroundSample probeForeground()`, which uses `GetForegroundWindow`, `GetWindowThreadProcessId`, `OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION)`, `QueryFullProcessImageName`, `GetLastInputInfo` and `GetTickCount`. The name comes from `GetFileVersionInfo` FileDescription, with the exe base name as a fallback. Exe path → name results are cached in a `Map`.
  - `class WinTracker { WinTracker({required ForegroundSample Function() probe, required Future<void> Function(List<DayAppDelta>) flush}); void start(); Future<void> stop(); }`. It ticks every 5 s, flushes every 30 s, and `stop()` flushes before returning.

- [ ] **Step 1: Write the failing tests** (the first tick only sets the baseline):
  - `credits elapsed to current app`: ticks at t0 and t0+5s with chrome.exe give 5 s for chrome.exe.
  - `idle not counted`: `idleMs: 300000` gives 0.
  - `gap over 15s credits nothing`: ticks at t0 and t0+20min give an empty `drain()`.
  - `locked not counted`: `appId 'lockapp.exe'` gives 0.
  - `null appId counts as Other`: the delta has appId `unknown` and appName `Other`.
  - `tick across midnight splits seconds`: ticks at 23:59:57 and 00:00:02 give 3 s on day 1 and 2 s on day 2.
  - `drain merges and clears`: 3 ticks give one delta of 10 s, and a second `drain()` is empty.
- [ ] **Step 2:** Run `flutter test test/platform/windows/accumulator_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement `UsageAccumulator`.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Implement `probeForeground` and `WinTracker`. Then run a manual smoke check: a temporary debug button prints `probeForeground()`, then `flutter run -d windows`. Expected: the console shows the current app's exe and name.
- [ ] **Step 6:** Commit with message `feat: Windows foreground tracker`.

### Task 5: Local store

**Files:** Create `lib/data/local_store.dart`. Test `test/data/local_store_test.dart`, which uses `sqflite_common_ffi` with `inMemoryDatabasePath`.

**Interfaces:**
- Produces:
  - `class LocalStore { static Future<LocalStore> open({String? path}); Future<void> addDeltas(List<DayAppDelta> d); Future<void> replaceDay(DateTime day, List<AppUsage> apps); Future<List<AppUsage>> dayTotals(DateTime day); Future<List<DateTime>> unsyncedDays(); Future<void> markSynced(DateTime day); }`
  - Tables:
    - `usage(day TEXT, app_id TEXT, app_name TEXT, seconds INTEGER, PRIMARY KEY(day, app_id))`
    - `day_state(day TEXT PRIMARY KEY, dirty INTEGER)`
  - `addDeltas` and `replaceDay` set `dirty = 1`, and `markSynced` sets `dirty = 0`. On Windows, `open()` calls `sqfliteFfiInit()` and uses `databaseFactoryFfi`.

- [ ] **Step 1: Write the failing tests:**
  - `addDeltas accumulates`: adding chrome 5 s twice gives `dayTotals` chrome 10.
  - `replaceDay overwrites`.
  - `unsynced day stays unsynced until marked`: after `addDeltas`, `unsyncedDays` contains the day. After `markSynced`, it's empty. After another `addDeltas`, it's dirty again.
- [ ] **Step 2:** Run `flutter test test/data/local_store_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement `LocalStore`.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit with message `feat: local SQLite usage store`.

### Task 6: Supabase schema, repository and sync service

**Files:**
- Create: `supabase/migrations/0001_init.sql`, `lib/data/sync_repository.dart`, `lib/data/sync_service.dart`, `lib/data/device_identity.dart`
- Test: `test/data/sync_repository_test.dart`, `test/data/sync_service_test.dart`

**Interfaces:**
- SQL: the tables from spec §5.3 plus `devices.last_seen_at timestamptz`. `enable row level security` is on for both tables, and each has `select/insert/update/delete` policies `using (user_id = auth.uid()) with check (user_id = auth.uid())`. Add an index on `app_usage(user_id, day)`.
- Produces:
  - `class SyncRepository { SyncRepository(SupabaseClient c); static List<Map<String,dynamic>> buildUpsertPayload({required String deviceId, required String userId, required DateTime day, required List<AppUsage> apps}); Future<String> registerDevice(String name, String platform); Future<void> upsertDay(String deviceId, DateTime day, List<AppUsage> apps); Future<void> touchDevice(String deviceId); Future<List<DeviceInfo>> fetchDevices(); Future<List<UsageRow>> fetchRows(DateTime from, DateTime to); Future<void> renameDevice(String id, String name); }`. `upsertDay` uses `upsert(payload, onConflict: 'device_id,day,app_id')`.
  - `class DeviceIdentity { static Future<String> ensure(SyncRepository r, {required String platform, required String defaultName}); }`. It stores the id in `shared_preferences` under key `device_id` and the user id under `device_user`. It re-registers when the signed-in user changes.
  - `class SyncService { SyncService({required SyncRepository repo, required LocalStore store, required String deviceId, Future<void> Function()? refreshLocal}); Future<void> syncNow(); }`. It calls `refreshLocal` first; on Android that's `AndroidCollector.collectDay` for today and yesterday, followed by `store.replaceDay`. Then, for each `unsyncedDays()`, it calls `upsertDay` and then `markSynced`. If an upsert throws, it stops and leaves that day dirty. It calls `touchDevice` when everything succeeds.
- [ ] **Step 1: Write the failing tests:**
  - `payload has one row per app with dayKey and ids`: 2 apps give 2 maps with keys `{device_id,user_id,day,app_id,app_name,seconds}` and `day == '2026-11-17'`.
  - `sync marks days synced on success`: with a fake repo, `unsyncedDays` is empty afterwards.
  - `failed upsert leaves day dirty`: when the fake repo throws, the day is still in `unsyncedDays`.

  `SyncService` takes the repo through a small `abstract class UsageUploader { Future<void> upsertDay(...); Future<void> touchDevice(String); }` that `SyncRepository` implements, so it can be faked.
- [ ] **Step 2:** Run `flutter test test/data`. Expected: FAIL.
- [ ] **Step 3:** Implement the SQL, the repository, the identity class and the service.
- [ ] **Step 4:** Run `flutter test test/data`. Expected: PASS.
- [ ] **Step 5:** Commit with message `feat: Supabase schema and sync`.

### Task 7: App shell, auth and permission flow

**Files:**
- Create: `lib/main.dart`, `lib/app.dart`, `lib/ui/providers.dart`, `lib/ui/sign_in_screen.dart`, `lib/ui/permission_screen.dart`
- Test: `test/ui/sign_in_screen_test.dart`

**Interfaces:**
- Consumes: `SyncRepository`, `DeviceIdentity`, `LocalStore`, `AndroidCollector`, `WinTracker`.
- Produces:
  - `main()` reads `String.fromEnvironment('SUPABASE_URL')` and `'SUPABASE_ANON_KEY'`. If they're empty, it shows an error screen with the text "Missing Supabase config — run with --dart-define". Otherwise it calls `Supabase.initialize`.
  - Routing in `app.dart`:
    - no session → `SignInScreen`
    - Android without permission → `PermissionScreen`
    - otherwise → `DashboardScreen` (Task 8)
  - After sign-in, `DeviceIdentity.ensure` runs. The default name is `'My PC'` on Windows and `'My Phone'` on Android.
  - `SignInScreen` has email and password fields plus "Sign in" and "Create account" buttons. Errors show in a `SnackBar`.
  - `PermissionScreen` explains, in one sentence, that only app names and durations are read. Its button calls `openPermissionSettings()`, and it re-checks on `AppLifecycleState.resumed`.
- [ ] **Step 1: Write the failing widget test** `empty fields disable sign in`: the Sign in button's `onPressed` is null until both fields are non-empty.
- [ ] **Step 2:** Run `flutter test test/ui/sign_in_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the screens, the providers and the routing.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit with message `feat: auth and permission flow`.

### Task 8: Dashboard UI

**Files:**
- Create: `lib/ui/dashboard_screen.dart`, `lib/ui/device_detail_screen.dart`, `lib/ui/settings_screen.dart`, `lib/ui/widgets/*.dart`
- Test: `test/ui/dashboard_screen_test.dart`

**Interfaces:**
- Consumes: `summarize` (Task 2), and `SyncRepository.fetchDevices/fetchRows/renameDevice` behind a riverpod `dashboardDataProvider(range)`.
- Layout follows spec §6:
  - **Today tab:** `TotalCard`, a stacked device-split bar, the top 10 `AppTile`s (with a device badge: a computer icon for windows, a phone icon for android), and `DeviceStatus`, which shows "synced N min ago" from `lastSeenAt` or "never".
  - **Week tab:** `WeekChart`, a `fl_chart` BarChart over 7 days stacked by device, plus the top 10 apps for the week.
  - Pull-to-refresh calls `syncNow()` and then refetches.
  - **Offline (spec §5.4):** each successful fetch is cached as JSON in `shared_preferences` under the key `dash_cache_<range>`. If a fetch fails, the dashboard shows the cached rows, replaces this device's rows with `LocalStore.dayTotals`, and shows a banner reading "Offline — showing last synced data".
  - **Duration format:** `formatDuration(int seconds)` gives `'6h 02m'` when it's ≥ 1h, `'48m'` when it's ≥ 1m, and otherwise `'<1m'`. It lives in `lib/ui/widgets/total_card.dart` and is exported.
  - Tapping a device opens `DeviceDetailScreen`, which lists all of that device's apps for the range.
  - `SettingsScreen` has a rename-device field, a "Start at login" switch (Windows only, calls `launch_at_startup`), and a sign-out button.
- [ ] **Step 1: Write the failing tests:**
  - `formatDuration`: `21720 → '6h 02m'`, `2880 → '48m'`, `30 → '<1m'`.
  - `today shows total and top app`: pump `DashboardScreen` with an overridden provider containing the sample from Task 2. `find.text('1h 30m')` and `find.text('chrome.exe')` both find a widget.
- [ ] **Step 2:** Run `flutter test test/ui/dashboard_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the screens and widgets.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit with message `feat: combined dashboard`.

### Task 9: Background running (tray, autostart, periodic sync)

**Files:** Create `lib/background/windows_shell.dart` and `lib/background/android_worker.dart`. Modify `lib/main.dart`.

**Interfaces:**
- `Future<void> initWindowsShell({required WinTracker tracker, required SyncService sync})`:
  - Tray icon with the menu items "Open MyUse" and "Quit".
  - The window close button hides the window (`windowManager.setPreventClose(true)`).
  - "Quit" runs `tracker.stop()`, then `sync.syncNow()`, then exits.
  - `launch_at_startup` is set up and enabled by default on first run.
  - `Timer.periodic(5 min, sync.syncNow)`.
  - Starting the app with `--minimized` (the autostart argument) starts it hidden.
- `@pragma('vm:entry-point') void androidWorkerDispatcher()`:
  - Initialises Supabase from the same dart-defines, opens `LocalStore`, builds a `SyncService` with Android `refreshLocal`, and runs `syncNow()`.
  - It's registered with `Workmanager().registerPeriodicTask('myuse-sync', 'sync', frequency: Duration(minutes: 15), constraints: Constraints(networkType: NetworkType.connected))`.
  - `syncNow()` also runs on app start and resume.
- [ ] **Step 1:** Implement both files and wire them in `main.dart`.
- [ ] **Step 2:** Run `flutter analyze && flutter test`. Expected: no issues, and all tests pass.
- [ ] **Step 3: Windows manual check.** Run `flutter run -d windows --dart-define=...`, close the window, and confirm the tray icon stays. Use Chrome for 1 minute, then reopen. Expected: Chrome shows about 1m.
- [ ] **Step 4:** Commit with message `feat: tray, autostart and periodic sync`.

### Task 10: Release builds and end-to-end verification

**Files:** Create `README.md`, covering Supabase setup (create a project, paste `0001_init.sql` into the SQL editor, copy the URL and anon key), the build commands and install steps.

- [ ] **Step 1:** Run `flutter build windows --release --dart-define=...`. Expected: `build\windows\x64\runner\Release\myuse.exe` exists.
- [ ] **Step 2:** Run `flutter build apk --release --dart-define=...`. Expected: `build\app\outputs\flutter-apk\app-release.apk` exists.
- [ ] **Step 3: End-to-end check.** Install the APK with `adb install`, sign in to the same account on both devices, grant usage access, and use each device for a while. Expected:
  - Both devices show up on each dashboard.
  - The Android total is within about 5% of Digital Wellbeing for today.
  - Locking the PC for 10 minutes adds no time.
- [ ] **Step 4:** Commit with message `docs: setup and build README`.
