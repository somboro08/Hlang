import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/privacy_api.dart';
import '../../core/auth/auth_session_controller.dart';

class PrivacyManagementScreen extends StatefulWidget {
  const PrivacyManagementScreen({required this.authSession, super.key});

  final AuthSessionController authSession;

  @override
  State<PrivacyManagementScreen> createState() => _PrivacyManagementScreenState();
}

class _PrivacyManagementScreenState extends State<PrivacyManagementScreen> {
  late final PrivacyApi _api;
  List<PrivacyRequestRecord> _requests = [];
  bool _loading = true;
  bool _exporting = false;
  String? _busyType;
  String? _error;

  @override
  void initState() {
    super.initState();
    _api = PrivacyApi(accessToken: widget.authSession.requireAccessToken);
    unawaited(_load());
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final requests = await _api.listRequests();
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _loading = false;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final data = await _api.exportMyData();
      if (!mounted) return;
      final formatted = const JsonEncoder.withIndent('  ').convert(data);
      final directory = await getTemporaryDirectory();
      final exportFile = File(
        '${directory.path}/hlang-data-export-${DateTime.now().toUtc().millisecondsSinceEpoch}.json',
      );
      await exportFile.writeAsString(formatted, flush: true);
      if (!await exportFile.exists() || await exportFile.length() == 0) {
        throw const PrivacyApiException('Le fichier d’export n’a pas pu être créé.');
      }
      await Share.shareXFiles(
        [XFile(exportFile.path, mimeType: 'application/json', name: 'hlang-data-export.json')],
        subject: 'Export de mes données HLang',
        text: 'Archive JSON de tes données personnelles HLang.',
      );
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Export de mes données'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: SelectableText(
                formatted,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Fermer'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: formatted));
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Export JSON copié dans le presse-papiers.')),
                  );
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copier le JSON'),
            ),
          ],
        ),
      );
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _requestDeletion() async {
    final passwordController = TextEditingController();
    final confirmationController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Supprimer définitivement le compte ?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Cette action est irréversible. Ton profil, tes fichiers audio et images personnels, tes votes et tes contributions non conservées dans le corpus seront supprimés. Les entrées lexicales et unités pédagogiques conservées pour le corpus resteront sans attribution personnelle. Un identifiant technique pseudonymisé, sans e-mail ni profil, sera conservé pour bloquer les anciens jetons de session.',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: passwordController,
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Mot de passe actuel',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirmationController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Tape SUPPRIMER pour confirmer',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setDialogState(() {}),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: passwordController.text.isNotEmpty &&
                      confirmationController.text.trim() == 'SUPPRIMER'
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const Text('Supprimer mon compte'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      passwordController.dispose();
      confirmationController.dispose();
      return;
    }

    setState(() => _busyType = 'deletion');
    try {
      final reauthenticated = await widget.authSession.reauthenticateWithPassword(
        password: passwordController.text,
      );
      if (!reauthenticated) {
        throw PrivacyApiException(
          widget.authSession.message ?? 'Le mot de passe n’a pas pu être vérifié.',
        );
      }
      final currentRequests = await _api.listRequests();
      PrivacyRequestRecord? deletionRequest;
      for (final request in currentRequests) {
        if (request.requestType == 'deletion' && request.status == 'requested') {
          deletionRequest = request;
          break;
        }
      }
      if (deletionRequest == null) {
        try {
          deletionRequest = await _api.createRequest('deletion');
        } on PrivacyApiException catch (error) {
          if (error.statusCode != 409) rethrow;
          final refreshedRequests = await _api.listRequests();
          for (final request in refreshedRequests) {
            if (request.requestType == 'deletion' && request.status == 'requested') {
              deletionRequest = request;
              break;
            }
          }
          if (deletionRequest == null) rethrow;
        }
      }
      await _api.confirmDeletion(deletionRequest.id);
      await widget.authSession.signOut();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Demande confirmée. La suppression sécurisée est lancée et ta session est fermée.'),
          ),
        );
      }
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      passwordController.dispose();
      confirmationController.dispose();
      if (mounted) setState(() => _busyType = null);
    }
  }

  String _typeLabel(String type) => switch (type) {
        'export' => 'Export des données',
        'deletion' => 'Suppression du compte',
        _ => type,
      };

  String _statusLabel(String status) => switch (status) {
        'requested' => 'Demandée',
        'processing' => 'Suppression en cours',
        'completed' => 'Terminée',
        'rejected' => 'Refusée',
        'cancelled' => 'Annulée',
        _ => status,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Confidentialité et données'),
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
                  padding: const EdgeInsets.all(20),
                  children: [
                    const Icon(Icons.privacy_tip_outlined, size: 42),
                    const SizedBox(height: 12),
                    Text(
                      'Tes données restent sous ton contrôle',
                      style: theme.textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Consulte une copie structurée des données associées à ton compte ou enregistre une demande de suppression.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 22),
                    FilledButton.icon(
                      onPressed: _exporting ? null : _export,
                      icon: _exporting
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.download_outlined),
                      label: Text(_exporting ? 'Préparation…' : 'Exporter mes données'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _busyType == null ? _requestDeletion : null,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Supprimer définitivement mon compte'),
                    ),
                    const SizedBox(height: 26),
                    Text('Historique des demandes', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    if (_requests.isEmpty)
                      const Text('Aucune demande enregistrée.')
                    else
                      for (final request in _requests)
                        Card(
                          child: ListTile(
                            leading: Icon(
                              request.requestType == 'deletion'
                                  ? Icons.delete_outline
                                  : Icons.file_download_outlined,
                            ),
                            title: Text(_typeLabel(request.requestType)),
                            subtitle: Text(
                              '${_statusLabel(request.status)} · ${request.requestedAt.toString()}',
                            ),
                            trailing: request.status == 'requested' || request.status == 'processing'
                                ? const Icon(Icons.schedule)
                                : const Icon(Icons.check_circle_outline),
                          ),
                        ),
                    const SizedBox(height: 14),
                    Text(
                      'À noter : l’export contient les données structurées et les métadonnées de tes contributions. Les fichiers audio et images eux-mêmes ne sont pas encore inclus dans ce fichier.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
    );
  }
}
