import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';

class CorpusItem {
  const CorpusItem({
    required this.id,
    required this.languageCode,
    required this.type,
    required this.text,
    this.description,
    this.categoryId,
    this.categoryLabel,
  });

  final String id;
  final String languageCode;
  final String type;
  final String text;
  final String? description;
  final String? categoryId;
  final String? categoryLabel;

  Map<String, dynamic> toJson() => {
        'id': id,
        'language_code': languageCode,
        'type': type,
        'text': text,
        if (description != null) 'description': description,
        if (categoryId != null) 'category_id': categoryId,
        if (categoryLabel != null) 'category_label': categoryLabel,
      };

  factory CorpusItem.fromJson(Map<String, dynamic> json) => CorpusItem(
        id: json['id'] as String,
        languageCode: json['language_code'] as String,
        type: json['type'] as String,
        text: json['text'] as String,
        description: json['description'] as String?,
        categoryId: json['category_id'] as String?,
        categoryLabel: json['category_label'] as String?,
      );
}


class CorpusLanguage {
  const CorpusLanguage({required this.code, required this.name, this.endonym, this.isActive = true});
  final String code;
  final String name;
  final String? endonym;
  final bool isActive;

  String get displayName =>
      endonym == null || endonym!.trim().isEmpty || endonym == name
          ? name
          : '$name · $endonym';

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        if (endonym != null) 'endonym': endonym,
        'is_active': isActive,
      };

  factory CorpusLanguage.fromJson(Map<String, dynamic> json) => CorpusLanguage(
        code: json['code'] as String,
        name: json['name'] as String,
        endonym: json['endonym'] as String?,
        isActive: json['is_active'] as bool? ?? true,
      );
}

class CorpusSense {
  const CorpusSense({
    required this.id,
    required this.definition,
    this.partOfSpeech,
    this.usageNote,
    this.dialectId,
    this.sortOrder = 0,
  });

  final String id;
  final String definition;
  final String? partOfSpeech;
  final String? usageNote;
  final String? dialectId;
  final int sortOrder;

  Map<String, dynamic> toJson() => {
        'id': id,
        'definition': definition,
        if (partOfSpeech != null) 'part_of_speech': partOfSpeech,
        if (usageNote != null) 'usage_note': usageNote,
        if (dialectId != null) 'dialect_id': dialectId,
        'sort_order': sortOrder,
      };

  factory CorpusSense.fromJson(Map<String, dynamic> json) => CorpusSense(
        id: json['id'] as String,
        definition: json['definition'] as String,
        partOfSpeech: json['part_of_speech'] as String?,
        usageNote: json['usage_note'] as String?,
        dialectId: json['dialect_id'] as String?,
        sortOrder: json['sort_order'] as int? ?? 0,
      );
}

class CorpusTranslation {
  const CorpusTranslation({
    required this.id,
    required this.languageCode,
    required this.text,
    required this.status,
    this.dialectId,
    this.orthographyId,
  });

  final String id;
  final String languageCode;
  final String text;
  final String status;
  final String? dialectId;
  final String? orthographyId;

  Map<String, dynamic> toJson() => {
        'id': id,
        'language_code': languageCode,
        'text': text,
        'status': status,
        if (dialectId != null) 'dialect_id': dialectId,
        if (orthographyId != null) 'orthography_id': orthographyId,
      };

  factory CorpusTranslation.fromJson(Map<String, dynamic> json) =>
      CorpusTranslation(
        id: json['id'] as String,
        languageCode: json['language_code'] as String,
        text: json['text'] as String,
        status: json['status'] as String,
        dialectId: json['dialect_id'] as String?,
        orthographyId: json['orthography_id'] as String?,
      );
}

class CorpusExample {
  const CorpusExample({
    required this.id,
    this.sourceLanguageCode,
    this.sourceText,
    this.targetLanguageCode,
    this.targetText,
    this.context,
  });

  final String id;
  final String? sourceLanguageCode;
  final String? sourceText;
  final String? targetLanguageCode;
  final String? targetText;
  final String? context;

  Map<String, dynamic> toJson() => {
        'id': id,
        if (sourceLanguageCode != null) 'source_language_code': sourceLanguageCode,
        if (sourceText != null) 'source_text': sourceText,
        if (targetLanguageCode != null) 'target_language_code': targetLanguageCode,
        if (targetText != null) 'target_text': targetText,
        if (context != null) 'context': context,
      };

  factory CorpusExample.fromJson(Map<String, dynamic> json) => CorpusExample(
        id: json['id'] as String,
        sourceLanguageCode: json['source_language_code'] as String?,
        sourceText: json['source_text'] as String?,
        targetLanguageCode: json['target_language_code'] as String?,
        targetText: json['target_text'] as String?,
        context: json['context'] as String?,
      );
}

class CorpusRelation {
  const CorpusRelation({
    required this.id,
    required this.relationKind,
    required this.relatedItemId,
    required this.relatedLanguageCode,
    required this.relatedText,
    required this.direction,
    this.note,
  });

