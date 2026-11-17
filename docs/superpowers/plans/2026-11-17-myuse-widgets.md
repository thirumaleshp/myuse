# MyUse Android Home-Screen Widgets Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add two customisable Android home-screen widgets: a 2×2 device list, and a 2×4 device list with a graph or top-apps panel. They show screen time across all MyUse devices.

**Architecture:**
- Dart builds a JSON **snapshot** from the same devices/rows the dashboard uses, and writes it through `home_widget` after every sync (app and workmanager).
- Kotlin **Glance** widgets read the snapshot plus a per-widget **config** JSON and render. The 7-day graph is a Kotlin-drawn Bitmap.
- A Flutter **settings screen**, hosted by a native `WidgetConfigActivity`, edits the config.

**Tech Stack:** Flutter/Dart, `home_widget`, Kotlin, Jetpack Glance (`androidx.glance:glance-appwidget`), Compose compiler plugin, JUnit for JVM tests.

**Spec:** `docs/superpowers/specs/2026-11-17-myuse-widgets-design.md`

## Global Constraints

- Android only. All new Dart calls into `home_widget` are guarded by `Platform.isAndroid`. Windows behaviour is unchanged.
- Storage keys:
  - snapshot: `widget_snapshot`
  - per-widget config: `widget_config_<appWidgetId>`
- Snapshot schema `v: 1`, exactly as in spec §5.1. The signed-out snapshot is `{"v":1,"signedOut":true}`.
- Config defaults: `devices: "all"`, `panel: "graph"`, `bg: "#1E1E2E"`, `text: "auto"`, `opacity: 0.65`.
- Auto text colour: the contrast ratio is ≥ 4.5:1 against the background at full opacity.
- Duration format is identical to the app's `formatDuration`: `'6h 02m'` / `'48m'` / `'<1m'`.
- Header label:
  - `"Today"` when the snapshot `day` equals the local date, otherwise `"Yesterday"`;
  - followed by `" · HH:mm"` from `generatedAt` in local time.
- Device rows: up to **3** on 2×2 and **4** on 2×4, sorted by today's seconds (highest first). The overflow is shown as `"+N more"`.
- Top apps: 3 shown on the 2×4 panel and 2 on the 2×2 when a single device is selected.
- Empty-state copy, exactly:
  - "Open MyUse to sign in"
  - "No usage yet today"
  - "Open MyUse once to set up"
  - "device not found"
- No new network polling by the widget. The worker adds one devices fetch and one 7-day rows fetch per run.
- Only app names, device names and seconds go into the snapshot.

## Review Focus

1. **Midnight:** a snapshot from yesterday must show "Yesterday", never yesterday's numbers labelled as today. Tests: Task 4 `header says Yesterday for old snapshot`.
2. **Selected device was removed:** fall back to all devices and show "device not found". Tests: Task 4 `missing selected device falls back to all`.
3. **Cancel on first placement:** returns RESULT_CANCELED and writes no config. Tests: Task 6 `cancel does not save`.
4. **Offline worker run:** keep the other devices' numbers and `generatedAt`, update only this phone's numbers. Tests: Task 1 `withLocalTotals keeps others and generatedAt`.
5. **Light background with auto text:** the text must be dark and readable. Tests: Task 2 `auto text is dark on light bg`, plus contrast ≥ 4.5 over all presets.

---

## File Structure

```
lib/home_widgets/
  widget_snapshot.dart     # WidgetSnapshot: build from devices/rows, JSON, signedOut, withLocalTotals
  widget_config.dart       # WidgetConfig model, defaults, presets, JSON, contrast/autoText
  widget_bridge.dart       # WidgetBridge interface + HomeWidgetBridge (home_widget impl)
  widget_publisher.dart    # publishSnapshot(): fetch → build → save → update; offline fallback
  widget_config_screen.dart# Flutter settings UI + preview
  widget_config_app.dart   # Minimal MaterialApp hosting the settings screen
  widget_preview.dart      # Flutter look-alike preview of the widget
android/app/src/main/kotlin/com/myuse/myuse/widget/
  SnapshotModels.kt        # parse snapshot + config JSON (org.json)
  WidgetLogic.kt           # pure helpers: formatDuration, header, device rows, top apps
  GraphRenderer.kt         # Bitmap of 7 stacked bars
  DevicesWidget.kt         # Glance 2×2 + receiver
  DevicesPanelWidget.kt    # Glance 2×4 + receiver
  WidgetUi.kt              # shared Glance composables (background, header, rows)
  WidgetConfigActivity.kt  # FlutterActivity hosting /widget-config
android/app/src/main/res/xml/devices_widget_info.xml, devices_panel_widget_info.xml
android/app/src/test/kotlin/com/myuse/myuse/widget/WidgetLogicTest.kt
test/home_widgets/*_test.dart
```

