import 'dart:async';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:continuum_drafts/continuum_drafts.dart';
import '../../core/language/language_workspace.dart';
import 'audio_capture_panel.dart';
import '../../core/theme/hlang_theme.dart';

class ContributionScreen extends StatefulWidget {
  const ContributionScreen({required this.draft, required this.autosaveController, super.key});
  final DraftSession draft;
  final DraftAutosaveController autosaveController;

  @override
  State<ContributionScreen> createState() => _ContributionScreenState();
}

class _ContributionScreenState extends State<ContributionScreen> {
  late final TextEditingController _source;
  late final TextEditingController _target;
  late final TextEditingController _context;
  late final TextEditingController _exampleSource;
  late final TextEditingController _exampleTarget;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final values = widget.draft.values;
    _source = TextEditingController(text: values['sourceText'] as String? ?? '');
    _target = TextEditingController(text: values['targetText'] as String? ?? '');
    _context = TextEditingController(text: values['context'] as String? ?? '');
    _exampleSource = TextEditingController(text: values['exampleSource'] as String? ?? '');
    _exampleTarget = TextEditingController(text: values['exampleTarget'] as String? ?? '');
  }

  @override
  void dispose() {
    _source.dispose();
    _target.dispose();
    _context.dispose();
    _exampleSource.dispose();
    _exampleTarget.dispose();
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
          AudioCapturePanel(draft: widget.draft),
          const SizedBox(height: 24),
          const _FieldLabel(number: '01', title: 'Le mot ou l’expression', subtitle: 'La forme de départ en français.'),
          const SizedBox(height: 10),
          TextField(controller: _source, onChanged: (value) => unawaited(_update('sourceText', value)), textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: 'Un mot en ${workspace.source.name}…')),
          const SizedBox(height: 22),
          _FieldLabel(number: '02', title: 'Ta proposition en ${workspace.target.name}', subtitle: 'Écris la forme que tu connais. Une variante est toujours la bienvenue.'),
          const SizedBox(height: 10),
          TextField(controller: _target, onChanged: (value) => unawaited(_update('targetText', value)), textCapitalization: TextCapitalization.sentences, minLines: 2, maxLines: 4, decoration: const InputDecoration(hintText: 'Écris dans la langue…')),
          const SizedBox(height: 22),
          const _FieldLabel(number: '03', title: 'Le contexte', subtitle: 'Dans quelle situation utilise-t-on ce mot ?'),
          const SizedBox(height: 10),
          TextField(controller: _context, onChanged: (value) => unawaited(_update('context', value)), minLines: 3, maxLines: 5, decoration: const InputDecoration(hintText: 'Sens, nuance, région, situation…')),
          const SizedBox(height: 22),
          const _FieldLabel(number: '04', title: 'Un exemple de phrase', subtitle: 'Associe un exemple français à son équivalent dans la langue cible.'),
          const SizedBox(height: 10),
          TextField(controller: _exampleSource, onChanged: (value) => unawaited(_update('exampleSource', value)), minLines: 2, maxLines: 3, decoration: InputDecoration(hintText: 'Phrase en ${workspace.source.name} (facultatif)')),
          const SizedBox(height: 10),
          TextField(controller: _exampleTarget, onChanged: (value) => unawaited(_update('exampleTarget', value)), minLines: 2, maxLines: 3, decoration: InputDecoration(hintText: 'Phrase en ${workspace.target.name} (facultatif)')),
          const SizedBox(height: 22),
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
          const Text('Cette première version conserve le brouillon localement. L’envoi au corpus communautaire sera connecté au backend dans une prochaine étape.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, height: 1.45, color: HlangColors.muted)),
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
