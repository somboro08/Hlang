import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:continuum_drafts/continuum_drafts.dart';
import '../../core/language/language_workspace.dart';
import '../../core/api/learning_api.dart';
import '../../core/api/learning_repository.dart';
import '../../core/contribution/contribution_sync_service.dart';
import 'audio_capture_panel.dart';
import 'linguistic_text_field.dart';
import '../../core/theme/hlang_theme.dart';

class ContributionScreen extends StatefulWidget {
  const ContributionScreen({required this.draft, required this.autosaveController, super.key});
  final DraftSession draft;
  final DraftAutosaveController autosaveController;

  @override
  State<ContributionScreen> createState() => _ContributionScreenState();
}

class _ContributionScreenState extends State<ContributionScreen> with WidgetsBindingObserver {
  late final TextEditingController _source;
  late final TextEditingController _target;
  late final TextEditingController _context;
  late final TextEditingController _exampleSource;
  late final TextEditingController _exampleTarget;
  bool _saving = false;
  bool _submitting = false;
  bool _submitted = false;
  bool _consentCommunityPlayback = false;
  bool _consentResearch = false;
  bool _consentModelTraining = false;
  bool _consentPublicDistribution = false;
  late final ContributionSyncService _syncService;
  late final LearningRepository _learningRepository;
  bool _syncingConsents = false;

