# vector_signal_flutter

Flutter SDK for **Vector Signal**, mobile UX analytics. It records screens, taps, API calls
and errors, and optionally masked session replay, so the Vector Signal dashboard can show
where users get stuck: rage taps, dead taps, slow or failing APIs, screen loops and
abandoned funnels.

The SDK needs a Vector Signal server and a project **write key**. It does nothing on its own.

## Install

```yaml
dependencies:
  vector_signal_flutter:
    git:
      url: https://github.com/lee3010/vector-signal-flutter.git
      ref: v0.7.0
```

Flutter 3.13 or newer. Android adds a small native part (API capture for OkHttp, fast
replay image encoding); other platforms use pure Dart.

## Start it

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await VectorSignal.init(
    writeKey: 'vs_...',                    // public project write key (can only send events)
    host: 'https://signal.example.com',   // your Vector Signal server
    appVersion: '1.4.0+2051',
  );
  runApp(const MyApp());
}
```

After login, link events to your **internal** user id (never a phone number or email). The
screens used before login are linked to the same user. On logout, forget the user:

```dart
await VectorSignal.identify(userId);
await VectorSignal.reset();
```

## Screens

```dart
MaterialApp(navigatorObservers: [VectorSignalObserver()], ...);
GoRouter(observers: [VectorSignalObserver()], routes: [...]);
```

Routes need a name. Pages inside a go_router `ShellRoute` / `StatefulShellRoute` use nested
navigators: add an observer there too, or call `VectorSignal.screen('/tab')` on tab change.

## Taps (and the replay area)

Wrap the app once:

```dart
MaterialApp(
  builder: (context, child) => VectorSignalTapCapture(child: child!),
  ...
);
```

Each tap records its position, the screen size (for heatmaps), the screen and what it hit
(`button`, `toggle`, `text`, `none`), never any text. Only button taps with no visible effect count as dead taps. Give
important buttons a stable label:

```dart
VSLabel(name: 'create_order', child: FilledButton(onPressed: create, child: Text(l10n.create)));
```

## API calls

One line where your app makes HTTP calls:

| Your app calls its API from | Add |
|---|---|
| Kotlin (OkHttp / Retrofit) | `OkHttpClient.Builder().addInterceptor(VectorSignalOkHttpInterceptor())` |
| Dart (Dio) | `dio.interceptors.add(VectorSignalDioInterceptor())` |
| Anything else | `await VectorSignal.timeApi('getWallet', () => call())` |

Only the method and path are recorded, with ids and personal values replaced:
`/api/user/12345` becomes `GET /api/user/{id}`. Query strings, headers and bodies are never
read.

## Custom events

```dart
VectorSignal.track('checkout_start');
VectorSignal.track('checkout_success', {'source': 'cart'});
```

## Errors

Uncaught Flutter and platform errors are recorded as `$error`: the type, a short message and the top
of the stack trace (code locations only, e.g. `Wallet.load (package:app/wallet.dart:42)`). The dashboard
groups them into issues on the Errors page.
Handlers installed before `init`, such as Crashlytics, keep working. Turn off with
`captureErrors: false`.

## Session replay (off until turned on in the dashboard)

Turn it on in the dashboard: **Project settings, Session replay**. No app change or new
release is needed: the SDK reads the project's settings at start-up (and again when the app
comes back after 30 minutes), keeps them on the device for offline starts, and replay stays
off until they were loaded once. Turned off in the dashboard, recording stops right away;
new percentages apply from the next app start and a new masking level from the next frame.

Two kinds of recording, decided once per session:

- **In full** (dashboard: "Record in full"): frames are sent as the session happens.
- **On struggle** (dashboard: "Record on struggle"): the other sessions keep the last
  minute on the device. When a struggle happens (rage tap, dead tap, app error, failed
  API, or an API slower than 3 s), those frames are sent and the rest of the session is
  recorded in full. Sessions without a struggle send no frames at all.

`ReplayConfig` tunes masking and capture timing only:

```dart
await VectorSignal.init(..., replay: const ReplayConfig(maskImages: true));
```

To set the percentages in code instead of the dashboard, pass `remoteSettings: false` and
`ReplayConfig(sampleRate: 0.1, onStruggleSampleRate: 1)`.

- **Masked on the device, before upload.** The level is set on the dashboard
  (Project settings, Session replay, Masking); Strict until the settings are loaded:

  | | Strict (default) | Balanced | Relaxed |
  |---|---|---|---|
  | Text fields, passwords, `VSMask` | hidden | hidden | hidden |
  | Text with a digit (any script: amounts, balances, account numbers, dates) | hidden | hidden | shown |
  | Other text (labels, buttons, names) | hidden | shown | shown |
  | Charts (custom-painted areas) | hidden | hidden | shown |
  | Inside `VSUnmask` | shown | shown | shown |

  Icons stay visible. Wrap anything else sensitive in `VSMask`; wrap safe labels in `VSUnmask`.
  An organization admin can set the lowest level its projects may use (Settings, Security).
  To keep an app stricter whatever the dashboard says, set a floor in code:

  ```dart
  replay: const ReplayConfig(minMasking: ReplayMasking.strict)
  ```

  `maskAllText` (0.6 and older) still works: `true` keeps Strict, `false` means Relaxed.
- Small frames only when something changes: about 1 per second for a few seconds after a
  touch or screen change, at most 1 per 10 s while untouched, and nothing after 2 minutes
  without a touch. At most 600 frames per session. WebP on Android.
- Frames are kept in memory only (never on the device's disk), at most about 90 at a time.
- Tell your users: mention usage analytics and screen recording in your privacy policy.

## Sending and offline

- Events are queued, saved to a private file and sent in batches: every 30 s, at 20 events,
  or when the app goes to the background. Network errors back off up to 5 minutes.
- At most 1,000 queued events; the oldest are dropped first.
- Every event carries the app version, the phone model (e.g. `Samsung SM-A155F`) and the
  Android version (e.g. `Android 14 (API 34)`), so the dashboard can filter by them. The
  server adds the country from the request's IP address and keeps only the 2-letter code,
  never the IP itself.

## Privacy

- **Never collected:** text from widgets or text fields (in replay frames it is covered),
  contacts, location, device identifiers such as IMEI or advertising id.
- **Property filter:** keys that look sensitive (`password`, `pin`, `otp`, `token`,
  `balance`, `amount`, `account`, `card`, `bank`, `phone`, `email`, `address`...) are removed
  on the device and again on the server. Nested values are dropped, strings cut to 500
  characters, at most 50 properties per event.
- **Opt out:** `VectorSignal.setEnabled(false)` stops recording and clears unsent events.
- **Sampling:** `sampleRate: 0.1` records about 10% of installs.

## Example

See [example/](example/README.md).

## Licence

Free to use in apps that send data to a Vector Signal service. See [LICENSE](LICENSE).
