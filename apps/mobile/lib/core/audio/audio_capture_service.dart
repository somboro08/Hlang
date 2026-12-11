import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class AudioCaptureException implements Exception {
  const AudioCaptureException(this.code);
  final String code;

  @override
  String toString() => code;
}

class WavFileMetadata {
  const WavFileMetadata({
    required this.durationMs,
    required this.sizeBytes,
    required this.sampleRateHz,
    required this.channels,
  });

  final int durationMs;
  final int sizeBytes;
  final int sampleRateHz;
  final int channels;
}

class AudioRecordingResult {
  const AudioRecordingResult({
    required this.path,
    required this.durationMs,
    required this.sizeBytes,
    required this.checksumSha256,
    required this.sampleRateHz,
    required this.channels,
  });

  final String path;
  final int durationMs;
  final int sizeBytes;
  final String checksumSha256;
  final int sampleRateHz;
  final int channels;

  Map<String, Object?> toDraftValues() => {
        'audioPath': path,
        'audioDurationMs': durationMs,
        'audioSizeBytes': sizeBytes,
        'audioChecksumSha256': checksumSha256,
        'audioSampleRateHz': sampleRateHz,
        'audioChannels': channels,
        'audioMimeType': 'audio/wav',
      };
}

class WavFileInspector {
  const WavFileInspector._();

  static const expectedSampleRateHz = 16000;
  static const expectedChannels = 1;
  static const expectedBitsPerSample = 16;
  static const maxFileSizeBytes = 20 * 1024 * 1024;
  static const maxDurationMs = 120000;
  static const minDurationMs = 500;

  static Future<WavFileMetadata> inspect(File file) async {
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file ||
        stat.size < 44 ||
        stat.size > maxFileSizeBytes) {
      throw const AudioCaptureException('invalid_audio_file_size');
    }

    final handle = await file.open(mode: FileMode.read);
    late final Uint8List header;
    try {
      header = await handle.read(44);
    } finally {
      await handle.close();
    }

    if (header.length != 44 ||
        ascii.decode(header.sublist(0, 4), allowInvalid: true) != 'RIFF' ||
        ascii.decode(header.sublist(8, 12), allowInvalid: true) != 'WAVE' ||
        ascii.decode(header.sublist(12, 16), allowInvalid: true) != 'fmt ' ||
        ascii.decode(header.sublist(36, 40), allowInvalid: true) != 'data') {
      throw const AudioCaptureException('invalid_wav_header');
    }

    final data = ByteData.sublistView(header);
    final riffSize = data.getUint32(4, Endian.little);
    final formatChunkSize = data.getUint32(16, Endian.little);
    final byteRate = data.getUint32(28, Endian.little);
    final blockAlign = data.getUint16(32, Endian.little);
    final dataSize = data.getUint32(40, Endian.little);

    // The recorder is configured to emit the canonical 44-byte PCM WAV
    // layout. Reject inconsistent lengths rather than trusting forged headers.
    if (riffSize != stat.size - 8 ||
        formatChunkSize != 16 ||
        dataSize == 0 ||
        dataSize != stat.size - 44) {
      throw const AudioCaptureException('invalid_wav_header');
    }

    final format = data.getUint16(20, Endian.little);
    final channels = data.getUint16(22, Endian.little);
    final sampleRate = data.getUint32(24, Endian.little);
    final bitsPerSample = data.getUint16(34, Endian.little);
    final expectedBlockAlign = expectedChannels * (expectedBitsPerSample ~/ 8);
    final expectedByteRate = expectedSampleRateHz * expectedBlockAlign;

    if (format != 1 ||
        channels != expectedChannels ||
        sampleRate != expectedSampleRateHz ||
        bitsPerSample != expectedBitsPerSample ||
        blockAlign != expectedBlockAlign ||
        byteRate != expectedByteRate ||
        dataSize % expectedBlockAlign != 0) {
      throw const AudioCaptureException('unsupported_audio_format');
    }

    final bytesPerSecond = sampleRate * channels * (bitsPerSample ~/ 8);
    final durationMs = (dataSize * 1000 / bytesPerSecond).round();
    if (durationMs < minDurationMs || durationMs > maxDurationMs) {
      throw const AudioCaptureException('audio_duration_out_of_range');
    }

    return WavFileMetadata(
      durationMs: durationMs,
      sizeBytes: stat.size,
      sampleRateHz: sampleRate,
      channels: channels,
    );
  }
}

class AudioCaptureService {
  AudioCaptureService({
    AudioRecorder Function()? recorderFactory,
    Future<Directory> Function()? supportDirectory,
  })  : _recorderFactory = recorderFactory ?? AudioRecorder.new,
        _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  final AudioRecorder Function() _recorderFactory;
  AudioRecorder? _recorder;
  AudioRecorder get _activeRecorder => _recorder ??= _recorderFactory();
  final Future<Directory> Function() _supportDirectory;
  String? _activePath;

