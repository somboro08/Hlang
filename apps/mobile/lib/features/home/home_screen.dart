import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/theme/hlang_theme.dart';
import '../explore/word_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({required this.onSearch, required this.onExplore, required this.onContribute, super.key});
  final ValueChanged<String> onSearch;
  final VoidCallback onExplore;
  final VoidCallback onContribute;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
            sliver: SliverList.list(children: [
              Row(children: [
                Container(width: 42, height: 42, decoration: BoxDecoration(color: HlangColors.blue, borderRadius: BorderRadius.circular(14)), child: const Center(child: Text('H', style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w800)))),
                const SizedBox(width: 10),
                const Text('hlang', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: HlangColors.ink)),
                const Spacer(),
                IconButton(onPressed: () {}, style: IconButton.styleFrom(backgroundColor: const Color(0xFFF5F7FB)), icon: const Icon(Iconsax.notification, color: HlangColors.ink, size: 20)),
                const SizedBox(width: 4),
                const CircleAvatar(radius: 20, backgroundColor: HlangColors.blueSoft, child: const Icon(Iconsax.user, color: HlangColors.blue, size: 19)),
              ]),
              const SizedBox(height: 30),
              const Text('Une langue,\nune richesse à découvrir.', style: TextStyle(fontSize: 33, height: 1.13, fontWeight: FontWeight.w800, letterSpacing: -1.1, color: HlangColors.ink)),
              const SizedBox(height: 10),
              const Text('Explore les mots, les histoires et les voix qui font vivre les langues.', style: TextStyle(fontSize: 15, height: 1.5, color: HlangColors.secondaryInk)),
              const SizedBox(height: 22),
              TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: widget.onSearch,
                decoration: InputDecoration(
                  hintText: 'Un mot, une expression, une idée…',
                  prefixIcon: const Icon(Iconsax.search_normal_1, color: HlangColors.blue),
                  suffixIcon: IconButton(onPressed: () => widget.onSearch(_searchController.text), icon: const Icon(Iconsax.arrow_right_3, color: HlangColors.blue)),
                ),
              ),
              const SizedBox(height: 22),
              Row(children: [
                Expanded(child: _ActionCard(icon: Iconsax.discover, title: 'Découvrir', subtitle: 'Explorer la langue', color: HlangColors.blue, onTap: widget.onExplore)),
                const SizedBox(width: 12),
                Expanded(child: _ActionCard(icon: Iconsax.add_square, title: 'Contribuer', subtitle: 'Enrichir le corpus', color: HlangColors.ink, onTap: widget.onContribute)),
              ]),
              const SizedBox(height: 30),
              _SectionHeading(title: 'Explorer par univers', action: 'Tout voir', onTap: widget.onExplore),
              const SizedBox(height: 14),
              SizedBox(height: 145, child: ListView(scrollDirection: Axis.horizontal, children: const [
                _CategoryCard(title: 'Le vivant', subtitle: 'Animaux & plantes', icon: Iconsax.tree, tint: Color(0xFFEAF5EF), iconColor: Color(0xFF27815F)),
                SizedBox(width: 12),
                _CategoryCard(title: 'Le quotidien', subtitle: 'Objets & aliments', icon: Iconsax.home_2, tint: Color(0xFFFFF3E7), iconColor: Color(0xFFB77935)),
                SizedBox(width: 12),
                _CategoryCard(title: 'Les idées', subtitle: 'Sciences & savoirs', icon: Iconsax.lamp_on, tint: Color(0xFFEEF0FF), iconColor: Color(0xFF5C65BD)),
                SizedBox(width: 12),
                _CategoryCard(title: 'La mémoire', subtitle: 'Expressions & récits', icon: Iconsax.book_1, tint: Color(0xFFFCEEF2), iconColor: Color(0xFFB85A78)),
              ])),
              const SizedBox(height: 30),
              _SectionHeading(title: 'À découvrir', action: 'Explorer', onTap: widget.onExplore),
              const SizedBox(height: 14),
              _DiscoveryCard(title: 'Les mots du monde agricole', description: 'Découvre comment les langues nomment la terre, les récoltes et les gestes du quotidien.', tag: 'COLLECTION', icon: Iconsax.sun_1, onTap: widget.onExplore),
              const SizedBox(height: 14),
              _WordOfTheDay(onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WordDetailScreen(word: 'Récolte')))),
              const SizedBox(height: 26),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: HlangColors.blueTint, borderRadius: BorderRadius.circular(22)),
                child: Row(children: [
                  const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Chaque contribution compte.', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: HlangColors.ink)),
                    SizedBox(height: 6),
                    Text('Aide à transmettre les mots et les savoirs de ta langue.', style: TextStyle(fontSize: 13, height: 1.45, color: HlangColors.secondaryInk)),
                  ])),
                  const SizedBox(width: 12),
                  Container(width: 48, height: 48, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)), child: const Icon(Iconsax.heart, color: HlangColors.blue, size: 24)),
                ]),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.icon, required this.title, required this.subtitle, required this.color, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: Colors.white, size: 23),
        const SizedBox(height: 18),
        Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 3),
        Text(subtitle, style: TextStyle(color: Colors.white.withValues(alpha: 0.76), fontSize: 11)),
      ])),
    ),
  );
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.title, required this.subtitle, required this.icon, required this.tint, required this.iconColor});
  final String title;
  final String subtitle;
  final IconData icon;
  final Color tint;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => Container(
    width: 154,
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(20)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: iconColor, size: 25),
      const Spacer(),
      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: HlangColors.ink)),
      const SizedBox(height: 3),
      Text(subtitle, style: const TextStyle(fontSize: 11, color: HlangColors.secondaryInk)),
    ]),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.action, required this.onTap});
  final String title;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: HlangColors.ink))),
    TextButton(onPressed: onTap, child: Text(action, style: const TextStyle(color: HlangColors.blue, fontWeight: FontWeight.w700))),
  ]);
}

