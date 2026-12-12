import 'dart:async';

import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:continuum_drafts/continuum_drafts.dart';

import '../../core/auth/auth_session_controller.dart';
import '../account/account_screen.dart';
import '../contribute/contribution_screen.dart';
import '../explore/explore_screen.dart';
import '../home/home_screen.dart';
import '../learn/learn_screen.dart';
import '../review/review_screen.dart';

class HlangShell extends StatefulWidget {
  const HlangShell({
    required this.contributionDraft,
    required this.exploreDraft,
    required this.autosaveController,
    required this.authSession,
    super.key,
  });

  final DraftSession contributionDraft;
  final DraftSession exploreDraft;
  final DraftAutosaveController autosaveController;
  final AuthSessionController authSession;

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

  Future<void> _checkpointBeforeLeavingExplore() async {
    try {
      final result = await widget.autosaveController.checkpointNow();
      if (result.failed.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Certaines modifications restent à sauvegarder.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('La sauvegarde a échoué. Réessaie avant de quitter Explorer.'),
          ),
        );
      }
    }
  }

  void _selectDestination(int index) {
    if (_selectedIndex == 1 && index != 1) {
      unawaited(_checkpointBeforeLeavingExplore());
    }
    setState(() {
      _selectedIndex = index;
      if (index == 1) _exploreInitialized = true;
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
          ? ExploreScreen(
              initialQuery: _searchQuery,
              draft: widget.exploreDraft,
              autosaveController: widget.autosaveController,
              authSession: widget.authSession,
            )
          : const SizedBox.shrink(),
      ContributionScreen(
        draft: widget.contributionDraft,
        autosaveController: widget.autosaveController,
      ),
      const ReviewScreen(),
      const LearnScreen(),
      AccountScreen(authSession: widget.authSession),
    ];

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _selectDestination,
        destinations: const [
          NavigationDestination(icon: Icon(Iconsax.home_2), label: 'Accueil'),
          NavigationDestination(icon: Icon(Iconsax.search_normal_1), label: 'Explorer'),
          NavigationDestination(icon: Icon(Iconsax.add_circle), label: 'Contribuer'),
          NavigationDestination(icon: Icon(Iconsax.shield_tick), label: 'Vérifier'),
          NavigationDestination(icon: Icon(Iconsax.book_1), label: 'Apprendre'),
          NavigationDestination(icon: Icon(Icons.person_outline), label: 'Compte'),
        ],
      ),
    );
  }
}
