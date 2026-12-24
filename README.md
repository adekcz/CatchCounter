# Juggle Timer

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

The Android release build is signed with debug keys. That is fine for your own
phone, but Google Play needs a key of your own.

## How detection works

1. `lib/detector/onset_detector.dart` finds short, sudden sounds that rise above
   the background noise and die away quickly.
2. `lib/detector/run_tracker.dart` looks for a steady rhythm of 2.2 to 10 of them
   per second. It allows uneven hands, changes of speed, extra noises and catches
   that were not heard, which it fills in. A run ends where the rhythm was last
   convincing.
3. `lib/app/` holds the screen, history and microphone access.

The detector is plain Dart, so it can be tried on any recording:

    ffmpeg -i video.mp4 -ac 1 -ar 16000 -c:a pcm_s16le out.wav
    dart run tool/analyze.dart out.wav

Add `--onsets` to print every sound considered.

## Known limits

- The detector was tuned on synthetic sound. Check it against real recordings.
- It hears rhythm, not balls. Clapping, or music with a clear beat, can be
  taken for juggling.
- Loud throws halfway between catches can double the count. Tap a run to
  correct it.
- Time runs from the first catch to the last one.
