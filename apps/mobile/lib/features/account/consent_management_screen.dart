import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/consent_api.dart';
import '../../core/auth/auth_session_controller.dart';

class ConsentManagementScreen extends StatefulWidget {
  const ConsentManagementScreen({required this.authSession, super.key});
  final AuthSessionController authSession;

  @override
  State<ConsentManagementScreen> createState() => _ConsentManagementScreenState();
}

class _ConsentManagementScreenState extends State<ConsentManagementScreen> {
  late final ConsentApi _api;
  Map<String, ConsentRecord> _records = {};
  bool _loading = true;
  String? _error;
  String? _busyPurpose;

  static const _purposes = <({String id, String title, String description})>[
    (
      id: 'community_playback',
      title: 'Écoute par les réviseurs',
      description: 'Autoriser les réviseurs de la communauté à écouter tes enregistrements pour vérifier leur qualité.',
    ),
    (
      id: 'research',
      title: 'Recherche scientifique',
      description: 'Autoriser l’utilisation de tes contributions dans des travaux de recherche.',
    ),
    (
      id: 'model_training',
      title: 'Entraînement de modèles',
      description: 'Autoriser l’utilisation de tes contributions pour entraîner ou évaluer des modèles linguistiques et vocaux.',
    ),
    (
      id: 'public_distribution',
      title: 'Diffusion publique',
      description: 'Autoriser la redistribution de tes contributions dans des corpus ou jeux de données accessibles publiquement.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _api = ConsentApi(accessToken: widget.authSession.requireAccessToken);
    unawaited(_load());
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final items = await _api.list();
      if (!mounted) return;
      setState(() {
        _records = {for (final item in items) item.purpose: item};
        _loading = false;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _loading = false; });
    }
  }

  Future<void> _change(String purpose, bool granted) async {
    final previous = _records[purpose];
    setState(() => _busyPurpose = purpose);
    try {
      final updated = await _api.set(purpose: purpose, granted: granted);
      if (!mounted) return;
      setState(() => _records[purpose] = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(granted
            ? 'Autorisation enregistrée.'
            : 'Autorisation retirée.')),
      );
    } on Exception catch (error) {
      if (!mounted) return;
      if (previous != null) setState(() => _records[purpose] = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    } finally {
      if (mounted) setState(() => _busyPurpose = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes autorisations'),
        actions: [
          IconButton(
            tooltip: 'Actualiser',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.shield_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Icon(Icons.privacy_tip_outlined, size: 38),
                    const SizedBox(height: 12),
                    Text(
                      'Tu gardes le contrôle de tes contributions',
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Chaque autorisation est indépendante et facultative. Elles sont désactivées tant que tu ne les accordes pas. Tu peux les retirer à tout moment.',
                      style: Theme.of(context).textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    for (final purpose in _purposes)
                      Card(
                        child: SwitchListTile.adaptive(
                          value: _records[purpose.id]?.isGranted ?? false,
                          onChanged: _busyPurpose != null
                              ? null
                              : (value) => _change(purpose.id, value),
                          title: Text(purpose.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(purpose.description),
                          ),
                          secondary: _busyPurpose == purpose.id
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Icon(
                                  _records[purpose.id]?.isGranted == true
                                      ? Icons.check_circle_outline
                                      : Icons.lock_outline,
                                  color: _records[purpose.id]?.isGranted == true
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Text(
                      'Version du texte de consentement : hlang-consent-v1',
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
    );
  }
}