class _DiscoveryCard extends StatelessWidget {
  const _DiscoveryCard({required this.title, required this.description, required this.tag, required this.icon, required this.onTap});
  final String title;
  final String description;
  final String tag;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: HlangColors.line)),
        child: Row(children: [
          Container(width: 54, height: 62, decoration: BoxDecoration(color: HlangColors.blueSoft, borderRadius: BorderRadius.circular(16)), child: Icon(icon, color: HlangColors.blue, size: 27)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tag, style: const TextStyle(fontSize: 9, letterSpacing: 1.1, fontWeight: FontWeight.w800, color: HlangColors.blue)),
            const SizedBox(height: 5),
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: HlangColors.ink)),
            const SizedBox(height: 4),
            Text(description, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, height: 1.4, color: HlangColors.secondaryInk)),
          ])),
          const Icon(Iconsax.arrow_right_3, color: HlangColors.muted, size: 18),
        ]),
      ),
    ),
  );
}

class _WordOfTheDay extends StatelessWidget {
  const _WordOfTheDay({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: HlangColors.ink,
    borderRadius: BorderRadius.circular(22),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Padding(padding: const EdgeInsets.all(19), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('MOT À EXPLORER', style: TextStyle(color: Color(0xFFB9C7E4), fontSize: 10, letterSpacing: 1.3, fontWeight: FontWeight.w800)),
          const Spacer(),
          Icon(Iconsax.arrow_right_3, color: Colors.white.withValues(alpha: 0.8), size: 19),
        ]),
        const SizedBox(height: 14),
        const Text('Récolte', style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
        const SizedBox(height: 5),
        const Text('Un mot à découvrir à travers ses sens, ses usages et les voix de la communauté.', style: TextStyle(color: Color(0xFFC5CEE0), fontSize: 13, height: 1.45)),
      ])),
    ),
  );
}
