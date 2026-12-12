import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../core/api/corpus_api.dart';
import '../../core/api/corpus_repository.dart';
import '../../core/language/language_workspace.dart';
import '../../core/theme/hlang_theme.dart';

class WordDetailScreen extends StatefulWidget {
  const WordDetailScreen({required this.word, this.itemId, super.key});

  final String word;
  final String? itemId;

  @override
  State<WordDetailScreen> createState() => _WordDetailScreenState();
}

class _WordDetailScreenState extends State<WordDetailScreen> {
  late final CorpusRepository _repository;
  late Future<CorpusItemDetail?> _detailFuture;

  @override
  void initState() {
    super.initState();
    _repository = CorpusRepository(api: CorpusApi());
    _detailFuture = _loadDetail();
  }

  Future<CorpusItemDetail?> _loadDetail() {
    final id = widget.itemId;
    if (id == null) return Future.value(null);
    return _repository.getItem(id);
  }

  @override
  void didUpdateWidget(covariant WordDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemId != widget.itemId) {
      _detailFuture = _loadDetail();
    }
  }

  @override
  void dispose() {
    _repository.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const workspace = LanguageWorkspace.initial;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Iconsax.arrow_left_2),
        ),
        title: const Text(
          'Fiche lexicale',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(Iconsax.bookmark),
          ),
        ],
      ),
      body: FutureBuilder<CorpusItemDetail?>(
        future: _detailFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: HlangColors.blue),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Iconsax.info_circle,
                      color: HlangColors.muted,
                      size: 30,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Fiche indisponible',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: HlangColors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Impossible de charger les détails de cette entrée. Vérifie ta connexion puis réessaie.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: HlangColors.secondaryInk,
                      ),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton(
                      onPressed: () => setState(
                        () => _detailFuture = _loadDetail(),
                      ),
                      child: const Text('Réessayer'),
                    ),
                  ],
                ),
              ),
            );
          }

          final detail = snapshot.data;
          final title = detail?.item.text ?? widget.word;
          return ListView(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 32),
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: HlangColors.blueTint,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${(detail?.item.languageCode ?? workspace.source.code).toUpperCase()} · ENTRÉE LEXICALE',
                      style: const TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w800,
                        color: HlangColors.blue,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 34,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        color: HlangColors.ink,
                      ),
                    ),
                    if (detail?.item.categoryLabel != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        detail!.item.categoryLabel!,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: HlangColors.blue,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      detail?.item.description ??
                          'Une entrée à explorer dans ses différents sens et contextes.',
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: HlangColors.secondaryInk,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _DetailSection(
                title: 'Traductions en ${workspace.target.name}',
                icon: Iconsax.translate,
                child: detail == null || detail.translations.isEmpty
                    ? const _EmptyState(
                        text:
                            'Aucune traduction validée pour cette entrée. La communauté peut proposer plusieurs formes selon le sens et le dialecte.',
                      )
                    : Column(
                        children: [
                          for (final translation in detail.translations)
                            _DataTile(
                              title: translation.text,
                              subtitle:
                                  '${translation.languageCode.toUpperCase()} · ${translation.status}',
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 18),
              _DetailSection(
                title: 'Significations',
                icon: Iconsax.hierarchy_square_3,
                child: detail == null || detail.senses.isEmpty
                    ? const _EmptyState(
                        text:
                            'Les différents sens seront documentés séparément pour éviter les traductions hors contexte.',
                      )
                    : Column(
                        children: [
                          for (final sense in detail.senses)
                            _DataTile(
                              title: sense.definition,
                              subtitle: [
                                if (sense.partOfSpeech != null)
                                  sense.partOfSpeech!,
                                if (sense.usageNote != null) sense.usageNote!,
                              ].join(' · '),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 18),
              _DetailSection(
                title: 'Relations linguistiques',
                icon: Iconsax.hierarchy_square_3,
                child: detail == null || detail.relations.isEmpty
                    ? const _EmptyState(
                        text: 'Les liens entre synonymes, antonymes, formes dérivées et expressions associées apparaîtront ici lorsqu’ils auront été documentés.',
                      )
                    : Column(
                        children: [
                          for (final relation in detail.relations)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(15),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => WordDetailScreen(
                                      word: relation.relatedText,
                                      itemId: relation.relatedItemId,
                                    ),
                                  ),
                                ),
                                child: _DataTile(
                                  title: relation.relatedText,
                                  subtitle: [
                                    _relationLabel(relation),
                                    relation.relatedLanguageCode.toUpperCase(),
                                    if (relation.note != null && relation.note!.isNotEmpty)
                                      relation.note!,
                                  ].join(' · '),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 18),
              _DetailSection(
                title: 'Variantes',
                icon: Iconsax.translate,
                child: detail == null || detail.variants.isEmpty
                    ? const _EmptyState(
                        text: 'Les variantes orthographiques, régionales et de prononciation validées seront affichées ici.',
                      )
                    : Column(
                        children: [
                          for (final variant in detail.variants)
                            _DataTile(
                              title: variant.form,
                              subtitle: [
                                _variantKindLabel(variant.variantKind),
                                if (variant.note != null && variant.note!.isNotEmpty)
                                  variant.note!,
                              ].join(' · '),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 18),
              _DetailSection(
                title: 'Exemples d’utilisation',
                icon: Iconsax.message_text,
                child: detail == null || detail.examples.isEmpty
                    ? const _EmptyState(
                        text:
                            'Les exemples dans les différentes langues apparaîtront ici avec leur contexte et leur provenance.',
                      )
                    : Column(
                        children: [
                          for (final example in detail.examples)
                            _DataTile(
                              title: [
                                if (example.sourceText != null)
                                  example.sourceText!,
                                if (example.targetText != null)
                                  example.targetText!,
                              ].join('\n'),
                              subtitle: example.context ?? '',
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 18),
              const _DetailSection(
                title: 'Prononciations',
                icon: Iconsax.volume_high,
                child: _EmptyState(
                  text:
                      'Les enregistrements audio des locuteurs seront consultables ici après leur validation communautaire.',
                ),
              ),
              const SizedBox(height: 22),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Iconsax.arrow_left_2),
                label: const Text('Revenir à l’exploration'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: HlangColors.blue,
                  side: const BorderSide(color: HlangColors.blue),
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

String _relationLabel(CorpusRelation relation) {
  return switch (relation.relationKind) {
    'synonym_of' => 'Synonyme',
    'antonym_of' => 'Contraire',
    'part_of' => relation.direction == 'outgoing' ? 'Fait partie de' : 'Contient',
    'derived_from' => relation.direction == 'outgoing' ? 'Dérivé de' : 'A donné naissance à',
    'refers_to' => 'Fait référence à',
    'used_in' => relation.direction == 'outgoing' ? 'Utilisé dans' : 'Utilise',
    'variant_of' => relation.direction == 'outgoing' ? 'Variante de' : 'A pour variante',
    _ => 'Associé à',
  };
}

String _variantKindLabel(String kind) {
  return switch (kind) {
    'spelling' => 'Variante orthographique',
    'pronunciation' => 'Variante de prononciation',
    'regional' => 'Variante régionale',
    'historical' => 'Forme historique',
    _ => 'Autre variante',
  };
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: HlangColors.blue, size: 19),
              const SizedBox(width: 9),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: HlangColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          child,
        ],
      );
}

class _DataTile extends StatelessWidget {
  const _DataTile({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: HlangColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                height: 1.45,
                fontWeight: FontWeight.w700,
                color: HlangColors.ink,
              ),
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.4,
                  color: HlangColors.secondaryInk,
                ),
              ),
            ],
          ],
        ),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFF7F9FC),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 13,
            height: 1.5,
            color: HlangColors.secondaryInk,
          ),
        ),
      );
}