---

### Task 1: Widget snapshot (pure Dart)

**Files:**
- Create: `lib/home_widgets/widget_snapshot.dart`
- Test: `test/home_widgets/widget_snapshot_test.dart`

**Interfaces:**
- Consumes:
  - `summarize(rows, devices, from:, to:)` from lib/core/summary.dart
  - `DeviceInfo`, `UsageRow` and `AppUsage` from lib/core/models.dart
  - `dayOf` and `dayKey` from lib/core/day.dart
- Produces:
  - `class WidgetSnapshot { static Map<String, dynamic> build({required List<DeviceInfo> devices, required List<UsageRow> rows, required DateTime now}); static const Map<String, dynamic> signedOut = {'v': 1, 'signedOut': true}; static Map<String, dynamic> withLocalTotals(Map<String, dynamic> previous, {required String deviceId, required List<AppUsage> localToday, required DateTime now}); }`
  - `build` produces the full v1 map:
    - `week` has 7 entries, from today−6 through today;
    - `topAppsAll` is the top 5 across devices, with platform;
    - `topAppsByDevice` is the top 5 per device;
    - `generatedAt` is `now.toUtc().toIso8601String()`.
  - `withLocalTotals`:
    - replaces this device's `todaySeconds`, its value in today's `week` entry, and its `topAppsByDevice` entry, then recomputes `topAppsAll`;
    - keeps `generatedAt`;
    - if `previous['day']` isn't today, it resets the other devices' today values to 0, shifts `week` so it ends today, and sets `day` to today.

- [ ] **Step 1: Write failing tests:**
  - `build totals per device today`: pc 3600 + ph 1800 today give todaySeconds 3600 and 1800.
  - `build fills 7 week days with zeros`.
  - `build top apps all and by device` (sorted by seconds descending, max 5).
  - `signedOut constant`.
  - `withLocalTotals keeps others and generatedAt`.
  - `withLocalTotals on a new day zeroes others and shifts week`.
- [ ] **Step 2:** Run `flutter test test/home_widgets/widget_snapshot_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the same command. Expected: PASS.
- [ ] **Step 5:** Commit with message `feat: widget snapshot builder`.

### Task 2: Widget config and contrast (pure Dart)

**Files:**
- Create: `lib/home_widgets/widget_config.dart`
- Test: `test/home_widgets/widget_config_test.dart`

**Interfaces:**
- Produces:
  - `enum WidgetPanel { graph, apps }`
  - `enum TextMode { auto, light, dark }`
  - `class WidgetConfig { final String devices; final WidgetPanel panel; final Color bg; final TextMode text; final double opacity; static const defaults; Map<String,dynamic> toJson(); static WidgetConfig fromJson(Map<String,dynamic>?); WidgetConfig copyWith(...); }`. `fromJson(null)` and unknown values fall back to the defaults. `opacity` is clamped to 0..1. `bg` is serialised as `#RRGGBB`.
  - `const List<Color> widgetPresets`: 8 colours including `Color(0xFF1E1E2E)`.
  - `const String materialYouPreset = 'system'`. It's stored as `bg: "system"`; Dart represents it as `WidgetConfig.useSystemColors == true`.
  - `double contrastRatio(Color a, Color b)` (WCAG).
  - `Color resolvedTextColor(WidgetConfig c)`. For auto, it picks white or near-black (`0xFF111111`), whichever has the higher contrast against `bg`.
- [ ] **Step 1: Write failing tests:**
  - `defaults` and `fromJson null gives defaults`.
  - JSON round-trip, including `system`.
  - `opacity clamped`.
  - `auto text is dark on light bg` (bg `#F5F5F5`).
  - `auto text is light on dark bg`.
  - `auto text meets 4.5 on every preset`.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit with message `feat: widget config model`.

