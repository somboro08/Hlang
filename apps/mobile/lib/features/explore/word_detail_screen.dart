import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/language/language_workspace.dart';
import '../../core/theme/hlang_theme.dart';

class WordDetailScreen extends StatelessWidget {
  const WordDetailScreen({required this.word, super.key});
  final String word;

  @override
  Widget build(BuildContext context) {
    const workspace = LanguageWorkspace.initial;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Iconsax.arrow_left_2)),
        title: const Text('Fiche lexicale', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        actions: [IconButton(onPressed: () {}, icon: const Icon(Iconsax.bookmark))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(22, 10, 22, 32), children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: HlangColors.blueTint, borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${workspace.source.name.toUpperCase()} · ENTRÉE LEXICALE', style: const TextStyle(fontSize: 10, letterSpacing: 1.1, fontWeight: FontWeight.w800, color: HlangColors.blue)),
            const SizedBox(height: 12),
            Text(word, style: const TextStyle(fontSize: 34, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: HlangColors.ink)),
            const SizedBox(height: 8),
            const Text('Une entrée à explorer dans ses différents sens et contextes.', style: TextStyle(fontSize: 14, height: 1.5, color: HlangColors.secondaryInk)),
          ]),
        ),
        const SizedBox(height: 24),
        _DetailSection(title: 'Traductions en ${workspace.target.name}', icon: Iconsax.translate, child: const _EmptyState(text: 'Aucune traduction validée pour cette entrée. La communauté peut proposer une ou plusieurs formes selon le sens et le dialecte.')),
        const SizedBox(height: 18),
        const _DetailSection(title: 'Significations', icon: Iconsax.hierarchy_square_3, child: _EmptyState(text: 'Les différents sens seront documentés séparément pour éviter les traductions hors contexte.')),
        const SizedBox(height: 18),
        const _DetailSection(title: 'Exemples d’utilisation', icon: Iconsax.message_text, child: _EmptyState(text: 'Les exemples dans les deux langues apparaîtront ici avec leur contexte et leur provenance.')),
        const SizedBox(height: 18),
        const _DetailSection(title: 'Prononciations', icon: Iconsax.volume_high, child: _EmptyState(text: 'Les enregistrements audio des locuteurs seront consultables ici.')),
        const SizedBox(height: 22),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Iconsax.arrow_left_2),
          label: const Text('Revenir à l’exploration'),
          style: OutlinedButton.styleFrom(foregroundColor: HlangColors.blue, side: const BorderSide(color: HlangColors.blue), minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        ),
      ]),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.title, required this.icon, required this.child});
  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Row(children: [
      Icon(icon, color: HlangColors.blue, size: 19),
      const SizedBox(width: 9),
      Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: HlangColors.ink)),
    ]),
    const SizedBox(height: 11),
    child,
  ]);
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: const Color(0xFFF7F9FC), borderRadius: BorderRadius.circular(16)),
    child: Text(text, style: const TextStyle(fontSize: 13, height: 1.5, color: HlangColors.secondaryInk)),
  );
}
