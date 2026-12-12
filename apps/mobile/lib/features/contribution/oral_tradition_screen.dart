import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:image_picker/image_picker.dart';

import 'package:flutter/material.dart';

import '../../core/api/oral_tradition_api.dart';
import '../../core/api/media_asset_api.dart';
import '../../core/auth/auth_session_controller.dart';

class OralTraditionScreen extends StatefulWidget {
  const OralTraditionScreen({required this.authSession, super.key});
  final AuthSessionController authSession;

  @override
  State<OralTraditionScreen> createState() => _OralTraditionScreenState();
}

class _OralTraditionScreenState extends State<OralTraditionScreen>
    with SingleTickerProviderStateMixin {
  late final OralTraditionApi _api;
  late final MediaAssetApi _mediaApi;
  final ImagePicker _imagePicker = ImagePicker();
  late final TabController _tabs;
  final _formKey = GlobalKey<FormState>();
  final _language = TextEditingController(text: 'bba');
  final _title = TextEditingController();
  final _original = TextEditingController();
  final _translation = TextEditingController();
  final _contextNote = TextEditingController();
  final _genre = TextEditingController();

  SpeakerProfileRef? _speaker;
  List<OralTraditionRecord> _mine = [];
  List<OralTraditionRecord> _public = [];
  List<MediaAssetRecord> _mediaAssets = [];
  String _recordType = 'proverb';
  String _attribution = 'anonymous';
  bool _loading = true;
  bool _saving = false;
  String? _uploadingMediaFor;
  String? _error;

  @override
  void initState() {
    super.initState();
    _api = OralTraditionApi(accessToken: widget.authSession.requireAccessToken);
    _mediaApi = MediaAssetApi(accessToken: widget.authSession.requireAccessToken);
    _tabs = TabController(length: 2, vsync: this);
    unawaited(_load());
  }

  @override
  void dispose() {
    _api.close();
    _mediaApi.close();
    _tabs.dispose();
    _language.dispose();
    _title.dispose();
    _original.dispose();
    _translation.dispose();
    _contextNote.dispose();
    _genre.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _api.speakerProfile(),
        _api.listMine(),
        _api.listPublic(languageCode: _language.text.trim().isEmpty ? 'bba' : _language.text.trim()),
        _mediaApi.listMine(),
      ]);
      if (!mounted) return;
      setState(() {
        _speaker = results[0] as SpeakerProfileRef;
        _mine = results[1] as List<OralTraditionRecord>;
        _public = results[2] as List<OralTraditionRecord>;
        _mediaAssets = results[3] as List<MediaAssetRecord>;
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

  Future<void> _create({required bool submit}) async {
    if (!(_formKey.currentState?.validate() ?? false) || _speaker == null) return;
    setState(() => _saving = true);
    try {
      final record = await _api.create(
        languageCode: _language.text.trim(),
        recordType: _recordType,
        title: _title.text.trim(),
        originalText: _original.text.trim(),
        speakerId: _speaker!.id,
        translationText: _translation.text.trim(),
        contextNote: _contextNote.text.trim(),
        genre: _genre.text.trim(),
        attributionMode: _attribution,
      );
      if (submit) await _api.submit(record.id);
      if (!mounted) return;
      _title.clear();
      _original.clear();
      _translation.clear();
      _contextNote.clear();
      _genre.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(submit
              ? 'Contribution envoyée pour vérification.'
              : 'Brouillon enregistré.'),
        ),
      );
      await _load();
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _uploadImage(OralTraditionRecord record) async {
    if (_speaker == null || _uploadingMediaFor != null) return;
    final picked = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1800,
      maxHeight: 1800,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Image vide ou supérieure à 10 Mo.')),
        );
      }
      return;
    }
    final mimeType = _detectImageMime(bytes);
    if (mimeType == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Format non pris en charge. Utilise JPEG, PNG ou WebP.')),
        );
      }
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirmer les droits sur cette image'),
        content: const Text(
          'Confirme que tu as créé cette image ou que tu disposes des droits nécessaires pour la partager avec la communauté HLang. Elle restera privée jusqu’à sa vérification.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Je confirme'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _uploadingMediaFor = record.id);
    try {
      final checksum = sha256.convert(bytes).toString();
      final ticket = await _mediaApi.createUpload(
        oralTraditionId: record.id,
        speakerId: _speaker!.id,
        mimeType: mimeType,
        fileSizeBytes: bytes.length,
        checksumSha256: checksum,
        rightsEvidence: 'creator_attestation_v1: owner confirms rights for HLang community use',
      );
      await _mediaApi.uploadBytes(
        ticket: ticket,
        bytes: bytes,
        mimeType: mimeType,
      );
      await _mediaApi.completeUpload(ticket.assetId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Image envoyée. Elle attend la vérification des droits et du contenu.')),
      );
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingMediaFor = null);
    }
  }

  String? _detectImageMime(List<int> bytes) {
    if (bytes.length >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71 &&
        bytes[4] == 13 && bytes[5] == 10 && bytes[6] == 26 && bytes[7] == 10) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }

  String _mediaStatusLabel(String status) => switch (status) {
        'pending_upload' => 'Transfert en attente',
        'pending_review' => 'En modération',
        'approved' => 'Validée',
        'rejected' => 'Refusée',
        'removed' => 'Supprimée',
        _ => status,
      };

  Future<void> _publishRecord(OralTraditionRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rendre ce contenu public ?'),
        content: const Text(
          'Le proverbe ou le chant pourra être consulté publiquement. Cette action exige que tu aies activé l’autorisation « Diffusion publique » dans tes autorisations.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Publier')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _api.setVisibility(record.id, 'public');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Contenu rendu public.')),
      );
      await _load();
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _removeMedia(MediaAssetRecord asset) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer cette image ?'),
        content: const Text('L’image sera retirée du stockage et ne sera plus accessible dans HLang.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _mediaApi.deleteAsset(asset.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Image supprimée.')),
      );
      await _load();
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  String _typeLabel(String type) => type == 'song' ? 'Chant' : 'Proverbe';

  String _statusLabel(String status) => switch (status) {
        'draft' => 'Brouillon',
        'under_review' => 'En vérification',
        'published' => 'Validé',
        'rejected' => 'À corriger',
        'archived' => 'Archivé',
        _ => status,
      };

  Widget _recordTile(OralTraditionRecord record, {bool own = false}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(record.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                Text(_typeLabel(record.recordType), style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(record.originalText),
            if ((record.translationText ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(record.translationText!, style: Theme.of(context).textTheme.bodyMedium),
            ],
            if ((record.contextNote ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(record.contextNote!, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Text(record.languageCode, style: Theme.of(context).textTheme.labelSmall),
                const Spacer(),
                if (own)
                  Text(
                    _statusLabel(record.publicationStatus),
                    style: TextStyle(
                      color: record.publicationStatus == 'published'
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else if (record.speakerName != null)
                  Text(record.speakerName!, style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
            if (own && record.publicationStatus == 'published' && record.visibility != 'public') ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _publishRecord(record),
                  icon: const Icon(Icons.public),
                  label: const Text('Rendre public'),
                ),
              ),
            ],
            if (own) ...[
              for (final asset in _mediaAssets.where((item) => item.oralTraditionId == record.id)) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.image_outlined, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_mediaStatusLabel(asset.status))),
                    IconButton(
                      tooltip: 'Supprimer cette image',
                      onPressed: () => _removeMedia(asset),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
                if (asset.status == 'approved')
                  FutureBuilder<Uri>(
                    future: _mediaApi.imageUrl(asset.id),
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Padding(
                          padding: EdgeInsets.all(12),
                          child: LinearProgressIndicator(),
                        );
                      }
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          snapshot.data.toString(),
                          height: 160,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Text('Aperçu indisponible.'),
                        ),
                      );
                    },
                  ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _uploadingMediaFor == null
                      ? () => _uploadImage(record)
                      : null,
                  icon: _uploadingMediaFor == record.id
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('Ajouter une image'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _contributionTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Nouvelle contribution', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _language,
                    decoration: const InputDecoration(labelText: 'Code de langue', hintText: 'bba'),
                    validator: (value) {
                      final code = value?.trim() ?? '';
                      return RegExp(r'^[a-z0-9-]{2,16}$').hasMatch(code)
                          ? null
                          : 'Code de langue invalide.';
                    },
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'proverb', label: Text('Proverbe'), icon: Icon(Icons.format_quote)),
                      ButtonSegment(value: 'song', label: Text('Chant'), icon: Icon(Icons.music_note)),
                    ],
                    selected: {_recordType},
                    onSelectionChanged: _saving ? null : (value) => setState(() => _recordType = value.first),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _title,
                    maxLength: 180,
                    decoration: const InputDecoration(labelText: 'Titre ou intitulé'),
                    validator: (value) => (value?.trim().isEmpty ?? true) ? 'Un titre est requis.' : null,
                  ),
                  TextFormField(
                    controller: _original,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: 12000,
                    decoration: InputDecoration(
                      labelText: _recordType == 'song' ? 'Paroles dans la langue d’origine' : 'Texte original',
                      alignLabelWithHint: true,
                    ),
                    validator: (value) => (value?.trim().isEmpty ?? true) ? 'Le texte original est requis.' : null,
                  ),
                  TextFormField(
                    controller: _translation,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 12000,
                    decoration: const InputDecoration(labelText: 'Traduction (facultative)'),
                  ),
                  TextFormField(
                    controller: _contextNote,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 4000,
                    decoration: const InputDecoration(labelText: 'Contexte, explication ou occasion (facultatif)'),
                  ),
                  TextFormField(
                    controller: _genre,
                    maxLength: 80,
                    decoration: InputDecoration(
                      labelText: _recordType == 'song' ? 'Genre du chant (facultatif)' : 'Catégorie (facultatif)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _attribution,
                    decoration: const InputDecoration(labelText: 'Attribution'),
                    items: const [
                      DropdownMenuItem(value: 'anonymous', child: Text('Anonyme')),
                      DropdownMenuItem(value: 'named', child: Text('Afficher mon nom')),
                    ],
                    onChanged: _saving ? null : (value) => setState(() => _attribution = value ?? 'anonymous'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Aucun contenu Bariba n’est prérempli. Saisis uniquement un texte que tu connais et que tu es autorisé à partager.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _saving ? null : () => _create(submit: false),
                          child: const Text('Enregistrer'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: _saving ? null : () => _create(submit: true),
                          child: _saving
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Text('Envoyer en vérification'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text('Mes contributions', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (_mine.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Text('Tu n’as pas encore de proverbe ou de chant enregistré.'),
          )
        else
          for (final record in _mine) _recordTile(record, own: true),
      ],
    );
  }

  Widget _catalogTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: _public.isEmpty
          ? ListView(
              children: const [
                SizedBox(height: 100),
                Icon(Icons.library_music_outlined, size: 42),
                SizedBox(height: 12),
                Center(child: Text('Aucun contenu public validé pour le moment.')),
                SizedBox(height: 8),
                Center(child: Text('Les contenus apparaîtront ici après vérification et autorisation de diffusion.')),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [for (final record in _public) _recordTile(record)],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Proverbes et chants'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Contribuer'),
            Tab(text: 'Explorer'),
          ],
        ),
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
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabs,
                  children: [_contributionTab(), _catalogTab()],
                ),
    );
  }
}
