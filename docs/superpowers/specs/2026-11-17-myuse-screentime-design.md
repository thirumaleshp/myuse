# MyUse — Cross-device Screen Time (Android + Windows) — Design

Date: 2026-11-17
Status: Draft, awaiting approval

## 1. Intent and why

Phones already have screen-time dashboards, but nothing simple shows your
**phone and PC usage together**. MyUse is a personal app that tracks screen
time and the most-used apps on an **Android phone** and a **Windows PC**,
syncs both to one account, and shows the combined picture on either device:
"6h today — 3h20 on the PC (VS Code, Chrome), 2h40 on the phone (YouTube,
Instagram)."

It's for the user's own devices, so the user can see where their time goes.

## 2. Goals, non-goals, anti-goals

**Goals (v1)**
- Track daily screen time and per-app time on Android and Windows.
- Sync both devices to one account through the cloud.
- Dashboard on both devices showing:
  - Today: total time across devices, the split by device, and top apps.
  - This week: a daily bar chart stacked by device, with top apps for the week.
  - Per-device drill-down showing that device's app list.
- Keep working offline and sync when back online.

**Non-goals (not in v1)**
- iPhone and macOS.
- Goals, limits, blocking or alerts. These can come in a later version.
- Monitoring other people's devices.
- A web dashboard.
- Merging "the same app" across devices (e.g. Chrome on phone + Chrome on PC).
  Apps are shown with a device badge instead.

**Anti-goals (would be a failure even if it "works")**
- Capturing anything beyond the app name and duration: no window titles,
  URLs, keystrokes or screenshots.
- Noticeable battery drain on Android, or noticeable CPU or RAM use on Windows.
- Numbers that are badly off from Android's own Digital Wellbeing figures.
- Counting time when the PC sits idle or locked.

## 3. Constraints

- Android: reading usage needs the special `PACKAGE_USAGE_STATS` permission,
  which the user grants in system settings (not with a normal popup).
- Windows: there's no OS screen-time API, so the app samples the foreground
  window itself.
- Free-tier cloud (Supabase free plan).
- Tooling already installed: Flutter (`C:\src\flutter`), Android SDK, JDK 21, git.

## 4. Approaches considered

| Approach | Trade-off | Decision |
|---|---|---|
| **A. Flutter (Android + Windows) + Supabase** | One codebase and one UI; the Windows tracker needs native Win32 calls via FFI | **Chosen**: least work for two platforms, and the UI is shared |
| B. Kotlin (Android) + C#/.NET (Windows) + Supabase | Most native, easiest Windows tracking; every screen built twice | Rejected: double the work |
| C. React Native + Electron | Only worth it with a JS background; Electron is heavy to run all day | Rejected |

## 5. Architecture

```
 Android phone                         Windows PC
 ┌──────────────────────┐              ┌──────────────────────────┐
 │ Flutter app          │              │ Flutter app (tray)       │
 │  UsageCollector      │              │  WinTracker (5s poll)    │
 │   (UsageStatsManager │              │   GetForegroundWindow    │
 │    via Kotlin chan.) │              │   + idle/lock detection  │
 │  Local cache (SQLite)│              │  Local store (SQLite)    │
 │  SyncService ────────┼──┐       ┌───┼── SyncService            │
 │  Dashboard UI        │  │       │   │  Dashboard UI            │
 └──────────────────────┘  ▼       ▼   └──────────────────────────┘
                       ┌──────────────────┐
                       │ Supabase         │
                       │  Auth (email/pw) │
                       │  Postgres + RLS  │
                       └──────────────────┘
```

One Flutter project (`myuse/`) with platform-specific collectors behind a
common interface:

```dart
abstract class UsageCollector {
  /// Per-app foreground seconds for the given local date on this device.
  Future<List<AppUsage>> collectDay(DateTime localDate);
}
```

- `AndroidUsageCollector`: a Kotlin platform channel calls
  `UsageStatsManager.queryEvents` and pairs `ACTIVITY_RESUMED`/`ACTIVITY_PAUSED`
  events per package to get foreground seconds. This matches Digital Wellbeing
  more closely than `queryUsageStats`. App labels come from `PackageManager`.
  Launcher and system UI packages are excluded.
- `WindowsUsageCollector`: reads totals that `WinTracker` writes to local
  SQLite.

### 5.1 Windows tracker
- Runs inside the Flutter Windows app. Closing the window hides it to the tray
  (`tray_manager`, `window_manager`), and the app starts at login
  (`launch_at_startup`).
- Every 5 s it calls `GetForegroundWindow` → `GetWindowThreadProcessId` →
  `QueryFullProcessImageName` to get the exe path. The display name comes from
  the exe's version info (FileDescription), with the exe name as a fallback
  (package `win32` via FFI).
