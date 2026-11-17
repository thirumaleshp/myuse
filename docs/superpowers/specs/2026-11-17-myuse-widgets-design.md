# MyUse — Android Home-Screen Widgets — Design

Date: 2026-11-17
Status: Draft, awaiting approval
Builds on: `2026-11-17-myuse-screentime-design.md` (MyUse v1)

## 1. Intent and why

MyUse v1 shows combined phone and PC screen time inside the app. The user
wants to see it at a glance on the Android home screen, without opening the
app. That means a list of their devices with today's screen time, styled to
match their wallpaper. The larger widget can also show a graph or their
most-used apps.

## 2. Goals, non-goals, anti-goals

**Goals**
- Two Android home-screen widgets:
  - **2×2 "Devices"**: today's total plus a list of devices with time
    ("📱 Phone – 2h 42m", "💻 Laptop – 2h 20m").
  - **2×4 "Devices + panel"**: the same list on the left, and one extra panel
    on the right that the user picks: a **7-day graph** or the **top 3 apps
    today**.
- Each placed widget can be customised on its own:
  - **Devices:** all devices, or one specific device.
  - **Panel** (2×4 only): graph or top apps.
  - **Background colour:** from presets or a custom colour.
  - **Text colour:** auto (picked for contrast), light or dark.
  - **Transparency:** 0–100%, for a see-through "frosted" look.
- Settings open when the widget is placed. They can be reopened later with
  long-press → Edit (Android 12+) or by tapping the small ⚙ in the widget's
  corner (all versions).
- Tapping the rest of the widget opens the MyUse dashboard.
- Widgets refresh after every sync (the 15-min background worker, app open
  and resume, and pull-to-refresh) without the app being open.

**Non-goals**
- Windows desktop widgets.
- Hour-by-hour graphs, which would need new per-hour data.
- Real wallpaper blur: Android widgets can't blur what's behind them.
- Widget-only data fetching on its own schedule (it reuses the existing
  sync).
- iPhone widgets.

**Anti-goals**
- Noticeable extra battery or data use. The widget must not add its own
  network polling.
- Stale numbers shown as if fresh. The widget always shows when its data was
  last updated.
- Text that's unreadable on the chosen background.

## 3. Constraints

- Android only. minSdk is unchanged (Flutter default, currently 24).
- Glance requires Jetpack Compose in the Android module.
- The widget process can't run Dart. It only reads data the Dart side wrote
  ahead of time.
- "Blur" is approximated with a translucent tint plus a subtle 1dp light
  border (frosted look). The user agreed to this.
- Widget redraws are rate-limited by Android. Our updates are pushed after a
  sync (at most every ~15 min in the background), plus `updatePeriodMillis`
  of 30 min so the "updated X ago" text stays honest.

## 4. Approaches considered

| Approach | Trade-off | Decision |
|---|---|---|
| **A. Jetpack Glance widgets + `home_widget` data bridge + Flutter settings screen** | Clean handling of both sizes, colours and transparency; adds about 1–2 MB of Compose/Glance | **Chosen** |
| B. Classic XML RemoteViews widgets | Same data flow, but a lot of fiddly code for per-widget colours and transparency, and separate layouts per size | Rejected |
| C. Render the whole widget in Flutter as an image | Looks identical to the app, but text isn't crisp, it uses more memory, and it refreshes only when Flutter runs | Rejected |

## 5. Architecture

```
 Dart (app or workmanager isolate)                Android (widget host)
 ┌──────────────────────────────────┐            ┌─────────────────────────────┐
 │ after any successful sync /      │  home_     │ DevicesWidget (2×2)         │
 │ dashboard fetch:                 │  widget    │ DevicesPanelWidget (2×4)    │
 │  WidgetSnapshotBuilder           │ ─────────► │  read snapshot JSON +       │
 │   → snapshot JSON                │  prefs     │  per-widget config JSON     │
 │  HomeWidget.saveWidgetData       │            │  Glance UI; graph = Bitmap  │
 │  HomeWidget.updateWidget (both)  │            │  drawn in Kotlin Canvas     │
 └──────────────────────────────────┘            └─────────────────────────────┘
 ┌──────────────────────────────────┐
 │ WidgetConfigActivity (Flutter)   │  writes widget_config_<appWidgetId>
 │  route: /widget-config?id=N      │  then RESULT_OK + updates that widget
 └──────────────────────────────────┘
```

