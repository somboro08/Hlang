import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/contribution/contribution_sync_service.dart';
import '../contribute/audio_alignment_screen.dart';

class ContributionHistoryScreen extends StatefulWidget {
  const ContributionHistoryScreen({super.key});

  @override
  State<ContributionHistoryScreen> createState() => _ContributionHistoryScreenState();
}

class _ContributionHistoryScreenState extends State<ContributionHistoryScreen> {
  final ContributionSyncService _sync = ContributionSyncService();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_sync.close());
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final items = await _sync.listMyContributions();
      if (!mounted) return;
      setState(() { _items = items; _loading = false; });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _loading = false; });
    }
  }

  String _statusLabel(String status) => switch (status) {
    'submitted' => 'Envoyée',
    'open' || 'in_progress' => 'En vérification',
    'accepted' || 'community_verified' => 'Validée',
    'needs_revision' => 'Correction demandée',
    'rejected' => 'Refusée',
    'needs_rerecording' => 'Nouvel enregistrement demandé',
    _ => status,
  };

  Color _statusColor(String status, ColorScheme scheme) => switch (status) {
    'accepted' || 'community_verified' => Colors.green.shade700,
    'needs_revision' || 'needs_rerecording' => scheme.primary,
    'rejected' => scheme.error,
    _ => scheme.onSurfaceVariant,
  };

  Future<void> _correct(Map<String, dynamic> item) async {
    final id = item['id'] as String? ?? '';
    if (id.isEmpty || item['kind'] != 'translation') return;
    final controller = TextEditingController(text: item['proposed_text'] as String? ?? '');
    final noteController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Corriger ma proposition'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: controller,
                  autofocus: true,
                  maxLength: 1000,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Proposition corrigée'),
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? 'La proposition ne peut pas être vide.'
                      : null,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteController,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Précision (facultative)'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('Renvoyer'),
          ),
        ],
      ),
    );
    if (accepted != true) {
      controller.dispose();
      noteController.dispose();
      return;
    }
    setState(() => _busyId = id);
    try {
      await _sync.correctContribution(
        translationId: id,
        text: controller.text,
        confidenceNote: noteController.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Correction renvoyée à la communauté pour une nouvelle vérification.')),
      );
      await _load();
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      controller.dispose();
      noteController.dispose();
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes contributions'),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const ListView(children: [SizedBox(height: 260, child: Center(child: CircularProgressIndicator()))])
            : _error != null
                ? ListView(children: [
                    const SizedBox(height: 100),
                    Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center))),
                    Center(child: TextButton(onPressed: _load, child: const Text('Réessayer'))),
                  ])
                : _items.isEmpty
                    ? ListView(children: const [
                        SizedBox(height: 100),
                        Center(child: Icon(Icons.inbox_outlined, size: 42)),
                        SizedBox(height: 12),
                        Center(child: Text('Tu n’as pas encore de contribution envoyée.')),
                      ])
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          final status = item['status'] as String? ?? '';
                          final reviewStatus = item['review_status'] as String? ?? status;
                          final displayStatus = reviewStatus == 'open' || reviewStatus == 'in_progress'
                              ? reviewStatus
                              : status;
                          final kind = item['kind'] == 'audio' ? 'Enregistrement audio' : 'Contribution textuelle';
                          final canCorrect = item['kind'] == 'translation' &&
                              status == 'needs_revision' && reviewStatus == 'needs_revision';
                          final canAlignAudio = item['kind'] == 'audio' &&
                              const ['community_verified', 'alignment_pending', 'text_aligned'].contains(status);
                          final id = item['id'] as String? ?? '';
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(child: Text(kind, style: Theme.of(context).textTheme.labelLarge)),
                                      Text(
                                        _statusLabel(displayStatus),
                                        style: TextStyle(fontWeight: FontWeight.w700, color: _statusColor(displayStatus, scheme)),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(item['source_text'] as String? ?? '', style: Theme.of(context).textTheme.titleMedium),
                                  const SizedBox(height: 4),
                                  Text(item['proposed_text'] as String? ?? '', style: Theme.of(context).textTheme.bodyLarge),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Avis : ${item['approve_votes'] ?? 0} validé(s) · ${item['reject_votes'] ?? 0} refus · ${item['needs_revision_votes'] ?? 0} à revoir',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                  if ((item['review_feedback'] as String? ?? '').trim().isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: scheme.primaryContainer.withValues(alpha: 0.35),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        'Retour de la communauté : ${item['review_feedback']}',
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                  if (canCorrect) ...[
                                    const SizedBox(height: 12),
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.icon(
                                        onPressed: _busyId == id ? null : () => _correct(item),
                                        icon: _busyId == id
                                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                            : const Icon(Icons.edit_outlined),
                                        label: const Text('Corriger et renvoyer'),
                                      ),
                                    ),
                                  ],
                                  if (canAlignAudio) ...[
                                    const SizedBox(height: 12),
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        onPressed: () => Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) => AudioAlignmentScreen(
                                              audioId: id,
                                              languageCode: item['language_code'] as String? ?? '',
                                              durationMs: item['duration_ms'] as int? ?? 0,
                                            ),
                                          ),
                                        ),
                                        icon: const Icon(Icons.graphic_eq),
                                        label: const Text('Aligner le texte et l’audio'),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}
