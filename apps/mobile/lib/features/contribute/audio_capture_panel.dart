import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:continuum_drafts/continuum_drafts.dart';
import 'package:flutter/material.dart';

import '../../core/audio/audio_capture_service.dart';
import '../../core/contribution/contribution_sync_service.dart';
import '../../core/language/language_workspace.dart';
import '../../core/theme/hlang_theme.dart';

class AudioCapturePanel extends StatefulWidget {
  const AudioCapturePanel({required this.draft, super.key});

  final DraftSession draft;

  @override
  State<AudioCapturePanel> createState() => _AudioCapturePanelState();
}

class _AudioCapturePanelState extends State<AudioCapturePanel> with WidgetsBindingObserver {
  final AudioCaptureService _service = AudioCaptureService();
  late final ContributionSyncService _syncService;
  late final AudioPlayer _player;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  AudioRecordingResult? _result;
  Timer? _timer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  int _elapsedSeconds = 0;
  bool _recording = false;
  bool _playing = false;
  bool _busy = false;
  bool _uploading = false;
  String? _uploadState;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncService = ContributionSyncService();
    _uploadState = widget.draft.values['audioUploadState'] as String?;
    _player = AudioPlayer();
    _playerStateSubscription = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        _playing = state == PlayerState.playing;
        if (state == PlayerState.completed) _position = Duration.zero;
      });
    });
    _positionSubscription = _player.onPositionChanged.listen((position) {
      if (mounted) setState(() => _position = position);
    });
    _durationSubscription = _player.onDurationChanged.listen((duration) {
      if (mounted) setState(() => _duration = duration);
    });
    unawaited(_restoreDraftAudio());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted || _uploading || _result == null) return;
    final stateValue = widget.draft.values['audioUploadState'] as String?;
    if (stateValue == 'preparing' || stateValue == 'uploaded') {
      unawaited(_submitAudio());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    unawaited(_playerStateSubscription?.cancel());
    unawaited(_positionSubscription?.cancel());
    unawaited(_durationSubscription?.cancel());
    unawaited(_player.dispose());
    unawaited(_service.dispose());
    unawaited(_syncService.close());
    super.dispose();
  }

  Future<void> _restoreDraftAudio() async {
    final savedPath = widget.draft.values['audioPath'] as String?;
    if (savedPath == null || savedPath.isEmpty) return;
    try {
      final restored = await _service.restore(savedPath);
      if (!mounted) return;
      if (restored == null) {
        await _clearDraftAudio();
        if (mounted) setState(() => _result = null);
        return;
      }

      final savedChecksum = widget.draft.values['audioChecksumSha256'];
      final savedSize = widget.draft.values['audioSizeBytes'];
      final savedDuration = widget.draft.values['audioDurationMs'];
      final metadataMatches =
          (savedChecksum is! String || savedChecksum.isEmpty ||
              savedChecksum == restored.checksumSha256) &&
          (savedSize is! int || savedSize == restored.sizeBytes) &&
          (savedDuration is! int || savedDuration == restored.durationMs);
      if (!metadataMatches) {
        await _service.delete(restored);
        await _clearDraftAudio();
        if (!mounted) return;
        setState(() {
          _result = null;
          _errorMessage =
              'Le fichier audio ne correspond plus à son brouillon. Il a été écarté ; tu peux enregistrer à nouveau.';
        });
        return;
      }

      setState(() {
        _result = restored;
        _duration = Duration(milliseconds: restored.durationMs);
      });
      if (_uploadState == 'preparing' || _uploadState == 'uploaded') {
        unawaited(_submitAudio());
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
      await _player.stop();
      await _service.start();
      if (!mounted) return;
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
      setState(() {
        _result = result;
        _duration = Duration(milliseconds: result.durationMs);
        _position = Duration.zero;
      });
      try {
        await widget.draft.updateFields({
          ...result.toDraftValues(),
          'audioUploadId': '',
          'audioUploadState': '',
          'audioContributionId': '',
        });
        if (mounted) setState(() => _uploadState = null);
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

  Future<void> _flushPendingConsents() async {
    final raw = widget.draft.values['audioConsentSyncQueue'];
    if (raw is! String || raw.isEmpty) return;
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const ContributionSyncException('La file de consentement locale est invalide.');
    }
    final remaining = decoded
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList(growable: true);
    while (remaining.isNotEmpty) {
      final event = remaining.first;
      final purpose = event['purpose'];
      final status = event['status'];
      final version = event['version'];
      if (purpose is! String || status is! String || version is! String) {
        remaining.removeAt(0);
        await widget.draft.updateField('audioConsentSyncQueue', jsonEncode(remaining));
        continue;
      }
      await _syncService.syncConsent(
        purpose: purpose,
        status: status,
        consentTextVersion: version,
      );
      remaining.removeAt(0);
      await widget.draft.updateField('audioConsentSyncQueue', jsonEncode(remaining));
    }
  }

  Future<void> _submitAudio() async {
    final recording = _result;
    if (recording == null || _uploading || _recording) return;
    final sourceText = (widget.draft.values['sourceText'] as String? ?? '').trim();
    final targetText = (widget.draft.values['targetText'] as String? ?? '').trim();
    if (sourceText.isEmpty && targetText.isEmpty) {
      setState(() => _errorMessage =
          'Ajoute au moins le mot source ou sa proposition avant l’envoi.');
      return;
    }

    final savedUploadId = widget.draft.values['audioUploadId'] as String?;
    final uploadId = savedUploadId?.isNotEmpty == true
        ? savedUploadId!
        : ContributionSyncService.newUploadId();
    setState(() {
      _uploading = true;
      _errorMessage = null;
    });

    try {
      await _flushPendingConsents();
      final previousUploadState =
          widget.draft.values['audioUploadState'] as String?;
      await widget.draft.updateFields({
        'audioUploadId': uploadId,
        'audioUploadState': 'preparing',
      });

      if (previousUploadState != 'uploaded' &&
          previousUploadState != 'submitted') {
        final ticket = await _syncService.prepareAudioUpload(
          uploadId: uploadId,
          languageCode: LanguageWorkspace.initial.target.code,
          sourceText: sourceText,
          targetText: targetText,
          contextNote: (widget.draft.values['context'] as String? ?? '').trim(),
          fileSizeBytes: recording.sizeBytes,
          durationMs: recording.durationMs,
          checksumSha256: recording.checksumSha256,
          sampleRateHz: recording.sampleRateHz,
          channels: recording.channels,
        );
        if (ticket.alreadyUploaded) {
          await widget.draft.updateFields({
            'audioUploadState': 'uploaded',
            'audioContributionId': ticket.audioContributionId,
          });
        } else {
          try {
            await _syncService.uploadAudioFile(
              ticket: ticket,
              file: File(recording.path),
              sizeBytes: recording.sizeBytes,
            );
            await widget.draft.updateFields({
              'audioUploadState': 'uploaded',
              'audioContributionId': ticket.audioContributionId,
            });
          } on Exception {
            // The network may have dropped after Storage accepted the bytes.
            // Ask Go to verify the object before attempting another transfer.
            try {
              final completed = await _syncService.completeAudioUpload(uploadId);
              await widget.draft.updateFields({
                'audioUploadState': 'submitted',
                'audioContributionId':
                    completed['audio_contribution_id'] as String? ?? ticket.audioContributionId,
              });
              if (mounted) {
                setState(() => _uploadState = 'submitted');
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enregistrement transmis à la validation communautaire.')),
                );
              }
              return;
            } on Exception {
              rethrow;
            }
          }
        }
      }

      final completed = await _syncService.completeAudioUpload(uploadId);
      await widget.draft.updateFields({
        'audioUploadState': 'submitted',
        'audioContributionId': completed['audio_contribution_id'] as String? ?? '',
      });
      if (!mounted) return;
      setState(() => _uploadState = 'submitted');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enregistrement transmis à la validation communautaire.')),
      );
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _togglePlayback() async {
    final result = _result;
    if (result == null || _busy || _recording) return;
    try {
      if (_playing) {
        await _player.pause();
      } else {
        if (_duration > Duration.zero && _position >= _duration) {
          await _player.seek(Duration.zero);
        }
        await _player.play(DeviceFileSource(result.path));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage =
            'La lecture de cet enregistrement a échoué. Tu peux le supprimer et recommencer.');
      }
    }
  }

  Future<void> _seekPlayback(double value) async {
    try {
      await _player.seek(Duration(milliseconds: value.round()));
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = 'Impossible de déplacer la lecture audio.');
      }
    }
  }

  Future<void> _deleteRecording() async {
    final result = _result;
    if (result == null || _busy) return;

    final alreadySubmitted = _uploadState == 'submitted';
    if (alreadySubmitted) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Supprimer la copie locale ?'),
          content: const Text(
            'Cette action supprime le fichier de ce téléphone. La contribution déjà transmise au corpus Hlang restera sur le serveur et continuera son parcours de validation.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Supprimer la copie'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _busy = true);
    try {
      await _player.stop();
      await _service.delete(result);
      await _clearDraftAudio(preserveSubmittedUpload: alreadySubmitted);
      if (!mounted) return;
      setState(() {
        _result = null;
        _position = Duration.zero;
        _duration = Duration.zero;
        _elapsedSeconds = 0;
        _errorMessage = null;
        if (!alreadySubmitted) _uploadState = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage =
          'Impossible de supprimer cet enregistrement local.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearDraftAudio({bool preserveSubmittedUpload = false}) async {
    await widget.draft.updateFields({
      'audioPath': '',
      'audioDurationMs': 0,
      'audioSizeBytes': 0,
      'audioChecksumSha256': '',
      'audioSampleRateHz': 0,
      'audioChannels': 0,
      'audioMimeType': '',
      if (!preserveSubmittedUpload) ...{
        'audioUploadId': '',
        'audioUploadState': '',
        'audioContributionId': '',
      },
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

  String _formatDuration(Duration duration) {
    final seconds = duration.inSeconds;
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remaining = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$remaining';
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final durationMs = _duration.inMilliseconds;
    final positionMs = _position.inMilliseconds.clamp(0, durationMs);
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
                    'Enregistrement prêt · ${_formatDuration(Duration(milliseconds: result.durationMs))} · ${(result.sizeBytes / 1024).ceil()} Ko',
                    style: const TextStyle(
                      color: HlangColors.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.filled(
                  onPressed: _busy ? null : _togglePlayback,
                  tooltip: _playing ? 'Mettre en pause' : 'Écouter',
                  icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  style: IconButton.styleFrom(
                    backgroundColor: HlangColors.blue,
                    foregroundColor: Colors.white,
                  ),
                ),
                Expanded(
                  child: Slider(
                    min: 0,
                    max: durationMs > 0 ? durationMs.toDouble() : 1,
                    value: positionMs.toDouble().clamp(
                      0,
                      durationMs > 0 ? durationMs.toDouble() : 1,
                    ).toDouble(),
                    onChanged: durationMs > 0 && !_busy
                        ? (value) => unawaited(_seekPlayback(value))
                        : null,
                    activeColor: HlangColors.blue,
                  ),
                ),
                Text(
                  _formatDuration(_position),
                  style: const TextStyle(
                    color: HlangColors.secondaryInk,
                    fontSize: 11,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _deleteRecording,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(_uploadState == 'submitted'
                  ? 'Supprimer la copie locale'
                  : 'Supprimer et refaire'),
              style: OutlinedButton.styleFrom(
                foregroundColor: HlangColors.blue,
                side: const BorderSide(color: HlangColors.blue),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy || _uploading || _uploadState == 'submitted'
                    ? null
                    : _submitAudio,
                icon: _uploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.cloud_upload_outlined),
                label: Text(
                  _uploading
                      ? 'Envoi et vérification…'
                      : _uploadState == 'submitted'
                          ? 'Envoyé · en attente de validation'
                          : 'Envoyer au corpus Hlang',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: HlangColors.blue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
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
                        ? 'Enregistrement en cours · ${_formatDuration(Duration(seconds: _elapsedSeconds))} / 02:00'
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