  Future<Directory> _draftDirectory() async {
    final support = await _supportDirectory();
    final directory = Directory(p.join(support.path, 'audio_drafts'));
    await directory.create(recursive: true);
    return directory;
  }

  Future<void> start() async {
    if (_activePath != null) {
      throw const AudioCaptureException('recording_already_active');
    }

    final permitted = await _activeRecorder.hasPermission();
    if (!permitted) {
      throw const AudioCaptureException('microphone_permission_denied');
    }

    final directory = await _draftDirectory();
    final path = p.join(
      directory.path,
      'hlang_${DateTime.now().toUtc().microsecondsSinceEpoch}.wav',
    );

    try {
      await _activeRecorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: WavFileInspector.expectedSampleRateHz,
          numChannels: WavFileInspector.expectedChannels,
          bitRate: 256000,
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
        ),
        path: path,
      );
      _activePath = path;
    } catch (_) {
      try {
        await _activeRecorder.cancel();
      } catch (_) {
        // The recorder may not have started; remove any partial output below.
      }
      final partial = File(path);
      if (await partial.exists()) await partial.delete();
      rethrow;
    }
  }

  Future<AudioRecordingResult> stop() async {
    final expectedPath = _activePath;
    if (expectedPath == null) {
      throw const AudioCaptureException('no_active_recording');
    }

    String? returnedPath;
    try {
      returnedPath = await _activeRecorder.stop();
    } catch (_) {
      _activePath = null;
      try {
        await _activeRecorder.cancel();
      } catch (_) {
        // Preserve the original stop failure; partial files are removed below.
      }
      final partial = File(expectedPath);
      if (await partial.exists()) await partial.delete();
      rethrow;
    }
    _activePath = null;
    final path = returnedPath ?? expectedPath;
    if (p.normalize(path) != p.normalize(expectedPath)) {
      final expectedFile = File(expectedPath);
      if (await expectedFile.exists()) await expectedFile.delete();
      throw const AudioCaptureException('recording_path_mismatch');
    }

    final file = File(expectedPath);
    try {
      final metadata = await WavFileInspector.inspect(file);
      final checksum = await sha256.bind(file.openRead()).first;
      return AudioRecordingResult(
        path: expectedPath,
        durationMs: metadata.durationMs,
        sizeBytes: metadata.sizeBytes,
        checksumSha256: checksum.toString(),
        sampleRateHz: metadata.sampleRateHz,
        channels: metadata.channels,
      );
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  Future<AudioRecordingResult?> restore(String? savedPath) async {
    if (savedPath == null || savedPath.trim().isEmpty) return null;
    final directory = await _draftDirectory();
    final normalizedPath = p.normalize(savedPath);
    if (!p.isWithin(directory.path, normalizedPath) ||
        p.extension(normalizedPath).toLowerCase() != '.wav') {
      return null;
    }

    final file = File(normalizedPath);
    if (!await file.exists()) return null;
    final realDirectory = await directory.resolveSymbolicLinks();
    final realFilePath = await file.resolveSymbolicLinks();
    if (!p.isWithin(realDirectory, realFilePath)) return null;
    try {
      final metadata = await WavFileInspector.inspect(file);
      final checksum = await sha256.bind(file.openRead()).first;
      return AudioRecordingResult(
        path: normalizedPath,
        durationMs: metadata.durationMs,
        sizeBytes: metadata.sizeBytes,
        checksumSha256: checksum.toString(),
        sampleRateHz: metadata.sampleRateHz,
        channels: metadata.channels,
      );
    } on AudioCaptureException {
      return null;
    }
  }

  Future<void> delete(AudioRecordingResult result) async {
    final directory = await _draftDirectory();
    final normalizedPath = p.normalize(result.path);
    if (!p.isWithin(directory.path, normalizedPath)) {
      throw const AudioCaptureException('audio_path_outside_private_storage');
    }
    final file = File(normalizedPath);
    if (!await file.exists()) return;
    final realDirectory = await directory.resolveSymbolicLinks();
    final realFilePath = await file.resolveSymbolicLinks();
    if (!p.isWithin(realDirectory, realFilePath)) {
      throw const AudioCaptureException('audio_path_outside_private_storage');
    }
    await file.delete();
  }

  Future<void> cancel() async {
    final path = _activePath;
    _activePath = null;
    try {
      await _activeRecorder.cancel();
    } finally {
      if (path != null) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
    }
  }

  Future<void> dispose() async {
    final recorder = _recorder;
    if (recorder == null) return;
    try {
      if (_activePath != null) await cancel();
    } finally {
      await recorder.dispose();
      _recorder = null;
    }
  }
}
