import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../core/api/corpus_api.dart';
import '../../core/api/learning_api.dart';
import '../../core/api/learning_repository.dart';
import '../../core/theme/hlang_theme.dart';

class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key});

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  static const _types = <String, String>{
    'Tout': '',
    'Alphabet': 'alphabet',
    'Orthographe': 'orthography',
    'Grammaire': 'grammar',
    'Vocabulaire': 'vocabulary',
    'Exercices': 'exercise',
  };

  late final CorpusApi _corpusApi;
  late final LearningRepository _learningRepository;
  late Future<List<CorpusLanguage>> _languagesFuture;
  Future<List<LearningUnit>>? _unitsFuture;
  Future<LearningReference>? _referenceFuture;
  String _languageCode = 'bba';
  String _selectedType = '';
  String _selectedLevel = '';

  @override
  void initState() {
    super.initState();
    _corpusApi = CorpusApi();
    _learningRepository = LearningRepository(api: LearningApi());
    _languagesFuture = _corpusApi.listLanguages();
    _refresh();
  }

  void _refresh() {
    final language = _languageCode;
    final type = _selectedType;
    final level = _selectedLevel;
    final units = _learningRepository.listUnits(
      languageCode: language,
      type: type,
      level: level,
    );
    final reference = _learningRepository.getReference(languageCode: language);
    setState(() {
      _unitsFuture = units;
      _referenceFuture = reference;
    });
  }

  @override
  void dispose() {
    _corpusApi.close();
    _learningRepository.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 30),
          sliver: SliverList.list(
            children: [
              const Text('Apprendre', style: TextStyle(
                fontSize: 31, fontWeight: FontWeight.w800,
                letterSpacing: -0.8, color: HlangColors.ink,
              )),
              const SizedBox(height: 6),
              const Text('Des ressources linguistiques validées par la communauté.',
                style: TextStyle(fontSize: 14, color: HlangColors.secondaryInk)),
              const SizedBox(height: 20),
              _buildLanguagePicker(),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: HlangColors.ink,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('PORTAIL LINGUISTIQUE', style: TextStyle(
                      fontSize: 10, letterSpacing: 1.2,
                      fontWeight: FontWeight.w800, color: Color(0xFFB9C7E4),
                    )),
                    SizedBox(height: 12),
                    Text('Apprendre une langue, c’est aussi transmettre ses savoirs.',
                      style: TextStyle(fontSize: 23, height: 1.18,
                        fontWeight: FontWeight.w800, color: Colors.white)),
                    SizedBox(height: 8),
                    Text('Cours, alphabet, règles d’écriture et exemples accessibles dans une même bibliothèque.',
                      style: TextStyle(fontSize: 13, height: 1.5,
                        color: Color(0xFFC5CEE0))),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _buildReferenceSection(),
              const SizedBox(height: 24),
              const Text('Bibliothèque de leçons', style: TextStyle(
                fontSize: 19, fontWeight: FontWeight.w800, color: HlangColors.ink,
              )),
              const SizedBox(height: 12),
              _buildTypeFilters(),
              const SizedBox(height: 12),
              _buildLevelPicker(),
              const SizedBox(height: 14),
              _buildUnits(),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildLanguagePicker() => FutureBuilder<List<CorpusLanguage>>(
    future: _languagesFuture,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _InlineNotice(
          message: 'Impossible de charger les langues. Réessaie après avoir vérifié ta connexion.',
          onRetry: () => setState(() => _languagesFuture = _corpusApi.listLanguages()),
        );
      }
      final languages = snapshot.data ?? const <CorpusLanguage>[];
      if (languages.isEmpty) {
        return const LinearProgressIndicator(minHeight: 2, color: HlangColors.blue);
      }
      final selected = languages.any((language) => language.code == _languageCode)
          ? _languageCode
          : languages.first.code;
      if (selected != _languageCode) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || selected == _languageCode) return;
          setState(() => _languageCode = selected);
          _refresh();
        });
      }
      return DropdownButtonFormField<String>(
        value: selected,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Langue étudiée',
          prefixIcon: Icon(Iconsax.translate, color: HlangColors.blue),
        ),
        items: languages.map((language) => DropdownMenuItem(
          value: language.code,
          child: Text(language.displayName, overflow: TextOverflow.ellipsis),
        )).toList(growable: false),
        onChanged: (code) {
          if (code == null || code == _languageCode) return;
          setState(() => _languageCode = code);
          _refresh();
        },
      );
    },
  );

  Widget _buildTypeFilters() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: _types.entries.map((entry) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(entry.key),
          selected: _selectedType == entry.value,
          onSelected: (_) {
            if (_selectedType == entry.value) return;
            setState(() => _selectedType = entry.value);
            _refresh();
          },
        ),
      )).toList(growable: false),
    ),
  );

  Widget _buildLevelPicker() => DropdownButtonFormField<String>(
    value: _selectedLevel,
    isExpanded: true,
    decoration: const InputDecoration(
      labelText: 'Niveau',
      prefixIcon: Icon(Iconsax.category, color: HlangColors.blue),
    ),
    items: const [
      DropdownMenuItem(value: '', child: Text('Tous les niveaux')),
      DropdownMenuItem(value: 'beginner', child: Text('Débutant')),
      DropdownMenuItem(value: 'intermediate', child: Text('Intermédiaire')),
      DropdownMenuItem(value: 'advanced', child: Text('Avancé')),
    ],
    onChanged: (value) {
      if (value == null) return;
      setState(() => _selectedLevel = value);
      _refresh();
    },
  );

  Widget _buildUnits() {
    final future = _unitsFuture;
    if (future == null) return const SizedBox.shrink();
    return FutureBuilder<List<LearningUnit>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 38),
            child: Center(child: CircularProgressIndicator(color: HlangColors.blue)),
          );
        }
        if (snapshot.hasError) {
          return _InlineNotice(
            message: 'Les leçons ne sont pas accessibles pour le moment.',
            onRetry: _refresh,
          );
        }
        final units = snapshot.data ?? const <LearningUnit>[];
        if (units.isEmpty) {
          return Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: HlangColors.amberSoft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Iconsax.info_circle, color: HlangColors.amber, size: 20),
                SizedBox(width: 10),
                Expanded(child: Text(
                  'Aucune leçon publiée pour ces critères. Les contenus apparaîtront ici après rédaction, vérification et publication. Aucun contenu linguistique non vérifié ne sera présenté comme une référence.',
                  style: TextStyle(fontSize: 12, height: 1.5, color: Color(0xFF765321)),
                )),
              ],
            ),
          );
        }
        return Column(
          children: units.map((unit) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _LearningUnitTile(
              unit: unit,
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => LearningUnitDetailScreen(
                  unit: unit,
                  repository: _learningRepository,
                ),
              )),
            ),
          )).toList(growable: false),
        );
      },
    );
  }

  Widget _buildReferenceSection() => FutureBuilder<LearningReference>(
    future: _referenceFuture,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const SizedBox.shrink();
      }
      if (snapshot.hasError) {
        return _InlineNotice(message: 'Le référentiel linguistique est momentanément indisponible.', onRetry: _refresh);
      }
      final reference = snapshot.data;
      final orthography = reference?.orthography;
      if (orthography == null) {
        return Container(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            color: HlangColors.blueTint,
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Iconsax.book_1, color: HlangColors.blue, size: 20),
              SizedBox(width: 10),
              Expanded(child: Text(
                'Le référentiel d’écriture de cette langue n’a pas encore été publié. Les caractères et règles seront affichés ici après validation de leur version de référence.',
                style: TextStyle(fontSize: 12, height: 1.5, color: HlangColors.secondaryInk),
              )),
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Référentiel d’écriture', style: TextStyle(
            fontSize: 19, fontWeight: FontWeight.w800, color: HlangColors.ink,
          )),
          const SizedBox(height: 5),
          Text('${orthography.name} · version ${orthography.version}',
            style: const TextStyle(fontSize: 12, color: HlangColors.secondaryInk)),
          if (orthography.notes?.isNotEmpty == true) ...[
            const SizedBox(height: 7),
            Text(orthography.notes!, style: const TextStyle(fontSize: 12, color: HlangColors.secondaryInk)),
          ],
          if (reference!.graphemes.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('Caractères et sons', style: TextStyle(
              fontSize: 14, fontWeight: FontWeight.w800, color: HlangColors.ink,
            )),
            const SizedBox(height: 9),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: reference.graphemes.map((item) => Container(
                width: 76,
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 7),
                decoration: BoxDecoration(
                  color: HlangColors.blueTint,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: HlangColors.line),
                ),
                child: Column(children: [
                  Text(item.grapheme, style: const TextStyle(
                    fontSize: 24, fontWeight: FontWeight.w800, color: HlangColors.blue,
                  )),
                  if (item.phoneme?.isNotEmpty == true)
                    Text(item.phoneme!, textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 10, color: HlangColors.secondaryInk)),
                ]),
              )).toList(growable: false),
            ),
          ],
          if (reference.rules.isNotEmpty) ...[
            const SizedBox(height: 15),
            const Text('Règles validées', style: TextStyle(
              fontSize: 14, fontWeight: FontWeight.w800, color: HlangColors.ink,
            )),
            const SizedBox(height: 8),
            for (final rule in reference.rules)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: HlangColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(rule.title, style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w800, color: HlangColors.ink,
                    )),
                    const SizedBox(height: 4),
                    Text(rule.explanation, style: const TextStyle(
                      fontSize: 12, height: 1.45, color: HlangColors.secondaryInk,
                    )),
                    for (final example in rule.examples)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text('• $example', style: const TextStyle(
                          fontSize: 12, color: HlangColors.blueDark,
                        )),
                      ),
                  ],
                ),
              ),
          ],
        ],
      );
    },
  );
}

