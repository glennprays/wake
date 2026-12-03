<p align="center">
  <img src="docs/images/icon.png" width="96" alt="Wake app icon">
</p>

<h1 align="center">Wake</h1>

<p align="center">An Android alarm clock for people who sleep through one alarm.</p>

<p align="center">
  <img src="docs/images/home.png" width="240" alt="Home screen with the next alarms">
  <img src="docs/images/editor.png" width="240" alt="Editing a sequence of alarms">
  <img src="docs/images/ringing.png" width="240" alt="An alarm ringing">
</p>

## Why

Most of us set three or four alarms a few minutes apart and fix them one by one every
night. Wake treats that habit as the main feature. You set up a sequence, for example
06:00, 06:07, 06:13 and so on, and turn it on or off with a single switch. Each alarm
in the sequence (a "nag") rings on its own, so stopping one leaves the rest waiting.
When you are actually up, one tap stops everything left for the day.

It runs fully on the phone. There is no account, no server and no tracking.

## What it does

- **Sequences.** Pick a start time, a gap and a count, and Wake fills in the times.
  Every time can then be moved, renamed or removed.
- **One switch per sequence.** Arming schedules every alarm in it. Disarming cancels them all.
- **Stop one, or stop all.** Stop silences the alarm that is ringing now. "I'm up. Stop all"
  ends the rest of today's sequence.
- **Repeat days.** Weekdays, weekends or any set of days. With no days picked it rings once.
  You can also skip just the next morning without turning the sequence off.
- **Wake-proof stopping.** Instead of a Stop button, ask for a sum, a shake, or a scan of a
  QR code you keep in another room. Snooze stays available either way.
- **Snooze, ring length and fade-in** can be set per sequence. If you ignore an alarm it
  goes quiet after its ring time, and the next one still rings on schedule.
- **Survives restarts.** Alarms come back after a reboot, an app update or a time zone change.
- **Backups.** Export every sequence to a JSON file from the `⋯` menu on Home, and
  import it again on another phone.

<p align="center">
  <img src="docs/images/wake-proof-math.png" width="240" alt="Math challenge before the alarm stops">
  <img src="docs/images/first-run.png" width="240" alt="First run permissions screen">
</p>

## Install

Download the latest `wake-x.y.z.apk` from
[Releases](https://github.com/glennprays/wake/releases) and open it on your phone.
Android will ask you to allow installs from your browser or file manager the first time.

Needs Android 7.0 or newer. Wake is not on the Play Store, and there is no iPhone version yet.

### Getting alarms to ring on time

On first launch Wake asks for three things: notifications, exact alarms, and to be left
out of battery optimization. Without them Android may hold an alarm back until you pick
up the phone.

Some phone makers add their own battery manager on top of Android and close apps in the
background anyway. Infinix, Tecno, itel, Xiaomi, Oppo, Realme, OnePlus, Vivo, Samsung and
Huawei are the usual ones. On those phones the first-run screen lists the extra settings
for your model. [dontkillmyapp.com](https://dontkillmyapp.com) has more detail.

## Building from source

You need Flutter 3.44 and an Android SDK.

The two typefaces are not in this repository. Their license (the ITF Free Font License)
allows shipping them inside the app but not publishing the font files. Download
[Clash Display](https://www.fontshare.com/fonts/clash-display) and
[General Sans](https://www.fontshare.com/fonts/general-sans) from Fontshare and put these
files in `assets/fonts/`:

```
ClashDisplay-Semibold.otf  ClashDisplay-Bold.otf
GeneralSans-Regular.otf    GeneralSans-Medium.otf    GeneralSans-Semibold.otf
```

Then:

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

Checks:

```bash
flutter analyze
flutter test                          # everything, including screenshot tests
flutter test --exclude-tags golden    # what CI runs
```

Screenshot ("golden") tests are rendered on macOS. Text renders slightly differently on
Linux, so CI skips them. After changing a screen on purpose, refresh them with
`flutter test --update-goldens`.

A local `flutter build apk --release` is signed with your debug key unless
`android/key.properties` points at the release keystore.

## Releases

Work happens on `dev`. To publish a version, open a pull request from `dev` to `main` and
add one label:

| Label | Example |
|---|---|
| `release:patch` | 1.2.3 to 1.2.4 |
| `release:minor` | 1.2.3 to 1.3.0 |
| `release:major` | 1.2.3 to 2.0.0 |

When the PR is merged, the Release workflow tests the code, builds a signed APK, and
publishes it on the Releases page under a new tag. A merge without a label releases nothing.

The signing key is stored in the repository secrets `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_CERT_SHA256`. Before
publishing, the workflow checks that the APK was signed with that key. Keep a copy of the
keystore somewhere safe: Android only installs an update if it is signed with the same
key as the version already on the phone.

CI restores the fonts from five more secrets, one per file (`FONT_CLASHDISPLAY_BOLD` and so
on, each a gzipped, base64 copy). Pull requests from forks do not get secrets, so their CI
run stops at that step.

## Project layout

```
lib/
  models/      sequences and alarms
  data/        storage (Hive) and JSON export / import
  services/    scheduling; Android code lives only in the *_scheduler.dart files
  state/       Riverpod controllers
  ui/          home, editor, ringing, first run
  theme/       colors, type and spacing
```

Design decisions are written up in [`docs/adr`](docs/adr). The visual rules are in
[`DESIGN_BRIEF.md`](DESIGN_BRIEF.md).

## Credits

Clash Display and General Sans are from Fontshare under the ITF Free Font License and are
not covered by this repository's license. The sounds are CC0; they and the other assets are
listed in [`ASSET_CREDITS.md`](ASSET_CREDITS.md).

## License

The code is MIT licensed, see [`LICENSE`](LICENSE).
