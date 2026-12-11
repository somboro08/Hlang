import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:continuum_drafts/continuum_drafts.dart';
import '../contribute/contribution_screen.dart';
import '../explore/explore_screen.dart';
import '../home/home_screen.dart';
import '../learn/learn_screen.dart';

class HlangShell extends StatefulWidget {
  const HlangShell({required this.contributionDraft, required this.exploreDraft, required this.autosaveController, super.key});
  final DraftSession contributionDraft;\n  final DraftSession exploreDraft;
  final DraftAutosaveController autosaveController;

  @override
  State<HlangShell> createState() => _HlangShellState();
}

class _HlangShellState extends State<HlangShell> {
  int _selectedIndex = 0;
  bool _exploreInitialized = false;
  String _searchQuery = '';

  void _openExplore([String query = '']) {
    setState(() {
      _searchQuery = query;
      _selectedIndex = 1;
      _exploreInitialized = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        onSearch: _openExplore,
        onExplore: () => _openExplore(),
        onContribute: () => setState(() => _selectedIndex = 2),
      ),
      _exploreInitialized
          ? ExploreScreen(initialQuery: _searchQuery, draft: widget.exploreDraft, autosaveController: widget.autosaveController)
          : const SizedBox.shrink(),
      ContributionScreen(draft: widget.contributionDraft, autosaveController: widget.autosaveController),
      const LearnScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) => setState(() {
          _selectedIndex = index;
          if (index == 1) _exploreInitialized = true;
        }),
        destinations: const [
          NavigationDestination(icon: Icon(Iconsax.home_2), label: 'Accueil'),
          NavigationDestination(icon: Icon(Iconsax.search_normal_1), label: 'Explorer'),
          NavigationDestination(icon: Icon(Iconsax.add_circle), label: 'Contribuer'),
          NavigationDestination(icon: Icon(Iconsax.book_1), label: 'Apprendre'),
        ],
      ),
    );
  }
}
