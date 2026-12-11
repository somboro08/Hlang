import 'dart:async';

import 'package:continuum_drafts/continuum_drafts.dart';
import 'package:flutter/material.dart';

import '../../core/audio/audio_capture_service.dart';
import '../../core/theme/hlang_theme.dart';

class AudioCapturePanel extends StatefulWidget {
  const AudioCapturePanel({required this.draft, super.key});

  final DraftSession draft;

  @override
  State<AudioCapturePanel> createState() => _AudioCapturePanelState();
}

class _AudioCapturePanelState extends State<AudioCapturePanel> {
  final AudioCaptureService _service = AudioCaptureService();
  AudioRecordingResult? _result;
  Timer? _timer;
  int _elapsedSeconds = 0;
  bool _recording = false;
  bool _busy = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreDraftAudio());
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_service.dispose());
    super.dispose();
  }

  Future<void> _restoreDraftAudio() async {
    final savedPath = widget.draft.values['audioPath'] as String?;
    if (savedPath == null || savedPath.isEmpty) return;
    try {
      final restored = await _service.restore(savedPath);
      if (!mounted) return;
      setState(() => _result = restored);
      if (restored == null) {
        await _clearDraftAudio();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage =
          'Le fichier audio local est indisponible. Tu peux enregistrer à nouveau.');
    }
  }

  Future<void> _startRecording() async {
    if (_busy || _recording || _result != null) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
      _elapsedSeconds = 0;
    });
    try {
      await _service.start();
      if (!mounted) {
        await _service.cancel();
        return;
      }
      setState(() {
        _recording = true;
        _busy = false;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recording) return;
        if (_elapsedSeconds >= 119) {
          unawaited(_stopRecording());
        } else {
          setState(() => _elapsedSeconds++);
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorMessage = _messageFor(error);
      });
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording || _busy) return;
    _timer?.cancel();
    setState(() {
      _busy = true;
      _recording = false;
    });
    try {
      final result = await _service.stop();
      if (!mounted) return;
      setState(() => _result = result);
      try {
        await widget.draft.updateFields(result.toDraftValues());
        if (!mounted) return;
        setState(() => _errorMessage = null);
      } catch (_) {
        if (!mounted) return;
        setState(() => _errorMessage =
            'Audio enregistré, mais ses informations n’ont pas pu être sauvegardées dans le brouillon.');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = _messageFor(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteRecording() async {
    final result = _result;
    if (result == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _service.delete(result);
      await _clearDraftAudio();
      if (!mounted) return;
      setState(() {
        _result = null;
        _elapsedSeconds = 0;
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage =
          'Impossible de supprimer cet enregistrement local.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearDraftAudio() async {
    await widget.draft.updateFields({
      'audioPath': '',
      'audioDurationMs': 0,
      'audioSizeBytes': 0,
      'audioChecksumSha256': '',
      'audioSampleRateHz': 0,
      'audioChannels': 0,
      'audioMimeType': '',
    });
  }

  String _messageFor(Object error) {
    final code = error is AudioCaptureException ? error.code : '';
    return switch (code) {
      'microphone_permission_denied' =>
        'Autorise le microphone dans les paramètres de ton téléphone pour enregistrer.',
      'audio_duration_out_of_range' =>
        'L’enregistrement doit durer entre une demi-seconde et deux minutes.',
      'unsupported_audio_format' =>
        'Le téléphone n’a pas produit le format audio attendu. Réessaie.',
      'invalid_audio_file_size' =>
        'Le fichier audio est vide ou trop volumineux.',
      'invalid_wav_header' => 'Le fichier audio est incomplet. Réessaie.',
      _ => 'L’enregistrement a échoué. Vérifie le microphone puis réessaie.',
    };
  }

  String _formatDuration(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remaining = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$remaining';
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: HlangColors.blueTint,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: HlangColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.mic_none_rounded, color: HlangColors.blue, size: 22),
              SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Enregistrement audio',
                  style: TextStyle(
                    color: HlangColors.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          const Text(
            'Enregistre une prononciation claire. Fichier WAV, mono, 16 kHz, durée maximale de 2 minutes.',
            style: TextStyle(
              color: HlangColors.secondaryInk,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          if (result != null) ...[
            Row(
              children: [
                const Icon(Icons.check_circle, color: HlangColors.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Enregistrement prêt · ${_formatDuration((result.durationMs / 1000).round())} · ${(result.sizeBytes / 1024).ceil()} Ko',
                    style: const TextStyle(
                      color: HlangColors.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _busy ? null : _deleteRecording,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Supprimer et refaire'),
              style: OutlinedButton.styleFrom(
                foregroundColor: HlangColors.blue,
                side: const BorderSide(color: HlangColors.blue),
              ),
            ),
          ] else ...[
            Row(
              children: [
                if (_recording)
                  const Icon(Icons.fiber_manual_record,
                      color: Colors.red, size: 13)
                else
                  const Icon(Icons.lock_outline,
                      color: HlangColors.muted, size: 17),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _recording
                        ? 'Enregistrement en cours · ${_formatDuration(_elapsedSeconds)} / 02:00'
                        : 'Le fichier reste privé sur cet appareil.',
                    style: const TextStyle(
                      color: HlangColors.secondaryInk,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy
                    ? null
                    : (_recording ? _stopRecording : _startRecording),
                icon: _busy
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(_recording
                        ? Icons.stop_rounded
                        : Icons.mic_rounded),
                label: Text(
                  _busy
                      ? 'Patiente…'
                      : (_recording
                          ? 'Terminer l’enregistrement'
                          : 'Commencer à enregistrer'),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor:
                      _recording ? HlangColors.ink : HlangColors.blue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
          if (_errorMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              _errorMessage!,
              style: const TextStyle(
                color: HlangColors.amber,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