  final String id;
  final String relationKind;
  final String relatedItemId;
  final String relatedLanguageCode;
  final String relatedText;
  final String direction;
  final String? note;

  Map<String, dynamic> toJson() => {
        'id': id,
        'relation_kind': relationKind,
        'related_item_id': relatedItemId,
        'related_language_code': relatedLanguageCode,
        'related_text': relatedText,
        'direction': direction,
        if (note != null) 'note': note,
      };

  factory CorpusRelation.fromJson(Map<String, dynamic> json) => CorpusRelation(
        id: json['id'] as String,
        relationKind: json['relation_kind'] as String,
        relatedItemId: json['related_item_id'] as String,
        relatedLanguageCode: json['related_language_code'] as String,
        relatedText: json['related_text'] as String,
        direction: json['direction'] as String? ?? 'outgoing',
        note: json['note'] as String?,
      );
}

class CorpusVariant {
  const CorpusVariant({
    required this.id,
    required this.form,
    required this.variantKind,
    this.dialectId,
    this.orthographyId,
    this.note,
  });

  final String id;
  final String form;
  final String variantKind;
  final String? dialectId;
  final String? orthographyId;
  final String? note;

  Map<String, dynamic> toJson() => {
        'id': id,
        'form': form,
        'variant_kind': variantKind,
        if (dialectId != null) 'dialect_id': dialectId,
        if (orthographyId != null) 'orthography_id': orthographyId,
        if (note != null) 'note': note,
      };

  factory CorpusVariant.fromJson(Map<String, dynamic> json) => CorpusVariant(
        id: json['id'] as String,
        form: json['form'] as String,
        variantKind: json['variant_kind'] as String,
        dialectId: json['dialect_id'] as String?,
        orthographyId: json['orthography_id'] as String?,
        note: json['note'] as String?,
      );
}

class CorpusItemDetail {
  const CorpusItemDetail({
    required this.item,
    required this.senses,
    required this.translations,
    required this.examples,
    this.relations = const [],
    this.variants = const [],
  });

  final CorpusItem item;
  final List<CorpusSense> senses;
  final List<CorpusTranslation> translations;
  final List<CorpusExample> examples;
  final List<CorpusRelation> relations;
  final List<CorpusVariant> variants;

  Map<String, dynamic> toJson() => {
        ...item.toJson(),
        'senses': senses.map((sense) => sense.toJson()).toList(),
        'translations': translations.map((translation) => translation.toJson()).toList(),
        'examples': examples.map((example) => example.toJson()).toList(),
        'relations': relations.map((relation) => relation.toJson()).toList(),
        'variants': variants.map((variant) => variant.toJson()).toList(),
      };

  factory CorpusItemDetail.fromJson(Map<String, dynamic> json) =>
      CorpusItemDetail(
        item: CorpusItem.fromJson(json),
        senses: (json['senses'] as List<dynamic>? ?? const [])
            .map((entry) => CorpusSense.fromJson(Map<String, dynamic>.from(entry as Map)))
            .toList(growable: false),
        translations: (json['translations'] as List<dynamic>? ?? const [])
            .map((entry) => CorpusTranslation.fromJson(Map<String, dynamic>.from(entry as Map)))
            .toList(growable: false),
        examples: (json['examples'] as List<dynamic>? ?? const [])
            .map((entry) => CorpusExample.fromJson(Map<String, dynamic>.from(entry as Map)))
            .toList(growable: false),
        relations: (json['relations'] as List<dynamic>? ?? const [])
            .map((entry) => CorpusRelation.fromJson(Map<String, dynamic>.from(entry as Map)))
            .toList(growable: false),
        variants: (json['variants'] as List<dynamic>? ?? const [])
            .map((entry) => CorpusVariant.fromJson(Map<String, dynamic>.from(entry as Map)))
            .toList(growable: false),
      );
}


class CorpusCategory {
  const CorpusCategory({
    required this.id,
    required this.slug,
    required this.label,
    this.languageCode,
    this.parentId,
    this.description,
    this.sortOrder = 0,
  });

  final String id;
  final String slug;
  final String label;
  final String? languageCode;
  final String? parentId;
  final String? description;
  final int sortOrder;

  factory CorpusCategory.fromJson(Map<String, dynamic> json) => CorpusCategory(
        id: json['id'] as String,
        slug: json['slug'] as String,
        label: json['label'] as String,
        languageCode: json['language_code'] as String?,
        parentId: json['parent_id'] as String?,
        description: json['description'] as String?,
        sortOrder: json['sort_order'] as int? ?? 0,
      );
}

class CorpusItemPage {
  const CorpusItemPage({
    required this.items,
    required this.hasMore,
    this.nextCursor,
  });

  final List<CorpusItem> items;
  final bool hasMore;
  final String? nextCursor;