### 5.1 Widget snapshot (written by Dart, read by Kotlin)

The snapshot is one JSON string under the key `widget_snapshot`, in
`home_widget`'s shared storage:

```json
{
  "v": 1,
  "generatedAt": "2026-11-17T14:05:00Z",
  "day": "2026-11-17",
  "devices": [
    {"id": "…", "name": "My Phone", "platform": "android",
     "todaySeconds": 9720, "lastSeenAt": "2026-11-17T14:04:10Z"}
  ],
  "week": [ {"day": "2026-11-11", "byDevice": {"<id>": 5400}} ],
  "topAppsAll":   [ {"deviceId": "…", "platform": "windows", "appName": "VS Code", "seconds": 3300} ],
  "topAppsByDevice": { "<id>": [ {"appName": "YouTube", "seconds": 4200} ] }
}
```

- `week` has 7 entries (6 days ago through today), including zero days.
- `topAppsAll` holds the top 5 across devices. `topAppsByDevice` holds the
  top 5 per device. The widget shows 3.
- It is built with the existing `summarize()` from the dashboard's
  rows/devices, so there's no new aggregation logic.
- Privacy is unchanged: only app names, device names and seconds.

**Who writes it:**
- **App (main isolate):** whenever `dashboardDataProvider(today)` or
  `(week)` loads successfully. The week data is used for the graph, and today
  for the list and top apps. To keep it simple and always complete, the app
  writes the snapshot from one helper that fetches the 7-day range: today is
  the last day of that range. When offline, it uses the same cached-plus-local
  merge the dashboard uses.
- **Background worker** (every 15 min): after `syncNow()`, it fetches devices
  and the last 7 days of rows and writes the snapshot. If the fetch fails
  (offline), it rebuilds from the previous snapshot, replacing only this
  phone's numbers with its local totals, and keeps `generatedAt` as the time
  of the last full fetch. This is one extra small read per worker run; the
  rows are about 50 per device per day.
- After writing, it calls `HomeWidget.updateWidget` for both widget
  receivers.
- When signed out, it writes `{"v":1,"signedOut":true}`. The widget shows
  "Open MyUse to sign in".

### 5.2 Per-widget config

Each config is one JSON string under the key `widget_config_<appWidgetId>`:

```json
{ "devices": "all" | "<deviceId>",
  "panel": "graph" | "apps",
  "bg": "#1E1E2E", "text": "auto" | "light" | "dark",
  "opacity": 0.65 }
```

- **Defaults** when the widget is placed: all devices, graph, the
  `#1E1E2E` preset, auto text, 0.65 opacity.
- **Presets:** about 8 swatches, including a "Material You" option that
  follows the system's dynamic colour. A custom colour comes from a
  hue/saturation/brightness picker built in Flutter, so there's no new
  dependency.
- **Auto text colour:** light or dark is chosen by the background's
  luminance, with a contrast check. The result is always ≥ 4.5:1 against
  the background colour at full opacity.
- **Missing device:** if the chosen device no longer exists in the snapshot,
  the widget falls back to all devices and shows a small "device not found"
  hint.
- **Removing a widget:** `onDeleted` deletes its config key.

### 5.3 Settings screen (Flutter)

- `WidgetConfigActivity` is a `FlutterActivity` subclass. The manifest
  declares it as the configure activity for both widgets. It opens the
  Flutter route `/widget-config` with the `appWidgetId` and widget size.
- The screen has:
  - a live preview of the widget, drawn in Flutter to look like the widget;
  - a device picker (All plus each device from the snapshot);
  - a panel toggle (2×4 only);
  - colour swatches and a custom picker;
  - text colour (Auto/Light/Dark);
  - a transparency slider;
  - a **Save** button.
