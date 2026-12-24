import 'dart:io';

import 'package:flutter/services.dart';
import 'package:record/record.dart';

/// Source of mono 16-bit PCM audio.
abstract interface class Microphone {
  int get sampleRate;

  /// Starts listening, or returns null if the user refused access.
  Future<Stream<Uint8List>?> start();
  Future<void> stop();
}

class PhoneMicrophone implements Microphone {
  // Android only: keeps the app listening while the screen is off.
  static const _background = MethodChannel('catch_counter/background');

  final _recorder = AudioRecorder();

  @override
  int get sampleRate => 16000;

  @override
  Future<Stream<Uint8List>?> start() async {
    if (!await _recorder.hasPermission()) return null;
    if (Platform.isAndroid) await _background.invokeMethod<void>('start');
    try {
      return await _recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRate,
          numChannels: 1,
          // Every bit of processing that phones do for speech hurts here.
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
          // Pausing would take audio focus on Android, which stops the user's
          // music, and would never resume once another app plays something.
          audioInterruption: AudioInterruptionMode.none,
          audioRouteChange: AudioRouteChangeMode.follow,
          androidConfig: const AndroidRecordConfig(
            audioSource: AndroidAudioSource.voiceRecognition,
            manageBluetooth: false,
          ),
          // Music may keep playing, and a headset is not used as microphone.
          iosConfig: const IosRecordConfig(
            categoryOptions: [
              IosAudioCategoryOption.mixWithOthers,
              IosAudioCategoryOption.defaultToSpeaker,
              IosAudioCategoryOption.allowBluetoothA2DP,
            ],
          ),
        ),
      );
    } on Object {
      await stop();
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _recorder.stop();
    } finally {
      if (Platform.isAndroid) await _background.invokeMethod<void>('stop');
    }
  }
}
