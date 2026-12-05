import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/theme/hlang_theme.dart';
import 'word_detail_screen.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({this.initialQuery = '', super.key});
  final String initialQuery;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  late final TextEditingController _controller;
  String _selectedFilter = 'Tout';

  static const _words = [
    _LexicalPreview('Récolte', 'Agriculture', 'Fiche à enrichir'),
    _LexicalPreview('Arbre', 'Nature', 'Plusieurs sens possibles'),
    _LexicalPreview('Marché', 'Vie quotidienne', 'Fiche à enrichir'),
    _LexicalPreview('Courage', 'Expressions', 'Contexte recherché'),
    _LexicalPreview('Eau', 'Nature', 'Fiche à enrichir'),
    _LexicalPreview('Transmission', 'Savoirs', 'Concept à documenter'),
  ];

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery);
  }

  @override
  void didUpdateWidget(covariant ExploreScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialQuery != widget.initialQuery) _controller.text = widget.initialQuery;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _controller.text.trim().toLowerCase();
    final filtered = _words.where((item) {
      final matchesQuery = query.isEmpty || item.word.toLowerCase().contains(query) || item.category.toLowerCase().contains(query);
      final matchesFilter = _selectedFilter == 'Tout' || item.category == _selectedFilter;
      return matchesQuery && matchesFilter;
    }).toList();

    return SafeArea(child: CustomScrollView(slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
        sliver: SliverList.list(children: [
          const Text('Explorer', style: TextStyle(fontSize: 31, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: HlangColors.ink)),
          const SizedBox(height: 6),
          const Text('Cherche un mot ou laisse-toi guider.', style: TextStyle(fontSize: 14, color: HlangColors.secondaryInk)),
          const SizedBox(height: 20),
          TextField(
            controller: _controller,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Rechercher un mot, un sens…',
              prefixIcon: const Icon(Iconsax.search_normal_1, color: HlangColors.blue),
              suffixIcon: IconButton(onPressed: () { _controller.clear(); setState(() {}); }, icon: const Icon(Iconsax.close_circle, color: HlangColors.muted)),
            ),
          ),
          const SizedBox(height: 18),
          Wrap(spacing: 8, children: [
            for (final filter in ['Tout', 'Agriculture', 'Nature', 'Vie quotidienne', 'Expressions', 'Savoirs'])
              ChoiceChip(
                label: Text(filter),
                selected: _selectedFilter == filter,
                onSelected: (_) => setState(() => _selectedFilter = filter),
                selectedColor: HlangColors.blueSoft,
                backgroundColor: const Color(0xFFF6F8FC),
                side: BorderSide(color: _selectedFilter == filter ? HlangColors.blue.withValues(alpha: 0.2) : HlangColors.line),
                labelStyle: TextStyle(color: _selectedFilter == filter ? HlangColors.blue : HlangColors.secondaryInk, fontWeight: FontWeight.w700, fontSize: 12),
              ),
          ]),
          const SizedBox(height: 22),
          Row(children: [
            Text('${filtered.length} entrées', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: HlangColors.secondaryInk)),
            const Spacer(),
            const Icon(Iconsax.sort, size: 16, color: HlangColors.muted),
            const SizedBox(width: 5),
            const Text('Récentes', style: TextStyle(fontSize: 12, color: HlangColors.muted)),
          ]),
          const SizedBox(height: 10),
          if (filtered.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(color: const Color(0xFFF7F9FC), borderRadius: BorderRadius.circular(18)),
              child: const Column(children: [
                Icon(Iconsax.search_status, color: HlangColors.muted, size: 30),
                SizedBox(height: 10),
                Text('Aucun résultat pour le moment', style: TextStyle(fontWeight: FontWeight.w700, color: HlangColors.ink)),
                SizedBox(height: 5),
                Text('Essaie un autre mot ou une autre catégorie.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: HlangColors.secondaryInk)),
              ]),
            )
          else
            for (final item in filtered)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _WordRow(item: item, onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WordDetailScreen(word: item.word)))),
              ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: HlangColors.blueTint, borderRadius: BorderRadius.circular(20)),
            child: const Row(children: [
              Icon(Iconsax.info_circle, color: HlangColors.blue, size: 21),
              SizedBox(width: 12),
              Expanded(child: Text('Les entrées affichées ici sont des exemples d’interface. Les traductions seront alimentées par le corpus validé.', style: TextStyle(fontSize: 12, height: 1.45, color: HlangColors.secondaryInk))),
            ]),
          ),
        ]),
      ),
    ]));
  }
}

class _LexicalPreview {
  const _LexicalPreview(this.word, this.category, this.status);
  final String word;
  final String category;
  final String status;
}

class _WordRow extends StatelessWidget {
  const _WordRow({required this.item, required this.onTap});
  final _LexicalPreview item;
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
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: HlangColors.line)),
        child: Row(children: [
          Container(width: 42, height: 42, decoration: BoxDecoration(color: HlangColors.blueTint, borderRadius: BorderRadius.circular(14)), child: const Icon(Iconsax.translate, color: HlangColors.blue, size: 20)),
          const SizedBox(width: 13),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.word, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: HlangColors.ink)),
            const SizedBox(height: 3),
            Text(item.category, style: const TextStyle(fontSize: 12, color: HlangColors.secondaryInk)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Icon(Iconsax.arrow_right_3, color: HlangColors.muted, size: 17),
            const SizedBox(height: 5),
            Text(item.status, style: const TextStyle(fontSize: 9, color: HlangColors.muted)),
          ]),
        ]),
      ),
    ),
  );
}