### Task 3: Publish snapshots from the app and the worker

**Files:**
- Create: `lib/home_widgets/widget_bridge.dart`, `lib/home_widgets/widget_publisher.dart`
- Modify:
  - `pubspec.yaml` (add `home_widget`)
  - `lib/app.dart` (after a successful `_sync`, and on sign-out)
  - `lib/background/android_worker.dart` (after `syncNow`)
  - `lib/main.dart` (`HomeWidget` init, if the package needs it)
- Test: `test/home_widgets/widget_publisher_test.dart`

**Interfaces:**
- Consumes:
  - `WidgetSnapshot` (Task 1)
  - `DashboardSource` (lib/ui/dashboard_data.dart: `fetchDevices()`, `fetchRows(from, to)`)
  - `LocalStore.dayTotals`
- Produces:
  - `abstract class WidgetBridge { Future<String?> read(String key); Future<void> write(String key, String value); Future<void> remove(String key); Future<void> updateAll(); }`
  - `class HomeWidgetBridge implements WidgetBridge`. It uses `HomeWidget.saveWidgetData`, `getWidgetData` and `updateWidget(qualifiedAndroidName: …)` for both receivers: `com.myuse.myuse.widget.DevicesWidgetReceiver` and `com.myuse.myuse.widget.DevicesPanelWidgetReceiver`.
  - `Future<void> publishSnapshot({required WidgetBridge bridge, required DashboardSource source, required LocalStore store, required String? deviceId, DateTime Function() now = DateTime.now})`:
    1. Fetch devices and rows for `rangeBounds(DashRange.week, now())`.
    2. Build the snapshot, write it to `widget_snapshot`, and call `updateAll`.
    3. If the fetch fails and a previous snapshot exists and `deviceId` isn't null: write `withLocalTotals(previous, deviceId, store.dayTotals(today), now)`.
    4. If the fetch fails and there's no previous snapshot: write nothing.
    5. Never throw; `debugPrint` errors instead.
  - `Future<void> publishSignedOut(WidgetBridge bridge)`.
- **Wiring:**
  - **app.dart:** after a successful `_sync` (Android only), call `publishSnapshot` with the dashboard source, store and device id from the providers. On sign-out, call `publishSignedOut`.
  - **Worker:** after `syncNow()` (Android only), call `publishSnapshot` with a `DashboardSource` adapter over `SyncRepository`. Reuse the existing `_RepoSource` by making a public factory `DashboardSource.fromRepo(SyncRepository)`.
- [ ] **Step 1: Write failing tests** with a fake bridge and source:
  - `publish writes snapshot and updates widgets`.
  - `fetch failure falls back to local totals over previous`.
  - `fetch failure without previous writes nothing`.
  - `publishSignedOut writes signedOut`.
  - `publish never throws`.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement and wire it up.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass and clean.
- [ ] **Step 5:** Commit with message `feat: publish widget snapshot after sync`.

### Task 4: Kotlin widget logic and parsing (JVM-tested)

**Files:**
- Modify: `android/app/build.gradle.kts` (add `testImplementation("junit:junit:4.13.2")` and `testImplementation("org.json:json:20240303")` for JVM org.json)
- Create: `android/app/src/main/kotlin/com/myuse/myuse/widget/SnapshotModels.kt`, `WidgetLogic.kt`
- Test: `android/app/src/test/kotlin/com/myuse/myuse/widget/WidgetLogicTest.kt`

**Interfaces:**
- Produces:
  - `data class DeviceToday(val id: String, val name: String, val platform: String, val todaySeconds: Int)`
  - `data class AppTime(val appName: String, val platform: String?, val seconds: Int)`
  - `data class Snapshot(val signedOut: Boolean, val day: String?, val generatedAtMillis: Long?, val devices: List<DeviceToday>, val week: List<Pair<String, Map<String, Int>>>, val topAppsAll: List<AppTime>, val topAppsByDevice: Map<String, List<AppTime>>)`, plus `fun parseSnapshot(json: String?): Snapshot?` (null for missing or invalid input).
  - `data class WidgetConfig(val devices: String, val panel: String, val bg: String, val text: String, val opacity: Float)`, plus `fun parseConfig(json: String?): WidgetConfig` (defaults per Global Constraints).
  - `fun formatDuration(seconds: Int): String`
  - `fun headerLabel(snapshotDay: String?, today: java.time.LocalDate): String` returns `"Today"` or `"Yesterday"`. A null day gives `"Today"`.
  - `data class DeviceRows(val rows: List<DeviceToday>, val moreCount: Int, val deviceNotFound: Boolean)`, plus `fun deviceRows(s: Snapshot, selected: String, max: Int): DeviceRows`
  - `fun topApps(s: Snapshot, selected: String, n: Int): List<AppTime>`
  - `fun resolveTextColor(bgArgb: Int, mode: String): Int`, using the same rule as Dart: white or `0xFF111111`, whichever has the higher contrast.