  factory CorpusItemPage.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    if (rawItems is! List) throw const FormatException('Expected items array');
    final cursor = json['next_cursor'];
    return CorpusItemPage(
      items: rawItems
          .map((entry) => CorpusItem.fromJson(Map<String, dynamic>.from(entry as Map)))
          .toList(growable: false),
      hasMore: json['has_more'] as bool? ?? false,
      nextCursor: cursor is String && cursor.isNotEmpty ? cursor : null,
    );
  }
}

class CorpusApiException implements Exception {
  const CorpusApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class CorpusApi {
  CorpusApi({
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
  })  : _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final http.Client _client;
  final Uri _baseUri;

  Future<List<CorpusLanguage>> listLanguages() async {
    final uri = _baseUri.resolve('/v1/languages');
    late final http.Response response;
    try {
      response = await _client.get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 8));
    } on Exception catch (error) {
      throw CorpusApiException('Impossible de charger les langues : $error');
    }
    if (response.statusCode != 200) {
      throw CorpusApiException(
        'Le catalogue des langues est indisponible (statut ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) throw const FormatException('Expected a JSON array');
      return decoded
          .map((entry) => CorpusLanguage.fromJson(Map<String, dynamic>.from(entry as Map)))
          .where((language) => language.isActive)
          .toList(growable: false);
    } on FormatException catch (error) {
      throw CorpusApiException('Catalogue des langues invalide : $error');
    } on TypeError catch (error) {
      throw CorpusApiException('Structure du catalogue invalide : $error');
    }
  }


  Future<List<CorpusCategory>> listCategories({required String languageCode}) async {
    final uri = _baseUri.resolve('/v1/categories').replace(
      queryParameters: {'language_code': languageCode},
    );
    late final http.Response response;
    try {
      response = await _client.get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 8));
    } on Exception catch (error) {
      throw CorpusApiException('Impossible de charger les catégories : $error');
    }
    if (response.statusCode != 200) {
      throw CorpusApiException(
        'Le catalogue des catégories est indisponible (statut ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) throw const FormatException('Expected category array');
      return decoded
          .map((entry) => CorpusCategory.fromJson(Map<String, dynamic>.from(entry as Map)))
          .toList(growable: false);
    } on Object catch (error) {
      throw CorpusApiException('Catalogue des catégories invalide : $error');
    }
  }

  Future<CorpusItemPage> listItemsPage({
    required String languageCode,
    String query = '',
    String? categoryId,
    String? type,
    String? cursor,
    int limit = 30,
  }) async {
    final parameters = <String, String>{
      'language_code': languageCode,
      'limit': limit.clamp(1, 100).toString(),
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
      if (type != null && type.isNotEmpty) 'type': type,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final uri = _baseUri.resolve('/v1/items/page').replace(queryParameters: parameters);
    late final http.Response response;
    try {
      response = await _client.get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));
    } on Exception catch (error) {
      throw CorpusApiException('Impossible de charger le corpus : $error');
    }
    if (response.statusCode != 200) {
      throw CorpusApiException(
        'Le corpus est indisponible (statut ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return CorpusItemPage.fromJson(Map<String, dynamic>.from(decoded as Map));
    } on Object catch (error) {
      throw CorpusApiException('Réponse paginée du corpus invalide : $error');
    }
  }

  Future<List<CorpusItem>> listItems({
    required String languageCode,
    String query = '',
    int limit = 50,
  }) async {
    final uri = _baseUri.resolve('/v1/items').replace(
      queryParameters: {
        'language_code': languageCode,
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'limit': limit.clamp(1, 100).toString(),
      },
    );

    late final http.Response response;
    try {
      response = await _client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 8));
    } on Exception catch (error) {
      throw CorpusApiException('Impossible de joindre Hlang : $error');
    }

    if (response.statusCode != 200) {
      throw CorpusApiException(
        'Le serveur Hlang a répondu avec le statut ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    }

    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) {
        throw const FormatException('Expected a JSON array');
      }
      return decoded
          .map((entry) => CorpusItem.fromJson(
                Map<String, dynamic>.from(entry as Map),
              ))
          .toList(growable: false);
    } on FormatException catch (error) {
      throw CorpusApiException('Réponse Hlang invalide : $error');
    } on TypeError catch (error) {
      throw CorpusApiException('Structure de données Hlang invalide : $error');
    }
  }


  Future<CorpusItemDetail> getItem(String id) async {
    final uri = _baseUri.resolve('/v1/items/${Uri.encodeComponent(id)}');
    late final http.Response response;
    try {
      response = await _client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 8));
    } on Exception catch (error) {
      throw CorpusApiException('Impossible de joindre Hlang : $error');
    }
    if (response.statusCode != 200) {
      throw CorpusApiException(
        'La fiche Hlang est indisponible (statut ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return CorpusItemDetail.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
    } on FormatException catch (error) {
      throw CorpusApiException('Réponse Hlang invalide : $error');
    } on TypeError catch (error) {
      throw CorpusApiException('Structure de fiche Hlang invalide : $error');
    }
  }

  void close() => _client.close();
}
