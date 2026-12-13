import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../core/contribution/contribution_sync_service.dart';
import '../../core/api/learning_api.dart';
import '../../core/api/learning_repository.dart';
import 'linguistic_text_field.dart';

class AudioAlignmentScreen extends StatefulWidget {
  const AudioAlignmentScreen({
    required this.audioId,
    required this.languageCode,
    required this.durationMs,
    super.key,
  });

  final String audioId;
  final String languageCode;
  final int durationMs;

  @override
  State<AudioAlignmentScreen> createState() => _AudioAlignmentScreenState();
}

class _AudioAlignmentScreenState extends State<AudioAlignmentScreen> {
  final ContributionSyncService _sync = ContributionSyncService();
  late final LearningRepository _learningRepository;
  final AudioPlayer _player = AudioPlayer();
  final List<Map<String, dynamic>> _segments = [];
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<void>? _completionSubscription;
  int _positionMs = 0;
  int? _pendingStartMs;
  bool _loading = true;
  bool _playing = false;
  bool _hasSource = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _learningRepository = LearningRepository(api: LearningApi());
    _positionSubscription = _player.onPositionChanged.listen((position) {
      if (mounted) setState(() => _positionMs = position.inMilliseconds);
    });
    _completionSubscription = _player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _playing = false;
        _hasSource = false;
        _positionMs = 0;
      });
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_positionSubscription?.cancel());
    unawaited(_completionSubscription?.cancel());
    unawaited(_player.dispose());
    unawaited(_sync.close());
    _learningRepository.close();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final existing = await _sync.listAudioSegments(widget.audioId);
      if (!mounted) return;
      setState(() {
        _segments
          ..clear()
          ..addAll(existing);
        _loading = false;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _loading = false; });
    }
  }

  Future<void> _togglePlayback() async {
    try {
      if (_playing) {
        await _player.pause();
        if (mounted) setState(() => _playing = false);
        return;
      }
      if (_hasSource) {
        await _player.resume();
      } else {
        final url = await _sync.getMyAudioPlaybackUrl(widget.audioId);
        await _player.play(UrlSource(url));
        _hasSource = true;
      }
      if (mounted) setState(() => _playing = true);
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _addSegment() async {
    final start = _pendingStartMs;
    final end = _positionMs;
    if (widget.durationMs < 1 || end > widget.durationMs) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La durée de cet enregistrement est invalide. Recharge-le avant de continuer.')),
      );
      return;
    }
    if (_segments.length >= 300) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La limite de 300 segments par enregistrement est atteinte.')),
      );
      return;
    }
    if (start == null || start < 0 || end <= start || end > widget.durationMs) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Marque d’abord le début, puis la fin du segment.')),
      );
      return;
    }
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Texte du segment ${_format(start)} – ${_format(end)}'),
        content: Form(
          key: formKey,
          child: FormField<String>(
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return 'Saisis le texte entendu.';
              if (text.length > 1000) {
                return 'Le texte ne peut pas dépasser 1 000 caractères.';
              }
              return null;
            },
            builder: (field) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinguisticTextField(
                  controller: controller,
                  languageCode: widget.languageCode,
                  repository: _learningRepository,
                  minLines: 2,
                  maxLines: 5,
                  hintText: 'Texte prononcé',
                  onChanged: field.didChange,
                ),
                if (field.hasError)
                  Padding(
                    padding: const EdgeInsets.only(left: 12, top: 6),
                    child: Text(
                      field.errorText!,
                      style: TextStyle(
                        color: Theme.of(dialogContext).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(dialogContext, controller.text.trim());
              }
            },
            child: const Text('Ajouter'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || !mounted) return;
    final overlaps = _segments.any((segment) {
      final existingStart = segment['start_ms'] as int? ?? 0;
      final existingEnd = segment['end_ms'] as int? ?? 0;
      return start < existingEnd && end > existingStart;
    });
    if (overlaps) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ce segment chevauche un segment déjà ajouté.')),
      );
      return;
    }
    setState(() {
      _segments.add({
        'segment_index': _segments.length,
        'start_ms': start,
        'end_ms': end,
        'text': text,
        'language_code': widget.languageCode,
      });
      _segments.sort((a, b) => (a['start_ms'] as int).compareTo(b['start_ms'] as int));
      for (var i = 0; i < _segments.length; i++) {
        _segments[i]['segment_index'] = i;
      }
      _pendingStartMs = null;
    });
  }

  Future<void> _editSegment(int index) async {
    if (index < 0 || index >= _segments.length || _saving) return;
    final segment = _segments[index];
    final controller = TextEditingController(
      text: segment['text'] as String? ?? '',
    );
    final formKey = GlobalKey<FormState>();
    final updatedText = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Corriger le segment ${index + 1}'),
        content: Form(
          key: formKey,
          child: FormField<String>(
            initialValue: controller.text,
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return 'Saisis le texte entendu.';
              if (text.length > 1000) return 'Le texte ne peut pas dépasser 1 000 caractères.';
              return null;
            },
            builder: (field) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_format(segment['start_ms'] as int)} – ${_format(segment['end_ms'] as int)}',
                  style: Theme.of(dialogContext).textTheme.labelMedium,
                ),
                const SizedBox(height: 10),
                LinguisticTextField(
                  controller: controller,
                  languageCode: widget.languageCode,
                  repository: _learningRepository,
                  minLines: 2,
                  maxLines: 5,
                  hintText: 'Texte prononcé',
                  onChanged: field.didChange,
                ),
                if (field.hasError)
                  Padding(
                    padding: const EdgeInsets.only(left: 12, top: 6),
                    child: Text(
                      field.errorText!,
                      style: TextStyle(
                        color: Theme.of(dialogContext).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(dialogContext, controller.text.trim());
              }
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updatedText == null || !mounted) return;
    setState(() => _segments[index]['text'] = updatedText);
  }

  Future<void> _save() async {
    if (_segments.isEmpty || _saving) return;
    final ordered = [..._segments]
      ..sort((a, b) => (a['start_ms'] as int).compareTo(b['start_ms'] as int));
    var previousEnd = 0;
    final valid = widget.durationMs > 0 &&
        ordered.length <= 300 &&
        ordered.every((segment) {
          final start = segment['start_ms'] as int? ?? -1;
          final end = segment['end_ms'] as int? ?? -1;
          final text = (segment['text'] as String? ?? '').trim();
          final language = segment['language_code'] as String? ?? widget.languageCode;
          final currentValid = start >= 0 &&
              end > start &&
              end <= widget.durationMs &&
              start >= previousEnd &&
              text.isNotEmpty &&
              text.length <= 1000 &&
              language == widget.languageCode;
          previousEnd = end;
          return currentValid;
        });
    if (!valid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Certains segments sont invalides : vérifie les durées, les chevauchements et les textes.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final payload = <Map<String, dynamic>>[];
      for (var i = 0; i < ordered.length; i++) {
        payload.add({
          'segment_index': i,
          'start_ms': ordered[i]['start_ms'],
          'end_ms': ordered[i]['end_ms'],
          'text': ordered[i]['text'],
          'language_code': widget.languageCode,
          if (ordered[i]['item_id'] is String) 'item_id': ordered[i]['item_id'],
        });
      }
      final saved = await _sync.replaceAudioSegments(
        audioId: widget.audioId,
        segments: payload,
      );
      if (!mounted) return;
      setState(() {
        _segments
          ..clear()
          ..addAll(saved);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Alignement enregistré. L’enregistrement est maintenant transcrit.')),
      );
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _format(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    final millis = (milliseconds % 1000) ~/ 100;
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}.$millis';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Aligner le texte et l’audio')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : ListView(
                  padding: const EdgeInsets.all(18),
                  children: [
                    Text(
                      'Découpe l’enregistrement en segments et associe à chacun le texte réellement prononcé.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Text(
                              '${_format(_positionMs)} / ${_format(widget.durationMs)}',
                              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 12),
                            LinearProgressIndicator(
                              value: widget.durationMs <= 0 ? 0 : (_positionMs / widget.durationMs).clamp(0.0, 1.0),
                            ),
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: _togglePlayback,
                              icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                              label: Text(_playing ? 'Mettre en pause' : 'Écouter mon enregistrement'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _playing ? null : () => setState(() => _pendingStartMs = _positionMs),
                            child: Text(_pendingStartMs == null
                                ? 'Marquer le début'
                                : 'Début : ${_format(_pendingStartMs!)}'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: _playing || _pendingStartMs == null ? null : _addSegment,
                            child: const Text('Marquer la fin'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text('Segments (${_segments.length})', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    if (_segments.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text('Aucun segment. Écoute l’audio et marque le début et la fin de chaque phrase.'),
                      )
                    else
                      for (var i = 0; i < _segments.length; i++)
                        Card(
                          child: ListTile(
                            title: Text(_segments[i]['text'] as String? ?? ''),
                            subtitle: Text(
                              '${_format(_segments[i]['start_ms'] as int)} – ${_format(_segments[i]['end_ms'] as int)}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Corriger le texte',
                                  onPressed: _saving ? null : () => _editSegment(i),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Supprimer le segment',
                                  onPressed: _saving ? null : () => setState(() {
                                    _segments.removeAt(i);
                                    for (var j = 0; j < _segments.length; j++) {
                                      _segments[j]['segment_index'] = j;
                                    }
                                  }),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                          ),
                        ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: _saving || _segments.isEmpty ? null : _save,
                      icon: _saving
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.save_outlined),
                      label: Text(_saving ? 'Enregistrement…' : 'Enregistrer l’alignement'),
                    ),
                  ],
                ),
    );
  }
}