- **Idle:** if `GetLastInputInfo` shows no input for 5 minutes, the time isn't
  counted. Exception: when the foreground app is a known media player or browser
  in fullscreen. *(Builder's call: v1 may skip this exception.)*
- **Locked/asleep:** the time isn't counted. Detected through session-lock
  notifications (`WTSRegisterSessionNotification`), or by treating a gap of
  more than 15 s between ticks as not counted.
- Each tick adds 5 s to `(date, app_id)` in local SQLite. Totals are flushed in
  memory and written about every 30 s to keep disk writes low.
- `app_id` is the lower-cased exe file name, e.g. `chrome.exe`.

### 5.2 Android collection
- No always-on background service. Android already keeps usage events for
  about 7+ days, so the app reads them:
  - when the app opens, and
  - from a `workmanager` periodic job (every 15 min, the minimum) that uploads
    today's and yesterday's totals.
- `app_id` is the package name, e.g. `com.google.android.youtube`.
- A first-run screen explains the permission and has a button that opens
  `Settings.ACTION_USAGE_ACCESS_SETTINGS`.

### 5.3 Data model (Supabase Postgres)

```sql
devices (
  id uuid pk default gen_random_uuid(),
  user_id uuid references auth.users not null,
  name text not null,            -- "Thiru's PC", editable
  platform text not null,        -- 'android' | 'windows'
  created_at timestamptz default now()
)

app_usage (
  device_id uuid references devices on delete cascade,
  user_id uuid not null,         -- denormalised for simple RLS
  day date not null,             -- device-local calendar date
  app_id text not null,
  app_name text not null,
  seconds int not null,
  updated_at timestamptz default now(),
  primary key (device_id, day, app_id)
)
```

- Row-level security: a user can only read and write rows where
  `user_id = auth.uid()`.
- Sync is an **idempotent upsert of whole-day totals**: each device sends its
  current total for each `(day, app_id)`, which overwrites the old value.
  There are no deltas, so retries and duplicate syncs are harmless.
- Each device stores its `device_id` locally after registering on first sign-in.
- Days use each device's local date, with no time-zone conversion in v1.
- Retention: everything is kept. Each device adds roughly 50 rows a day, which
  is tiny.

### 5.4 Sync
- Windows: every 5 minutes, and when the app closes, upload today plus any
  unsynced days.
- Android: on app open, and from the 15-minute worker.
- The dashboard reads from Supabase, caches the last result locally, and shows
  "last synced X min ago" for each device.
- When offline, the app shows its own device's local data and cached
  other-device data.

### 5.5 Auth
- Supabase email + password sign-up and sign-in on both devices
  (`supabase_flutter`). Desktop OAuth deep links are fiddly and out of v1 scope.
- Session persists. Signing out stops syncing; tracking keeps going locally.

## 6. UI (shared Flutter, Material 3, light + dark)

```
┌────────────────────────────────────┐
│ Today ▾          Today | Week       │
│                                    │
│        6h 02m  total               │
│  ███████████████░░░░░░░░░          │
│  PC 3h 20m       Phone 2h 42m      │
│                                    │
│ Top apps                           │
│  [PC] VS Code            1h 55m    │
│  [📱] YouTube            1h 10m    │
│  [PC] Chrome             1h 02m    │
│  [📱] Instagram            48m     │
│  ...                               │
│                                    │
│ Devices: PC ✓ synced 2m ago         │
│          Phone ✓ synced 11m ago     │
└────────────────────────────────────┘
```

- Screens: Sign-in, Permission (Android only), Dashboard (Today/Week tabs),
  Device detail, Settings (device name, sign out, start at login on Windows).
- Week view: a bar chart of 7 days, stacked by device (`fl_chart`).
- App icons: Android icons come from `PackageManager` (cached locally and not
  synced). Windows and other-device apps use a generic icon with initials in v1.

## 7. Key packages (builder may adjust)
`supabase_flutter`, `drift` (+ `sqlite3_flutter_libs`) for local SQLite,
`win32` + `ffi`, `tray_manager`, `window_manager`, `launch_at_startup`,
`workmanager`, `fl_chart`, `riverpod` for state.

## 8. Testing
- Unit tests: Android event-pairing → seconds; Windows tick → day-total
  accumulation, including idle and lock gaps and the midnight rollover; the sync
  upsert payload.
- Manual check: compare Android totals against Digital Wellbeing on the same
  day (within about 5%), and lock the PC for 10 minutes to confirm that time
  isn't counted.

## 9. Distribution (v1)
- Android: a sideloaded release APK (personal use). Play Store publishing is
  out of scope.
- Windows: a release build folder or zip containing `myuse.exe`. An MSIX
  installer is later.

## 10. Left to the builder
- Exact folder structure, state-management wiring and widget breakdown.
- Whether to use session-lock notifications or the tick-gap rule for
  lock detection.
- Colour palette and visual polish within Material 3.
- Supabase project creation: the user creates the project, and the builder
  supplies the SQL migration and reads the URL and anon key from a
  git-ignored `.env`/`--dart-define`.
