import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../core/api/media_asset_api.dart';
import '../../core/api/oral_tradition_api.dart';
import '../../core/api/review_api.dart';
import '../../core/api/relation_api.dart';
import '../../core/auth/auth_session_controller.dart';

class ReviewQueueScreen extends StatefulWidget {
  const ReviewQueueScreen({required this.authSession, super.key});
  final AuthSessionController authSession;

  @override
  State<ReviewQueueScreen> createState() => _ReviewQueueScreenState();
}

class _ReviewQueueScreenState extends State<ReviewQueueScreen>
    with SingleTickerProviderStateMixin {
  late final ReviewApi _api;
  late final RelationApi _relationApi;
  late final TabController _tabs;
  List<OralTraditionRecord> _oral = [];
  List<MediaAssetRecord> _images = [];
  List<RelationProposal> _relations = [];
  List<ReviewTaskRecord> _audioTasks = [];
  final Map<String, Future<Uri>> _imageUrlFutures = {};
  final AudioPlayer _audioPlayer = AudioPlayer();
  StreamSubscription<void>? _audioCompletionSubscription;
  String? _playingAudioId;
  bool _loading = true;
  String? _error;
  String? _relationError;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _api = ReviewApi(accessToken: widget.authSession.requireAccessToken);
    _relationApi = RelationApi(accessToken: widget.authSession.requireAccessToken);
    _tabs = TabController(length: 4, vsync: this);
    _audioCompletionSubscription = _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingAudioId = null);
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _api.close();
    _relationApi.close();
    _tabs.dispose();
    unawaited(_audioCompletionSubscription?.cancel());
    unawaited(_audioPlayer.dispose());
    super.dispose();
  }

  Future<T?> _safeLoad<T>(
    Future<T> request,
    void Function(String message) onError,
  ) async {
    try {
      return await request;
    } on Object catch (error) {
      onError(error.toString());
      return null;
    }
  }

  Future<void> _load() async {
    if (_playingAudioId != null) await _audioPlayer.stop();
    setState(() {
      _loading = true;
      _error = null;
      _relationError = null;
      _imageUrlFutures.clear();
      _playingAudioId = null;
    });
    String? coreError;
    String? relationError;
    final result = await Future.wait([
      _safeLoad(_api.oralQueue(), (message) => coreError ??= message),
      _safeLoad(_api.imageQueue(), (message) => coreError ??= message),
      _safeLoad(_api.audioQueue(), (message) => coreError ??= message),
      _safeLoad(_relationApi.reviewQueue(), (message) => relationError = message),
    ]);
    if (!mounted) return;
    setState(() {
      _oral = result[0] as List<OralTraditionRecord>? ?? [];
      _images = result[1] as List<MediaAssetRecord>? ?? [];
      _audioTasks = result[2] as List<ReviewTaskRecord>? ?? [];
      _relations = result[3] as List<RelationProposal>? ?? [];
      _error = _oral.isEmpty && _images.isEmpty && _audioTasks.isEmpty ? coreError : null;
      _relationError = relationError;
      _loading = false;
    });
  }

  Future<String?> _reviewNote(String title, String action) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$action : $title'),
        content: TextField(
          controller: controller,
          maxLength: 2000,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Note de modération (facultative)',
            alignLabelWithHint: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(action),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _decideOral(OralTraditionRecord record, bool approve) async {
    final note = await _reviewNote(record.title, approve ? 'Valider' : 'Refuser');
    if (note == null || !mounted) return;
    setState(() => _busyId = record.id);
    try {
      await _api.decideOral(record.id, approve: approve, note: note);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(approve ? 'Contenu validé.' : 'Contenu refusé.')),
      );
      await _load();
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _decideImage(MediaAssetRecord asset, bool approve) async {
    final note = await _reviewNote('Image ${asset.id}', approve ? 'Valider' : 'Refuser');
    if (note == null || !mounted) return;
    setState(() => _busyId = asset.id);
    try {
      await _api.decideImage(asset.id, approve: approve, note: note);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(approve ? 'Image validée.' : 'Image refusée.')),
      );
      await _load();
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _decideRelation(RelationProposal proposal, bool approve) async {
    final note = await _reviewNote(
      '${proposal.fromText} → ${proposal.toText}',
      approve ? 'Valider' : 'Refuser',
    );
    if (note == null || !mounted) return;
    if (!approve && note.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Une explication est obligatoire pour refuser une relation.')),
      );
      return;
    }
    setState(() => _busyId = proposal.id);
    try {
      await _relationApi.decide(proposal.id, approve: approve, note: note);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(approve ? 'Relation publiée dans le corpus.' : 'Proposition refusée.')),
      );
      await _load();
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Widget _relationCard(RelationProposal proposal) {
    final busy = _busyId == proposal.id;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${proposal.fromText}  →  ${proposal.toText}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 6),
            Text('${proposal.relationKind} · ${proposal.languageCode.toUpperCase()}'),
            if ((proposal.note ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(proposal.note!),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: OutlinedButton(
                onPressed: _busyId == null ? () => _decideRelation(proposal, false) : null,
                child: const Text('Refuser'),
              )),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(
                onPressed: _busyId == null ? () => _decideRelation(proposal, true) : null,
                child: const Text('Valider'),
              )),
            ]),
            if (busy) const Padding(
              padding: EdgeInsets.only(top: 8),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _oralCard(OralTraditionRecord record) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(record.title, style: const TextStyle(fontWeight: FontWeight.w600))),
                Text(record.recordType == 'song' ? 'Chant' : 'Proverbe'),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(record.originalText),
            if ((record.translationText ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(record.translationText!),
            ],
            if ((record.contextNote ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(record.contextNote!, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Text(record.languageCode, style: Theme.of(context).textTheme.labelSmall),
                const Spacer(),
                Text(record.speakerName ?? 'Attribution anonyme', style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busyId == null ? () => _decideOral(record, false) : null,
                    child: const Text('Refuser'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _busyId == null ? () => _decideOral(record, true) : null,
                    child: const Text('Valider'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _imageCard(MediaAssetRecord asset) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Image · ${asset.mimeType}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('${(asset.fileSizeBytes / 1024).round()} Ko · ${asset.status}'),
            const SizedBox(height: 10),
            FutureBuilder<Uri>(
              future: _imageUrlFutures.putIfAbsent(
                asset.id,
                () => _api.reviewImageUrl(asset.id),
              ),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const SizedBox(
                    height: 100,
                    child: Center(child: Text('Aperçu indisponible. Réessaie en actualisant la file.')),
                  );
                }
                if (!snapshot.hasData) {
                  return const SizedBox(height: 100, child: Center(child: CircularProgressIndicator()));
                }
                return ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    snapshot.data.toString(),
                    width: double.infinity,
                    height: 220,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Text('Aperçu indisponible.'),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busyId == null ? () => _decideImage(asset, false) : null,
                    child: const Text('Refuser'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _busyId == null ? () => _decideImage(asset, true) : null,
                    child: const Text('Valider'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _playAudio(ReviewTaskRecord task) async {
    try {
      await _audioPlayer.stop();
      final url = await _api.reviewAudioUrl(task.id);
      await _audioPlayer.play(UrlSource(url.toString()));
      if (mounted) setState(() => _playingAudioId = task.id);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _playingAudioId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<void> _voteAudio(ReviewTaskRecord task, String decision) async {
    final action = switch (decision) {
      'approve' => 'Valider',
      'reject' => 'Refuser',
      _ => 'Demander une correction',
    };
    final comment = await _reviewNote('Enregistrement ${task.id}', action);
    if (comment == null || !mounted) return;
    if (decision == 'needs_revision' && comment.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Une explication est obligatoire pour demander une correction.')),
      );
      return;
    }
    setState(() => _busyId = task.id);
    try {
      await _api.submitAudioVote(task.id, decision: decision, comment: comment);
      if (_playingAudioId == task.id) {
        await _audioPlayer.stop();
        _playingAudioId = null;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Avis enregistré. Merci pour cette vérification.')),
      );
      await _load();
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Widget _audioCard(ReviewTaskRecord task) {
    final busy = _busyId == task.id;
    final playing = _playingAudioId == task.id;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.graphic_eq),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Enregistrement à vérifier',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text('${task.requiredVotes} avis requis'),
              ],
            ),
            if (task.sourceText.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('Texte source', style: TextStyle(fontWeight: FontWeight.w600)),
              SelectableText(task.sourceText),
            ],
            if (task.proposedText.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Transcription proposée', style: TextStyle(fontWeight: FontWeight.w600)),
              SelectableText(task.proposedText),
            ],
            if (task.text.isNotEmpty && task.text != task.proposedText) ...[
              const SizedBox(height: 8),
              Text(task.text),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy ? null : () async {
                if (playing) {
                  await _audioPlayer.pause();
                  if (mounted) setState(() => _playingAudioId = null);
                } else {
                  await _playAudio(task);
                }
              },
              icon: Icon(playing ? Icons.pause_circle_outline : Icons.play_circle_outline),
              label: Text(playing ? 'Mettre en pause' : 'Écouter l’enregistrement'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busyId == null ? () => _voteAudio(task, 'reject') : null,
                    child: const Text('Refuser'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busyId == null ? () => _voteAudio(task, 'needs_revision') : null,
                    child: const Text('Corriger'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: _busyId == null ? () => _voteAudio(task, 'approve') : null,
                    child: const Text('Valider'),
                  ),
                ),
              ],
            ),
            if (busy) const Padding(
              padding: EdgeInsets.only(top: 8),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _queue(List<Widget> children, String emptyLabel) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: children.isEmpty
            ? [
                const SizedBox(height: 90),
                const Icon(Icons.verified_outlined, size: 42),
                const SizedBox(height: 12),
                Center(child: Text(emptyLabel)),
              ]
            : children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Espace de modération'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Audio'),
            Tab(text: 'Proverbes et chants'),
            Tab(text: 'Images'),
            Tab(text: 'Relations'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Actualiser',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lock_outline, size: 42),
                        const SizedBox(height: 12),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _queue(_audioTasks.map(_audioCard).toList(), 'Aucun enregistrement audio à vérifier.'),
                    _queue(_oral.map(_oralCard).toList(), 'Aucun contenu oral à vérifier.'),
                    _queue(_images.map(_imageCard).toList(), 'Aucune image à modérer.'),
                    _relationError == null
                        ? _queue(_relations.map(_relationCard).toList(), 'Aucune relation à vérifier.')
                        : _queue([
                            Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                'La file des relations est indisponible pour le moment : $_relationError',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ], 'Aucune relation à vérifier.'),
                  ],
                ),
    );
  }
}