- **Save:** writes the config, triggers the widget update, and finishes with
  `RESULT_OK`. Back/cancel on first placement returns `RESULT_CANCELED`, so
  Android doesn't add the widget.
- **Reconfigure:** `android:widgetFeatures="reconfigurable"` (Android 12+),
  plus the ⚙ tap target on every version.
- **Tap anywhere else:** opens `MainActivity` (the dashboard).

### 5.4 Widget UI (Glance)

2×2:
```
┌──────────────────┐
│ Today · 14:05  ⚙ │
│ 5h 02m           │
│ 📱 My Phone 2h42m│
│ 💻 My PC    2h20m│
└──────────────────┘
```
2×4:
```
┌─────────────────────────────────────┐
│ Today · 14:05 5h 02m  │ ▂▅▃▇▄▆█   ⚙ │
│ 📱 My Phone   2h 42m  │ M T W T F S S│
│ 💻 My PC      2h 20m  │  (or top 3)  │
└─────────────────────────────────────┘
```
- **Header:**
  - "Today", or "Yesterday" when the snapshot's `day` is before the local
    date (so midnight never shows yesterday's totals as today's).
  - "· HH:mm" is the snapshot's `generatedAt` in local time.
  - The ⚙ opens the settings screen.
- **One device selected:** the header shows that device's name and total. The
  list area shows its top apps on 2×2 (top 2), and the panel follows the
  user's choice on 2×4.
- **All devices:** up to 3 devices on 2×2 and 4 on 2×4, sorted by today's
  time (highest first). Extra devices are folded into "+N more".
- **Duration format:** the same rules as the app ("6h 02m", "48m", "<1m").
- **Graph:**
  - A Kotlin `Canvas` draws a `Bitmap`: 7 stacked bars, one colour per device
    in a fixed order, and weekday initials underneath.
  - Device colours come from a small palette checked for contrast against
    the background.
  - The bitmap is drawn at the widget's current size (Glance `LocalSize`) and
    pixel density.
- **Background:**
  - The chosen colour at the chosen opacity.
  - Rounded corners use the system widget radius on Android 12+
    (`system_app_widget_background_radius`), otherwise 16dp.
  - Frosted look: a 1dp border in the text colour at 12% alpha.
- **Empty or error states:**
  - Signed out: "Open MyUse to sign in".
  - No data yet: "No usage yet today".
  - Snapshot missing: "Open MyUse once to set up".
- **Sizes:** the 2×2 widget uses `targetCellWidth/Height` 2×2, and the 2×4
  widget uses 4×2 (2 rows × 4 columns). Each one has `minWidth/minHeight`
  for launchers before Android 12. Both are resizable horizontally and
  vertically within sensible limits, with `SizeMode.Exact` layouts.

## 6. Testing

- **Dart unit tests:**
  - snapshot building from rows and devices: totals, 7-day fill, top-apps
    per device and across devices, the signed-out snapshot;
  - the worker offline rebuild, which replaces only this device's numbers;
  - config JSON round-trip and defaults;
  - the auto text-colour contrast function.
- **Flutter widget tests for the settings screen:**
  - the preview reflects the choices;
  - Save writes the config, through a fake bridge;
  - cancel on first placement doesn't save.
- **Kotlin unit tests (JVM)** for pure helpers:
  - snapshot/config parsing;
  - device filtering and sorting, and "+N more";
  - "Today" vs "Yesterday";
  - duration formatting matching Dart's rules.
- **Manual checks on a phone:**
  - place both widgets and confirm the settings screen opens;
  - check each option;
  - check transparency on a busy wallpaper;
  - confirm the widget updates after a background sync while the app is
    closed;
  - check the midnight header;
  - check reconfigure.

## 7. Left to the builder

- Glance library versions, and Compose compiler setup compatible with the
  project's Kotlin/AGP.
- The exact preset swatches and the device bar palette, as long as they meet
  the contrast rule.
- Widget preview images/layouts for the launcher's widget picker.
- File and package layout inside `android/app/src/main/kotlin/…/widget/`.
