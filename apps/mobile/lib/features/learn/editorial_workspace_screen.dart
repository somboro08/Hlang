import 'package:flutter/material.dart';

import '../../core/api/editorial_api.dart';
import '../../core/api/learning_api.dart';
import '../../core/auth/auth_session_controller.dart';

class EditorialWorkspaceScreen extends StatefulWidget {
  const EditorialWorkspaceScreen({required this.authSession, super.key});
  final AuthSessionController authSession;

  @override
  State<EditorialWorkspaceScreen> createState() => _EditorialWorkspaceScreenState();
}

class _EditorialWorkspaceScreenState extends State<EditorialWorkspaceScreen> {
  late final EditorialApi _api;
  late Future<({List<EditorialUnit> units, bool queue})> _future;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _api = EditorialApi(accessToken: widget.authSession.requireAccessToken);
    _future = _api.listUnits();
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  void _reload() => setState(() => _future = _api.listUnits());

  Future<void> _createDraft() async {
    final language = TextEditingController(text: 'bba');
    final slug = TextEditingController();
    final title = TextEditingController();
    final summary = TextEditingController();
    final sectionTitle = TextEditingController(text: 'Présentation');
    final sectionBody = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var type = 'vocabulary';
    var level = 'beginner';
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Nouveau contenu pédagogique'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: language,
                      decoration: const InputDecoration(labelText: 'Code de langue'),
                      validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Code requis.' : null,
                    ),
                    TextFormField(
                      controller: title,
                      decoration: const InputDecoration(labelText: 'Titre'),
                      onChanged: (value) {
                        if (slug.text.isEmpty || slug.text == _slug(title.text)) {
                          slug.text = _slug(value);
                        }
                      },
                      validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Titre trop court.' : null,
                    ),
                    TextFormField(
                      controller: slug,
                      decoration: const InputDecoration(labelText: 'Identifiant URL (slug)'),
                      validator: (v) => RegExp(r'^[a-z0-9-]{2,80}$').hasMatch(v?.trim() ?? '') ? null : 'Utilise a-z, 0-9 et des tirets.',
                    ),
                    TextFormField(
                      controller: summary,
                      maxLength: 500,
                      decoration: const InputDecoration(labelText: 'Résumé'),
                    ),
                    DropdownButtonFormField<String>(
                      value: type,
                      decoration: const InputDecoration(labelText: 'Type de contenu'),
                      items: const [
                        DropdownMenuItem(value: 'alphabet', child: Text('Alphabet')),
                        DropdownMenuItem(value: 'orthography', child: Text('Orthographe')),
                        DropdownMenuItem(value: 'grammar', child: Text('Grammaire')),
                        DropdownMenuItem(value: 'vocabulary', child: Text('Vocabulaire')),
                        DropdownMenuItem(value: 'exercise', child: Text('Exercice')),
                      ],
                      onChanged: (v) { if (v != null) setDialogState(() => type = v); },
                    ),
                    DropdownButtonFormField<String>(
                      value: level,
                      decoration: const InputDecoration(labelText: 'Niveau'),
                      items: const [
                        DropdownMenuItem(value: 'beginner', child: Text('Débutant')),
                        DropdownMenuItem(value: 'intermediate', child: Text('Intermédiaire')),
                        DropdownMenuItem(value: 'advanced', child: Text('Avancé')),
                      ],
                      onChanged: (v) { if (v != null) setDialogState(() => level = v); },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: sectionTitle,
                      decoration: const InputDecoration(labelText: 'Titre de la première section'),
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Titre de section requis.' : null,
                    ),
                    TextFormField(
                      controller: sectionBody,
                      minLines: 3,
                      maxLines: 6,
                      decoration: const InputDecoration(labelText: 'Contenu de la section'),
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Contenu requis.' : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) Navigator.pop(dialogContext, true);
              },
              child: const Text('Créer le brouillon'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      language.dispose(); slug.dispose(); title.dispose(); summary.dispose();
      sectionTitle.dispose(); sectionBody.dispose();
      return;
    }
    try {
      await _api.createDraft(
        languageCode: language.text.trim(),
        slug: slug.text.trim(),
        type: type,
        title: title.text.trim(),
        summary: summary.text.trim(),
        level: level,
        estimatedMinutes: 5,
        sections: [LearningSection(title: sectionTitle.text.trim(), body: sectionBody.text.trim())],
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Brouillon créé.')));
        _reload();
      }
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      language.dispose(); slug.dispose(); title.dispose(); summary.dispose();
      sectionTitle.dispose(); sectionBody.dispose();
    }
  }


  Future<void> _editDraft(EditorialUnit item) async {
    final unit = item.unit;
    final language = TextEditingController(text: unit.languageCode);
    final slug = TextEditingController(text: unit.slug);
    final title = TextEditingController(text: unit.title);
    final summary = TextEditingController(text: unit.summary);
    final sectionTitles = unit.sections
        .map((section) => TextEditingController(text: section.title)).toList();
    final sectionBodies = unit.sections
        .map((section) => TextEditingController(text: section.body)).toList();
    final sectionExamples = unit.sections.map((section) => section.examples).toList();
    if (sectionTitles.isEmpty) {
      sectionTitles.add(TextEditingController());
      sectionBodies.add(TextEditingController());
      sectionExamples.add(const []);
    }
    final formKey = GlobalKey<FormState>();
    var type = unit.type;
    var level = unit.level;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Modifier le brouillon'),
          content: SizedBox(
            width: 480,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: language,
                      decoration: const InputDecoration(labelText: 'Code de langue'),
                      validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Code requis.' : null,
                    ),
                    TextFormField(
                      controller: title,
                      decoration: const InputDecoration(labelText: 'Titre'),
                      onChanged: (value) {
                        if (slug.text == unit.slug || slug.text.isEmpty) {
                          slug.text = _slug(value);
                        }
                      },
                      validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Titre trop court.' : null,
                    ),
                    TextFormField(
                      controller: slug,
                      decoration: const InputDecoration(labelText: 'Identifiant URL (slug)'),
                      validator: (v) => RegExp(r'^[a-z0-9-]{2,80} => value.toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');

  Future<void> _submit(String id) async {
    setState(() => _busyId = id);
    try {
      await _api.submit(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Brouillon envoyé en vérification.')));
      _reload();
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _decide(EditorialUnit item, bool approve) async {
    var note = '';
    if (!approve) {
      final controller = TextEditingController();
      note = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Demander une correction'),
          content: TextField(
            controller: controller,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            maxLength: 4000,
            decoration: const InputDecoration(hintText: 'Explique les corrections attendues.'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                if (controller.text.trim().isNotEmpty) Navigator.pop(ctx, controller.text.trim());
              },
              child: const Text('Envoyer'),
            ),
          ],
        ),
      ) ?? '';
      controller.dispose();
      if (note.isEmpty) return;
    }
    setState(() => _busyId = item.unit.id);
    try {
      await _api.decide(id: item.unit.id, approve: approve, note: note);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(approve ? 'Contenu publié.' : 'Corrections demandées.'),
      ));
      _reload();
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _showHistory(EditorialUnit item) async {
    try {
      final events = await _api.history(item.unit.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Historique · ${item.unit.title}'),
          content: SizedBox(
            width: 420,
            child: events.isEmpty
                ? const Text('Aucune décision enregistrée pour le moment.')
                : ListView(
                    shrinkWrap: true,
                    children: events.map((event) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        event.decision == 'approved' ? Icons.check_circle_outline : Icons.edit_note,
                      ),
                      title: Text(event.decision == 'approved' ? 'Approuvé' : 'Corrections demandées'),
                      subtitle: Text([
                        if (event.note.isNotEmpty) event.note,
                        event.createdAt.toString(),
                      ].join('\n')),
                    )).toList(),
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
        ),
      );
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  String _status(String status) => switch (status) {
    'under_review' => 'En vérification',
    'published' => 'Publié',
    'draft' => 'Brouillon',
    _ => status,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Espace éditorial'),
      actions: [IconButton(onPressed: _reload, icon: const Icon(Icons.refresh))],
    ),
    body: FutureBuilder<({List<EditorialUnit> units, bool queue})>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 36),
                  const SizedBox(height: 12),
                  const Text('Accès éditorial indisponible', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(snapshot.error.toString(), textAlign: TextAlign.center),
                  const SizedBox(height: 14),
                  OutlinedButton(onPressed: _reload, child: const Text('Réessayer')),
                ],
              ),
            ),
          );
        }
        final data = snapshot.data!;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            children: [
              Text(
                data.queue ? 'File de vérification' : 'Mes contenus',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(data.queue
                  ? 'Examine les contenus soumis par les autres auteurs. Tu ne peux pas réviser tes propres contenus.'
                  : 'Crée tes leçons, conserve-les en brouillon et soumets-les à la vérification.'),
              if (!data.queue) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _createDraft,
                  icon: const Icon(Icons.add),
                  label: const Text('Créer un contenu pédagogique'),
                ),
              ],
              const SizedBox(height: 14),
              if (data.units.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Text('Aucun contenu à afficher pour le moment.', textAlign: TextAlign.center),
                ),
              for (final item in data.units)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(child: Text(item.unit.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                          Chip(label: Text(_status(item.status))),
                        ]),
                        Text('${item.unit.languageCode} · ${item.unit.type} · v${item.unit.version}'),
                        if (item.unit.summary.isNotEmpty) Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(item.unit.summary),
                        ),
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, children: [
                          OutlinedButton.icon(
                            onPressed: () => _showHistory(item),
                            icon: const Icon(Icons.history, size: 16),
                            label: const Text('Historique'),
                          ),
                          if (!data.queue && item.status == 'draft') ...[
                            OutlinedButton.icon(
                              onPressed: _busyId == item.unit.id ? null : () => _editDraft(item),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Modifier'),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: _busyId == item.unit.id ? null : () => _submit(item.unit.id),
                              icon: const Icon(Icons.send, size: 16),
                              label: const Text('Soumettre'),
                            ),
                          ],
                          if (data.queue) ...[
                            FilledButton.tonalIcon(
                              onPressed: _busyId == item.unit.id ? null : () => _decide(item, true),
                              icon: const Icon(Icons.check, size: 16),
                              label: const Text('Publier'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _busyId == item.unit.id ? null : () => _decide(item, false),
                              icon: const Icon(Icons.edit, size: 16),
                              label: const Text('Demander correction'),
                            ),
                          ],
                        ]),
                        if (_busyId == item.unit.id) const LinearProgressIndicator(),
                      ],
                    ),
                  ),
                ),
              if (data.queue && data.units.isEmpty)
                const Text('La file est vide. Les nouveaux contenus soumis apparaîtront ici.'),
            ],
          ),
        );
      },
    ),
  );
}
).hasMatch(v?.trim() ?? '')
                          ? null : 'Utilise a-z, 0-9 et des tirets.',
                    ),
                    TextFormField(
                      controller: summary,
                      maxLength: 500,
                      decoration: const InputDecoration(labelText: 'Résumé'),
                    ),
                    DropdownButtonFormField<String>(
                      value: type,
                      decoration: const InputDecoration(labelText: 'Type de contenu'),
                      items: const [
                        DropdownMenuItem(value: 'alphabet', child: Text('Alphabet')),
                        DropdownMenuItem(value: 'orthography', child: Text('Orthographe')),
                        DropdownMenuItem(value: 'grammar', child: Text('Grammaire')),
                        DropdownMenuItem(value: 'vocabulary', child: Text('Vocabulaire')),
                        DropdownMenuItem(value: 'exercise', child: Text('Exercice')),
                      ],
                      onChanged: (v) { if (v != null) setDialogState(() => type = v); },
                    ),
                    DropdownButtonFormField<String>(
                      value: level,
                      decoration: const InputDecoration(labelText: 'Niveau'),
                      items: const [
                        DropdownMenuItem(value: 'beginner', child: Text('Débutant')),
                        DropdownMenuItem(value: 'intermediate', child: Text('Intermédiaire')),
                        DropdownMenuItem(value: 'advanced', child: Text('Avancé')),
                      ],
                      onChanged: (v) { if (v != null) setDialogState(() => level = v); },
                    ),
                    const SizedBox(height: 12),
                    for (var i = 0; i < sectionTitles.length; i++) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Section ${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      TextFormField(
                        controller: sectionTitles[i],
                        decoration: const InputDecoration(labelText: 'Titre de section'),
                        validator: (v) => (v?.trim().isEmpty ?? true) ? 'Titre requis.' : null,
                      ),
                      TextFormField(
                        controller: sectionBodies[i],
                        minLines: 3,
                        maxLines: 6,
                        decoration: const InputDecoration(labelText: 'Contenu'),
                        validator: (v) => (v?.trim().isEmpty ?? true) ? 'Contenu requis.' : null,
                      ),
                      if (sectionTitles.length > 1)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => setDialogState(() {
                              sectionTitles.removeAt(i).dispose();
                              sectionBodies.removeAt(i).dispose();
                              sectionExamples.removeAt(i);
                            }),
                            icon: const Icon(Icons.remove_circle_outline),
                            label: const Text('Supprimer cette section'),
                          ),
                        ),
                      const Divider(),
                    ],
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: sectionTitles.length >= 40 ? null : () => setDialogState(() {
                          sectionTitles.add(TextEditingController());
                          sectionBodies.add(TextEditingController());
                          sectionExamples.add(const []);
                        }),
                        icon: const Icon(Icons.add),
                        label: const Text('Ajouter une section'),
                      ),
                    ),
                  ],
                ),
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
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    if (result == true && mounted) {
      setState(() => _busyId = unit.id);
      try {
        final sections = <LearningSection>[
          for (var i = 0; i < sectionTitles.length; i++)
            LearningSection(
              title: sectionTitles[i].text.trim(),
              body: sectionBodies[i].text.trim(),
              examples: sectionExamples[i],
            ),
        ];
        await _api.updateDraft(
          id: unit.id,
          languageCode: language.text.trim(),
          orthographyId: unit.orthographyId,
          slug: slug.text.trim(),
          type: type,
          title: title.text.trim(),
          summary: summary.text.trim(),
          level: level,
          estimatedMinutes: unit.estimatedMinutes,
          sections: sections,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Brouillon mis à jour.')),
          );
          _reload();
        }
      } on Exception catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
        }
      } finally {
        if (mounted) setState(() => _busyId = null);
      }
    }
    language.dispose();
    slug.dispose();
    title.dispose();
    summary.dispose();
    for (final controller in sectionTitles) { controller.dispose(); }
    for (final controller in sectionBodies) { controller.dispose(); }
  }

  String _slug(String value) => value.toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');

  Future<void> _submit(String id) async {
    setState(() => _busyId = id);
    try {
      await _api.submit(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Brouillon envoyé en vérification.')));
      _reload();
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _decide(EditorialUnit item, bool approve) async {
    var note = '';
    if (!approve) {
      final controller = TextEditingController();
      note = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Demander une correction'),
          content: TextField(
            controller: controller,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            maxLength: 4000,
            decoration: const InputDecoration(hintText: 'Explique les corrections attendues.'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                if (controller.text.trim().isNotEmpty) Navigator.pop(ctx, controller.text.trim());
              },
              child: const Text('Envoyer'),
            ),
          ],
        ),
      ) ?? '';
      controller.dispose();
      if (note.isEmpty) return;
    }
    setState(() => _busyId = item.unit.id);
    try {
      await _api.decide(id: item.unit.id, approve: approve, note: note);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(approve ? 'Contenu publié.' : 'Corrections demandées.'),
      ));
      _reload();
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _showHistory(EditorialUnit item) async {
    try {
      final events = await _api.history(item.unit.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Historique · ${item.unit.title}'),
          content: SizedBox(
            width: 420,
            child: events.isEmpty
                ? const Text('Aucune décision enregistrée pour le moment.')
                : ListView(
                    shrinkWrap: true,
                    children: events.map((event) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        event.decision == 'approved' ? Icons.check_circle_outline : Icons.edit_note,
                      ),
                      title: Text(event.decision == 'approved' ? 'Approuvé' : 'Corrections demandées'),
                      subtitle: Text([
                        if (event.note.isNotEmpty) event.note,
                        event.createdAt.toString(),
                      ].join('\n')),
                    )).toList(),
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
        ),
      );
    } on Exception catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  String _status(String status) => switch (status) {
    'under_review' => 'En vérification',
    'published' => 'Publié',
    'draft' => 'Brouillon',
    _ => status,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Espace éditorial'),
      actions: [IconButton(onPressed: _reload, icon: const Icon(Icons.refresh))],
    ),
    body: FutureBuilder<({List<EditorialUnit> units, bool queue})>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 36),
                  const SizedBox(height: 12),
                  const Text('Accès éditorial indisponible', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(snapshot.error.toString(), textAlign: TextAlign.center),
                  const SizedBox(height: 14),
                  OutlinedButton(onPressed: _reload, child: const Text('Réessayer')),
                ],
              ),
            ),
          );
        }
        final data = snapshot.data!;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            children: [
              Text(
                data.queue ? 'File de vérification' : 'Mes contenus',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(data.queue
                  ? 'Examine les contenus soumis par les autres auteurs. Tu ne peux pas réviser tes propres contenus.'
                  : 'Crée tes leçons, conserve-les en brouillon et soumets-les à la vérification.'),
              if (!data.queue) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _createDraft,
                  icon: const Icon(Icons.add),
                  label: const Text('Créer un contenu pédagogique'),
                ),
              ],
              const SizedBox(height: 14),
              if (data.units.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Text('Aucun contenu à afficher pour le moment.', textAlign: TextAlign.center),
                ),
              for (final item in data.units)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(child: Text(item.unit.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                          Chip(label: Text(_status(item.status))),
                        ]),
                        Text('${item.unit.languageCode} · ${item.unit.type} · v${item.unit.version}'),
                        if (item.unit.summary.isNotEmpty) Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(item.unit.summary),
                        ),
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, children: [
                          OutlinedButton.icon(
                            onPressed: () => _showHistory(item),
                            icon: const Icon(Icons.history, size: 16),
                            label: const Text('Historique'),
                          ),
                          if (!data.queue && item.status == 'draft')
                            FilledButton.tonalIcon(
                              onPressed: _busyId == item.unit.id ? null : () => _submit(item.unit.id),
                              icon: const Icon(Icons.send, size: 16),
                              label: const Text('Soumettre'),
                            ),
                          if (data.queue) ...[
                            FilledButton.tonalIcon(
                              onPressed: _busyId == item.unit.id ? null : () => _decide(item, true),
                              icon: const Icon(Icons.check, size: 16),
                              label: const Text('Publier'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _busyId == item.unit.id ? null : () => _decide(item, false),
                              icon: const Icon(Icons.edit, size: 16),
                              label: const Text('Demander correction'),
                            ),
                          ],
                        ]),
                        if (_busyId == item.unit.id) const LinearProgressIndicator(),
                      ],
                    ),
                  ),
                ),
              if (data.queue && data.units.isEmpty)
                const Text('La file est vide. Les nouveaux contenus soumis apparaîtront ici.'),
            ],
          ),
        );
      },
    ),
  );
}
