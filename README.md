# CatchCounter

Put the phone nearby, press **Start listening** and juggle. The app hears the
catches and saves every run with its time, number of catches and speed. After a
drop or a pause, the next run becomes a new entry. It keeps listening with the
screen off. Sound is analysed on the phone and is never stored or sent.

## Build

Needs [Flutter](https://docs.flutter.dev/get-started/install).

    flutter run                    # on a connected phone
    flutter build apk --release    # build/app/outputs/flutter-apk/app-release.apk
    flutter build ipa              # iOS, on a Mac with Xcode
    flutter test

Every push to GitHub also runs the tests and builds an APK. Open the run under
**Actions** and download the APK from **Artifacts**.

### Signing key

Android only installs an update over an existing app if both are signed with the
same key; otherwise the app has to be uninstalled, which deletes its history.
Without the setup below, GitHub signs every build with a different throwaway key.

1. Create a key, with `keytool` from any Java installation. Choose a password when
   asked:

       keytool -genkeypair -keystore catchcounter.p12 -storetype PKCS12 \
         -alias catchcounter -keyalg RSA -keysize 4096 -validity 10000 \
         -dname CN=CatchCounter

2. In the repository, open **Settings > Secrets and variables > Actions** and add:
   - `ANDROID_KEYSTORE_BASE64`: the output of `base64 -w0 catchcounter.p12`
     (on a Mac, `base64 -i catchcounter.p12`)
   - `ANDROID_KEYSTORE_PASSWORD`: the password

Keep the file and password somewhere safe, and never commit them. A lost key
cannot be replaced. For a signed build on your own computer, set
`ANDROID_KEYSTORE_PATH` and `ANDROID_KEYSTORE_PASSWORD`.

## How detection works

1. `lib/detector/onset_detector.dart` finds short, sudden sounds that rise above
   the background noise and die away quickly.
2. `lib/detector/run_tracker.dart` looks for a steady rhythm of 2.2 to 10 of them
   per second. It allows uneven hands, changes of speed, extra noises and catches
   that were not heard, which it fills in. A run ends where the rhythm was last
   convincing.
3. `lib/detector/pattern_tracker.dart` is the experimental detector for siteswaps
   with holds or gaps, off by default. It looks for any sequence that repeats,
   and only adds runs that the main detector did not find.
4. `lib/app/` holds the screen, history and microphone access.

The detector is plain Dart, so it can be tried on any recording:

    ffmpeg -i video.mp4 -ac 1 -ar 16000 -c:a pcm_s16le out.wav
    dart run tool/analyze.dart out.wav

Add `--onsets` to print every sound considered, and `--uneven` to switch on the
experimental detector.

## Known limits

- The detector was tuned on synthetic sound and thirteen real recordings from one
  juggler. Other balls, rooms and patterns may need adjustments.
- It hears rhythm, not balls. Clapping, or music with a clear beat, can be
  taken for juggling.
- Loud throws halfway between catches can double the count. Tap a run to
  correct it.
- Time runs from the first catch to the last one.
