import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../core/contribution/contribution_sync_service.dart';
import '../../core/theme/hlang_theme.dart';

class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key});

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  final ContributionSyncService _sync = ContributionSyncService();
  final AudioPlayer _player = AudioPlayer();
  List<Map<String, dynamic>> _tasks = [];
  bool _loading = true;
  String? _error;
  String? _playingTaskId;
  String? _votingTaskId;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTasks());
  }

  @override
  void dispose() {
    unawaited(_player.dispose());
    unawaited(_sync.close());
    super.dispose();
  }

  Future<void> _loadTasks() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final tasks = await _sync.listReviewTasks();
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _loading = false;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _playAudio(String taskId) async {
    if (_playingTaskId == taskId) {
      await _player.stop();
      if (mounted) setState(() => _playingTaskId = null);
      return;
    }
    try {
      await _player.stop();
      final url = await _sync.getReviewAudioUrl(taskId);
      await _player.play(UrlSource(url));
      if (mounted) setState(() => _playingTaskId = taskId);
      unawaited(_player.onPlayerComplete.first.then((_) {
        if (mounted && _playingTaskId == taskId) {
          setState(() => _playingTaskId = null);
        }
      }));
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<String?> _askRevisionComment() async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Pourquoi faut-il revoir cette contribution ?'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            maxLength: 1000,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              hintText: 'Explique ce que l’auteur doit corriger…',
            ),
            validator: (value) => (value?.trim().isEmpty ?? true)
                ? 'Une explication est nécessaire.'
                : null,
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
            child: const Text('Continuer'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _vote(String taskId, String decision) async {
    var comment = '';
    if (decision == 'needs_revision') {
      final feedback = await _askRevisionComment();
      if (feedback == null || feedback.trim().isEmpty) return;
      comment = feedback.trim();
    }
    if (!mounted) return;
    setState(() => _votingTaskId = taskId);
    try {
      if (_playingTaskId == taskId) {
        await _player.stop();
        _playingTaskId = null;
      }
      await _sync.submitReviewVote(taskId: taskId, decision: decision, comment: comment);
      if (!mounted) return;
      setState(() {
        _tasks.removeWhere((task) => task['id'] == taskId);
        _votingTaskId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ton avis a été enregistré. Merci pour ta contribution.')),
      );
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _votingTaskId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
      unawaited(_loadTasks());
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _loadTasks,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Vérifier',
                          style: TextStyle(
                            fontSize: 31,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            color: HlangColors.ink,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Actualiser',
                        onPressed: _loading ? null : _loadTasks,
                        icon: const Icon(Iconsax.refresh, color: HlangColors.blue),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Écoute, compare et aide la communauté à construire un corpus fiable.',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      color: HlangColors.secondaryInk,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: HlangColors.blueTint,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Row(
                      children: [
                        Icon(Iconsax.shield_tick, color: HlangColors.blue),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Les contributions sont exclues de la file de leur auteur. Évalue uniquement ce que tu peux réellement vérifier.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: HlangColors.secondaryInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 42),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    _StateMessage(
                      icon: Iconsax.wifi,
                      title: 'File indisponible',
                      message: _error!,
                      actionLabel: 'Réessayer',
                      onAction: _loadTasks,
                    )
                  else if (_tasks.isEmpty)
                    const _StateMessage(
                      icon: Iconsax.task_square,
                      title: 'Aucune tâche pour le moment',
                      message: 'La file de vérification est vide. Reviens un peu plus tard.',
                    )
                  else ...[
                    Text(
                      '${_tasks.length} contribution(s) à vérifier',
                      style: const TextStyle(
                        color: HlangColors.ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final task in _tasks) _taskCard(task),
                  ],
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _taskCard(Map<String, dynamic> task) {
    final id = task['id'] is String ? task['id'] as String : '';
    final type = task['target_type'] == 'audio' ? 'Enregistrement audio' : 'Traduction';
    final prompt = (task['text'] as String? ?? '').trim();
    final sourceText = (task['source_text'] as String? ?? '').trim();
    final proposedText = (task['proposed_text'] as String? ?? prompt).trim();
    final isAudio = task['target_type'] == 'audio';
    final busy = _votingTaskId == id;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: HlangColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isAudio ? Iconsax.microphone_2 : Iconsax.translate,
                size: 17,
                color: HlangColors.blue,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  type,
                  style: const TextStyle(
                    color: HlangColors.blue,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${task['required_votes'] ?? 2} avis requis',
                style: const TextStyle(
                  color: HlangColors.muted,
                  fontSize: 10,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (sourceText.isNotEmpty) ...[
            const Text(
              'Texte source',
              style: TextStyle(color: HlangColors.muted, fontSize: 11, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              sourceText,
              style: const TextStyle(color: HlangColors.ink, fontSize: 15, height: 1.4),
            ),
            const SizedBox(height: 12),
            const Text(
              'Proposition à vérifier',
              style: TextStyle(color: HlangColors.muted, fontSize: 11, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            proposedText.isEmpty ? (prompt.isEmpty ? 'Aucun texte fourni avec cette contribution.' : prompt) : proposedText,
            style: const TextStyle(
              color: HlangColors.ink,
              fontSize: 16,
              height: 1.45,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (isAudio) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: id.isEmpty || busy ? null : () => _playAudio(id),
              icon: Icon(
                _playingTaskId == id ? Iconsax.pause : Iconsax.play,
                size: 18,
              ),
              label: Text(_playingTaskId == id ? 'Arrêter l’écoute' : 'Écouter l’enregistrement'),
              style: OutlinedButton.styleFrom(
                foregroundColor: HlangColors.blue,
                side: const BorderSide(color: HlangColors.blue),
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ],
          const SizedBox(height: 14),
          const Text(
            'Ton évaluation',
            style: TextStyle(
              color: HlangColors.ink,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: _voteButton(
                  label: 'Valide',
                  icon: Iconsax.tick_circle,
                  color: HlangColors.blue,
                  onPressed: id.isEmpty || busy ? null : () => _vote(id, 'approve'),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _voteButton(
                  label: 'À revoir',
                  icon: Iconsax.edit_2,
                  color: HlangColors.secondaryInk,
                  onPressed: id.isEmpty || busy ? null : () => _vote(id, 'needs_revision'),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _voteButton(
                  label: 'Refuser',
                  icon: Iconsax.close_circle,
                  color: HlangColors.secondaryInk,
                  onPressed: id.isEmpty || busy ? null : () => _vote(id, 'reject'),
                ),
              ),
            ],
          ),
          if (busy) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(minHeight: 2),
          ],
        ],
      ),
    );
  }

  Widget _voteButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
        side: BorderSide(color: color.withValues(alpha: 0.35)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _StateMessage extends StatelessWidget {
  const _StateMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 10),
      child: Column(
        children: [
          Icon(icon, size: 34, color: HlangColors.muted),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              color: HlangColors.ink,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: HlangColors.secondaryInk,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