- [ ] **Step 1: Write failing JVM tests:**
  - `formatDuration matches app` (21720 gives `6h 02m`, 2880 gives `48m`, 30 gives `<1m`).
  - `header says Yesterday for old snapshot`.
  - `devices sorted desc and capped with more count`.
  - `missing selected device falls back to all`.
  - `single device top apps`.
  - `parseSnapshot handles signedOut and garbage`.
  - `parseConfig defaults`.
  - `auto text dark on light bg`.
- [ ] **Step 2:** Run `cd android && ./gradlew :app:testDebugUnitTest --tests "*WidgetLogicTest*"`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the same command. Expected: PASS.
- [ ] **Step 5:** Commit with message `feat: widget logic and parsing (Kotlin)`.

### Task 5: Glance widgets (2×2 and 2×4) and graph

**Files:**
- Modify:
  - `android/settings.gradle.kts`: add the `org.jetbrains.kotlin.plugin.compose` plugin at the same version as Kotlin (2.4.0).
  - `android/app/build.gradle.kts`: apply the compose plugin, set `buildFeatures { compose = true }`, and add `androidx.glance:glance-appwidget` (latest stable compatible version).
  - `android/app/src/main/AndroidManifest.xml`: add the 2 receivers.
- Create:
  - `GraphRenderer.kt`, `WidgetUi.kt`, `DevicesWidget.kt`, `DevicesPanelWidget.kt`
  - `res/xml/devices_widget_info.xml` and `res/xml/devices_panel_widget_info.xml`
  - `res/values/strings.xml` entries: the widget names "MyUse" and "MyUse + graph/apps"

**Interfaces:**
- Consumes the Task 4 helpers, and the snapshot and config read from home_widget's SharedPreferences. Use the documented access: `HomeWidgetPlugin.getData(context)`.
- Produces:
  - `class DevicesWidgetReceiver : GlanceAppWidgetReceiver` and `class DevicesPanelWidgetReceiver : GlanceAppWidgetReceiver`. Both must match the qualified names in Task 3. `onDeleted` removes `widget_config_<id>`.
  - `fun renderGraph(week: List<Pair<String, Map<String, Int>>>, deviceOrder: List<String>, colors: List<Int>, textColor: Int, widthPx: Int, heightPx: Int): android.graphics.Bitmap` draws 7 stacked bars with weekday initials. If every value is zero, it draws empty baseline bars.
- **Layout and behaviour:**
  - Follow spec §5.4: header, total, device rows, panel, the ⚙ corner and the empty states, with the exact copy from Global Constraints.
  - Background colour uses the config's opacity. A `"system"` bg uses `GlanceTheme.colors.widgetBackground`.
  - Draw a 1dp border in the text colour at 12% alpha.
  - Corner radius: `android.R.dimen.system_app_widget_background_radius` on API 31+, otherwise 16dp.
  - Use `SizeMode.Exact`.
- **Actions:**
  - The ⚙ button runs `actionStartActivity<WidgetConfigActivity>` with extra `appWidgetId`.
  - The rest of the widget runs `actionStartActivity<MainActivity>`.
- **Provider XML:**
  - 2×2: `targetCellWidth=2`, `targetCellHeight=2`, `minWidth=110dp`, `minHeight=110dp`.
  - 2×4: `targetCellWidth=4`, `targetCellHeight=2`, `minWidth=250dp`, `minHeight=110dp`.
  - Both: `updatePeriodMillis=1800000`, `resizeMode=horizontal|vertical`, `widgetFeatures=reconfigurable`, and `configure=com.myuse.myuse.widget.WidgetConfigActivity`.