class LearningUnitDetailScreen extends StatefulWidget {
  const LearningUnitDetailScreen({required this.unit, required this.repository, super.key});
  final LearningUnit unit;
  final LearningRepository repository;

  @override
  State<LearningUnitDetailScreen> createState() => _LearningUnitDetailScreenState();
}

class _LearningUnitDetailScreenState extends State<LearningUnitDetailScreen> {
  late Future<LearningUnit> _unitFuture;

  @override
  void initState() {
    super.initState();
    _unitFuture = _load();
  }

  Future<LearningUnit> _load() => widget.repository.getUnit(
    languageCode: widget.unit.languageCode,
    slug: widget.unit.slug,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Leçon')),
    body: SafeArea(
      child: FutureBuilder<LearningUnit>(
        future: _unitFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: HlangColors.blue));
          }
          if (snapshot.hasError) {
            return Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Iconsax.info_circle, color: HlangColors.amber, size: 30),
                const SizedBox(height: 12),
                const Text('Cette leçon est momentanément inaccessible.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: HlangColors.secondaryInk)),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => setState(() => _unitFuture = _load()),
                  child: const Text('Réessayer'),
                ),
              ]),
            ));
          }
          final unit = snapshot.data ?? widget.unit;
          return ListView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 30),
            children: [
              Text(unit.title, style: const TextStyle(
                fontSize: 27, height: 1.2, fontWeight: FontWeight.w800, color: HlangColors.ink,
              )),
              const SizedBox(height: 8),
              Text(unit.summary, style: const TextStyle(
                fontSize: 14, height: 1.5, color: HlangColors.secondaryInk,
              )),
              const SizedBox(height: 12),
              Wrap(spacing: 8, children: [
                _MetadataChip(label: _levelLabel(unit.level)),
                _MetadataChip(label: '${unit.estimatedMinutes} min'),
                _MetadataChip(label: 'Version ${unit.version}'),
              ]),
              const SizedBox(height: 22),
              if (unit.sections.isEmpty)
                const Text('Cette leçon ne contient pas encore de sections publiées.')
              else
                for (final section in unit.sections)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(section.title, style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800, color: HlangColors.ink,
                        )),
                        const SizedBox(height: 8),
                        SelectableText(section.body, style: const TextStyle(
                          fontSize: 15, height: 1.65, color: HlangColors.secondaryInk,
                        )),
                        for (final example in section.examples)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 9),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: HlangColors.blueTint,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: SelectableText(example, style: const TextStyle(
                              fontSize: 14, height: 1.5, color: HlangColors.blueDark,
                              fontWeight: FontWeight.w600,
                            )),
                          ),
                      ],
                    ),
                  ),
              const Text(
                'Cette ressource est une version publiée du portail Hlang. Signale toute erreur linguistique à l’équipe de validation.',
                style: TextStyle(fontSize: 11, height: 1.5, color: HlangColors.muted),
              ),
            ],
          );
        },
      ),
    ),
  );

  static String _levelLabel(String level) => switch (level) {
    'intermediate' => 'Intermédiaire',
    'advanced' => 'Avancé',
    _ => 'Débutant',
  };
}

