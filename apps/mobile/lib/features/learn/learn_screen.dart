import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/theme/hlang_theme.dart';

class LearnScreen extends StatelessWidget {
  const LearnScreen({super.key});

  static const _lessons = [
    _LearningTopic('Alphabet & sons', 'Découvrir les lettres et apprendre à reconnaître les sons.', Iconsax.text, 'Leçon à préparer'),
    _LearningTopic('Orthographe', 'Comprendre les conventions pour écrire les mots.', Iconsax.edit_2, 'Référentiel à valider'),
    _LearningTopic('Grammaire', 'Découvrir comment les phrases sont construites.', Iconsax.book, 'Leçon à préparer'),
    _LearningTopic('Vocabulaire', 'Explorer les mots, les sens et les expressions.', Iconsax.category, 'Enrichi par la communauté'),
    _LearningTopic('Clavier Bariba', 'Accéder aux caractères nécessaires pour écrire.', Iconsax.keyboard, 'Configuration à définir'),
    _LearningTopic('Construire une phrase', 'Apprendre à exprimer une idée avec des exemples.', Iconsax.message_text, 'Exercices à préparer'),
  ];

  @override
  Widget build(BuildContext context) => SafeArea(child: CustomScrollView(slivers: [
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 30),
      sliver: SliverList.list(children: [
        const Text('Apprendre', style: TextStyle(fontSize: 31, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: HlangColors.ink)),
        const SizedBox(height: 6),
        const Text('Comprendre la langue, à son rythme.', style: TextStyle(fontSize: 14, color: HlangColors.secondaryInk)),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: HlangColors.ink, borderRadius: BorderRadius.circular(22)),
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('LE PORTAIL LINGUISTIQUE', style: TextStyle(fontSize: 10, letterSpacing: 1.2, fontWeight: FontWeight.w800, color: Color(0xFFB9C7E4))),
            SizedBox(height: 12),
            Text('La langue s’apprend aussi en la pratiquant.', style: TextStyle(fontSize: 24, height: 1.18, fontWeight: FontWeight.w800, color: Colors.white)),
            SizedBox(height: 8),
            Text('Des ressources pour celles et ceux qui parlent la langue et souhaitent mieux la lire, l’écrire et la transmettre.', style: TextStyle(fontSize: 13, height: 1.5, color: Color(0xFFC5CEE0))),
          ]),
        ),
        const SizedBox(height: 26),
        const Text('Ressources', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: HlangColors.ink)),
        const SizedBox(height: 13),
        for (final topic in _lessons)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _TopicTile(topic: topic),
          ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: HlangColors.amberSoft, borderRadius: BorderRadius.circular(18)),
          child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Iconsax.info_circle, color: HlangColors.amber, size: 20),
            SizedBox(width: 10),
            Expanded(child: Text('Les règles et l’alphabet devront être documentés et validés par des locuteurs et spécialistes. Hlang ne présume pas encore de l’orthographe de référence.', style: TextStyle(fontSize: 12, height: 1.45, color: Color(0xFF765321)))),
          ]),
        ),
      ]),
    ),
  ]));

}

class _LearningTopic {
  const _LearningTopic(this.title, this.description, this.icon, this.status);
  final String title;
  final String description;
  final IconData icon;
  final String status;
}

class _TopicTile extends StatelessWidget {
  const _TopicTile({required this.topic});
  final _LearningTopic topic;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: HlangColors.line)),
    child: Row(children: [
      Container(width: 44, height: 44, decoration: BoxDecoration(color: HlangColors.blueTint, borderRadius: BorderRadius.circular(14)), child: Icon(topic.icon, color: HlangColors.blue, size: 21)),
      const SizedBox(width: 13),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(topic.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: HlangColors.ink)),
        const SizedBox(height: 3),
        Text(topic.description, style: const TextStyle(fontSize: 11, height: 1.4, color: HlangColors.secondaryInk)),
        const SizedBox(height: 6),
        Text(topic.status, style: const TextStyle(fontSize: 10, color: HlangColors.muted)),
      ])),
      const Icon(Iconsax.arrow_right_3, color: HlangColors.muted, size: 17),
    ]),
  );
}
