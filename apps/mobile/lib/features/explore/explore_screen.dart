import 'dart:async';

import 'package:continuum_drafts/continuum_drafts.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../core/api/corpus_api.dart';
import '../../core/api/corpus_repository.dart';
import '../../core/theme/hlang_theme.dart';
import '../../core/auth/auth_session_controller.dart';
import 'word_detail_screen.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({
    this.initialQuery = '',
    required this.draft,
    required this.autosaveController,
    required this.authSession,
    super.key,
  });

  final DraftSession draft;
  final DraftAutosaveController autosaveController;
  final AuthSessionController authSession;
  final String initialQuery;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  static const _types = <String, String>{
    'Tout': '',
    'Mots': 'lexical_entry',
    'Expressions': 'idiom',
    'Phrases': 'phrase',
    'Proverbes': 'proverb',
    'Chants': 'song',
    'Textes': 'passage',
  };

  late final TextEditingController _controller;
  late final CorpusRepository _repository;
  late Future<CorpusPageLoadResult> _itemsFuture;
  late Future<List<CorpusLanguage>> _languagesFuture;
  late Future<List<CorpusCategory>> _categoriesFuture;
  late String _selectedLanguageCode;
  String? _selectedCategoryId;
  String _selectedType = '';
  String? _nextCursor;
  bool _hasMore = false;
  bool _loadingMore = false;
  int _queryGeneration = 0;
  final List<CorpusItem> _additionalItems = [];
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    final values = widget.draft.values;
    _selectedLanguageCode = values['languageCode'] as String? ?? 'bba';
    _selectedCategoryId = values['categoryId'] as String?;
    _selectedType = values['itemType'] as String? ?? '';
    if (!_types.values.contains(_selectedType)) _selectedType = '';
    _controller = TextEditingController(
      text: values['searchQuery'] as String? ?? widget.initialQuery,
    );
    _repository = CorpusRepository(api: CorpusApi());
    _languagesFuture = _repository.listLanguages();
    _categoriesFuture = _repository.listCategories(languageCode: _selectedLanguageCode);
    _itemsFuture = _loadItems();
  }

  Future<void> _persistExploreField(String field, String value) async {
    try {
      await widget.draft.updateField(field, value);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('État de navigation non sauvegardé : $error')),
      );
    }
  }

  Future<CorpusPageLoadResult> _loadItems() async {
    final generation = ++_queryGeneration;
    final result = await _repository.listItemsPage(
      languageCode: _selectedLanguageCode,
      query: _controller.text,
      categoryId: _selectedCategoryId,
      type: _selectedType,
      limit: 30,
    );
    if (mounted && generation == _queryGeneration) {
      _nextCursor = result.page.nextCursor;
      _hasMore = result.page.hasMore;
    }
    return result;
  }

  void _refreshItems() {
    _additionalItems.clear();
    _nextCursor = null;
    _hasMore = false;
    _loadingMore = false;
    setState(() => _itemsFuture = _loadItems());
  }

  Future<void> _loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null || !_hasMore || _loadingMore) return;
    final generation = _queryGeneration;
    setState(() => _loadingMore = true);
    try {
      final result = await _repository.listItemsPage(
        languageCode: _selectedLanguageCode,
        query: _controller.text,
        categoryId: _selectedCategoryId,
        type: _selectedType,
        cursor: cursor,
        limit: 30,
      );
      if (!mounted || generation != _queryGeneration) return;
      setState(() {
        _additionalItems.addAll(result.page.items);
        _nextCursor = result.page.nextCursor;
        _hasMore = result.page.hasMore;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossible de charger la suite : $error')),
      );
    } finally {
      if (mounted && generation == _queryGeneration) {
        setState(() => _loadingMore = false);
      }
    }
  }

  void _scheduleSearch(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      unawaited(_persistExploreField('searchQuery', value));
      _refreshItems();
    });
  }

  void _retry() {
    _categoriesFuture = _repository.listCategories(languageCode: _selectedLanguageCode);
    _refreshItems();
  }

  @override
  void didUpdateWidget(covariant ExploreScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialQuery != widget.initialQuery) {
      _controller.text = widget.initialQuery;
      _scheduleSearch(widget.initialQuery);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _controller.dispose();
    _repository.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FutureBuilder<CorpusPageLoadResult>(
        future: _itemsFuture,
        builder: (context, snapshot) {
          final loadResult = snapshot.data;
          final items = <CorpusItem>[
            ...?loadResult?.page.items,
            ..._additionalItems,
          ];

          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
                sliver: SliverList.list(
                  children: [
                    const Text(
                      'Explorer',
                      style: TextStyle(
                        fontSize: 31,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        color: HlangColors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Cherche un mot ou laisse-toi guider.',
                      style: TextStyle(fontSize: 14, color: HlangColors.secondaryInk),
                    ),
                    const SizedBox(height: 20),
                    FutureBuilder<List<CorpusLanguage>>(
                      future: _languagesFuture,
                      builder: (context, languageSnapshot) {
                        final languages = languageSnapshot.data ?? const <CorpusLanguage>[];
                        if (languageSnapshot.hasError || languages.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        final selected = languages.any((language) => language.code == _selectedLanguageCode)
                            ? _selectedLanguageCode
                            : languages.first.code;
                        if (selected != _selectedLanguageCode) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (!mounted || _selectedLanguageCode == selected) return;
                            setState(() {
                              _selectedLanguageCode = selected;
                              _selectedCategoryId = null;
                              _categoriesFuture = _repository.listCategories(languageCode: selected);
                            });
                            _refreshItems();
                            unawaited(_persistExploreField('languageCode', selected));
                          });
                        }
                        return DropdownButtonFormField<String>(
                          value: selected,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Langue du corpus',
                            prefixIcon: Icon(Iconsax.translate, color: HlangColors.blue),
                          ),
                          items: languages.map((language) => DropdownMenuItem<String>(
                            value: language.code,
                            child: Text(language.displayName, overflow: TextOverflow.ellipsis),
                          )).toList(growable: false),
                          onChanged: (code) {
                            if (code == null || code == _selectedLanguageCode) return;
                            setState(() {
                              _selectedLanguageCode = code;
                              _selectedCategoryId = null;
                              _categoriesFuture = _repository.listCategories(languageCode: code);
                            });
                            _refreshItems();
                            unawaited(_persistExploreField('languageCode', code));
                            unawaited(_persistExploreField('categoryId', ''));
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _controller,
                      onChanged: _scheduleSearch,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) {
                        _searchDebounce?.cancel();
                        _refreshItems();
                      },
                      decoration: InputDecoration(
                        hintText: 'Rechercher un mot, un sens…',
                        prefixIcon: const Icon(Iconsax.search_normal_1, color: HlangColors.blue),
                        suffixIcon: IconButton(
                          onPressed: () {
                            _controller.clear();
                            _searchDebounce?.cancel();
                            unawaited(_persistExploreField('searchQuery', ''));
                            _refreshItems();
                          },
                          icon: const Icon(Iconsax.close_circle, color: HlangColors.muted),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      value: _selectedType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Type de contenu',
                        prefixIcon: Icon(Iconsax.category, color: HlangColors.blue),
                      ),
                      items: _types.entries.map((entry) => DropdownMenuItem<String>(
                        value: entry.value,
                        child: Text(entry.key),
                      )).toList(growable: false),
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() => _selectedType = value);
                        unawaited(_persistExploreField('itemType', value));
                        _refreshItems();
                      },
                    ),
                    const SizedBox(height: 16),
                    FutureBuilder<List<CorpusCategory>>(
                      future: _categoriesFuture,
                      builder: (context, categorySnapshot) {
                        final categories = categorySnapshot.data ?? const <CorpusCategory>[];
                        if (categories.isEmpty && !categorySnapshot.hasError) {
                          return const SizedBox.shrink();
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Catégories', style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700,
                              color: HlangColors.secondaryInk,
                            )),
                            const SizedBox(height: 8),
                            if (categorySnapshot.hasError)
                              const Text('Catégories momentanément indisponibles.',
                                style: TextStyle(fontSize: 12, color: HlangColors.muted))
                            else
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ChoiceChip(
                                    label: const Text('Tout'),
                                    selected: _selectedCategoryId == null,
                                    onSelected: (_) {
                                      setState(() => _selectedCategoryId = null);
                                      unawaited(_persistExploreField('categoryId', ''));
                                      _refreshItems();
                                    },
                                  ),
                                  for (final category in categories)
                                    ChoiceChip(
                                      label: Text(category.label),
                                      selected: _selectedCategoryId == category.id,
                                      onSelected: (_) {
                                        setState(() => _selectedCategoryId = category.id);
                                        unawaited(_persistExploreField('categoryId', category.id));
                                        _refreshItems();
                                      },
                                    ),
                                ],
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 22),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 56),
                        child: Center(child: CircularProgressIndicator(color: HlangColors.blue)),
                      )
                    else if (snapshot.hasError)
                      _ApiState(
                        icon: Iconsax.info_circle,
                        title: 'Corpus indisponible',
                        message: 'Impossible de charger les entrées depuis le serveur. Vérifie ta connexion puis réessaie.',
                        actionLabel: 'Réessayer',
                        onAction: _retry,
                      )
                    else ...[
                      if (loadResult?.isFromCache == true) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: HlangColors.blueTint,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Row(
                            children: [
                              Icon(Iconsax.info_circle, color: HlangColors.blue, size: 18),
                              SizedBox(width: 9),
                              Expanded(child: Text(
                                'Mode hors ligne : affichage de la dernière version du corpus synchronisée.',
                                style: TextStyle(fontSize: 11, color: HlangColors.secondaryInk),
                              )),
                            ],
                          ),
                        ),
                      ],
                      Row(
                        children: [
                          Text('${items.length} entrées',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: HlangColors.secondaryInk)),
                          const Spacer(),
                          const Icon(Iconsax.sort, size: 16, color: HlangColors.muted),
                          const SizedBox(width: 5),
                          const Text('Récentes', style: TextStyle(fontSize: 12, color: HlangColors.muted)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (items.isEmpty)
                        const _ApiState(
                          icon: Iconsax.search_status,
                          title: 'Aucune entrée pour le moment',
                          message: 'Le corpus ne contient pas encore d’entrée publique correspondant à ces filtres. Les contributions validées apparaîtront ici.',
                        )
                      else
                        for (final item in items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _WordRow(
                              item: item,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => WordDetailScreen(word: item.text, itemId: item.id, authSession: widget.authSession),
                                ),
                              ),
                            ),
                          ),
                      if (_hasMore) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _loadingMore ? null : _loadMore,
                            icon: _loadingMore
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Iconsax.arrow_down_2),
                            label: Text(_loadingMore ? 'Chargement…' : 'Charger plus'),
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(color: HlangColors.blueTint, borderRadius: BorderRadius.circular(20)),
                      child: const Row(
                        children: [
                          Icon(Iconsax.info_circle, color: HlangColors.blue, size: 21),
                          SizedBox(width: 12),
                          Expanded(child: Text(
                            'Les entrées affichées proviennent du corpus public Hlang. Les propositions non validées ne sont pas présentées comme des traductions établies.',
                            style: TextStyle(fontSize: 12, height: 1.45, color: HlangColors.secondaryInk),
                          )),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ApiState extends StatelessWidget {
  const _ApiState({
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
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFFF7F9FC),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            Icon(icon, color: HlangColors.muted, size: 30),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: HlangColors.ink,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                height: 1.45,
                color: HlangColors.secondaryInk,
              ),
            ),
            if (onAction != null) ...[
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: onAction,
                child: Text(actionLabel ?? 'Réessayer'),
              ),
            ],
          ],
        ),
      );
}

class _WordRow extends StatelessWidget {
  const _WordRow({required this.item, required this.onTap});

  final CorpusItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: HlangColors.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: HlangColors.blueTint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Iconsax.translate,
                    color: HlangColors.blue,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.text,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: HlangColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.categoryLabel ?? 'Sans catégorie',
                        style: const TextStyle(
                          fontSize: 12,
                          color: HlangColors.secondaryInk,
                        ),
                      ),
                    ],
                  ),
                ),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Icon(
                      Iconsax.arrow_right_3,
                      color: HlangColors.muted,
                      size: 17,
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Corpus',
                      style: TextStyle(
                        fontSize: 9,
                        color: HlangColors.muted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}