- [ ] **Step 1:** Implement the Gradle setup, then run `flutter build apk --debug`. Expected: it builds.
- [ ] **Step 2:** Implement the widgets, the graph and the XML.
- [ ] **Step 3:** Run `flutter build apk --debug` and `cd android && ./gradlew :app:testDebugUnitTest`. Expected: it builds and the tests pass.
- [ ] **Step 4:** Commit with message `feat: Glance home-screen widgets`.

### Task 6: Widget settings screen (Flutter) and configure activity

**Files:**
- Create:
  - `android/app/src/main/kotlin/com/myuse/myuse/widget/WidgetConfigActivity.kt`, registered in the manifest with an `APPWIDGET_CONFIGURE` intent-filter, `exported=true`, and `taskAffinity=""` with `excludeFromRecents=true`
  - `lib/home_widgets/widget_config_app.dart`, `widget_config_screen.dart`, `widget_preview.dart`
- Modify: `lib/main.dart`, routing by `PlatformDispatcher.instance.defaultRouteName`.
- Test: `test/home_widgets/widget_config_screen_test.dart`

**Interfaces:**
- **Native side:**
  - `WidgetConfigActivity : FlutterActivity` reads `appWidgetId`, sets the result to RESULT_CANCELED first, and finds out which provider the widget belongs to, so it can tell the 2×2 from the 2×4.
  - It overrides `getInitialRoute()` to `"/widget-config?id=<id>&size=<small|wide>"`.
  - It exposes MethodChannel `myuse/widget_config` with method `finish({saved: bool})`. When `saved`, it calls `GlanceAppWidgetManager` update for that id and sets RESULT_OK with `EXTRA_APPWIDGET_ID`. Then it calls `finish()`.
- **Dart side:**
  - In `main()`, if `defaultRouteName` starts with `/widget-config`, parse `id` and `size` and run `WidgetConfigApp(id:, size:, bridge: HomeWidgetBridge(), channel: MethodChannel('myuse/widget_config'))`. Skip the tracker, Supabase and the shell.
  - `WidgetConfigScreen({required int id, required String size, required WidgetBridge bridge, required Future<void> Function(bool saved) onDone})`:
    - It loads `widget_config_<id>` (falling back to the defaults) and `widget_snapshot`, for the device names and the preview.
    - Controls:
      - device dropdown: "All devices" plus each snapshot device;
      - panel `SegmentedButton`, Graph/Top apps, shown only when size is `wide`;
      - preset swatches, including a "System" swatch;
      - a custom colour picker with HSV sliders;
      - text mode `SegmentedButton`;
      - an opacity `Slider` with 0.05 steps.
    - `WidgetPreview` updates live.
    - Save writes the config JSON, calls `bridge.updateAll()`, then `onDone(true)`.
    - Back calls `onDone(false)` and writes nothing.
  - `WidgetPreview({required WidgetConfig config, required Map<String,dynamic>? snapshot, required String size})`. It's a Flutter look-alike: background at the chosen opacity over a checkerboard, so transparency is visible.
- [ ] **Step 1: Write failing widget tests:**
  - `loads defaults when no config`.
  - `panel toggle only for wide`.
  - `save writes config and calls onDone true`.
  - `cancel does not save`.
  - `preview reflects opacity and colour`.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement the Dart side, the activity and the manifest.
- [ ] **Step 4:** Run `flutter test`, `flutter analyze` and `flutter build apk --debug`. Expected: all pass and it builds.
- [ ] **Step 5:** Commit with message `feat: widget settings screen`.

### Task 7: README and final verification

**Files:** Modify `README.md` by adding a "Home-screen widgets" section: how to add a widget, the settings, the "frosted" note (Android can't blur the wallpaper), the refresh timing (after each sync, roughly every 15 minutes), and a manual checklist from spec §6.

- [ ] **Step 1:** Write the README section.
- [ ] **Step 2:** Run `flutter test`, `flutter analyze`, `flutter build apk --release` and `cd android && ./gradlew :app:testDebugUnitTest`. Expected: everything passes and the release APK builds.
- [ ] **Step 3:** Commit with message `docs: home-screen widgets`.
