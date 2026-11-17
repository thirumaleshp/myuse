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

## Verify it works

1. Install the APK with `adb install`, sign in to the same account on both devices, grant Usage access, and use each device for a while.
2. Both devices show up on each dashboard.
3. The Android total is within about 5% of Digital Wellbeing for today.
4. Locking the PC for 10 minutes adds no time.

## Privacy

MyUse stores only app names and how long each was used. It does not record window titles, web addresses, or keystrokes.

## Troubleshooting

- **"Building with plugins requires symlink support"**: Windows Developer Mode is off. Run `start ms-settings:developers`, turn on Developer Mode, then build again.
- **"Missing Supabase config"**: the app was built or run without the keys. Add `--dart-define=SUPABASE_URL=...` and `--dart-define=SUPABASE_ANON_KEY=...` (or `--dart-define-from-file=env.json`) and rebuild.
- **Sign-up says to confirm your email, or you can't sign in after sign-up**: Supabase is waiting for you to click the confirmation link it emailed. Click it, or turn off "Confirm email" under Authentication, then Providers, then Email.