  bool get _lexicalPending => widget.draft.values['lexicalSubmissionPending'] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncService = ContributionSyncService();
    _learningRepository = LearningRepository(api: LearningApi());
    final values = widget.draft.values;
    _source = TextEditingController(text: values['sourceText'] as String? ?? '');
    _target = TextEditingController(text: values['targetText'] as String? ?? '');
    _context = TextEditingController(text: values['context'] as String? ?? '');
    _exampleSource = TextEditingController(text: values['exampleSource'] as String? ?? '');
    _exampleTarget = TextEditingController(text: values['exampleTarget'] as String? ?? '');
    _consentCommunityPlayback = values['audioConsentCommunityPlayback'] as bool? ?? false;
    _consentResearch = values['audioConsentResearch'] as bool? ?? false;
    _consentModelTraining = values['audioConsentModelTraining'] as bool? ?? false;
    _consentPublicDistribution = values['audioConsentPublicDistribution'] as bool? ?? false;
    _submitted = values['lexicalSubmitted'] == true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_flushConsentQueue());
      if (widget.draft.values['lexicalSubmissionPending'] == true) {
        unawaited(_flushPendingLexicalSubmission());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    unawaited(_flushConsentQueue());
    if (widget.draft.values['lexicalSubmissionPending'] == true) {
      unawaited(_flushPendingLexicalSubmission());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _source.dispose();
    _target.dispose();
    _context.dispose();
    _exampleSource.dispose();
    _exampleTarget.dispose();
    unawaited(_syncService.close());
    _learningRepository.close();
    super.dispose();
  }

  Future<void> _update(String field, String value) async {
    try {
      await widget.draft.updateField(field, value);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Le brouillon n’a pas pu être sauvegardé : $error')));
    }
  }

  String _purposeForField(String field) => switch (field) {
        'audioConsentCommunityPlayback' => 'community_playback',
        'audioConsentResearch' => 'research',
        'audioConsentModelTraining' => 'model_training',
        'audioConsentPublicDistribution' => 'public_distribution',
        _ => throw ArgumentError.value(field, 'field'),
      };

  List<Map<String, dynamic>> _readConsentQueue() {
    final raw = widget.draft.values['audioConsentSyncQueue'];
    if (raw is! String || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .toList(growable: true);
    } on Object {
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> _enqueueConsent({
    required String purpose,
    required String status,
  }) async {
    final queue = _readConsentQueue();
    queue.add({
      'purpose': purpose,
      'status': status,
      'version': 'audio-consent-v1',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    await widget.draft.updateField('audioConsentSyncQueue', jsonEncode(queue));
    await _flushConsentQueue();
  }

  Future<void> _flushConsentQueue() async {
    if (_syncingConsents || !mounted) return;
    _syncingConsents = true;
    try {
      while (mounted) {
        final queue = _readConsentQueue();
        if (queue.isEmpty) return;
        final event = queue.first;
        final purpose = event['purpose'];
        final status = event['status'];
        final version = event['version'];
        if (purpose is! String || status is! String || version is! String) {
          queue.removeAt(0);
          await widget.draft.updateField('audioConsentSyncQueue', jsonEncode(queue));
          continue;
        }
        try {
          await _syncService.syncConsent(
            purpose: purpose,
            status: status,
            consentTextVersion: version,
          );
        } on Exception {
          // Keep the event in Continuum. It is retried the next time this
          // screen opens or the user changes a consent while online.
          return;
        }
        queue.removeAt(0);
        await widget.draft.updateField('audioConsentSyncQueue', jsonEncode(queue));
      }
    } finally {
      _syncingConsents = false;
    }
  }

  Future<void> _setAudioConsent(String field, bool value) async {
    final previous = switch (field) {
      'audioConsentCommunityPlayback' => _consentCommunityPlayback,
      'audioConsentResearch' => _consentResearch,
      'audioConsentModelTraining' => _consentModelTraining,
      'audioConsentPublicDistribution' => _consentPublicDistribution,
      _ => false,
    };
    setState(() {
      switch (field) {
        case 'audioConsentCommunityPlayback':
          _consentCommunityPlayback = value;
        case 'audioConsentResearch':
          _consentResearch = value;
        case 'audioConsentModelTraining':
          _consentModelTraining = value;
        case 'audioConsentPublicDistribution':
          _consentPublicDistribution = value;
      }
    });
    try {
      await widget.draft.updateFields({
        field: value,
        'audioConsentVersion': 'audio-consent-v1',
        'audioConsentUpdatedAt': DateTime.now().toUtc().toIso8601String(),
      });
      if (previous != value) {
        await _enqueueConsent(
          purpose: _purposeForField(field),
          status: value ? 'granted' : 'withdrawn',
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        switch (field) {
          case 'audioConsentCommunityPlayback':
            _consentCommunityPlayback = previous;
          case 'audioConsentResearch':
            _consentResearch = previous;
          case 'audioConsentModelTraining':
            _consentModelTraining = previous;
          case 'audioConsentPublicDistribution':
            _consentPublicDistribution = previous;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Le choix de consentement n’a pas pu être sauvegardé. Réessaie.'),
        ),
      );
    }
  }

  Widget _buildAudioConsentCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: HlangColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Iconsax.shield_tick, color: HlangColors.blue, size: 20),
              SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Tes choix pour l’utilisation de ta voix',
                  style: TextStyle(
                    color: HlangColors.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Chaque autorisation est indépendante. Tu peux enregistrer un brouillon sans autoriser ces usages. Aucun fichier audio n’est envoyé à ce stade.',
            style: TextStyle(
              color: HlangColors.secondaryInk,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 8),
          _consentTile(
            value: _consentCommunityPlayback,
            title: 'Écoute par la communauté',
            subtitle: 'Autoriser les membres Hlang à écouter cet audio.',
            onChanged: (value) => _setAudioConsent('audioConsentCommunityPlayback', value),
          ),
          _consentTile(
            value: _consentResearch,
            title: 'Recherche scientifique',
            subtitle: 'Utilisation dans des travaux et analyses de recherche.',
            onChanged: (value) => _setAudioConsent('audioConsentResearch', value),
          ),
          _consentTile(
            value: _consentModelTraining,
            title: 'Entraînement de modèles IA',
            subtitle: 'Utilisation pour entraîner ou évaluer des modèles vocaux.',
            onChanged: (value) => _setAudioConsent('audioConsentModelTraining', value),
          ),
          _consentTile(
            value: _consentPublicDistribution,
            title: 'Diffusion publique',
            subtitle: 'Autoriser la redistribution dans des corpus ouverts.',
            onChanged: (value) => _setAudioConsent('audioConsentPublicDistribution', value),
          ),
        ],
      ),
    );
  }

  Widget _consentTile({
    required bool value,
    required String title,
    required String subtitle,
    required ValueChanged<bool> onChanged,
  }) {
    return CheckboxListTile(
      value: value,
      onChanged: (next) {
        if (next != null) onChanged(next);
      },
      activeColor: HlangColors.blue,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(
        title,
        style: const TextStyle(
          color: HlangColors.ink,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(
          color: HlangColors.secondaryInk,
          fontSize: 11,
          height: 1.35,
        ),
      ),
    );
  }

  Future<void> _submitContribution() async {
    if (_submitting || _submitted) return;
    final sourceText = _source.text.trim();
    final targetText = _target.text.trim();
    if (sourceText.isEmpty || targetText.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Renseigne le mot source et sa proposition dans la langue cible.')),
      );
      return;
    }
    if (_exampleSource.text.trim().isEmpty != _exampleTarget.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pour ajouter un exemple, renseigne les deux phrases.')),
      );
      return;
    }
    try {
      final values = widget.draft.values;
      final savedRequestId = values['lexicalSubmissionRequestId'] as String?;
      final requestId = savedRequestId == null || savedRequestId.isEmpty
          ? ContributionSyncService.newUploadId()
          : savedRequestId;
      await widget.draft.updateFields({
        'lexicalSubmissionRequestId': requestId,
        'lexicalSubmissionPending': true,
        'lexicalSubmitted': false,
        'sourceText': sourceText,
        'targetText': targetText,
        'context': _context.text,
        'exampleSource': _exampleSource.text,
        'exampleTarget': _exampleTarget.text,
      });
      await _flushPendingLexicalSubmission(showFeedback: true);
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de préparer l’envoi. Le brouillon reste enregistré sur cet appareil.')),
      );
    }
  }

  Future<void> _flushPendingLexicalSubmission({bool showFeedback = false}) async {
    if (!mounted || _submitting || _submitted ||
        widget.draft.values['lexicalSubmissionPending'] != true) {
      return;
    }
    final values = widget.draft.values;
    final requestId = values['lexicalSubmissionRequestId'] as String?;
    final sourceText = (values['sourceText'] as String? ?? '').trim();
    final targetText = (values['targetText'] as String? ?? '').trim();
    if (requestId == null || requestId.isEmpty || sourceText.isEmpty || targetText.isEmpty) {
      await widget.draft.updateField('lexicalSubmissionPending', false);
      return;
    }
    setState(() => _submitting = true);
    try {
      const workspace = LanguageWorkspace.initial;
      final result = await _syncService.submitLexicalContribution(
        requestId: requestId,
        sourceLanguageCode: workspace.source.code,
        targetLanguageCode: workspace.target.code,
        sourceText: sourceText,
        targetText: targetText,
        contextNote: (values['context'] as String? ?? '').trim(),
        exampleSource: (values['exampleSource'] as String? ?? '').trim(),
        exampleTarget: (values['exampleTarget'] as String? ?? '').trim(),
      );
      await widget.draft.updateFields({
        'lexicalSubmissionPending': false,
        'lexicalSubmitted': true,
      });
      if (!mounted) return;
      setState(() => _submitted = true);
      if (showFeedback) {
        final reused = result['reused'] == true;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(reused
              ? 'Cette contribution avait déjà été reçue. Aucun doublon créé.'
              : 'Contribution envoyée. Elle attend maintenant la vérification de la communauté.')),
        );
      }
    } on ContributionSyncException catch (error) {
      final status = error.statusCode;
      final retryable = status == null || status == 408 || status == 429 || status >= 500;
      if (!retryable) {
        await widget.draft.updateField('lexicalSubmissionPending', false);
      }
      if (showFeedback && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on Exception {
      // Keep the idempotent request in Continuum for the next app resume.
      if (showFeedback && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Connexion impossible. Ta contribution sera réessayée automatiquement.')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
  Future<void> _saveNow() async {
    setState(() => _saving = true);
    try {
      final result = await widget.autosaveController.checkpointNow();
      if (!mounted) return;
      if (result.failed.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Brouillon enregistré sur cet appareil.')));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('La sauvegarde a échoué. Tes modifications restent dans le formulaire.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur de sauvegarde : $error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const workspace = LanguageWorkspace.initial;
    return SafeArea(child: CustomScrollView(slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 32),
        sliver: SliverList.list(children: [
          const Text('Contribuer', style: TextStyle(fontSize: 31, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: HlangColors.ink)),
          const SizedBox(height: 6),
          const Text('Chaque mot partagé enrichit la mémoire de la langue.', style: TextStyle(fontSize: 14, height: 1.45, color: HlangColors.secondaryInk)),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: HlangColors.blueTint, borderRadius: BorderRadius.circular(18)),
            child: const Row(children: [
              Icon(Iconsax.shield_tick, color: HlangColors.blue, size: 21),
              SizedBox(width: 11),
              Expanded(child: Text('Tu peux commencer simplement. Les précisions et les exemples sont facultatifs, mais précieux.', style: TextStyle(fontSize: 12, height: 1.45, color: HlangColors.secondaryInk))),
            ]),
          ),
          const SizedBox(height: 20),
          _buildAudioConsentCard(),
          const SizedBox(height: 14),
          AudioCapturePanel(draft: widget.draft),
          const SizedBox(height: 24),
          const _FieldLabel(number: '01', title: 'Le mot ou l’expression', subtitle: 'La forme de départ en français.'),
          const SizedBox(height: 10),
          TextField(controller: _source, readOnly: _lexicalPending, onChanged: (value) => unawaited(_update('sourceText', value)), textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: 'Un mot en ${workspace.source.name}…')),
          const SizedBox(height: 22),
          _FieldLabel(number: '02', title: 'Ta proposition en ${workspace.target.name}', subtitle: 'Écris la forme que tu connais. Une variante est toujours la bienvenue.'),
          const SizedBox(height: 10),
          LinguisticTextField(controller: _target, enabled: !_lexicalPending, languageCode: workspace.target.code, repository: _learningRepository, onChanged: (value) => unawaited(_update('targetText', value)), textCapitalization: TextCapitalization.sentences, minLines: 2, maxLines: 4, hintText: 'Écris dans la langue…'),
          const SizedBox(height: 22),
          const _FieldLabel(number: '03', title: 'Le contexte', subtitle: 'Dans quelle situation utilise-t-on ce mot ?'),
          const SizedBox(height: 10),
          TextField(controller: _context, readOnly: _lexicalPending, onChanged: (value) => unawaited(_update('context', value)), minLines: 3, maxLines: 5, decoration: const InputDecoration(hintText: 'Sens, nuance, région, situation…')),
          const SizedBox(height: 22),
          const _FieldLabel(number: '04', title: 'Un exemple de phrase', subtitle: 'Associe un exemple français à son équivalent dans la langue cible.'),
          const SizedBox(height: 10),
          TextField(controller: _exampleSource, readOnly: _lexicalPending, onChanged: (value) => unawaited(_update('exampleSource', value)), minLines: 2, maxLines: 3, decoration: InputDecoration(hintText: 'Phrase en ${workspace.source.name} (facultatif)')),
          const SizedBox(height: 10),
          LinguisticTextField(controller: _exampleTarget, enabled: !_lexicalPending, languageCode: workspace.target.code, repository: _learningRepository, onChanged: (value) => unawaited(_update('exampleTarget', value)), minLines: 2, maxLines: 3, hintText: 'Phrase en ${workspace.target.name} (facultatif)'),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: (_submitting || _submitted) ? null : _submitContribution,
              icon: _submitting
                  ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Icon(_submitted ? Iconsax.tick_circle : Iconsax.send_2),
              label: Text(_submitting ? 'Envoi en cours…' : _submitted ? 'Contribution envoyée' : _lexicalPending ? 'Envoi en attente · Réessayer' : 'Envoyer à la communauté'),
              style: FilledButton.styleFrom(
                backgroundColor: HlangColors.blue,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(54),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _saving ? null : _saveNow,
            icon: _saving ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Iconsax.save_2),
            label: Text(_saving ? 'Sauvegarde…' : 'Enregistrer le brouillon'),
            style: OutlinedButton.styleFrom(foregroundColor: HlangColors.blue, side: const BorderSide(color: HlangColors.blue), minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          ),
          const SizedBox(height: 12),
          const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Iconsax.cloud_change, color: HlangColors.muted, size: 15),
            SizedBox(width: 7),
            Text('Sauvegarde automatique sur cet appareil', style: TextStyle(fontSize: 11, color: HlangColors.muted)),
          ]),
          const SizedBox(height: 8),
          const Text('Les champs texte sont conservés comme brouillon local. Les enregistrements audio sont envoyés à l’API après ton action, avec les contrôles de consentement et de vérification communautaire.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, height: 1.45, color: HlangColors.muted)),
        ]),
      ),
    ]));
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.number, required this.title, required this.subtitle});
  final String number;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Container(width: 30, height: 30, decoration: BoxDecoration(color: HlangColors.blueSoft, borderRadius: BorderRadius.circular(10)), child: Center(child: Text(number, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: HlangColors.blue)))),
    const SizedBox(width: 11),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: HlangColors.ink)),
      const SizedBox(height: 3),
      Text(subtitle, style: const TextStyle(fontSize: 12, height: 1.4, color: HlangColors.secondaryInk)),
    ])),
  ]);
}
