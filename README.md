# MyUse

MyUse is a personal screen-time tracker. It records how long you use each app on your Android phone and your Windows PC, and shows both on one dashboard. Your data syncs through a free Supabase project that you own.

## One-time setup

1. **Turn on Windows Developer Mode.** Open Settings, then System, then For developers, and switch on Developer Mode. Flutter needs this to build with plugins.
2. **Create a free Supabase project** at https://supabase.com (the free plan is enough).
3. **Create the tables.** In your project open the SQL Editor, paste in the whole contents of `supabase/migrations/0001_init.sql`, and click Run.
4. **Check sign-in.** Go to Authentication, then Providers, and make sure Email is enabled. For a quick personal setup you can also turn off "Confirm email" so new accounts work straight away.
5. **Copy your keys.** Go to Project Settings, then API, and copy the **Project URL** and the **anon public** key (newer dashboards call it the **publishable** key). You will pass these to the app below.

## Run in development

Replace the placeholders with your own values.

Windows:

```
flutter run -d windows --dart-define=SUPABASE_URL=https://YOUR-PROJECT-ID.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR-ANON-PUBLIC-KEY
```

Android (phone connected with USB debugging on):

```
flutter run -d <device-id> --dart-define=SUPABASE_URL=https://YOUR-PROJECT-ID.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR-ANON-PUBLIC-KEY
```

Run `flutter devices` to see your phone's device id.

Prefer not to type the keys each time? Copy `env.example.json` to `env.json`, fill in your values, and run:

```
flutter run -d windows --dart-define-from-file=env.json
```

`env.json` is git-ignored so your keys are not committed.

## Build for real use

Use the same `--dart-define` flags (or `--dart-define-from-file=env.json`) as above. Without them the app starts but only shows "Missing Supabase config".

**Windows**

```
flutter build windows --release --dart-define-from-file=env.json
```

The app is in `build\windows\x64\runner\Release\`. Keep and copy the **whole folder**, not just `myuse.exe`, because the DLLs and `data` folder next to it are required. Put the folder somewhere permanent (for example `C:\Apps\MyUse`) and run `myuse.exe`.

**Android**

```
flutter build apk --release --dart-define-from-file=env.json
```

The APK is at `build\app\outputs\flutter-apk\app-release.apk`. Install it with a connected phone:

```
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

Or copy the APK to the phone and open it there (you may need to allow installs from your file manager).

## First run on each device

- Sign in (or create an account) with the **same email and password** on both devices.
- **Android:** MyUse asks for **Usage access**. Tap through to the system screen, find MyUse, and allow it. Without this it cannot see which apps you use.
- **Windows:** MyUse lives in the system tray (near the clock). Closing the window hides it rather than quitting; use the tray menu's Quit to exit. It starts at login automatically, and you can turn that off in Settings inside the app.

## Home-screen widgets (Android)

MyUse has two home-screen widgets that show today's screen time without opening the app.

**Add one**

1. Long-press an empty spot on your home screen and open **Widgets**.
2. Find **MyUse** in the list.
3. Pick **MyUse** (2×2, one small square) or **MyUse + graph/apps** (2×4, a wide one).
4. Drag it onto the home screen. The settings screen opens straight away; choose your options and tap **Save**. Backing out on first placement means the widget is not added.

**Change settings later:** tap the ⚙ on the widget, or long-press the widget and choose **Edit**.

**Options**

- **Device:** all devices, or just one of them.
- **Panel** (2×4 widget only): a 7-day **Graph** or your **Top apps**.
- **Background:** a preset colour, **System** (follows your phone's colours), or **Custom colour** to mix your own.
- **Text:** **Auto** picks light or dark text so it stays readable on your background, or force **Light** or **Dark**.
- **Transparency:** an opacity slider from see-through to solid. It applies only to preset and custom background colours; the **System** background is always solid.

**About the "frosted" look:** Android does not let apps blur your wallpaper, so a real frosted-glass effect is not possible. Lowering the opacity gives a soft frosted tint instead. This works only with preset and custom background colours, not **System**.

**When it updates:** after each sync. That happens about every 15 minutes in the background, and also whenever you open or refresh the app. The header shows when it last updated, for example "Today · 14:05".

**After midnight:** the widgets redraw shortly after midnight (Android may delay this by a few minutes), and the header says "Yesterday" until the next sync brings in the new day's numbers.

**Empty-state messages**

- "Open MyUse once to set up": the app has not synced yet. Open MyUse once.
- "Open MyUse to sign in": you are signed out. Open MyUse and sign in.
- "No usage yet today": nothing has been recorded today. This is normal early in the day.
- "device not found": the device this widget was set to is no longer in your data. Tap the ⚙ and pick another device.

## Verify it works

1. Install the APK with `adb install`, sign in to the same account on both devices, grant Usage access, and use each device for a while.
2. Both devices show up on each dashboard.
3. The Android total is within about 5% of Digital Wellbeing for today.
4. Locking the PC for 10 minutes adds no time.
5. Widgets: place both widgets and confirm the settings screen opens each time.
6. Widgets: try each option (device, panel, background, text, transparency) and confirm the widget changes.
7. Widgets: check transparency on a busy wallpaper.
8. Widgets: close the app, wait for a background sync (about 15 minutes), and confirm the widget updates.
9. Widgets: after midnight, confirm the header says "Yesterday" until the next sync.
10. Widgets: reconfigure an existing widget with the ⚙ or long-press, then Edit, and confirm the change sticks.
11. Widgets: place two 2×4 widgets and check that both update (`adb logcat` shows no TransactionTooLargeException).

## Privacy

MyUse stores only app names and how long each was used. It does not record window titles, web addresses, or keystrokes.

## Troubleshooting

- **"Building with plugins requires symlink support"**: Windows Developer Mode is off. Run `start ms-settings:developers`, turn on Developer Mode, then build again.
- **"Missing Supabase config"**: the app was built or run without the keys. Add `--dart-define=SUPABASE_URL=...` and `--dart-define=SUPABASE_ANON_KEY=...` (or `--dart-define-from-file=env.json`) and rebuild.
- **Sign-up says to confirm your email, or you can't sign in after sign-up**: Supabase is waiting for you to click the confirmation link it emailed. Click it, or turn off "Confirm email" under Authentication, then Providers, then Email.



W4QADS
