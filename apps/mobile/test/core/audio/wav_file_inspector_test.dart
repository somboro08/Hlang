import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/audio/audio_capture_service.dart';

void main() {
  group('WavFileInspector', () {\n    test('uses the private Storage bucket file-size ceiling', () {\n      expect(WavFileInspector.maxFileSizeBytes, 12 * 1024 * 1024);\n    });
    late Directory temporaryDirectory;

    setUp(() async {
      temporaryDirectory = await Directory.systemTemp.createTemp('hlang-wav-test-');
    });

    tearDown(() async {
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
    });

    test('accepts mono 16 kHz PCM WAV and derives duration from payload', () async {
      final file = File('${temporaryDirectory.path}/valid.wav');
      await file.writeAsBytes(_wavBytes(dataBytes: 32000));

      final metadata = await WavFileInspector.inspect(file);

      expect(metadata.durationMs, 1000);
      expect(metadata.sampleRateHz, 16000);
      expect(metadata.channels, 1);
      expect(metadata.sizeBytes, 32044);
    });

    test('rejects a malformed WAV header', () async {
      final file = File('${temporaryDirectory.path}/invalid.wav');
      await file.writeAsBytes(List<int>.filled(64, 0));

      expect(
        () => WavFileInspector.inspect(file),
        throwsA(isA<AudioCaptureException>()),
      );
    });

    test('rejects a RIFF length that does not match the file', () async {
      final bytes = _wavBytes(dataBytes: 32000);
      ByteData.sublistView(bytes).setUint32(4, bytes.length, Endian.little);
      final file = File('${temporaryDirectory.path}/bad-riff-size.wav');
      await file.writeAsBytes(bytes);

      expect(
        () => WavFileInspector.inspect(file),
        throwsA(isA<AudioCaptureException>()),
      );
    });

    test('rejects inconsistent PCM byte rate and block alignment', () async {
      final bytes = _wavBytes(dataBytes: 32000);
      ByteData.sublistView(bytes).setUint32(28, 1, Endian.little);
      final file = File('${temporaryDirectory.path}/bad-byte-rate.wav');
      await file.writeAsBytes(bytes);

      expect(
        () => WavFileInspector.inspect(file),
        throwsA(isA<AudioCaptureException>()),
      );
    });

    test('rejects trailing bytes outside the declared data chunk', () async {
      final bytes = [..._wavBytes(dataBytes: 32000), 0, 0, 0, 0];
      final file = File('${temporaryDirectory.path}/trailing-data.wav');
      await file.writeAsBytes(bytes);

      expect(
        () => WavFileInspector.inspect(file),
        throwsA(isA<AudioCaptureException>()),
      );
    });

    test('rejects stereo recordings', () async {
      final file = File('${temporaryDirectory.path}/stereo.wav');
      await file.writeAsBytes(_wavBytes(dataBytes: 32000, channels: 2));

      expect(
        () => WavFileInspector.inspect(file),
        throwsA(isA<AudioCaptureException>()),
      );
    });

    test('rejects recordings longer than the two-minute capture limit', () async {
      final file = File('${temporaryDirectory.path}/long.wav');
      await file.writeAsBytes(_wavBytes(dataBytes: 32000 * 121));

      expect(
        () => WavFileInspector.inspect(file),
        throwsA(isA<AudioCaptureException>()),
      );
    });


    test('restores an audio file only from the private draft directory', () async {
      final support = Directory('${temporaryDirectory.path}/support');
      final privateDrafts = Directory('${support.path}/audio_drafts');
      await privateDrafts.create(recursive: true);
      final privateFile = File('${privateDrafts.path}/saved.wav');
      await privateFile.writeAsBytes(_wavBytes(dataBytes: 32000));
      final outsideFile = File('${temporaryDirectory.path}/outside.wav');
      await outsideFile.writeAsBytes(_wavBytes(dataBytes: 32000));
      final service = AudioCaptureService(
        supportDirectory: () async => support,
      );

      final restored = await service.restore(privateFile.path);
      final rejected = await service.restore(outsideFile.path);

      expect(restored, isNotNull);
      expect(restored!.durationMs, 1000);
      expect(restored.checksumSha256, hasLength(64));
      expect(rejected, isNull);
    });

    test('rejects empty audio payloads', () async {
      final file = File('${temporaryDirectory.path}/empty.wav');
      await file.writeAsBytes(_wavBytes(dataBytes: 0));

      expect(
        () => WavFileInspector.inspect(file),
        throwsA(isA<AudioCaptureException>()),
      );
    });
  });
}

Uint8List _wavBytes({
  required int dataBytes,
  int channels = 1,
  int sampleRate = 16000,
}) {
  final bytes = Uint8List(44 + dataBytes);
  final data = ByteData.sublistView(bytes);
  data.setUint32(0, 0x46464952, Endian.little); // RIFF
  data.setUint32(4, bytes.length - 8, Endian.little);
  data.setUint32(8, 0x45564157, Endian.little); // WAVE
  data.setUint32(12, 0x20746d66, Endian.little); // fmt
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * channels * 2, Endian.little);
  data.setUint16(32, channels * 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  data.setUint32(36, 0x61746164, Endian.little); // data
  data.setUint32(40, dataBytes, Endian.little);
  return bytes;
}