class _LearningUnitTile extends StatelessWidget {
  const _LearningUnitTile({required this.unit, required this.onTap});
  final LearningUnit unit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: HlangColors.line),
        ),
        child: Row(children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: HlangColors.blueTint, borderRadius: BorderRadius.circular(14)),
            child: const Icon(Iconsax.book_1, color: HlangColors.blue, size: 21),
          ),
          const SizedBox(width: 13),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(unit.title, style: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w800, color: HlangColors.ink,
              )),
              const SizedBox(height: 3),
              Text(unit.summary, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, height: 1.4, color: HlangColors.secondaryInk)),
              const SizedBox(height: 6),
              Text('${unit.estimatedMinutes} min · ${unit.level}',
                style: const TextStyle(fontSize: 10, color: HlangColors.muted)),
            ],
          )),
          const Icon(Iconsax.arrow_right_3, color: HlangColors.muted, size: 17),
        ]),
      ),
    ),
  );
}

class _MetadataChip extends StatelessWidget {
  const _MetadataChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Chip(
    label: Text(label, style: const TextStyle(fontSize: 11, color: HlangColors.blueDark)),
    backgroundColor: HlangColors.blueTint,
    side: BorderSide.none,
    visualDensity: VisualDensity.compact,
  );
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: HlangColors.amberSoft,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Row(children: [
      const Icon(Iconsax.info_circle, color: HlangColors.amber, size: 19),
      const SizedBox(width: 9),
      Expanded(child: Text(message, style: const TextStyle(
        fontSize: 12, height: 1.4, color: HlangColors.secondaryInk,
      ))),
      TextButton(onPressed: onRetry, child: const Text('Réessayer')),
    ]),
  );
}
